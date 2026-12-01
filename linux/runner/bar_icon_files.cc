#include "bar_icon_files.h"

#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <unordered_set>

namespace {

constexpr gsize kMaxIconFileBytes = 16 * 1024 * 1024;
constexpr gsize kMaxIndexBytes = 256 * 1024;
constexpr int kMaxPictureSize = 640;
constexpr int kMaxSourceSide = 16 * 1024;
constexpr int64_t kMaxSourcePixels = 40 * 1024 * 1024;
constexpr size_t kMaxThemes = 16;
constexpr size_t kMaxThemeDirs = 1024;

struct IconFd {
  int fd;
  ~IconFd() {
    if (fd >= 0) close(fd);
  }
};

GBytes* read_icon_file(const std::string& path, gsize limit) {
  // Inspect the inode before opening it for I/O, while allowing icon symlinks.
  const IconFd entry{open(path.c_str(), O_PATH | O_CLOEXEC)};
  struct stat status;
  if (entry.fd < 0 || fstat(entry.fd, &status) != 0 || !S_ISREG(status.st_mode)) {
    return nullptr;
  }
  const auto fd_path = "/proc/self/fd/" + std::to_string(entry.fd);
  const IconFd file{open(fd_path.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC)};
  if (file.fd < 0 || fstat(file.fd, &status) != 0 || !S_ISREG(status.st_mode) ||
      status.st_size <= 0 || static_cast<uint64_t>(status.st_size) > limit) {
    return nullptr;
  }

  const auto length = static_cast<gsize>(status.st_size);
  g_autofree auto* bytes = static_cast<guchar*>(g_malloc(length));
  gsize offset = 0;
  while (offset < length) {
    const ssize_t count = read(file.fd, bytes + offset, length - offset);
    if (count < 0 && errno == EINTR) continue;
    if (count <= 0) return nullptr;
    offset += count;
  }
  // Growth never enlarges the read past the checked file size.
  char extra;
  ssize_t count;
  do {
    count = read(file.fd, &extra, sizeof(extra));
  } while (count < 0 && errno == EINTR);
  return count == 0 ? g_bytes_new_take(g_steal_pointer(&bytes), length) : nullptr;
}

struct IconDimensions {
  bool picture;
  bool valid = false;
};

void prepare_size(GdkPixbufLoader* loader, int width, int height, gpointer data) {
  auto* dimensions = static_cast<IconDimensions*>(data);
  dimensions->valid = width > 0 && height > 0 && width <= kMaxSourceSide &&
                      height <= kMaxSourceSide &&
                      static_cast<int64_t>(width) * height <= kMaxSourcePixels;
  if (!dimensions->valid) {
    gdk_pixbuf_loader_set_size(loader, 0, 0);
    return;
  }
  const int longest = std::max(width, height);
  const int size = dimensions->picture ? std::clamp(longest, kBarIconSize, kMaxPictureSize)
                                       : kBarIconSize;
  const double scale = static_cast<double>(size) / longest;
  gdk_pixbuf_loader_set_size(loader, std::max(1, static_cast<int>(std::round(width * scale))),
                            std::max(1, static_cast<int>(std::round(height * scale))));
}

GdkPixbuf* decode_icon(GBytes* bytes, bool picture) {
  if (bytes == nullptr || g_bytes_get_size(bytes) > kMaxIconFileBytes) return nullptr;
  IconDimensions dimensions{picture};
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
  g_signal_connect(loader, "size-prepared", G_CALLBACK(prepare_size), &dimensions);
  const bool written = gdk_pixbuf_loader_write_bytes(loader, bytes, nullptr);
  const bool closed = gdk_pixbuf_loader_close(loader, nullptr);
  if (!written || !closed || !dimensions.valid) return nullptr;
  auto* pixbuf = gdk_pixbuf_loader_get_pixbuf(loader);
  return pixbuf != nullptr ? GDK_PIXBUF(g_object_ref(pixbuf)) : nullptr;
}

GdkPixbuf* load_icon_file(const std::string& file, bool picture = false) {
  g_autoptr(GBytes) bytes = read_icon_file(file, kMaxIconFileBytes);
  return decode_icon(bytes, picture);
}

bool path_part(const std::string& part) {
  return !part.empty() && part != "." && part != ".." &&
      part.find_first_of("/\r\n") == std::string::npos;
}

bool relative_directory(const std::string& path) {
  size_t start = 0;
  for (;;) {
    const size_t end = path.find('/', start);
    if (!path_part(path.substr(start, end - start))) return false;
    if (end == std::string::npos) return true;
    start = end + 1;
  }
}

bool load_theme_index(GKeyFile* key, const std::string& directory) {
  g_autoptr(GBytes) bytes = read_icon_file(directory + "/index.theme", kMaxIndexBytes);
  if (bytes == nullptr) return false;
  gsize length = 0;
  const auto* data = static_cast<const char*>(g_bytes_get_data(bytes, &length));
  return g_key_file_load_from_data(key, data, length, G_KEY_FILE_NONE, nullptr);
}

int theme_integer(GKeyFile* key, const char* group, const char* entry, int fallback) {
  g_autoptr(GError) error = nullptr;
  const int value = g_key_file_get_integer(key, group, entry, &error);
  return error == nullptr ? std::clamp(value, 0, kMaxSourceSide) : fallback;
}

int directory_distance(GKeyFile* key, const char* group) {
  const int size = theme_integer(key, group, "Size", 0);
  if (size == 0) return -1;
  const int scale = std::max(1, theme_integer(key, group, "Scale", 1));
  g_autofree char* type = g_key_file_get_string(key, group, "Type", nullptr);
  int low = size;
  int high = size;
  if (g_strcmp0(type, "Scalable") == 0) {
    low = theme_integer(key, group, "MinSize", size);
    high = theme_integer(key, group, "MaxSize", size);
  } else if (type == nullptr || g_strcmp0(type, "Threshold") == 0) {
    const int threshold = theme_integer(key, group, "Threshold", 2);
    low -= threshold;
    high += threshold;
  }
  return std::max({0, low * scale - kBarIconSize, kBarIconSize - high * scale});
}

void append_indexed_dirs(GKeyFile* key, const std::string& root,
                         std::vector<std::string>& directories) {
  std::vector<std::pair<int, std::string>> candidates;
  for (const char* field : {"Directories", "ScaledDirectories"}) {
    g_auto(GStrv) parts = g_key_file_get_string_list(key, "Icon Theme", field, nullptr, nullptr);
    for (size_t i = 0; parts != nullptr && i < kMaxThemeDirs && parts[i] != nullptr; ++i) {
      if (!relative_directory(parts[i])) continue;
      const int distance = directory_distance(key, parts[i]);
      auto directory = root + "/" + parts[i];
      if (distance >= 0 && g_file_test(directory.c_str(), G_FILE_TEST_IS_DIR)) {
        candidates.emplace_back(distance, std::move(directory));
      }
    }
  }
  std::stable_sort(candidates.begin(), candidates.end(), [](const auto& a, const auto& b) {
    return a.first < b.first;
  });
  for (auto& candidate : candidates) directories.push_back(std::move(candidate.second));
}

void append_theme(const std::string& name, const std::string& root,
                  const std::vector<std::string>& desktop_paths,
                  std::unordered_set<std::string>& visited,
                  std::vector<std::string>& directories) {
  if (!path_part(name) || visited.size() >= kMaxThemes || !visited.insert(name).second) return;
  const auto theme_root = root + "/" + name;
  g_autoptr(GKeyFile) key = g_key_file_new();
  g_key_file_set_list_separator(key, ',');
  if (!load_theme_index(key, theme_root)) {
    bool found = false;
    for (const auto& path : desktop_paths) {
      if (load_theme_index(key, path + "/" + name)) {
        found = true;
        break;
      }
    }
    if (!found) return;
  }
  if (g_file_test(theme_root.c_str(), G_FILE_TEST_IS_DIR)) {
    append_indexed_dirs(key, theme_root, directories);
  }
  g_auto(GStrv) parents = g_key_file_get_string_list(key, "Icon Theme", "Inherits", nullptr, nullptr);
  for (size_t i = 0; parents != nullptr && parents[i] != nullptr && i < kMaxThemes; ++i) {
    append_theme(parents[i], root, desktop_paths, visited, directories);
  }
}

}  // namespace

