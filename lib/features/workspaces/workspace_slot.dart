import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/bar_icon_trim.dart';
import '../hyprland/hyprland_backend.dart';

/// The Material shape for display [number]: its corners or lobes count the
/// number, so shape and digit agree (circle 1, bun 2, triangle 3, ...).
RoundedPolygon outputShape(int number) => switch (number) {
  1 => MaterialShapes.circle,
  2 => MaterialShapes.bun,
  3 => MaterialShapes.triangle,
  4 => MaterialShapes.cookie4Sided,
  5 => MaterialShapes.pentagon,
  6 => MaterialShapes.cookie6Sided,
  7 => MaterialShapes.cookie7Sided,
  8 => MaterialShapes.clover8Leaf,
  9 => MaterialShapes.cookie9Sided,
  _ => MaterialShapes.cookie12Sided,
};

class OutputMark extends StatelessWidget {
  const OutputMark({
    super.key,
    required this.number,
    required this.size,
    this.strong = false,
  });

  final int number;
  final double size;

  /// Uses the stronger `tertiary` role: on a `tertiaryContainer` surface, or
  /// for a workspace its display shows right now.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Compact marks sit on a slot or beside its connector name.
    final compact = size <= 10;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: strong ? colors.tertiary : colors.tertiaryContainer,
          shape: MaterialShapeBorder(
            shape: outputShape(number),
            side: compact
                ? BorderSide(
                    color: colors.surfaceContainerHigh,
                    width: 1.5,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : .none,
          ),
        ),
        child: compact
            ? null
            : Align(
                // A triangle's visual centre sits below its box centre.
                alignment: Alignment(0, number == 3 ? .35 : 0),
                child: Text(
                  '$number',
                  textScaler: .noScaling,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: strong
                        ? colors.onTertiary
                        : colors.onTertiaryContainer,
                    fontSize: 11,
                    fontWeight: .w600,
                  ),
                ),
              ),
      ),
    );
  }
}

/// A workspace shown on another display sits on that display's shape: the
/// shape is the container behind the slot content, never a stroke over it.
class _VisibleShape extends StatelessWidget {
  const _VisibleShape({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 24,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        shape: MaterialShapeBorder(shape: outputShape(number)),
      ),
    ),
  );
}

class WorkspaceSlot extends StatefulWidget {
  const WorkspaceSlot({
    super.key,
    required this.backend,
    required this.slot,
    required this.output,
    required this.onPressed,
  });

  final HyprlandBackend backend;
  final HyprlandWorkspaceSlot slot;
  final HyprlandMonitor output;
  final ValueChanged<bool> onPressed;

  @override
  State<WorkspaceSlot> createState() => _WorkspaceSlotState();
}

