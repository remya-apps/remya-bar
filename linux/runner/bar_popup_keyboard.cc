#include "bar_popup_state.h"

#include <cerrno>
#include <cstring>

namespace bar_popup_internal {

namespace {

bool contains(const GdkRectangle& bounds, int x, int y) {
  return x >= bounds.x && x < bounds.x + bounds.width && y >= bounds.y &&
         y < bounds.y + bounds.height;
}

// Values are the drag delta, then the pointer in global coordinates when known.
// [crossing] reports whether the pointer is over another output.
bool floating_drag(BarPopup* state, FlValue* value, bool drop, bool* crossing) {
  constexpr int limit = 1 << 24;
  if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_LIST) return false;
  const size_t length = fl_value_get_length(value);
  int dx, dy;
  if ((length != 2 && length != 4) ||
      !int_at(value, 0, -limit, limit, &dx) || !int_at(value, 1, -limit, limit, &dy)) {
    return false;
  }
  auto* window = GTK_WINDOW(state->window);
  auto* monitor = gtk_layer_get_monitor(window);
  const auto geometry = monitor_geometry(monitor);
  const int left = state->drag_left + dx;
  const int bottom = state->drag_bottom - dy;
  // A touch drop has no pointer; the card's top center stands in for it.
  int x = geometry.x + geometry.width / 2 + left;
  int y = geometry.y + geometry.height - state->floating_height - bottom + 11;
  if (length == 4 &&
      (!int_at(value, 2, -limit, limit, &x) || !int_at(value, 3, -limit, limit, &y))) {
    return false;
  }
  auto* target = gdk_display_get_monitor_at_point(gtk_widget_get_display(state->window), x, y);
  const auto bounds = monitor_geometry(target);
  *crossing = target != nullptr && target != monitor && contains(bounds, x, y);
  if (drop && *crossing) {
    // Layer surfaces live on one output, and remapping ends the pointer grab,
    // so outputs change on drop. The drag origin moves into the new frame.
    state->drag_left += geometry.x + geometry.width / 2 - bounds.x - bounds.width / 2;
    state->drag_bottom += bounds.y + bounds.height - geometry.y - geometry.height;
    gtk_layer_set_monitor(window, target);
    size_floating(state, bounds);
    state->floating_left = state->drag_left + dx;
    state->floating_bottom = state->drag_bottom - dy;
    place_floating(state, bounds, true);
    return true;
  }
  state->floating_left = left;
  state->floating_bottom = bottom;
  place_floating(state, geometry);
  return true;
}

void save_floating_position(BarPopup* state) {
  g_autofree gchar* path = floating_state_path(state);
  g_autofree gchar* directory = g_path_get_dirname(path);
  const auto output = monitor_geometry(gtk_layer_get_monitor(GTK_WINDOW(state->window)));
  // The output's origin names it across restarts without using an index.
  g_autofree gchar* contents = g_strdup_printf(
      "[floating]\nleft=%d\nbottom=%d\noutput-x=%d\noutput-y=%d\n",
      state->floating_left, state->floating_bottom, output.x, output.y);
  g_autoptr(GError) error = nullptr;
  if (g_mkdir_with_parents(directory, 0700) != 0 ||
      !g_file_set_contents_full(path, contents, -1, G_FILE_SET_CONTENTS_CONSISTENT, 0600, &error)) {
    g_warning("Could not save floating position: %s",
              error != nullptr ? error->message : g_strerror(errno));
  }
}

}  // namespace

int pinned_left(BarPopup* state, const GdkRectangle& monitor) {
  return (monitor.width - state->width) / 2 - 24;
}

gchar* floating_state_path(BarPopup* state) {
  const char* name = state->pinned ? "pinned.ini" : "keyboard.ini";
  const char* base = g_getenv("XDG_STATE_HOME");
  if (base != nullptr && g_path_is_absolute(base))
    return g_build_filename(base, "remya", "bar", name, nullptr);
  return g_build_filename(g_get_home_dir(), ".local", "state", "remya", "bar",
                          name, nullptr);
}

