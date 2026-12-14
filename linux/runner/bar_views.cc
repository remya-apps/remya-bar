#include "bar_views.h"

namespace {
constexpr char kChannel[] = "top.remya.bar/views";
}  // namespace

BarViews::BarViews(FlView* implicit)
    : messenger_(fl_engine_get_binary_messenger(fl_view_get_engine(implicit))) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  channel_ = fl_method_channel_new(messenger_, kChannel, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel_,
      [](FlMethodChannel*, FlMethodCall* call, gpointer data) {
        if (g_strcmp0(fl_method_call_get_name(call), "list") == 0) {
          auto* self = static_cast<BarViews*>(data);
          self->listening_ = true;
          g_autoptr(FlValue) snapshot = self->snapshot();
          fl_method_call_respond_success(call, snapshot, nullptr);
        } else {
          fl_method_call_respond_not_implemented(call, nullptr);
        }
      }, this, nullptr);
}

BarViews::~BarViews() {
  fl_binary_messenger_set_message_handler_on_channel(messenger_, kChannel,
      nullptr, nullptr, nullptr);
  g_object_unref(channel_);
}

void BarViews::add(FlView* view, const char* role) {
  roles_.emplace(fl_view_get_id(view), role);
  changed();
}

void BarViews::remove(FlView* view) {
  const auto id = fl_view_get_id(view);
  auto entry = roles_.find(id);
  if (entry == roles_.end()) return;
  roles_.erase(entry);
  changed();
}

FlValue* BarViews::snapshot() const {
  auto* views = fl_value_new_map();
  for (const auto& entry : roles_) {
    g_autofree gchar* key = g_strdup_printf("%" G_GINT64_FORMAT, entry.first);
    fl_value_set_string_take(views, key, fl_value_new_string(entry.second));
  }
  auto* snapshot = fl_value_new_map();
  fl_value_set_string_take(snapshot, "revision", fl_value_new_int(revision_));
  fl_value_set_string_take(snapshot, "views", views);
  return snapshot;
}

void BarViews::changed() {
  ++revision_;
  // The initial list already includes changes before Dart installs its handler.
  if (!listening_) return;
  g_autoptr(FlValue) current = snapshot();
  fl_method_channel_invoke_method(channel_, "changed", current, nullptr, nullptr, nullptr);
}

gchar* bar_channel_name(FlView* view, const char* endpoint) {
  return g_strdup_printf("top.remya.bar/bar/%" G_GINT64_FORMAT "/%s",
      fl_view_get_id(view), endpoint);
}
