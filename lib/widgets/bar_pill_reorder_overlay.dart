import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import 'bar_pill_reorder_model.dart';

/// Tells pills, hover cards, and tooltips that the bar is currently reordering
/// pills, so hover expansion, popups, and tooltips stay suppressed.
class BarReorderScope extends InheritedWidget {
  const BarReorderScope({
    super.key,
    required this.active,
    this.draggedId,
    required super.child,
  });

  final bool active;
  final String? draggedId;

  static bool activeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BarReorderScope>()?.active ??
      false;

  static String? draggedIdOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BarReorderScope>()?.draggedId;

  @override
  bool updateShouldNotify(BarReorderScope oldWidget) =>
      active != oldWidget.active || draggedId != oldWidget.draggedId;
}

/// Continuous spring-interpolated scalar that preserves velocity across
/// mid-flight target changes.
class ReorderSpringValue {
  ReorderSpringValue(this.value) : target = value;

  double value;
  double target;
  SpringSimulation? _sim;
  double _elapsed = 0;

  void snap(double next) {
    value = target = next;
    _sim = null;
    _elapsed = 0;
  }

  void setTarget(
    double next,
    SpringDescription spring, {
    bool instant = false,
  }) {
    if (instant) {
      snap(next);
      return;
    }
    if ((next - target).abs() < 0.01 &&
        (_sim != null || (value - next).abs() < 0.01)) {
      return;
    }
    final velocity = _sim?.dx(_elapsed) ?? 0.0;
    target = next;
    _elapsed = 0;
    _sim = SpringSimulation(spring, value, next, velocity);
  }

  bool step(double dt) {
    final sim = _sim;
    if (sim == null) return false;
    _elapsed += dt;
    value = sim.x(_elapsed);
    if (sim.isDone(_elapsed)) {
      value = target;
      _sim = null;
      return false;
    }
    return true;
  }
}

/// Group capsules, centered anchor tick, dashed placeholder slot, and
/// new-group drop zone rendered behind pills during reorder mode.
class BarReorderBackdrop extends StatelessWidget {
  const BarReorderBackdrop({
    super.key,
    required this.preview,
    required this.trayLeft,
    required this.trayRight,
    required this.trayPad,
    required this.bottom,
    required this.showPlaceholder,
    required this.placeholderLeft,
    required this.placeholderWidth,
    required this.newGroupScale,
    required this.newGroupLeft,
    required this.newGroupWidth,
  });

  final BarReorderPreview? preview;
  final Map<int, ReorderSpringValue> trayLeft;
  final Map<int, ReorderSpringValue> trayRight;
  final double trayPad;
  final bool bottom;
  final bool showPlaceholder;
  final double placeholderLeft;
  final double placeholderWidth;
  final double newGroupScale;
  final double newGroupLeft;
  final double newGroupWidth;

