#include "bar_drag.h"
#include "bar_popup_state.h"

namespace bar_popup_internal {

// A card window lives for one card kind, so the shelf's window alone takes
// drops and starts drags.
void prepare_shelf(BarPopup* state) {
  auto* window = state->window;
  bar_drag_accept(GTK_WIDGET(state->view), state->owner_channel, "panel");
  bar_drag_prepare_source(window, state->owner_channel);
  // A hover-opened shelf stays through a drag out of it, then hides once the
  // pointer is gone.
  g_signal_connect_after(window, "drag-end", G_CALLBACK(
      +[](GtkWidget*, GdkDragContext*, gpointer data) {
        auto* state = static_cast<BarPopup*>(data);
        if (state->visible && !state->owner_hovered && !state->popup_hovered)
          schedule_hide(state);
      }), state);
}

}  // namespace bar_popup_internal
