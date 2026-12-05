#include "bar_drag.h"

#include <cstring>

namespace {

constexpr char kPlace[] = "bar-drag-place";
constexpr char kHover[] = "bar-drag-hover";
constexpr char kSource[] = "bar-drag-source";
constexpr gsize kTextLimit = 256 * 1024;

const GtkTargetEntry kTargets[] = {
    {const_cast<char*>("text/uri-list"), 0, 0},
    {const_cast<char*>("text/plain;charset=utf-8"), 0, 1},
    {const_cast<char*>("UTF8_STRING"), 0, 1},
    {const_cast<char*>("text/plain"), 0, 1},
};

void send(FlMethodChannel* channel, FlValue* args) {
  fl_method_channel_invoke_method(channel, "action", args, nullptr, nullptr, nullptr);
}

void set_hover(GtkWidget* view, FlMethodChannel* channel, bool hover) {
  if ((g_object_get_data(G_OBJECT(view), kHover) != nullptr) == hover) return;
  g_object_set_data(G_OBJECT(view), kHover, hover ? GINT_TO_POINTER(1) : nullptr);
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "action", fl_value_new_string("shelf.drag"));
  fl_value_set_string_take(args, "place", fl_value_new_string(
      static_cast<const char*>(g_object_get_data(G_OBJECT(view), kPlace))));
  fl_value_set_string_take(args, "active", fl_value_new_bool(hover));
  send(channel, args);
}

// Items dragged out of the shelf are already on it.
GdkAtom target_of(GtkWidget* view, GdkDragContext* context) {
  return gtk_drag_get_source_widget(context) != nullptr
      ? GDK_NONE : gtk_drag_dest_find_target(view, context, nullptr);
}

gboolean on_motion(GtkWidget* view, GdkDragContext* context, gint, gint, guint time,
                   gpointer channel) {
  const bool accepts = target_of(view, context) != GDK_NONE;
  // Only ever a copy: the shelf must not make a source delete its file.
  gdk_drag_status(context, accepts ? GDK_ACTION_COPY : static_cast<GdkDragAction>(0), time);
  set_hover(view, FL_METHOD_CHANNEL(channel), accepts);
  return TRUE;
}

void on_leave(GtkWidget* view, GdkDragContext*, guint, gpointer channel) {
  set_hover(view, FL_METHOD_CHANNEL(channel), false);
}

gboolean on_drop(GtkWidget* view, GdkDragContext* context, gint, gint, guint time, gpointer) {
  const GdkAtom target = target_of(view, context);
  if (target == GDK_NONE) return FALSE;
  gtk_drag_get_data(view, context, target, time);
  return TRUE;
}

void on_received(GtkWidget* view, GdkDragContext* context, gint, gint,
                 GtkSelectionData* data, guint, guint time, gpointer channel) {
  set_hover(view, FL_METHOD_CHANNEL(channel), false);
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "action", fl_value_new_string("shelf.drop"));
  bool accepted = false;
  g_auto(GStrv) uris = gtk_selection_data_get_uris(data);
  if (uris != nullptr) {
    auto* paths = fl_value_new_list();
    GString* links = g_string_new(nullptr);
    for (gchar** uri = uris; *uri != nullptr; ++uri) {
      g_autofree gchar* path = g_filename_from_uri(*uri, nullptr, nullptr);
      if (path != nullptr && g_utf8_validate(path, -1, nullptr)) {
        fl_value_append_take(paths, fl_value_new_string(path));
        accepted = true;
      } else if (path == nullptr && g_utf8_validate(*uri, -1, nullptr)) {
        if (links->len > 0) g_string_append_c(links, '\n');
        g_string_append(links, *uri);
        accepted = true;
      }
    }
    fl_value_set_string_take(args, "paths", paths);
    if (links->len > 0) fl_value_set_string_take(args, "text", fl_value_new_string(links->str));
    g_string_free(links, TRUE);
  } else {
    g_autofree guchar* text = gtk_selection_data_get_text(data);
    if (text != nullptr && text[0] != '\0') {
      if (strlen(reinterpret_cast<char*>(text)) <= kTextLimit) {
        fl_value_set_string_take(args, "text",
                                 fl_value_new_string(reinterpret_cast<char*>(text)));
      } else {
        fl_value_set_string_take(args, "tooLarge", fl_value_new_bool(TRUE));
      }
      accepted = true;
    }
  }
  if (accepted) send(FL_METHOD_CHANNEL(channel), args);
  gtk_drag_finish(context, accepted, FALSE, time);
}

