import 'package:material_ui/material_ui.dart';

import 'spatial_spring.dart';

const editLiftDuration = Duration(milliseconds: 240);
final editLiftCurve = SpatialSpring(
  editLiftDuration,
  Springs.expressiveFastSpatial,
);

/// Keep hit targets fixed while pressing into an edit surface.
class BarEditPress extends StatefulWidget {
  const BarEditPress({super.key, required this.child});
  final Widget child;

  @override
  State<BarEditPress> createState() => _BarEditPressState();
}

class _BarEditPressState extends State<BarEditPress> {
  bool _pressed = false;

  void _press(bool value) {
    // The drag preview can replace this child before pointer up.
    if (mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: .translucent,
    onPointerDown: (_) => _press(true),
    onPointerUp: (_) => _press(false),
    onPointerCancel: (_) => _press(false),
    child: AnimatedScale(
      scale: _pressed ? .97 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Easing.emphasizedDecelerate,
      child: widget.child,
    ),
  );
}

/// Visual lift treatment (scale, primary ring, elevation shadow) for the
/// dragged pills and sidebar tiles.
class BarEditLift extends StatelessWidget {
  const BarEditLift({
    super.key,
    required this.lift,
    required this.child,
    this.newGroup = false,
  });

  final bool newGroup;

  final double lift;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final clamped = lift.clamp(0.0, 1.0);
    return Transform.scale(
      scale: 1 + 0.06 * lift,
      child: Stack(
        clipBehavior: .none,
        children: [
          DecoratedBox(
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
          if (newGroup) Positioned(right: -4, top: -2, child: BarEditBadge()),
        ],
      ),
    );
  }
}

class BarEditBadge extends StatelessWidget {
  const BarEditBadge({super.key, this.remove = false});

  final bool remove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      curve: editLiftCurve,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : editLiftDuration,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          shape: .circle,
          color: remove ? colors.errorContainer : colors.primary,
          border: Border.all(color: colors.surface, width: 1.5),
        ),
        child: Icon(
          remove ? Icons.close_rounded : Icons.add_rounded,
          color: remove ? colors.onErrorContainer : colors.onPrimary,
          size: 14,
        ),
      ),
    );
  }
}