class _WorkspaceSlotState extends State<WorkspaceSlot>
    with SingleTickerProviderStateMixin {
  final _states = WidgetStatesController();
  late final _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final _ringScale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1, end: 1.15), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.15, end: 1), weight: 2),
  ]).animate(_bounce);

  Future<void> _activate(bool remote) async {
    final switched = await widget.backend.switchWorkspace(
      widget.slot.id.toString(),
    );
    if (mounted && switched && remote) _bounce.forward(from: 0);
  }

  @override
  void dispose() {
    _states.dispose();
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slot = widget.slot;
    final backend = widget.backend;
    final owner = backend.monitors
        .where((m) => m.name == slot.owner)
        .firstOrNull;
    final other = slot.owner != null && slot.owner != widget.output.name;
    final visible =
        other && owner?.activeWorkspaceAddress == slot.id.toString();
    final showOwner = other && owner != null && backend.monitors.length > 1;
    final outputName = owner == null
        ? slot.owner ?? widget.output.name
        : l10n.displayNumberName(
            number: '${owner.outputNumber}',
            name: owner.name,
          );
    final apps = slot.apps.where((name) => name.isNotEmpty).join(', ');
    final label = [
      l10n.workspaceName(name: slot.name),
      outputName,
      if (apps.isNotEmpty) apps,
    ].join(', ');
    final colors = Theme.of(context).colorScheme;
    final numbers = backend.superHeld;
    final onShape = visible && showOwner;
    final color = slot.active
        ? colors.onPrimary
        : onShape
        ? colors.onTertiaryContainer
        : slot.occupied && !other
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;

    final content = _SlotContent(
      slot: slot,
      backend: backend,
      color: color,
      bandColor: onShape
          ? colors.tertiaryContainer
          : other
          ? colors.surfaceContainerHigh
          : colors.secondaryContainer,
    );
    final button = Semantics(
      button: true,
      selected: slot.active,
      label: label,
      child: ListenableBuilder(
        listenable: _states,
        builder: (context, _) {
          final pressed = _states.value.contains(WidgetState.pressed);
          final hovered = _states.value.contains(WidgetState.hovered);
          final focused = _states.value.contains(WidgetState.focused);
          return Stack(
            alignment: .center,
            clipBehavior: .none,
            children: [
              Positioned.fill(
                left: 2,
                top: 2,
                right: 2,
                bottom: 2,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    borderRadius: .circular(pressed ? 7 : 11),
                    color: (slot.active ? colors.onPrimary : colors.onSurface)
                        .withValues(
                          alpha: pressed
                              ? .10
                              : hovered
                              ? .08
                              : 0,
                        ),
                  ),
                ),
              ),
              if (onShape)
                ScaleTransition(
                  scale: _ringScale,
                  child: _VisibleShape(number: owner.outputNumber),
                ),
              // Only app icons of other outputs are dimmed; Super-held IDs
              // and visible workspaces stay at full strength.
              Opacity(
                opacity: other && !visible && !numbers ? .6 : 1,
                child: content,
              ),
              if (focused)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(color: colors.secondary, width: 3),
                      ),
                    ),
                  ),
                ),
              if (numbers && showOwner)
                Positioned(
                  right: 0,
                  bottom: 1,
                  child: OutputMark(
                    number: owner.outputNumber,
                    size: 9,
                    strong: true,
                  ),
                ),
              if (slot.urgent)
                Positioned(
                  top: 1,
                  right: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.error,
                      shape: .circle,
                      border: Border.all(
                        color: colors.surfaceContainerHigh,
                        width: 1.5,
                        strokeAlign: BorderSide.strokeAlignOutside,
                      ),
                    ),
                    child: const SizedBox.square(dimension: 6),
                  ),
                ),
              Positioned.fill(
                child: Material(
                  type: .transparency,
                  child: InkWell(
                    statesController: _states,
                    borderRadius: .circular(13),
                    overlayColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    onHighlightChanged: widget.onPressed,
                    onTap: slot.id == 0
                        ? null
                        : () => unawaited(_activate(showOwner)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    return SizedBox(width: double.infinity, height: 26, child: button);
  }
}

class _SlotContent extends StatelessWidget {
  const _SlotContent({
    required this.slot,
    required this.backend,
    required this.color,
    required this.bandColor,
  });
  final HyprlandWorkspaceSlot slot;
  final HyprlandBackend backend;
  final Color color;
  final Color bandColor;

  @override
  Widget build(BuildContext context) {
    if (backend.superHeld || !slot.occupied) {
      return Text(
        slot.id == 0 ? '—' : '${slot.id}',
        maxLines: 1,
        textScaler: .noScaling,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: color, fontSize: 13, fontWeight: .w600),
      );
    }
    final apps = slot.apps;
    if (apps.length <= 1) return _icon(apps.firstOrNull, 18);
    if (slot.active) {
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < (apps.length == 2 ? 42 : 62)) {
            return _icon(apps.first, 18);
          }
          return Row(
            mainAxisSize: .min,
            spacing: 2,
            children: [
              _icon(apps.first, 18),
              _icon(apps[1], 18),
              if (apps.length > 2)
                _Count(
                  value: apps.length - 2,
                  size: 18,
                  color: Theme.of(context).colorScheme.onPrimary,
                  textColor: Theme.of(context).colorScheme.primary,
                ),
            ],
          );
        },
      );
    }
    // Primary 16 px at (3, 3); secondary 13 px at (11, 11) with a 1.5 px
    // band-coloured outline outside it, as in the Slot spec.
    return SizedBox.square(
      dimension: 24,
      child: Stack(
        clipBehavior: .none,
        children: [
          Positioned(top: 2, left: 2, child: _icon(apps.first, 16)),
          Positioned(
            right: 1,
            bottom: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: .circle,
                border: Border.all(
                  color: bandColor,
                  width: 1.5,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: apps.length == 2
                  ? _icon(apps[1], 13)
                  : _Count(
                      value: apps.length - 1,
                      size: 13,
                      color: color,
                      textColor: bandColor,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _icon(String? app, double size) => WorkspaceAppIcon(
    path: app == null ? null : backend.iconPath(app),
    color: color,
    size: size,
  );
}

class _Count extends StatelessWidget {
  const _Count({
    required this.value,
    required this.size,
    required this.color,
    required this.textColor,
  });
  final int value;
  final double size;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: .circle),
        child: Center(
          child: FittedBox(
            child: Text(
              '+$value',
              textScaler: .noScaling,
              style: TextStyle(
                color: textColor,
                fontSize: size == 18 ? 9 : 7,
                fontWeight: .w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WorkspaceAppIcon extends StatelessWidget {
  const WorkspaceAppIcon({
    super.key,
    required this.path,
    required this.color,
    required this.size,
    this.round = true,
  });

  final String? path;
  final Color color;
  final double size;

  /// Pill slots crop icons to circles; containers show them as drawn.
  final bool round;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.apps_rounded, size: size, color: color);
    if (path == null) return fallback;
    final image = BarTrimmedIcon(path: path!, size: size, fallback: fallback);
    return round ? ClipOval(child: image) : image;
  }
}
