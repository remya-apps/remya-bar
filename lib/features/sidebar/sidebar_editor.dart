part of 'right_sidebar.dart';

/// Pixel-style tile editing: select, resize, drag anywhere, add by category.
extension _Editor on _RightSidebarState {
  void _syncEditor() {
    final editor = widget.editor;
    if (editor == null) return;
    if (editor.active) {
      if (_draft == null) _beginDraft();
    } else {
      _clearDraft();
    }
  }

  void _beginDraft() {
    _detail = null;
    _power = false;
    _clearConfirmation();
    final saved = _saved;
    if (saved == null && !_layoutInvalid) return;
    _stored = saved == null ? null : widget.data['layout'];
    _draft = _original = saved ?? _parseLayout(sidebarDefaultLayout);
  }

  void _clearDraft() {
    _draft = _original = _selected = null;
    _stored = null;
  }

  Future<void> _edit() async {
    if (_busy) return;
    final draft = _draft;
    if (draft == null) {
      _update(_beginDraft);
      if (_draft != null) widget.editor?.begin();
      return;
    }
    // Keep the Replace target from the start of this draft across live updates.
    if (_stored == null || !listEquals(draft, _original)) {
      final saved = await _send(
        'sidebar.layout',
        value: _layoutJson(draft),
        target: _stored,
      );
      if (!mounted || !saved || _draft != draft) return;
    }
    _update(_clearDraft);
    widget.editor?.finish();
  }

  void _change(void Function(List<_Tile>) change) {
    final before = _draft;
    if (_busy || before == null) return;
    final selected = _selected;
    final next = [...before];
    _update(() {
      change(next);
      _draft = _sections(next);
    });
    final after = _draft!;
    if (listEquals(before, after)) return;
    final selection = _selected;
    widget.editor?.record(
      owner: this,
      undo: () => _restore(before, selected),
      redo: () => _restore(after, selection),
    );
  }

  void _restore(List<_Tile> tiles, String? selected) {
    if (!mounted || _draft == null) return;
    _update(() {
      _draft = tiles;
      _selected = selected;
    });
  }

  /// Moves or adds [id] to where [target] is, taking its size, or to the
  /// end of its own size's section.
  void _place(String id, String? target) {
    _change((draft) {
      final targetLarge = draft
          .where((tile) => tile.id == target)
          .firstOrNull
          ?.large;
      final from = draft.indexWhere((tile) => tile.id == id);
      final moved = from < 0
          ? (id: id, large: _defaultLarge(id))
          : draft.removeAt(from);
      final tile = (id: id, large: targetLarge ?? moved.large);
      final to = target == null
          ? -1
          : draft.indexWhere((tile) => tile.id == target);
      // Dropping on a later tile lands after it, on an earlier one before it.
      final index = to < 0
          ? draft.length
          : from >= 0 && from <= to
          ? to + 1
          : to;
      draft.insert(math.min(index, draft.length), tile);
      _selected = id;
    });
  }

  void _remove(String id) {
    _change((draft) {
      draft.removeWhere((tile) => tile.id == id);
      if (_selected == id) _selected = null;
    });
  }

  void _resize(String id) {
    _change((draft) {
      final index = draft.indexWhere((tile) => tile.id == id);
      if (index < 0) return;
      // The tile lands where the two sections meet.
      draft[index] = (id: id, large: !draft[index].large);
    });
  }

  void _reset() {
    _change((draft) {
      draft
        ..clear()
        ..addAll(_parseLayout(sidebarDefaultLayout));
      _selected = null;
    });
  }

  /// Each tile's row and horizontal centre (0 to 1) in the two sections.
  List<(int, double)> _cells(List<_Tile> tiles) {
    final large = tiles.where((tile) => tile.large).length;
    final largeRows = (large / _largeColumns).ceil();
    return [
      for (final (index, tile) in tiles.indexed)
        tile.large
            ? (
                index ~/ _largeColumns,
                (index % _largeColumns + .5) / _largeColumns,
              )
            : (
                largeRows + (index - large) ~/ _smallColumns,
                ((index - large) % _smallColumns + .5) / _smallColumns,
              ),
    ];
  }

