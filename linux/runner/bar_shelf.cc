#include "bar_drag.h"
#include "bar_popup_state.h"

namespace bar_popup_internal {

void show_shelf(BarPopup* state, BarPopup* root, FlValue* args, const GdkRectangle& anchor,
                int width, int height, bool focus) {
  if (root->sidebar_popup != nullptr) root->sidebar_popup->hide();
  if (root->notifications_popup != nullptr) root->notifications_popup->hide();
  root->hide();
  const bool opening = !state->visible;
  if (state->window == nullptr) {
    create_popup(state, false, false, false, false);
    state->shelf = true;
    auto* window = GTK_WINDOW(state->window);
    // Escape first closes a preview in Flutter; a card would close at once.
    g_signal_handlers_disconnect_by_data(window, state);
    gtk_layer_set_namespace(window, "top.remya.bar/shelf");
    bar_drag_accept(GTK_WIDGET(state->view), root->owner_channel, "panel");
    bar_drag_prepare_source(state->window, root->owner_channel);
    // Focus is taken once; afterwards a click elsewhere keeps the panel open.
    g_signal_connect_after(window, "focus-in-event", G_CALLBACK(
        +[](GtkWidget* window, GdkEventFocus*, gpointer) -> gboolean {
          gtk_layer_set_keyboard_mode(GTK_WINDOW(window),
                                      GTK_LAYER_SHELL_KEYBOARD_MODE_ON_DEMAND);
          return FALSE;
        }), nullptr);
  }
  auto* window = GTK_WINDOW(state->window);
  auto* owner = GTK_WINDOW(gtk_widget_get_toplevel(GTK_WIDGET(root->owner)));
  GdkRectangle monitor;
  gdk_monitor_get_geometry(gtk_layer_get_monitor(owner), &monitor);
  state->vertical_insets = 56;
  state->width = MIN(width, MAX(1, monitor.width - 16));
  state->monitor_width = monitor.width;
  if (opening) {
    place_vertical(state, 8);
    gtk_layer_set_margin(window, GTK_LAYER_SHELL_EDGE_LEFT,
        CLAMP(anchor.x + (anchor.width - state->width) / 2, 8,
              MAX(8, monitor.width - state->width - 8)));
    height = MIN(height, MAX(1, monitor.height - state->vertical_insets));
    gtk_widget_set_size_request(GTK_WIDGET(state->view), state->width, height);
    gtk_window_resize(window, state->width, height);
  }
  if (focus) {
    gtk_window_set_focus_on_map(window, TRUE);
    gtk_layer_set_keyboard_mode(window, GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE);
  }
  replace_content(state, args, opening);
  state->visible = true;
  gtk_widget_show_all(state->window);
  if (focus) gtk_widget_grab_focus(GTK_WIDGET(state->view));
  send_content(state);
}

}  // namespace bar_popup_internal
