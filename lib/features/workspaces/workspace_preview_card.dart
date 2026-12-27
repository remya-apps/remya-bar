import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List, ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../popups/bar_card_surface.dart';
import '../popups/bar_detail_card.dart';
import 'bar_workspaces.dart' show SpatialSpring;
import 'workspace_captures.dart';
import 'workspace_preview_data.dart';
import 'workspace_slot.dart';

part 'workspace_preview_tile.dart';
part 'workspace_preview_window.dart';

const _move = Duration(milliseconds: 280);
final _moveCurve = SpatialSpring(_move, Springs.expressiveFastSpatial);
const _stateDuration = Duration(milliseconds: 180);
const _fade = Duration(milliseconds: 150);
const _tileRadius = 18.0;
const _windowRadius = 10.0;

/// The workspace pill's card: a spacious MD3E grid of live workspace tiles.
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
  PreviewWindow? _hoveredWindow;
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

  void _hoverWindow(PreviewWindow? window) {
    if (_hoveredWindow?.address == window?.address &&
        _hoveredWindow?.title == window?.title) {
      return;
    }
    setState(() => _hoveredWindow = window);
  }

  void _switch(PreviewWorkspace workspace) => widget.onAction({
    'action': 'workspace.switch',
    'address': '${workspace.id}',
  });

  int? _digitWorkspace(LogicalKeyboardKey key) => switch (key) {
    LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => 1,
    LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 2,
    LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => 3,
    LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => 4,
    LogicalKeyboardKey.digit5 || LogicalKeyboardKey.numpad5 => 5,
    LogicalKeyboardKey.digit6 || LogicalKeyboardKey.numpad6 => 6,
    LogicalKeyboardKey.digit7 || LogicalKeyboardKey.numpad7 => 7,
    LogicalKeyboardKey.digit8 || LogicalKeyboardKey.numpad8 => 8,
    LogicalKeyboardKey.digit9 || LogicalKeyboardKey.numpad9 => 9,
    LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0 => 10,
    _ => null,
  };

  KeyEventResult _key(FocusNode _, KeyEvent event, int columns) {
    if (event is KeyUpEvent || _workspaces.isEmpty) return .ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onAction(const {'action': 'close'});
      return .handled;
    }
    if (_digitWorkspace(key) case final digit?) {
      final match = _workspaces
          .where((workspace) => workspace.id == digit)
          .firstOrNull;
      if (match != null) {
        _switch(match);
        return .handled;
      }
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

  PreviewWindow? _liveWindow(PreviewWindow? stale) {
    if (stale == null) return null;
    for (final workspace in _workspaces) {
      for (final window in workspace.windows) {
        if (window.address == stale.address) return window;
      }
    }
    return null;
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
      _ => const Size(360, 202),
    };
    final columns = switch (data['columns']) {
      final int columns when columns > 0 => columns,
      _ => 4,
    };
    final hoveredWindow = _liveWindow(_hoveredWindow);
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
                  _tile(workspace, Size(width, cell.height), hoveredWindow),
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

  Widget _tile(
    PreviewWorkspace workspace,
    Size size,
    PreviewWindow? hoveredWindow,
  ) {
    final selected = _selected == workspace.id;
    final tileHoveredWindow =
        hoveredWindow != null &&
            workspace.windows.any(
              (window) => window.address == hoveredWindow.address,
            )
        ? hoveredWindow
        : null;
    final tile = _WorkspaceTile(
      workspace: workspace,
      captures: _captures,
      hovered: selected && !_keyboard && tileHoveredWindow == null,
      focused: selected && _keyboard && _focus.hasFocus,
      hoveredWindow: tileHoveredWindow,
      onTap: () => _switch(workspace),
      onWindowTap: (window) => widget.onAction({
        'action': 'window.focus',
        'address': window.address,
      }),
      onWindowHover: _hoverWindow,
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