  /// The tile above or below [index], nearest to its column.
  int? _vertical(List<_Tile> tiles, int index, int step) {
    final cells = _cells(tiles);
    final (row, column) = cells[index];
    int? best;
    for (var i = 0; i < cells.length; i++) {
      if (cells[i].$1 != row + step) continue;
      if (best == null ||
          (cells[i].$2 - column).abs() < (cells[best].$2 - column).abs()) {
        best = i;
      }
    }
    return best;
  }

  KeyEventResult _editorKey(KeyEvent event) {
    final draft = _draft;
    if (draft == null ||
        _busy ||
        event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return .ignored;
    }
    final key = event.logicalKey;
    final index = draft.indexWhere((tile) => tile.id == _selected);
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (index >= 0) _remove(draft[index].id);
      return .handled;
    }
    if (key == LogicalKeyboardKey.keyR) {
      if (index >= 0) _resize(draft[index].id);
      return .handled;
    }
    final arrows = [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ];
    if (!arrows.contains(key) || draft.isEmpty) return .ignored;
    if (index < 0) {
      _update(() => _selected = draft.first.id);
      return .handled;
    }
    final next = switch (key) {
      LogicalKeyboardKey.arrowLeft => math.max(0, index - 1),
      LogicalKeyboardKey.arrowRight => math.min(draft.length - 1, index + 1),
      LogicalKeyboardKey.arrowUp => _vertical(draft, index, -1) ?? index,
      _ => _vertical(draft, index, 1) ?? index,
    };
    if (HardwareKeyboard.instance.isShiftPressed) {
      // A tile moves within its own section.
      _change((tiles) => tiles.insert(next, tiles.removeAt(index)));
    } else {
      _update(() => _selected = draft[next].id);
    }
    return .handled;
  }

  Widget _editHeader() => Row(
    children: [
      Expanded(
        child: _SidebarLabel(
          l10n.editTiles,
          l10n.selectTilesToRearrangeAndResize,
          titleSize: 20,
          bold: true,
        ),
      ),
      BarPopupButton(
        const Icon(Icons.restart_alt_rounded, size: 20),
        l10n.reset,
        _busy ? null : _reset,
      ),
      BarPopupButton(
        const Icon(Icons.check_rounded, size: 20),
        l10n.done,
        _busy ? null : _edit,
        selected: true,
      ),
    ],
  );

  Widget _editable(_Tile tile, _TileView view, Widget child) => _EditableTile(
    id: tile.id,
    selected: _selected == tile.id,
    large: tile.large,
    onSelect: _busy ? null : () => _update(() => _selected = tile.id),
    onResize: _busy ? null : () => _resize(tile.id),
    onRemove: _busy ? null : () => _remove(tile.id),
    onDrop: (moving) => _place(moving, tile.id),
    title: view.title,
    child: child,
  );

  Widget _dropAtEnd(double width) => DragTarget<String>(
    onWillAcceptWithDetails: (_) => !_busy,
    onAcceptWithDetails: (drag) => _place(drag.data, null),
    builder: (context, candidates, _) {
      final colors = Theme.of(context).colorScheme;
      return CustomPaint(
        foregroundPainter: _TileOutline(
          candidates.isEmpty ? colors.outlineVariant : colors.primary,
        ),
        child: SizedBox(
          width: width,
          height: _draft!.isEmpty ? _tileHeight : _smallTileHeight,
          child: Center(
            child: _draft!.isEmpty
                ? Text(candidates.isEmpty ? l10n.dragTilesHere : l10n.dropToAdd)
                : Icon(Icons.add_rounded, color: colors.onSurfaceVariant),
          ),
        ),
      );
    },
  );

  /// Tiles not in the layout, grouped like the Pixel tile picker.
  Widget _available(ThemeData theme) {
    final used = {for (final tile in _draft!) tile.id};
    final colors = theme.colorScheme;
    return DragTarget<String>(
      // Dragging a tile back here removes it.
      onWillAcceptWithDetails: (drag) => !_busy && used.contains(drag.data),
      onAcceptWithDetails: (drag) => _remove(drag.data),
      builder: (context, candidates, _) => AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Easing.emphasizedDecelerate,
        padding: const .all(12),
        decoration: ShapeDecoration(
          color: candidates.isEmpty
              ? colors.surfaceContainerLow
              : colors.errorContainer,
          shape: RoundedRectangleBorder(borderRadius: .circular(28)),
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final cell = _cellWidth(bounds.maxWidth, 4);
            return Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                if (candidates.isNotEmpty)
                  Text(
                    l10n.dropToRemove,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                for (final (group, icon, ids) in _tileGroups)
                  if (ids.where((id) => !used.contains(id)).toList()
                      case final hidden when hidden.isNotEmpty) ...[
                    Row(
                      spacing: 8,
                      children: [
                        Icon(icon, size: 18, color: colors.onSurfaceVariant),
                        Text(group, style: theme.textTheme.titleSmall),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 12,
                      children: [
                        for (final id in hidden)
                          SizedBox(
                            width: cell,
                            child: _AvailableTile(
                              id: id,
                              label: _tileInfo[id]!.$1,
                              icon: _tileInfo[id]!.$2,
                              onAdd: _busy ? null : () => _place(id, null),
                            ),
                          ),
                      ],
                    ),
                  ],
                if (used.length == _tileInfo.length)
                  Text(
                    l10n.allTilesAreInUse,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _editHints() => Wrap(
    spacing: 16,
    runSpacing: 6,
    children: [
      RemyaKeyHint(const ['Arrows'], label: l10n.select),
      RemyaKeyHint(const ['Shift', 'Arrows'], label: l10n.move),
      RemyaKeyHint(const ['R'], label: l10n.resize),
      RemyaKeyHint(const ['Del'], label: l10n.remove),
      if (widget.editor != null) ...[
        RemyaKeyHint(const ['Ctrl', 'Z'], label: l10n.undo),
        RemyaKeyHint(const ['Ctrl', 'Y'], label: l10n.redo),
      ],
      RemyaKeyHint(const ['Esc'], label: l10n.done),
    ],
  );
}

/// A tile in edit mode: click selects, drag moves, the handle resizes.
class _EditableTile extends StatelessWidget {
  const _EditableTile({
    required this.id,
    required this.title,
    required this.selected,
    required this.large,
    required this.child,
    required this.onDrop,
    this.onSelect,
    this.onResize,
    this.onRemove,
  });

  final String id;
  final String title;
  final bool selected;
  final bool large;
  final Widget child;
  final ValueChanged<String> onDrop;
  final VoidCallback? onSelect;
  final VoidCallback? onResize;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final draggable = LayoutBuilder(
      builder: (context, bounds) => Draggable<String>(
        data: id,
        maxSimultaneousDrags: onSelect == null ? 0 : 1,
        onDragStarted: onSelect,
        feedback: _DragFeedback(
          child: SizedBox.fromSize(size: bounds.biggest, child: child),
        ),
        childWhenDragging: CustomPaint(
          foregroundPainter: _TileOutline(colors.primary),
          child: Opacity(opacity: .26, child: child),
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: BarEditPress(
            child: GestureDetector(onTap: onSelect, child: child),
          ),
        ),
      ),
    );
    return Semantics(
      label: title,
      selected: selected,
      button: true,
      onTap: onSelect,
      child: DragTarget<String>(
        onWillAcceptWithDetails: (drag) => onSelect != null && drag.data != id,
        onAcceptWithDetails: (drag) => onDrop(drag.data),
        builder: (context, candidates, _) => Stack(
          fit: .expand,
          clipBehavior: .none,
          children: [
            draggable,
            if (selected || candidates.isNotEmpty)
              // A gap between tile and outline, following the tile's corners.
              Positioned.fill(
                left: -_outlineGap,
                top: -_outlineGap,
                right: -_outlineGap,
                bottom: -_outlineGap,
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    curve: Easing.emphasizedDecelerate,
                    decoration: ShapeDecoration(
                      color: colors.primary.withValues(
                        alpha: candidates.isEmpty ? 0 : .14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: .circular(
                          (large ? 28 : 26) + _outlineGap,
                        ),
                        side: BorderSide(color: colors.primary, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
            if (selected)
              Positioned(
                // Hit tests only reach inside the tile; the grip paints
                // further out, on the outline.
                right: 0,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _ResizeHandle(large: large, onResize: onResize),
                ),
              ),
            Positioned(
              right: 0,
              top: 0,
              child: BarTooltip(
                message: l10n.removeWithName(name: title),
                child: InkResponse(
                  onTap: onRemove,
                  radius: 12,
                  child: const SizedBox.square(
                    dimension: 20,
                    child: Align(
                      alignment: .topRight,
                      child: BarEditBadge(remove: true),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _outlineGap = 3.0;

/// The selected tile's resize grip on its outline: a click or a horizontal
/// drag toward the other size switches it.
class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({required this.large, this.onResize});

  final bool large;
  final VoidCallback? onResize;

  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _hovered = false;
  double _dragged = 0;

  void _drag(DragUpdateDetails details) {
    if (_dragged.isNaN) return;
    _dragged += details.delta.dx;
    if (widget.large ? _dragged < -16 : _dragged > 16) {
      _dragged = double.nan; // Once per drag.
      widget.onResize?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return BarTooltip(
      message: l10n.resize,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: .opaque,
          onTap: widget.onResize,
          onHorizontalDragStart: (_) => _dragged = 0,
          onHorizontalDragUpdate: _drag,
          child: SizedBox(
            width: 16,
            height: 40,
            child: Transform.translate(
              offset: const Offset(8 + _outlineGap - 1, 0),
              transformHitTests: false,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  curve: Easing.emphasizedDecelerate,
                  width: _hovered ? 6 : 4,
                  height: _hovered ? 28 : 20,
                  decoration: ShapeDecoration(
                    color: colors.primary,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tile that is not in the layout: an icon, its name and a + badge.
class _AvailableTile extends StatelessWidget {
  const _AvailableTile({
    required this.id,
    required this.label,
    required this.icon,
    this.onAdd,
  });

  final String id;
  final String label;
  final IconData icon;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final circle = Stack(
      clipBehavior: .none,
      children: [
        Material(
          color: colors.surfaceContainerHighest,
          shape: const CircleBorder(),
          clipBehavior: .antiAlias,
          child: InkWell(
            onTap: onAdd,
            child: SizedBox.square(
              dimension: 52,
              child: Icon(
                icon,
                size: 22,
                fill: 1,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Positioned(
          right: -4,
          top: -4,
          child: IgnorePointer(
            child: Container(
              width: 22,
              height: 22,
              decoration: ShapeDecoration(
                color: colors.primaryContainer,
                shape: CircleBorder(
                  side: BorderSide(color: colors.surfaceContainerLow, width: 2),
                ),
              ),
              child: Icon(
                Icons.add_rounded,
                size: 14,
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      label: l10n.add(label: label),
      onTap: onAdd,
      excludeSemantics: true,
      child: Draggable<String>(
        data: id,
        maxSimultaneousDrags: onAdd == null ? 0 : 1,
        feedback: _DragFeedback(
          child: Material(
            shape: const CircleBorder(),
            color: colors.primaryContainer,
            child: SizedBox.square(
              dimension: 52,
              child: Icon(icon, fill: 1, color: colors.onPrimaryContainer),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: .38, child: circle),
        child: Column(
          spacing: 6,
          children: [
            MouseRegion(cursor: SystemMouseCursors.grab, child: circle),
            Text(
              label,
              maxLines: 2,
              textAlign: .center,
              overflow: .ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                height: 1.2,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    curve: editLiftCurve,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : editLiftDuration,
    builder: (_, lift, child) => BarEditLift(lift: lift, child: child!),
    child: child,
  );
}

class _TileOutline extends CustomPainter {
  const _TileOutline(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(26),
        ),
      );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = .stroke;
    for (final metric in path.computeMetrics()) {
      for (double start = 0; start < metric.length; start += 8) {
        canvas.drawPath(metric.extractPath(start, start + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_TileOutline oldDelegate) => oldDelegate.color != color;
}