GdkPixbuf* BarIconFiles::load(const std::string& name, const std::string& theme_path,
                             const std::string& default_file, bool picture) {
  if (g_path_is_absolute(name.c_str())) return load_icon_file(name, picture);
  if (!path_part(name)) return nullptr;

  if (g_path_is_absolute(theme_path.c_str())) {
    if (theme_path != custom_path_) {
      custom_path_ = theme_path;
      custom_dirs_.clear();
      if (g_file_test(theme_path.c_str(), G_FILE_TEST_IS_DIR)) {
        g_autoptr(GKeyFile) key = g_key_file_new();
        g_key_file_set_list_separator(key, ',');
        if (load_theme_index(key, theme_path)) append_indexed_dirs(key, theme_path, custom_dirs_);
        std::unordered_set<std::string> visited;
        for (const auto& theme : {desktop_theme, std::string("Adwaita"), std::string("gnome"),
                                  std::string("hicolor")}) {
          append_theme(theme, theme_path, desktop_paths, visited, custom_dirs_);
        }
        custom_dirs_.push_back(theme_path);
      }
    }
    for (const auto& dir : custom_dirs_) {
      for (const char* extension : {".png", ".svg", ".xpm", ""}) {
        if (auto* pixbuf = load_icon_file(dir + "/" + name + extension)) return pixbuf;
      }
    }
  }

  if (default_file.empty()) return nullptr;
  if (g_str_has_prefix(default_file.c_str(), "/org/gtk/libgtk/icons/")) {
    g_autoptr(GBytes) bytes = g_resources_lookup_data(default_file.c_str(),
                                                     G_RESOURCE_LOOKUP_FLAGS_NONE, nullptr);
    if (bytes != nullptr) return decode_icon(bytes, false);
  }
  return load_icon_file(default_file);
}
