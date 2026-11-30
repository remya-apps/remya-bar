#include "bar_recent.h"

#include <gtk/gtk.h>

namespace {

constexpr char kChannel[] = "top.remya.bar/recent";

struct Recent {
  FlMethodChannel* channel;
  gulong watch = 0;

  void stop() {
    if (watch != 0) g_signal_handler_disconnect(gtk_recent_manager_get_default(), watch);
    watch = 0;
  }
};

// Seconds since the epoch when each path was last recorded as used; 0 if never.
FlValue* visited(FlValue* paths) {
  auto* result = fl_value_new_list();
  auto* manager = gtk_recent_manager_get_default();
  for (size_t i = 0; i < fl_value_get_length(paths); ++i) {
    auto* path = fl_value_get_list_value(paths, i);
    g_autofree gchar* uri = fl_value_get_type(path) == FL_VALUE_TYPE_STRING
        ? g_filename_to_uri(fl_value_get_string(path), nullptr, nullptr) : nullptr;
    auto* info = uri == nullptr ? nullptr : gtk_recent_manager_lookup_item(manager, uri, nullptr);
    int64_t time = 0;
    if (info != nullptr) {
      time = MAX(gtk_recent_info_get_visited(info), gtk_recent_info_get_modified(info));
      gtk_recent_info_unref(info);
    }
    fl_value_append_take(result, fl_value_new_int(time));
  }
  return result;
}

}  // namespace

GObject* bar_recent_channel(FlEngine* engine) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  auto* recent = new Recent{fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), kChannel, FL_METHOD_CODEC(codec))};
  fl_method_channel_set_method_call_handler(recent->channel,
      [](FlMethodChannel* channel, FlMethodCall* call, gpointer data) {
        auto* recent = static_cast<Recent*>(data);
        const char* method = fl_method_call_get_name(call);
        FlValue* args = fl_method_call_get_args(call);
        if (g_strcmp0(method, "watch") == 0 && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
          recent->stop();
          if (fl_value_get_bool(args)) {
            recent->watch = g_signal_connect(gtk_recent_manager_get_default(), "changed",
                G_CALLBACK(+[](GtkRecentManager*, gpointer data) {
                  fl_method_channel_invoke_method(static_cast<Recent*>(data)->channel, "changed",
                                                  nullptr, nullptr, nullptr, nullptr);
                }), recent);
          }
          fl_method_call_respond_success(call, nullptr, nullptr);
        } else if (g_strcmp0(method, "visited") == 0 &&
                   fl_value_get_type(args) == FL_VALUE_TYPE_LIST) {
          g_autoptr(FlValue) result = visited(args);
          fl_method_call_respond_success(call, result, nullptr);
        } else {
          fl_method_call_respond_not_implemented(call, nullptr);
        }
      }, recent, [](gpointer data) {
        auto* recent = static_cast<Recent*>(data);
        recent->stop();
        delete recent;
      });
  return G_OBJECT(recent->channel);
}