void restore_floating_position(BarPopup* state, int left) {
  state->floating_left = left;
  state->floating_bottom = 24;
  g_autoptr(GKeyFile) position = g_key_file_new();
  g_autofree gchar* path = floating_state_path(state);
  if (!g_key_file_load_from_file(position, path, G_KEY_FILE_NONE, nullptr)) return;
  g_autoptr(GError) error = nullptr;
  left = g_key_file_get_integer(position, "floating", "left", &error);
  if (error) return;
  const int bottom = g_key_file_get_integer(position, "floating", "bottom", &error);
  if (error) return;
  state->floating_left = left;
  state->floating_bottom = bottom;
}

GdkMonitor* saved_floating_monitor(BarPopup* state) {
  g_autoptr(GKeyFile) position = g_key_file_new();
  g_autofree gchar* path = floating_state_path(state);
  if (!g_key_file_load_from_file(position, path, G_KEY_FILE_NONE, nullptr)) return nullptr;
  g_autoptr(GError) error = nullptr;
  const int x = g_key_file_get_integer(position, "floating", "output-x", &error);
  if (error) return nullptr;
  const int y = g_key_file_get_integer(position, "floating", "output-y", &error);
  if (error) return nullptr;
  auto* display = gdk_display_get_default();
  for (int index = 0; index < gdk_display_get_n_monitors(display); index++) {
    auto* monitor = gdk_display_get_monitor(display, index);
    const auto geometry = monitor_geometry(monitor);
    if (geometry.x == x && geometry.y == y) return monitor;
  }
  return nullptr;
}

GdkRectangle monitor_geometry(GdkMonitor* monitor) {
  GdkRectangle geometry = {};
  if (monitor != nullptr) gdk_monitor_get_geometry(monitor, &geometry);
  return geometry;
}

void size_floating(BarPopup* state, const GdkRectangle& monitor) {
  const int width = state->floating_requested_width;
  const int height = state->floating_requested_height;
  state->width = MAX(1, MIN(width, MIN(monitor.width - 16,
      MAX(1, monitor.height - 56) * width / height)));
  state->floating_height = MAX(1, height * state->width / width);
}

void place_floating(BarPopup* state, const GdkRectangle& monitor, bool resize) {
  const int center = (monitor.width - state->width) / 2;
  state->floating_left = CLAMP(state->floating_left, -center,
                               monitor.width - state->width - center);
  state->floating_bottom = CLAMP(state->floating_bottom, 0,
                                 MAX(0, monitor.height - state->floating_height));
  auto* window = GTK_WINDOW(state->window);
  gtk_layer_set_margin(window, GTK_LAYER_SHELL_EDGE_LEFT,
                       state->docked ? 0 : center + state->floating_left - kFloatingShadow);
  gtk_layer_set_margin(window, GTK_LAYER_SHELL_EDGE_BOTTOM,
                       state->docked ? 0 : state->floating_bottom - kFloatingShadow);
  if (!resize) return;
  gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_LEFT, !state->docked);
  gtk_layer_set_exclusive_zone(window, state->docked ? state->floating_height : -1);
  const int width = state->width + 2 * kFloatingShadow;
  const int height = state->floating_height + (state->docked ? 1 : 2) * kFloatingShadow;
  gtk_widget_set_size_request(GTK_WIDGET(state->view), width, height);
  gtk_window_resize(window, width, height);
  const cairo_rectangle_int_t panel = {
      kFloatingShadow, kFloatingShadow, state->width, state->floating_height};
  auto* input = cairo_region_create_rectangle(&panel);
  gtk_widget_input_shape_combine_region(state->window, input);
  cairo_region_destroy(input);
}

