import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Space between a level track and its handle.
const levelTrackGap = 6.0;

const _cut = 4.0;
const _innerRadius = Radius.circular(4);

/// Paints the track shared by the OSD and the sidebar sliders.
///
/// A [split] always cuts the track: [active] fills the part before it and
/// [activePast] the part after it, on both sides of [thumb].
void paintLevelTrack(
  Canvas canvas,
  Rect track, {
  required double thumb,
  required double radius,
  required Color active,
  required Color inactive,
  double gap = levelTrackGap,
  double? split,
  Color? activePast,
}) {
  final end = Radius.circular(radius);
  void segment(double left, double right, Color color) {
    if (right <= left) return;
    final start = left <= track.left ? end : _innerRadius;
    final stop = right >= track.right ? end : _innerRadius;
    final paint = Paint()..color = color;
    if (right - left >= start.x + stop.x) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          left,
          track.top,
          right,
          track.bottom,
          topLeft: start,
          bottomLeft: start,
          topRight: stop,
          bottomRight: stop,
        ),
        paint,
      );
      return;
    }
    // Too narrow for its corners: cut it from the rounded track instead.
    // Clip edges are not antialiased, so wider segments avoid this.
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(track, end))
      ..drawRRect(
        RRect.fromLTRBR(left, track.top, right, track.bottom, _innerRadius),
        paint,
      )
      ..restore();
  }

  void zone(double left, double right, Color color) {
    segment(left, math.min(right, thumb - gap), color);
    segment(math.max(left, thumb + gap), right, inactive);
  }

  if (split == null) {
    zone(track.left, track.right, active);
  } else {
    zone(track.left, split - _cut / 2, active);
    zone(split + _cut / 2, track.right, activePast ?? active);
  }
}

/// An icon laid over a level track without taking part in its scale.
///
/// It sits at [start] while the fill can hold it and moves past the [handle]
/// onto the inactive track otherwise.
class InsetTrackIcon extends StatelessWidget {
  const InsetTrackIcon({
    super.key,
    required this.start,
    required this.handle,
    required this.active,
    required this.inactive,
    required this.builder,
    this.gap = levelTrackGap,
  });

  static const size = 20.0;
  static const inset = 10.0;

  /// Box handed to [builder], large enough for a button.
  static const extent = size + inset * 2;

  final double start;
  final double handle;
  final double gap;
  final Color active;
  final Color inactive;
  final Widget Function(Color color) builder;

  @override
  Widget build(BuildContext context) {
    final home = start + inset;
    final filled = handle - gap >= home + size + 4;
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: filled ? 0 : 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        curve: Easing.standard,
        builder: (context, t, _) {
          // Only the side change is eased; the icon tracks the handle exactly.
          final past = math.max(home, handle + gap + 6);
          return Align(
            alignment: .centerLeft,
            child: Transform.translate(
              offset: Offset(home + (past - home) * t - inset, 0),
              child: SizedBox.square(
                dimension: extent,
                child: Center(child: builder(Color.lerp(active, inactive, t)!)),
              ),
            ),
          );
        },
      ),
    );
  }
}
