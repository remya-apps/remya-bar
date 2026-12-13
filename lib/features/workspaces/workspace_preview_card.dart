import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;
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
const _screenRadius = 16.0;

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
  int? _selected;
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

  void _select(int? id, {bool keyboard = false}) {
    if (id == _selected && keyboard == _keyboard) return;
    setState(() {
      _keyboard = keyboard;
      _selected = id;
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
    final current = _workspaces.indexWhere(
      (workspace) =>
          _selected == null ? workspace.active : workspace.id == _selected,
    );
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
    final next = (math.max(current, 0) + step).clamp(0, _workspaces.length - 1);
    _select(_workspaces[next].id, keyboard: true);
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
    final gap = (columns - 1) * previewGap;
    final grid = LayoutBuilder(
      builder: (context, constraints) {
        final available = (constraints.maxWidth - gap) / columns;
        final width = available.floorToDouble().clamp(1.0, cell.width);
        return Center(
          child: SizedBox(
            width: columns * width + gap,
            child: Wrap(
              spacing: previewGap,
              runSpacing: previewGap,
              children: [
                for (final workspace in _workspaces)
                  _tile(workspace, Size(width, cell.height)),
              ],
            ),
          ),
        );
      },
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
        child: BarCardSections(children: [grid]),
      ),
    );
  }

  Widget _tile(PreviewWorkspace workspace, Size size) {
    final selected = _selected == workspace.id;
    final tile = _Tile(
      workspace: workspace,
      captures: _captures,
      hovered: selected && !_keyboard,
      focused: selected && _keyboard && _focus.hasFocus,
      onTap: () => _switch(workspace),
      onWindowTap: (window) => widget.onAction({
        'action': 'window.focus',
        'address': window.address,
      }),
      onDrop: (window) => widget.onAction({
        'action': 'window.move',
        'address': window.address,
        'workspace': '${workspace.id}',
      }),
    );
    return SizedBox.fromSize(
      key: ValueKey(workspace.id),
      size: size,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _select(workspace.id),
        onExit: (_) {
          if (!_keyboard && _selected == workspace.id) _select(null);
        },
        child: tile,
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.workspace,
    required this.captures,
    required this.hovered,
    required this.focused,
    required this.onTap,
    required this.onWindowTap,
    required this.onDrop,
  });

  final PreviewWorkspace workspace;
  final WorkspaceCaptures captures;
  final bool hovered;
  final bool focused;
  final VoidCallback onTap;
  final ValueChanged<PreviewWindow> onWindowTap;
  final ValueChanged<PreviewWindow> onDrop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final empty = workspace.windows.isEmpty;
    final content = Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          child: Container(
            padding: const .all(3),
            decoration: BoxDecoration(
              borderRadius: .circular(_screenRadius + 3),
              border: Border.all(
                color: workspace.active ? colors.primary : Colors.transparent,
                width: 2,
              ),
            ),
            child: ClipRRect(
              borderRadius: .circular(_screenRadius),
              child: ColoredBox(
                color: empty
                    ? colors.surfaceContainerHigh
                    : colors.surfaceContainerLowest,
                child: empty
                    ? Center(child: ExcludeSemantics(child: _Number(workspace)))
                    : _Screen(
                        workspace: workspace,
                        captures: captures,
                        onWindowTap: onWindowTap,
                      ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: previewTileLabel,
          child: ExcludeSemantics(child: _Label(workspace)),
        ),
      ],
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      selected: workspace.active,
      focused: focused,
      label: [
        'Workspace ${workspace.label}',
        if (empty) 'Empty',
        if (workspace.owner != null)
          workspace.visible
              ? 'Visible on ${workspace.ownerName}'
              : workspace.ownerName,
        if (workspace.urgent) 'Urgent',
      ].join(', '),
      onTap: onTap,
      child: DragTarget<PreviewWindow>(
        onWillAcceptWithDetails: (details) => !workspace.windows.any(
          (window) => window.address == details.data.address,
        ),
        onAcceptWithDetails: (details) => onDrop(details.data),
        builder: (context, candidates, _) {
          final drop = candidates.isNotEmpty;
          return GestureDetector(
            behavior: .opaque,
            excludeFromSemantics: true,
            onTap: onTap,
            child: DecoratedBox(
              position: .foreground,
              decoration: BoxDecoration(
                color: drop
                    ? colors.tertiary.withValues(alpha: .12)
                    : hovered
                    ? colors.onSurface.withValues(alpha: .08)
                    : null,
                borderRadius: .circular(_screenRadius + 4),
                border: focused || drop
                    ? Border.all(
                        color: drop ? colors.tertiary : colors.secondary,
                        width: 3,
                        strokeAlign: BorderSide.strokeAlignOutside,
                      )
                    : null,
              ),
              child: content,
            ),
          );
        },
      ),
    );
  }
}