struct Source {
  FlMethodChannel* channel;
  GtkGesture* gesture = nullptr;
  GdkEvent* press = nullptr;
  GdkEvent* release = nullptr;
  FlValue* items = nullptr;
  bool active = false;
  bool failed = false;

  ~Source() {
    g_clear_object(&gesture);
    g_clear_pointer(&press, gdk_event_free);
    g_clear_pointer(&release, gdk_event_free);
    g_clear_pointer(&items, fl_value_unref);
    g_clear_object(&channel);
  }
};

Source* source_of(GtkWidget* window) {
  return static_cast<Source*>(g_object_get_data(G_OBJECT(window), kSource));
}

void passthrough(GtkWidget* window, bool enabled) {
  auto* surface = gtk_widget_get_window(window);
  if (surface == nullptr) return;
  auto* region = enabled ? cairo_region_create() : nullptr;
  gdk_window_input_shape_combine_region(surface, region, 0, 0);
  if (region != nullptr) cairo_region_destroy(region);
  gtk_widget_queue_draw(window);
}

void on_press(GtkGestureMultiPress* gesture, int, double, double, gpointer data) {
  auto* source = static_cast<Source*>(data);
  auto* base = GTK_GESTURE(gesture);
  const GdkEvent* event = gtk_gesture_get_last_event(
      base, gtk_gesture_get_last_updated_sequence(base));
  g_clear_pointer(&source->press, gdk_event_free);
  if (event != nullptr && event->type == GDK_BUTTON_PRESS) source->press = gdk_event_copy(event);
}

void on_data_get(GtkWidget*, GdkDragContext*, GtkSelectionData* data, guint info, guint,
                 gpointer user_data) {
  auto* items = static_cast<Source*>(user_data)->items;
  if (items == nullptr) return;
  if (info == 1) {
    auto* text = fl_value_lookup_string(items, "text");
    gtk_selection_data_set_text(data, fl_value_get_string(text), -1);
    return;
  }
  auto* paths = fl_value_lookup_string(items, "paths");
  g_autoptr(GPtrArray) uris = g_ptr_array_new_with_free_func(g_free);
  for (size_t i = 0; i < fl_value_get_length(paths); ++i) {
    gchar* uri = g_filename_to_uri(
        fl_value_get_string(fl_value_get_list_value(paths, i)), nullptr, nullptr);
    if (uri != nullptr) g_ptr_array_add(uris, uri);
  }
  g_ptr_array_add(uris, nullptr);
  gtk_selection_data_set_uris(data, reinterpret_cast<gchar**>(uris->pdata));
}

gboolean on_failed(GtkWidget*, GdkDragContext*, GtkDragResult, gpointer data) {
  static_cast<Source*>(data)->failed = true;
  return TRUE;
}

void on_end(GtkWidget* window, GdkDragContext*, gpointer data) {
  auto* source = static_cast<Source*>(data);
  source->active = false;
  passthrough(window, false);
  // The drag swallowed the release; without it Flutter ignores the next press.
  if (source->release != nullptr) {
    source->release->button.time = gtk_get_current_event_time();
    gtk_main_do_event(source->release);
    g_clear_pointer(&source->release, gdk_event_free);
  }
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "action", fl_value_new_string("shelf.dragged"));
  fl_value_set_string_take(args, "dropped", fl_value_new_bool(!source->failed));
  fl_value_set_string(args, "items", source->items);
  send(source->channel, args);
  g_clear_pointer(&source->items, fl_value_unref);
}

}  // namespace

