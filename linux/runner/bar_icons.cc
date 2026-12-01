#include "bar_icons.h"

#include "bar_icon_files.h"

#include <gio/gdesktopappinfo.h>
#include <gtk/gtk.h>
#include <memory>
#include <string>
#include <vector>

namespace {

constexpr char kIconsChannel[] = "top.remya.bar/icons";

std::string normalized(const char* value) {
  if (value == nullptr) return {};
  g_autofree char* folded = g_utf8_casefold(value, -1);
  std::string result(folded);
  const std::string suffix = ".desktop";
  if (result.size() > suffix.size() &&
      result.compare(result.size() - suffix.size(), suffix.size(), suffix) == 0) {
    result.resize(result.size() - suffix.size());
  }
  return result;
}

std::string icon_file(GtkIconInfo* info) {
  if (info == nullptr) return {};
  const char* filename = gtk_icon_info_get_filename(info);
  std::string result = filename != nullptr ? filename : "";
  g_object_unref(info);
  return result;
}

std::string lookup_icon(const std::string& app_id, GList* applications) {
  const std::string wanted = normalized(app_id.c_str());
  GtkIconTheme* theme = gtk_icon_theme_get_default();
  std::string result;
  for (GList* entry = applications; entry != nullptr; entry = entry->next) {
    auto* app = G_APP_INFO(entry->data);
    const char* wm_class = G_IS_DESKTOP_APP_INFO(app)
        ? g_desktop_app_info_get_startup_wm_class(G_DESKTOP_APP_INFO(app)) : nullptr;
    g_autofree char* executable = g_path_get_basename(g_app_info_get_executable(app) != nullptr
        ? g_app_info_get_executable(app) : "");
    if (normalized(g_app_info_get_id(app)) != wanted &&
        normalized(wm_class) != wanted && normalized(executable) != wanted) continue;
    GIcon* icon = g_app_info_get_icon(app);
    if (icon != nullptr) result = icon_file(gtk_icon_theme_lookup_by_gicon(
        theme, icon, 32, GTK_ICON_LOOKUP_NO_SVG));
    if (!result.empty()) break;
  }
  if (!result.empty()) return result;
  for (const auto& candidate : {app_id, wanted,
       wanted.substr(wanted.find_last_of('.') == std::string::npos
           ? 0 : wanted.find_last_of('.') + 1)}) {
    result = icon_file(gtk_icon_theme_lookup_icon(theme, candidate.c_str(), 32, GTK_ICON_LOOKUP_NO_SVG));
    if (!result.empty()) return result;
  }
  return {};
}

struct IconRequest {
  std::string name;
  std::string theme_path;
  std::string default_file;
};

struct IconBatch {
  BarIconFiles files;
  std::vector<IconRequest> requests;
  bool picture;
};

constexpr unsigned kMaxIconBatches = 4;
constexpr gsize kMaxIconReplyBytes = 16 * 1024 * 1024;
unsigned active_icon_batches = 0;

void load_icon_batch(GTask* task, gpointer, gpointer data, GCancellable*) {
  auto* batch = static_cast<IconBatch*>(data);
  g_autoptr(GHashTable) result = g_hash_table_new_full(g_str_hash, g_str_equal, g_free,
      +[](gpointer value) { g_bytes_unref(static_cast<GBytes*>(value)); });
  gsize remaining = kMaxIconReplyBytes;
  for (const auto& request : batch->requests) {
    if (g_task_return_error_if_cancelled(task)) return;
    g_autoptr(GdkPixbuf) icon = batch->files.load(request.name, request.theme_path,
                                               request.default_file, batch->picture);
    if (icon == nullptr) continue;
    g_autofree gchar* png = nullptr;
    gsize length = 0;
    if (!gdk_pixbuf_save_to_buffer(icon, &png, &length, "png", nullptr, nullptr) ||
        length > remaining) continue;
    remaining -= length;
    const auto key = request.theme_path + "\n" + request.name;
    g_hash_table_replace(result, g_strdup(key.c_str()),
                         g_bytes_new_take(g_steal_pointer(&png), length));
  }
  g_task_return_pointer(task, g_steal_pointer(&result),
      +[](gpointer value) { g_hash_table_unref(static_cast<GHashTable*>(value)); });
}

void reply_icon_batch(GObject*, GAsyncResult* task, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  --active_icon_batches;
  g_autoptr(GHashTable) icons = static_cast<GHashTable*>(g_task_propagate_pointer(G_TASK(task), nullptr));
  g_autoptr(GError) response_error = nullptr;
  if (icons == nullptr) {
    fl_method_call_respond_error(call, "cancelled", "Icon lookup cancelled", nullptr, &response_error);
    return;
  }
  g_autoptr(FlValue) result = fl_value_new_map();
  GHashTableIter iter;
  g_hash_table_iter_init(&iter, icons);
  gpointer key, icon;
  while (g_hash_table_iter_next(&iter, &key, &icon)) {
    gsize length;
    const auto* bytes = static_cast<const uint8_t*>(g_bytes_get_data(static_cast<GBytes*>(icon), &length));
    fl_value_set_string_take(result, static_cast<const char*>(key), fl_value_new_uint8_list(bytes, length));
  }
  fl_method_call_respond_success(call, result, &response_error);
}

void start_icon_batch(FlMethodCall* call, FlValue* args, bool picture, GCancellable* cancellable) {
  if (active_icon_batches >= kMaxIconBatches) {
    fl_method_call_respond_error(call, "busy", "Icon loader is busy", nullptr, nullptr);
    return;
  }
  auto batch = std::make_unique<IconBatch>();
  batch->picture = picture;
  auto* theme = gtk_icon_theme_get_default();
  bool custom = false;
  for (size_t index = 0; index < fl_value_get_length(args); ++index) {
    FlValue* item = fl_value_get_list_value(args, index);
    if (fl_value_get_type(item) != FL_VALUE_TYPE_LIST || fl_value_get_length(item) != 2) continue;
    FlValue* name_value = fl_value_get_list_value(item, 0);
    FlValue* path_value = fl_value_get_list_value(item, 1);
    if (fl_value_get_type(name_value) != FL_VALUE_TYPE_STRING ||
        fl_value_get_type(path_value) != FL_VALUE_TYPE_STRING) continue;
    IconRequest request{fl_value_get_string(name_value), fl_value_get_string(path_value), {}};
    if (request.name.empty() || request.name.size() > 4096 || request.theme_path.size() > 4096 ||
        request.name.find_first_of("\r\n") != std::string::npos ||
        request.theme_path.find_first_of("\r\n") != std::string::npos) continue;
    if (!g_path_is_absolute(request.name.c_str())) {
      if (request.name.find('/') != std::string::npos || request.name == "." || request.name == "..") continue;
      custom |= g_path_is_absolute(request.theme_path.c_str());
      request.default_file = icon_file(gtk_icon_theme_lookup_icon(
          theme, request.name.c_str(), kBarIconSize,
          static_cast<GtkIconLookupFlags>(GTK_ICON_LOOKUP_FORCE_SIZE | GTK_ICON_LOOKUP_USE_BUILTIN)));
    }
    batch->requests.push_back(std::move(request));
  }
  if (batch->requests.empty()) {
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_method_call_respond_success(call, result, nullptr);
    return;
  }
  if (custom) {
    g_autofree char* name = nullptr;
    g_object_get(gtk_settings_get_default(), "gtk-icon-theme-name", &name, nullptr);
    if (name != nullptr) batch->files.desktop_theme = name;
    int count = 0;
    g_auto(GStrv) paths = nullptr;
    gtk_icon_theme_get_search_path(theme, &paths, &count);
    for (int index = 0; index < count; ++index) batch->files.desktop_paths.emplace_back(paths[index]);
  }
  ++active_icon_batches;
  g_autoptr(GTask) task = g_task_new(nullptr, cancellable, reply_icon_batch, g_object_ref(call));
  g_task_set_task_data(task, batch.release(), +[](gpointer data) { delete static_cast<IconBatch*>(data); });
  g_task_run_in_thread(task, load_icon_batch);
}

void icon_method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  const char* method = fl_method_call_get_name(call);
  const bool picture = g_strcmp0(method, "lookupPicture") == 0;
  const bool tray = picture || g_strcmp0(method, "lookupTray") == 0;
  const bool names = g_strcmp0(method, "lookupNames") == 0;
  if (!tray && !names && g_strcmp0(method, "lookup") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(call);
  if (fl_value_get_type(args) != FL_VALUE_TYPE_LIST || fl_value_get_length(args) > 256) {
    fl_method_call_respond_error(call, "invalid-arguments", "Expected application identifiers", nullptr, nullptr);
    return;
  }
  if (tray) {
    start_icon_batch(call, args, picture, G_CANCELLABLE(data));
    return;
  }
  GList* applications = names ? nullptr : g_app_info_get_all();
  g_autoptr(FlValue) result = fl_value_new_map();
  for (size_t index = 0; index < fl_value_get_length(args); ++index) {
    FlValue* item = fl_value_get_list_value(args, index);
    if (fl_value_get_type(item) != FL_VALUE_TYPE_STRING) continue;
    const std::string app_id = fl_value_get_string(item);
    if (app_id.empty() || app_id.size() > 256 || app_id.find_first_of("/\\\n\r") != std::string::npos) continue;
    if (names) {
      // The hint omits the file suffix, including IDs such as org.telegram.desktop.
      g_autoptr(GDesktopAppInfo) app = g_desktop_app_info_new((app_id + ".desktop").c_str());
      if (app == nullptr && g_str_has_suffix(app_id.c_str(), ".desktop")) {
        app = g_desktop_app_info_new(app_id.c_str());
      }
      if (app != nullptr) {
        fl_value_set_string_take(result, app_id.c_str(),
            fl_value_new_string(g_app_info_get_name(G_APP_INFO(app))));
      }
      continue;
    }
    const auto path = lookup_icon(app_id, applications);
    if (!path.empty()) {
      fl_value_set_string_take(result, app_id.c_str(), fl_value_new_string(path.c_str()));
    }
  }
  g_list_free_full(applications, g_object_unref);
  fl_method_call_respond_success(call, result, nullptr);
}

}  // namespace