class _Number extends StatelessWidget {
  const _Number(this.workspace);

  final PreviewWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final empty = workspace.windows.isEmpty;
    final text = empty
        ? theme.textTheme.titleLarge
        : theme.textTheme.titleMedium;
    return Text(
      workspace.label,
      maxLines: 1,
      overflow: .ellipsis,
      style: text?.copyWith(
        fontWeight: .w600,
        color: workspace.active
            ? colors.primary
            : empty
            ? colors.onSurfaceVariant
            : colors.onSurface,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.workspace);

  final PreviewWorkspace workspace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const .symmetric(horizontal: 8),
      child: Row(
        mainAxisAlignment: .spaceBetween,
        spacing: 6,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                if (workspace.windows.isNotEmpty)
                  Flexible(child: _Number(workspace)),
                if (workspace.urgent)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.error,
                      shape: .circle,
                    ),
                    child: const SizedBox.square(dimension: 8),
                  ),
              ],
            ),
          ),
          if (workspace.owner case final owner?)
            Flexible(
              flex: 2,
              child: Row(
                mainAxisAlignment: .end,
                spacing: 5,
                children: [
                  OutputMark(
                    number: owner,
                    size: 10,
                    strong: workspace.visible,
                  ),
                  Flexible(
                    child: Text(
                      workspace.ownerName,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: workspace.visible
                            ? colors.tertiary
                            : colors.onSurfaceVariant,
                      ),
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
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _move,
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
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : _fade,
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

/// Keep the icon centred while the image loads or if decoding fails.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.window, required this.image});

  final PreviewWindow window;
  final ValueListenable<Uint8List?> image;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: FittedBox(
          fit: .scaleDown,
          child: WorkspaceAppIcon(
            path: window.icon,
            color: colors.onSurfaceVariant,
            size: 36,
            round: false,
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: .circular(_windowRadius),
      child: ValueListenableBuilder(
        valueListenable: image,
        builder: (context, bytes, _) => bytes == null
            ? placeholder
            : Image.memory(
                bytes,
                fit: .fill,
                gaplessPlayback: true,
                filterQuality: .medium,
                errorBuilder: (_, _, _) => placeholder,
                frameBuilder: (context, child, frame, _) => frame == null
                    ? placeholder
                    : Stack(
                        fit: .expand,
                        children: [child, _AppBadge(window.icon)],
                      ),
              ),
      ),
    );
  }
}

class _AppBadge extends StatelessWidget {
  const _AppBadge(this.icon);
  final String? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        if (side < 40) return const SizedBox.shrink();
        return Align(
          alignment: .bottomLeft,
          child: Container(
            margin: const .all(6),
            padding: const .all(3),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: .circular(9),
            ),
            child: WorkspaceAppIcon(
              path: icon,
              color: colors.onSurfaceVariant,
              size: side < 96 ? 20 : 24,
              round: false,
            ),
          ),
        );
      },
    );
  }
}
