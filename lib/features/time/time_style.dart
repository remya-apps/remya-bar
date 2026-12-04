import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import 'time_backend.dart';

/// How a countdown looks in the pill, its row and the pinned card.
extension CountdownStyle on Countdown {
  IconData get icon => switch (status) {
    'ringing' => Icons.notifications_active_rounded,
    'paused' => Icons.pause_rounded,
    'finished' => Icons.check_rounded,
    _ when alarm => Icons.alarm_rounded,
    _ => Icons.hourglass_bottom_rounded,
  };

  /// The container and content colors of a state that wants attention.
  (Color, Color)? alertColors(ColorScheme colors) => switch (status) {
    'ringing' => (colors.errorContainer, colors.onErrorContainer),
    'missed' => (colors.tertiaryContainer, colors.onTertiaryContainer),
    'finished' => (colors.primaryContainer, colors.onPrimaryContainer),
    _ => null,
  };
}

/// A due time, with its date when it is not today.
String dueLabel(BuildContext context, int dueMs, DateTime now) {
  final due = DateTime.fromMillisecondsSinceEpoch(dueMs);
  final formats = RemyaFormats.of(context);
  final time = formats.time(due);
  return DateUtils.isSameDay(due, now)
      ? time
      : '${formats.shortDate(due)} $time';
}

/// A round icon button of exactly [size], as time controls use.
ButtonStyle roundIconStyle(
  double size, {
  Color? background,
  Color? foreground,
}) => IconButton.styleFrom(
  fixedSize: Size.square(size),
  minimumSize: Size.square(size),
  padding: .zero,
  tapTargetSize: .shrinkWrap,
  backgroundColor: background,
  foregroundColor: foreground,
);
