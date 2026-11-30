#ifndef REMYA_BAR_RECENT_H_
#define REMYA_BAR_RECENT_H_

#include <flutter_linux/flutter_linux.h>

// Reports when the desktop's recently used files change.
GObject* bar_recent_channel(FlEngine* engine);

#endif  // REMYA_BAR_RECENT_H_
