#include "bar_cli.h"

#include <dlfcn.h>
#include <gio/gio.h>
#include <unistd.h>

#include <cerrno>
#include <cstdio>

namespace {

constexpr gsize kInputLimit = 1024 * 1024;
constexpr int kNotRunning = 3;

bool read_input(GByteArray* input) {
  guint8 buffer[8192];
  while (true) {
    const ssize_t count = read(STDIN_FILENO, buffer, sizeof(buffer));
    if (count == 0) return true;
    if (count < 0) {
      if (errno == EINTR) continue;
      g_printerr("Could not read standard input: %s\n", g_strerror(errno));
      return false;
    }
    if (input->len + count > kInputLimit) {
      g_printerr("Standard input is larger than 1 MiB\n");
      return false;
    }
    g_byte_array_append(input, buffer, count);
  }
}

void write_bytes(GVariant* reply, guint index, FILE* file) {
  g_autoptr(GVariant) value = g_variant_get_child_value(reply, index);
  gsize length;
  const auto* data = g_variant_get_fixed_array(value, &length, 1);
  fwrite(data, 1, length, file);
  fflush(file);
}

// Bar briefly leaves the bus while it re-execs after resume or an output change.
bool may_be_restarting(const GError* error) {
  return g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_SERVICE_UNKNOWN) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NAME_HAS_NO_OWNER);
}

bool connection_lost(const GError* error) {
  return g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_NO_REPLY) ||
         g_error_matches(error, G_DBUS_ERROR, G_DBUS_ERROR_DISCONNECTED);
}

}  // namespace

bool is_bar_cli(int argc, char** argv) {
  return argc > 1 && (g_strcmp0(argv[1], "timer") == 0 ||
                      g_strcmp0(argv[1], "stopwatch") == 0 ||
                      g_strcmp0(argv[1], "shelf") == 0);
}

int run_bar_cli(int argc, char** argv) {
  g_autoptr(GByteArray) input = g_byte_array_new();
  GVariantBuilder arguments;
  g_variant_builder_init(&arguments, G_VARIANT_TYPE("as"));
  for (int i = 1; i < argc; ++i) {
    if (!g_utf8_validate(argv[i], -1, nullptr)) {
      g_printerr("Arguments must be valid UTF-8\n");
      g_variant_builder_clear(&arguments);
      return 2;
    }
    if (g_strcmp0(argv[i], "-") == 0 && input->len == 0 && !read_input(input)) {
      g_variant_builder_clear(&arguments);
      return 1;
    }
    g_variant_builder_add(&arguments, "s", argv[i]);
  }
  g_autoptr(GVariant) args = g_variant_ref_sink(g_variant_builder_end(&arguments));
  g_autofree gchar* cwd = g_get_current_dir();
  g_autoptr(GVariant) bytes = g_variant_ref_sink(g_variant_new_fixed_array(
      G_VARIANT_TYPE_BYTE, input->data, input->len, 1));
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus == nullptr) {
    g_printerr("%s\n", error->message);
    return kNotRunning;
  }
  // Waiting is idempotent, so it survives a Bar restart.
  const bool waits = argc > 2 && g_strcmp0(argv[1], "timer") == 0 &&
                     g_strcmp0(argv[2], "wait") == 0;
  g_autoptr(GVariant) reply = nullptr;
  int retries = 5;
  while (true) {
    g_clear_error(&error);
    reply = g_dbus_connection_call_sync(
        bus, "top.remya.bar.Cli", "/top/remya/bar/cli", "top.remya.bar.Cli1", "Run",
        g_variant_new("(@ass@ay)", args, cwd, bytes), G_VARIANT_TYPE("(iayay)"),
        G_DBUS_CALL_FLAGS_NO_AUTO_START, waits ? G_MAXINT : 30000, nullptr, &error);
    if (reply != nullptr) break;
    if (waits && connection_lost(error)) retries = 30;
    const bool retry = may_be_restarting(error) || (waits && connection_lost(error));
    if (!retry || retries-- == 0) {
      g_dbus_error_strip_remote_error(error);
      g_printerr("%s\n", may_be_restarting(error) ? "Remy'a Bar is not running"
                                                  : error->message);
      return may_be_restarting(error) ? kNotRunning : 1;
    }
    g_usleep(G_USEC_PER_SEC / 5);
  }
  gint32 code;
  g_variant_get_child(reply, 0, "i", &code);
  write_bytes(reply, 1, stdout);
  write_bytes(reply, 2, stderr);
  return code;
}

int run_image_preview() {
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable == nullptr) return 1;
  g_autofree gchar* directory = g_path_get_dirname(executable);
  g_autofree gchar* path = g_build_filename(directory, "lib", "libremya_bar_system.so", nullptr);
  void* library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  if (library == nullptr) return 1;
  auto* worker = reinterpret_cast<int (*)()>(dlsym(library, "remya_bar_preview_image"));
  return worker == nullptr ? 1 : worker();
}