void register_bar_icons(FlView* owner) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(owner)),
      kIconsChannel, FL_METHOD_CODEC(codec));
  g_autoptr(GCancellable) cancellable = g_cancellable_new();
  fl_method_channel_set_method_call_handler(channel, icon_method, g_object_ref(cancellable), g_object_unref);
  g_object_set_data_full(G_OBJECT(owner), "icons-channel", g_object_ref(channel),
                         g_object_unref);
  g_signal_connect_object(owner, "destroy", G_CALLBACK(+[](GtkWidget* view, GCancellable* cancellable) {
    g_cancellable_cancel(cancellable);
    if (auto* engine = fl_view_get_engine(FL_VIEW(view))) {
      fl_binary_messenger_set_message_handler_on_channel(fl_engine_get_binary_messenger(engine),
          kIconsChannel, nullptr, nullptr, nullptr);
    }
    g_object_set_data(G_OBJECT(view), "icons-channel", nullptr);
  }), cancellable, G_CONNECT_DEFAULT);
  g_signal_connect_object(gtk_icon_theme_get_default(), "changed",
      G_CALLBACK(+[](GtkIconTheme*, FlView* view) {
        if (auto* channel = FL_METHOD_CHANNEL(g_object_get_data(G_OBJECT(view), "icons-channel"))) {
          fl_method_channel_invoke_method(channel, "themeChanged", nullptr,
                                          nullptr, nullptr, nullptr);
        }
      }), owner, G_CONNECT_DEFAULT);
}