bool keyboard_action(BarPopup* state, FlMethodCall* call, FlValue* value, const char* action) {
  if (!state->is_keyboard || !state->keyboard) return false;
  if (g_strcmp0(action, "keyboard.configure") == 0) {
    g_autoptr(FlValue) layout = state->keyboard->configure(value);
    if (layout != nullptr) fl_method_call_respond_success(call, layout, nullptr);
    else fl_method_call_respond_error(call, "keymap", "Could not load the keyboard layout", nullptr, nullptr);
    return true;
  }
  if (g_strcmp0(action, "keyboard.press") == 0) {
    int code, modifiers, locks;
    if (value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_LIST &&
        fl_value_get_length(value) == 3 && int_at(value, 0, 1, 127, &code) &&
        int_at(value, 1, 0, 31, &modifiers) && int_at(value, 2, 0, 3, &locks) &&
        state->keyboard->press(code, modifiers, locks & 1, locks & 2)) {
      fl_method_call_respond_success(call, nullptr, nullptr);
    } else {
      fl_method_call_respond_error(call, "key", "Could not send the key", nullptr, nullptr);
    }
    return true;
  }
  if (g_strcmp0(action, "keyboard.dock") != 0 || value == nullptr ||
      fl_value_get_type(value) != FL_VALUE_TYPE_BOOL) {
    return false;
  }
  state->docked = fl_value_get_bool(value);
  place_floating(state, monitor_geometry(gtk_layer_get_monitor(GTK_WINDOW(state->window))), true);
  fl_method_call_respond_success(call, nullptr, nullptr);
  return true;
}

bool floating_action(BarPopup* state, FlMethodCall* call, FlValue* args, const char* action) {
  if (!(state->is_keyboard || state->pinned) || !state->visible) return false;
  auto* value = fl_value_lookup_string(args, "value");
  if (keyboard_action(state, call, value, action)) return true;
  const char* prefix = state->pinned ? "pinned." : "keyboard.";
  if (state->docked || !g_str_has_prefix(action, prefix)) return false;
  const char* verb = action + strlen(prefix);
  if (g_strcmp0(verb, "drag-start") == 0) {
    state->drag_left = state->floating_left;
    state->drag_bottom = state->floating_bottom;
  } else if (g_strcmp0(verb, "drag") == 0 || g_strcmp0(verb, "drag-end") == 0) {
    const bool drop = g_strcmp0(verb, "drag-end") == 0;
    const bool canceled = drop && (value == nullptr || fl_value_get_type(value) == FL_VALUE_TYPE_NULL);
    bool crossing = false;
    if (!canceled && !floating_drag(state, value, drop, &crossing)) {
      fl_method_call_respond_error(call, "invalid-position", "Invalid floating position", nullptr, nullptr);
      return true;
    }
    if (drop) save_floating_position(state);
    if (!drop) {
      // The view shows that a drop here moves it to the pointer's output.
      g_autoptr(FlValue) result = fl_value_new_bool(crossing);
      fl_method_call_respond_success(call, result, nullptr);
      return true;
    }
  } else if (g_strcmp0(verb, "reset-position") == 0) {
    const auto geometry = monitor_geometry(gtk_layer_get_monitor(GTK_WINDOW(state->window)));
    state->floating_left = state->pinned ? pinned_left(state, geometry) : 0;
    state->floating_bottom = 24;
    place_floating(state, geometry);
    save_floating_position(state);
  } else {
    return false;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
  return true;
}

void show_pinned(BarPopup* state, BarPopup* root, FlValue* args, int width, int height) {
  if (open_pinned != nullptr && open_pinned != state) open_pinned->hide();
  const bool opening = !state->visible;
  if (state->window == nullptr) {
    create_popup(state, false, false, false, false, false, false, false, true);
    auto* owner = GTK_WINDOW(gtk_widget_get_toplevel(GTK_WIDGET(root->owner)));
    auto* saved = saved_floating_monitor(state);
    auto* monitor = saved != nullptr ? saved : gtk_layer_get_monitor(owner);
    gtk_layer_set_monitor(GTK_WINDOW(state->window), monitor);
    const auto geometry = monitor_geometry(monitor);
    state->floating_requested_width = width;
    state->floating_requested_height = height;
    size_floating(state, geometry);
    restore_floating_position(state, pinned_left(state, geometry));
    // A position saved on another output does not apply here.
    if (saved == nullptr) {
      state->floating_left = pinned_left(state, geometry);
      state->floating_bottom = 24;
    }
    place_floating(state, geometry, true);
  }
  replace_content(state, args, opening);
  state->visible = true;
  open_pinned = state;
  gtk_widget_show_all(state->window);
  send_content(state);
}

}  // namespace bar_popup_internal
