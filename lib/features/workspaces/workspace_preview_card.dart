import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/bar_card_surface.dart';
import '../popups/bar_detail_card.dart';
import 'bar_workspaces.dart' show SpatialSpring;
import 'workspace_captures.dart';
import 'workspace_preview_data.dart';
import 'workspace_slot.dart';

const _move = Duration(milliseconds: 300);
final _moveCurve = SpatialSpring(_move, Springs.expressiveFastSpatial);
const _fade = Duration(milliseconds: 150);
const _windowRadius = 6.0;

/// The hover and keyboard cursor. Each move retargets a spring from the
/// current position and velocity, so quick pointer sweeps neither restart
/// the motion nor overshoot between tiles.
class _Cursor extends StatefulWidget {
  const _Cursor({
    required this.target,
    required this.size,
    required this.visible,
    required this.focused,
  });

  final Offset target;
  final Size size;
  final bool visible;
  final bool focused;

  @override
  State<_Cursor> createState() => _CursorState();
}

class _CursorState extends State<_Cursor> with TickerProviderStateMixin {
  late final _x = AnimationController.unbounded(
    vsync: this,
    value: widget.target.dx,
  );
  late final _y = AnimationController.unbounded(
    vsync: this,
    value: widget.target.dy,
  );

  @override
  void didUpdateWidget(_Cursor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.target == oldWidget.target) return;
    // A cursor that was hidden appears in place instead of travelling.
    final jump = !oldWidget.visible || MediaQuery.disableAnimationsOf(context);
    for (final (controller, to) in [
      (_x, widget.target.dx),
      (_y, widget.target.dy),
    ]) {
      if (jump) {
        controller.value = to;
      } else {
        controller.animateWith(
          SpringSimulation(
            Springs.standardFastSpatial,
            controller.value,
            to,
            controller.velocity,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _x.dispose();
    _y.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: Listenable.merge([_x, _y]),
      builder: (context, child) => Positioned(
        left: _x.value,
        top: _y.value,
        width: widget.size.width,
        height: widget.size.height,
        child: child!,
      ),
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: widget.visible ? 1 : 0,
          duration: _fade,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.onSurface.withValues(alpha: .08),
              borderRadius: .circular(previewTileRadius + 4),
              border: widget.focused
                  ? Border.all(
                      color: colors.secondary,
                      width: 3,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// The workspace pill's card: one scaled snapshot per workspace slot.
class WorkspacePreviewCard extends StatefulWidget {
  const WorkspacePreviewCard({
    super.key,
    required this.data,
    required this.onAction,
    this.styleVariant = .tonalSpot,
    this.emergence = const AlwaysStoppedAnimation(1),
    this.captures,
  });

  final Map<String, Object?> data;
  final PopupAction onAction;
  final DynamicSchemeVariant styleVariant;
  final Animation<double> emergence;
  final WorkspaceCaptures? captures;

  @override
  State<WorkspacePreviewCard> createState() => _WorkspacePreviewCardState();
}

class _WorkspacePreviewCardState extends State<WorkspacePreviewCard> {
  final _focus = FocusNode(debugLabel: 'Workspace preview');
  // The tile under the pointer or keyboard cursor; the cursor keeps its last
  // place while it fades out.
  int? _selected;
  int _cursor = 0;
  int? _dropTarget;
  // The focus indicator shows only after keyboard navigation.
  bool _keyboard = false;
  List<PreviewWorkspace> _workspaces = const [];

  WorkspaceCaptures get _captures =>
      widget.captures ?? WorkspaceCaptures.instance;

  @override
  void dispose() {
    _captures.release({
      for (final workspace in _workspaces)
        for (final window in workspace.windows) window.address,
    });
    _focus.dispose();
    super.dispose();
  }

  void _select(int? index, {bool keyboard = false}) {
    if (index == _selected && keyboard == _keyboard) return;
    setState(() {
      _keyboard = keyboard;
      _selected = index;
      if (index != null) _cursor = index;
    });
  }

  void _switch(PreviewWorkspace workspace) => widget.onAction({
    'action': 'workspace.switch',
    'address': '${workspace.id}',
  });

  KeyEventResult _key(FocusNode _, KeyEvent event, int columns) {
    if (event is KeyUpEvent || _workspaces.isEmpty) return .ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onAction(const {'action': 'close'});
      return .handled;
    }
    final current =
        _selected ?? _workspaces.indexWhere((workspace) => workspace.active);
    if (current >= 0 &&
        (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space)) {
      _switch(_workspaces[current]);
      return .handled;
    }
    final step = switch (key) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowUp => -columns,
      LogicalKeyboardKey.arrowDown => columns,
      _ => null,
    };
    if (step == null) return .ignored;
    _select(
      (math.max(current, 0) + step).clamp(0, _workspaces.length - 1),
      keyboard: true,
    );
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    _workspaces = [
      for (final value in data['workspaces'] as List? ?? const [])
        ?PreviewWorkspace.fromData(value),
    ];
    final cell = switch (data['cell']) {
      [final num width, final num height] => Size(
        width.toDouble(),
        height.toDouble(),
      ),
      _ => const Size(240, 180),
    };
    final columns = switch (data['columns']) {
      final int columns when columns > 0 => columns,
      _ => 4,
    };
    final rows = math.max(1, (_workspaces.length / columns).ceil());
    Offset origin(int index) => Offset(
      (index % columns) * (cell.width + previewGap),
      (index ~/ columns) * (cell.height + previewGap),
    );
    final cursor = origin(_cursor);
    final grid = SizedBox(
      width: columns * cell.width + (columns - 1) * previewGap,
      height: rows * cell.height + (rows - 1) * previewGap,
      child: MouseRegion(
        onExit: (_) => _select(null),
        child: Stack(
          clipBehavior: .none,
          children: [
            for (final (index, workspace) in _workspaces.indexed)
              Positioned(
                key: ValueKey(workspace.id),
                left: origin(index).dx,
                top: origin(index).dy,
                width: cell.width,
                height: cell.height,
                child: _Entrance(
                  emergence: widget.emergence,
                  index: index,
                  child: MouseRegion(
                    onEnter: (_) => _select(index),
                    child: _Tile(
                      workspace: workspace,
                      captures: _captures,
                      dropTarget: _dropTarget == index,
                      onTap: () => _switch(workspace),
                      onWindowTap: (window) => widget.onAction({
                        'action': 'window.focus',
                        'address': window.address,
                      }),
                      onDropHover: (hovering) => setState(
                        () => _dropTarget = hovering
                            ? index
                            : _dropTarget == index
                            ? null
                            : _dropTarget,
                      ),
                      onDrop: (window) {
                        setState(() => _dropTarget = null);
                        widget.onAction({
                          'action': 'window.move',
                          'address': window.address,
                          'workspace': '${workspace.id}',
                        });
                      },
                    ),
                  ),
                ),
              ),
            // A tonal cursor glides between tiles, like the pill's indicator.
            _Cursor(
              target: cursor,
              size: cell,
              visible: _selected != null,
              focused: _keyboard && _focus.hasFocus,
            ),
          ],
        ),
      ),
    );
    return BarCardSurface(
      pill: cardPill(data['pill']),
      bodyWidth: cardBodyWidth(data['cardWidth']),
      styleVariant: widget.styleVariant,
      emergence: widget.emergence,
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onFocusChange: (_) => setState(() {}),
        onKeyEvent: (node, event) => _key(node, event, columns),
        child: BarCardSections(
          header: _Header(outputs: data['outputs'] as List? ?? const []),
          children: [Center(child: grid)],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.outputs});

  final List<Object?> outputs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      height: 48,
      child: Row(
        spacing: 4,
        children: [
          Expanded(
            child: Text(
              'Workspaces',
              maxLines: 1,
              overflow: .ellipsis,
              style: theme.textTheme.titleLarge!.copyWith(
                fontSize: 24,
                fontWeight: .w700,
                color: colors.brightness == .dark
                    ? colors.primaryFixed
                    : colors.onSurface,
              ),
            ),
          ),
          // The legend ties each display's shape to its number and name.
          for (final output in outputs)
            if (output case {
              'name': final String name,
              'number': final int number,
              'current': final bool current,
            })
              Container(
                padding: const .fromLTRB(4, 4, 10, 4),
                decoration: ShapeDecoration(
                  color: current ? colors.secondaryContainer : null,
                  shape: const StadiumBorder(),
                ),
                child: Row(
                  spacing: 6,
                  children: [
                    OutputMark(number: number, size: 20),
                    Text(
                      name,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: current
                            ? colors.onSecondaryContainer
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Tiles rise in one after another as the card emerges.
class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.emergence,
    required this.index,
    required this.child,
  });

  final Animation<double> emergence;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: emergence,
    builder: (context, child) {
      final start = math.min(index * .04, .4);
      final t = ((emergence.value - start) / (1 - start)).clamp(0.0, 1.0);
      if (t == 1) return child!;
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - t)),
          child: child,
        ),
      );
    },
    child: child,
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.workspace,
    required this.captures,
    required this.dropTarget,
    required this.onTap,
    required this.onWindowTap,
    required this.onDropHover,
    required this.onDrop,
  });

  final PreviewWorkspace workspace;
  final WorkspaceCaptures captures;
  final bool dropTarget;
  final VoidCallback onTap;
  final ValueChanged<PreviewWindow> onWindowTap;
  final ValueChanged<bool> onDropHover;
  final ValueChanged<PreviewWindow> onDrop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Selection rings the screen with a gap, so windows are never covered.
    final ring = dropTarget || workspace.active;
    return DragTarget<PreviewWindow>(
      onWillAcceptWithDetails: (details) {
        final accept = !workspace.windows.any(
          (window) => window.address == details.data.address,
        );
        if (accept) onDropHover(true);
        return accept;
      },
      onLeave: (_) => onDropHover(false),
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (context, _, _) => GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: AnimatedScale(
                scale: dropTarget ? 1.04 : 1,
                duration: _move,
                curve: _moveCurve,
                child: AnimatedContainer(
                  duration: _fade,
                  padding: const .all(3),
                  decoration: ShapeDecoration(
                    shape: RoundedRectangleBorder(
                      borderRadius: .circular(previewTileRadius + 3),
                      side: BorderSide(
                        color: ring ? colors.primary : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: .circular(previewTileRadius),
                    child: ColoredBox(
                      color: colors.surfaceContainerLowest,
                      child: workspace.windows.isEmpty
                          ? const SizedBox.expand()
                          : _Screen(
                              workspace: workspace,
                              captures: captures,
                              onWindowTap: onWindowTap,
                            ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: previewTileLabel,
              child: Center(child: _Label(workspace)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The workspace number, and the owning display's shape when that is
/// another display.
class _Label extends StatelessWidget {
  const _Label(this.workspace);

  final PreviewWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = workspace.active;
    return Row(
      mainAxisSize: .min,
      spacing: 6,
      children: [
        AnimatedContainer(
          duration: _fade,
          constraints: const BoxConstraints(minWidth: 28),
          height: 24,
          padding: const .symmetric(horizontal: 10),
          alignment: .center,
          decoration: ShapeDecoration(
            color: active ? colors.primary : Colors.transparent,
            shape: const StadiumBorder(),
          ),
          child: Text(
            workspace.name,
            maxLines: 1,
            overflow: .ellipsis,
            textScaler: .noScaling,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: .w600,
              color: active ? colors.onPrimary : colors.onSurface,
            ),
          ),
        ),
        if (workspace.owner case final owner?)
          OutputMark(number: owner, size: 20, strong: workspace.visible),
        if (workspace.urgent)
          DecoratedBox(
            decoration: BoxDecoration(color: colors.error, shape: .circle),
            child: const SizedBox.square(dimension: 8),
          ),
      ],
    );
  }
}

/// The owning output, letterboxed into the tile at its own aspect ratio.
class _Screen extends StatelessWidget {
  const _Screen({
    required this.workspace,
    required this.captures,
    required this.onWindowTap,
  });

  final PreviewWorkspace workspace;
  final WorkspaceCaptures captures;
  final ValueChanged<PreviewWindow> onWindowTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.max(1, workspace.width);
      final height = math.max(1, workspace.height);
      final k = math.min(
        constraints.maxWidth / width,
        constraints.maxHeight / height,
      );
      // grim scales buffer pixels: logical size x output scale.
      final capture =
          k *
          MediaQuery.devicePixelRatioOf(context) /
          math.max(workspace.scale, .1);
      return Center(
        child: SizedBox(
          width: width * k,
          height: height * k,
          child: Stack(
            clipBehavior: .none,
            children: [
              for (final window in workspace.windows)
                AnimatedPositioned(
                  key: ValueKey(window.address),
                  duration: _move,
                  curve: _moveCurve,
                  left: window.x * k,
                  top: window.y * k,
                  width: math.max(4, window.width * k),
                  height: math.max(4, window.height * k),
                  child: _Window(
                    window: window,
                    image: captures.image(
                      window.address,
                      stableId: window.stableId,
                      key: window.captureKey,
                      scale: capture,
                    ),
                    onTap: () => onWindowTap(window),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Window extends StatefulWidget {
  const _Window({
    required this.window,
    required this.image,
    required this.onTap,
  });

  final PreviewWindow window;
  final ValueListenable<Uint8List?> image;
  final VoidCallback onTap;

  @override
  State<_Window> createState() => _WindowState();
}

class _WindowState extends State<_Window> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final thumbnail = _Thumbnail(window: widget.window, image: widget.image);
    return Semantics(
      button: true,
      label: widget.window.title,
      child: LayoutBuilder(
        builder: (context, constraints) => Draggable<PreviewWindow>(
          data: widget.window,
          // The window lifts off its tile and follows the pointer.
          feedback: Transform.scale(
            scale: 1.08,
            child: Material(
              elevation: 6,
              borderRadius: .circular(6),
              child: SizedBox.fromSize(
                size: constraints.biggest,
                child: thumbnail,
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: .3, child: thumbnail),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: _fade,
                foregroundDecoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: _hovered ? .08 : 0),
                  borderRadius: .circular(_windowRadius),
                ),
                child: thumbnail,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The capture once it arrives, faded in over a tonal placeholder, with the
/// app icon on top: at tile scale the icon names the window, not its pixels.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.window, required this.image});

  final PreviewWindow window;
  final ValueListenable<Uint8List?> image;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(color: colors.surfaceContainerHighest);
    return ClipRRect(
      borderRadius: .circular(_windowRadius),
      child: Stack(
        fit: .expand,
        children: [
          ValueListenableBuilder(
            valueListenable: image,
            builder: (context, bytes, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: bytes == null
                  ? placeholder
                  : Image.memory(
                      bytes,
                      key: ValueKey(bytes),
                      fit: .fill,
                      gaplessPlayback: true,
                      filterQuality: .medium,
                      errorBuilder: (_, _, _) => placeholder,
                    ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              // One container shape for every app, whatever its icon's own
              // shape or margin: 36% of the window's shorter side, 16-36 px.
              final side = constraints.biggest.shortestSide;
              if (side < 24) return const SizedBox.shrink();
              final icon = (side * .36).clamp(16.0, 36.0).roundToDouble();
              final pad = (icon * .25).roundToDouble();
              return Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colors.surfaceContainerHighest,
                    shape: RoundedRectangleBorder(
                      borderRadius: .circular((icon + 2 * pad) * .3),
                    ),
                  ),
                  child: Padding(
                    padding: .all(pad),
                    child: WorkspaceAppIcon(
                      path: window.icon,
                      color: colors.onSurfaceVariant,
                      size: icon,
                      round: false,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
