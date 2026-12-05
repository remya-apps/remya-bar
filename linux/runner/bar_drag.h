#ifndef REMYA_BAR_DRAG_H_
#define REMYA_BAR_DRAG_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Reports files and text dragged over or dropped on `view` as shelf actions.
void bar_drag_accept(GtkWidget* view, FlMethodChannel* channel, const char* place);

// Lets `window` start drags from Flutter content; call once per window.
void bar_drag_prepare_source(GtkWidget* window, FlMethodChannel* channel);

// Starts dragging `items`, a map with "paths" and "text"; false if it cannot.
bool bar_drag_begin(GtkWidget* window, FlValue* items);

// Whether a drag started from `window` is in progress.
bool bar_drag_active(GtkWidget* window);

#endif  // REMYA_BAR_DRAG_H_