  @override
  Widget build(BuildContext context) {
    final preview = this.preview;
    if (preview == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ngOpacity = newGroupScale.clamp(0.0, 1.0);
    return Stack(
      clipBehavior: .none,
      children: [
        for (final tray in preview.groupTrays)
          _GroupTray(
            key: ValueKey('tray-${tray.groupIndex}'),
            left: (trayLeft[tray.groupIndex]?.value ?? tray.left) - trayPad,
            width:
                ((trayRight[tray.groupIndex]?.value ?? tray.right) -
                    (trayLeft[tray.groupIndex]?.value ?? tray.left)) +
                trayPad * 2,
            active: tray.active,
            centered: tray.centered,
            bottom: bottom,
          ),
        if (showPlaceholder && placeholderWidth > 4)
          Positioned(
            left: placeholderLeft,
            top: 4,
            width: placeholderWidth,
            height: 32,
            child: CustomPaint(
              key: const ValueKey('reorder-placeholder'),
              painter: _DashedStadiumPainter(
                fill: colors.primary.withValues(alpha: .14),
                stroke: colors.primary.withValues(alpha: .72),
                strokeWidth: 1.5,
              ),
            ),
          ),
        if (ngOpacity > 0.02 && newGroupWidth > 4)
          Positioned(
            left: newGroupLeft - trayPad,
            top: 0,
            width: newGroupWidth + trayPad * 2,
            height: 40,
            child: Opacity(
              opacity: ngOpacity,
              child: Transform.scale(
                scale: 0.85 + 0.15 * newGroupScale.clamp(0.0, 1.1),
                child: CustomPaint(
                  key: const ValueKey('reorder-new-group'),
                  painter: _DashedStadiumPainter(
                    fill: colors.primaryContainer.withValues(alpha: .82),
                    stroke: colors.primary,
                    strokeWidth: 1.5,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const .symmetric(horizontal: 10),
                      child: Row(
                        mainAxisSize: .min,
                        spacing: 4,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 18,
                            color: colors.onPrimaryContainer,
                          ),
                          if (newGroupWidth >= 112)
                            Flexible(
                              child: Text(
                                l10n.newGroup,
                                maxLines: 1,
                                overflow: .ellipsis,
                                style: text.labelMedium?.copyWith(
                                  fontSize: 13,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GroupTray extends StatelessWidget {
  const _GroupTray({
    super.key,
    required this.left,
    required this.width,
    required this.active,
    required this.centered,
    required this.bottom,
  });

  final double left;
  final double width;
  final bool active;
  final bool centered;
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return Positioned(
      left: left,
      top: 0,
      width: math.max(0, width),
      height: 40,
      child: AnimatedContainer(
        duration: still ? Duration.zero : const Duration(milliseconds: 160),
        curve: Easing.emphasizedDecelerate,
        decoration: ShapeDecoration(
          color: active
              ? colors.secondaryContainer.withValues(alpha: .72)
              : colors.surfaceContainer,
          shape: StadiumBorder(
            side: BorderSide(
              color: active
                  ? colors.primary
                  : centered
                  ? colors.primary.withValues(alpha: .42)
                  : colors.outlineVariant,
              width: active ? 1.5 : 1,
            ),
          ),
        ),
        child: centered
            ? Align(
                alignment: bottom ? .topCenter : .bottomCenter,
                child: Padding(
                  padding: const .symmetric(vertical: 1.5),
                  child: DecoratedBox(
                    key: const ValueKey('reorder-center-mark'),
                    decoration: ShapeDecoration(
                      color: colors.primary,
                      shape: const StadiumBorder(),
                    ),
                    child: const SizedBox(width: 20, height: 2.5),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// Wraps one pill slot with a long-press recognizer and subtle press-in scale.
class BarPillReorderTarget extends StatelessWidget {
  const BarPillReorderTarget({
    super.key,
    required this.holdDuration,
    required this.holding,
    required this.reduceMotion,
    required this.onHoldDown,
    required this.onStart,
    required this.onMoveUpdate,
    required this.onEnd,
    required this.onCancel,
    required this.child,
  });

  final Duration holdDuration;
  final bool holding;
  final bool reduceMotion;
  final VoidCallback onHoldDown;
  final GestureLongPressStartCallback onStart;
  final GestureLongPressMoveUpdateCallback onMoveUpdate;
  final VoidCallback onEnd;
  final VoidCallback onCancel;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: .opaque,
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: holdDuration,
              debugOwner: this,
            ),
            (recognizer) {
              recognizer
                ..onLongPressDown = (_) {
                  onHoldDown();
                }
                ..onLongPressStart = onStart
                ..onLongPressMoveUpdate = onMoveUpdate
                ..onLongPressEnd = (_) {
                  onEnd();
                }
                ..onLongPressCancel = onCancel;
            },
          ),
    },
    child: AnimatedScale(
      scale: holding ? 0.97 : 1.0,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Easing.emphasizedDecelerate,
      child: SizedBox(height: 40, child: Center(widthFactor: 1, child: child)),
    ),
  );
}

/// Visual lift treatment (scale, primary ring, elevation shadow) for the
/// floating dragged pill.
class BarLiftedPill extends StatelessWidget {
  const BarLiftedPill({super.key, required this.lift, required this.child});

  final double lift;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final clamped = lift.clamp(0.0, 1.0);
    return Transform.scale(
      scale: 1 + 0.06 * lift,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: clamped <= 0.01
              ? const []
              : [
                  BoxShadow(
                    color: colors.shadow.withValues(alpha: .26 * clamped),
                    blurRadius: 10 * clamped,
                    offset: Offset(0, 2 * clamped),
                  ),
                ],
        ),
        child: DecoratedBox(
          position: .foreground,
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: clamped <= 0.01
                  ? .none
                  : BorderSide(
                      color: colors.primary.withValues(alpha: clamped),
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DashedStadiumPainter extends CustomPainter {
  const _DashedStadiumPainter({
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
  });

  final Color fill;
  final Color stroke;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    if (rect.width <= 0 || rect.height <= 0) return;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(rect.height / 2),
    );
    canvas.drawRRect(rrect, Paint()..color = fill);

    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = stroke
      ..style = .stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = .round;
    const dash = 5.0;
    const gap = 4.0;
    for (final PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedStadiumPainter old) =>
      fill != old.fill ||
      stroke != old.stroke ||
      strokeWidth != old.strokeWidth;
}

/// Smoothly damps vertical drag offset inside the 40 px bar height.
double reorderVerticalOffset(double pointerY) {
  final e2x = math.exp(2 * ((pointerY - 20) / 36).clamp(-10.0, 10.0));
  return 2.5 * (e2x - 1) / (e2x + 1);
}