void bar_drag_accept(GtkWidget* view, FlMethodChannel* channel, const char* place) {
  g_object_set_data_full(G_OBJECT(view), kPlace, g_strdup(place), g_free);
  gtk_drag_dest_set(view, static_cast<GtkDestDefaults>(0), kTargets, G_N_ELEMENTS(kTargets),
                    GDK_ACTION_COPY);
  g_signal_connect_object(view, "drag-motion", G_CALLBACK(on_motion), channel, G_CONNECT_DEFAULT);
  g_signal_connect_object(view, "drag-leave", G_CALLBACK(on_leave), channel, G_CONNECT_DEFAULT);
  g_signal_connect_object(view, "drag-drop", G_CALLBACK(on_drop), channel, G_CONNECT_DEFAULT);
  g_signal_connect_object(view, "drag-data-received", G_CALLBACK(on_received), channel,
                          G_CONNECT_DEFAULT);
}

void bar_drag_prepare_source(GtkWidget* window, FlMethodChannel* channel) {
  auto* source = new Source{FL_METHOD_CHANNEL(g_object_ref(channel))};
  // Capture the press before FlView consumes it; a Wayland drag needs it.
  source->gesture = gtk_gesture_multi_press_new(window);
  gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(source->gesture),
                                             GTK_PHASE_CAPTURE);
  gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(source->gesture), GDK_BUTTON_PRIMARY);
  g_signal_connect(source->gesture, "pressed", G_CALLBACK(on_press), source);
  g_signal_connect(window, "drag-data-get", G_CALLBACK(on_data_get), source);
  g_signal_connect(window, "drag-failed", G_CALLBACK(on_failed), source);
  g_signal_connect(window, "drag-end", G_CALLBACK(on_end), source);
  g_object_set_data_full(G_OBJECT(window), kSource, source,
                         [](gpointer data) { delete static_cast<Source*>(data); });
}

bool bar_drag_begin(GtkWidget* window, FlValue* items) {
  auto* source = source_of(window);
  if (source == nullptr || source->active || source->press == nullptr ||
      !gtk_widget_get_mapped(window) || items == nullptr ||
      fl_value_get_type(items) != FL_VALUE_TYPE_MAP) {
    return false;
  }
  auto* paths = fl_value_lookup_string(items, "paths");
  auto* text = fl_value_lookup_string(items, "text");
  const bool has_paths = paths != nullptr && fl_value_get_type(paths) == FL_VALUE_TYPE_LIST &&
      fl_value_get_length(paths) > 0;
  const bool has_text = text != nullptr && fl_value_get_type(text) == FL_VALUE_TYPE_STRING;
  if (!has_paths && !has_text) return false;
  if (has_paths) {
    for (size_t i = 0; i < fl_value_get_length(paths); ++i) {
      auto* path = fl_value_get_list_value(paths, i);
      if (fl_value_get_type(path) != FL_VALUE_TYPE_STRING ||
          !g_path_is_absolute(fl_value_get_string(path))) return false;
    }
  }
  GtkTargetList* targets = gtk_target_list_new(nullptr, 0);
  if (has_paths) gtk_target_list_add_uri_targets(targets, 0);
  else gtk_target_list_add_text_targets(targets, 1);
  g_autoptr(GdkEvent) press = static_cast<GdkEvent*>(g_steal_pointer(&source->press));
  g_clear_pointer(&source->release, gdk_event_free);
  source->release = gdk_event_copy(press);
  source->release->type = GDK_BUTTON_RELEASE;
  source->release->button.state = static_cast<GdkModifierType>(
      source->release->button.state | GDK_BUTTON1_MASK);
  g_clear_pointer(&source->items, fl_value_unref);
  source->items = fl_value_ref(items);
  source->failed = false;
  auto* context = gtk_drag_begin_with_coordinates(window, targets, GDK_ACTION_COPY,
                                                  GDK_BUTTON_PRIMARY, press, -1, -1);
  gtk_target_list_unref(targets);
  if (context == nullptr) return false;
  source->active = true;
  gtk_drag_set_icon_default(context);
  // The panel must not catch a drop meant for the window below it.
  passthrough(window, true);
  return true;
}

bool bar_drag_active(GtkWidget* window) {
  auto* source = window == nullptr ? nullptr : source_of(window);
  return source != nullptr && source->active;
}
