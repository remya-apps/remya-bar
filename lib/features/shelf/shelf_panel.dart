import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_file_icons/remya_file_icons.dart';
import 'package:remya_ui/preview_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../widgets/bar_undo.dart';
import '../popups/bar_popup.dart';
import '../popups/bar_popup_button.dart';
import 'bar_shelf.dart' show emptyShelfSize;
import 'shelf_backend.dart';

part 'shelf_items.dart';

typedef ShelfAction = Future<Object?> Function(Map<String, Object?> action);

/// The list and its preview share a fixed viewport while the shelf is open.
class ShelfPanel extends StatefulWidget {
  const ShelfPanel({
    super.key,
    required this.backend,
    required this.dragging,
    required this.onAction,
  });

  final ShelfBackend backend;

  /// Whether something is being dragged over the bar or the panel.
  final bool dragging;
  final ShelfAction onAction;

  @override
  State<ShelfPanel> createState() => _ShelfPanelState();
}

class _ShelfPanelState extends State<ShelfPanel> {
  final _focus = FocusNode();
  final _cursorKey = GlobalKey();
  List<ShelfItem> _ordered = const [];
  final _selected = <int>{};
  int? _cursor;
  int? _anchor;
  String? _error;

  ShelfBackend get _backend => widget.backend;

  // Downloads stay in their section until the panel is opened again.
  late Set<int> _fresh;

  void _refreshItems() {
    final index = _ordered.indexWhere((item) => item.id == _cursor);
    _ordered = [
      ..._backend.items.where((item) => _fresh.contains(item.id)),
      ..._backend.items.where((item) => !_fresh.contains(item.id)),
    ];
    final ids = _ordered.map((item) => item.id).toSet();
    _selected.retainAll(ids);
    if (!ids.contains(_cursor)) {
      _cursor = _ordered.isEmpty
          ? null
          : _ordered[index.clamp(0, _ordered.length - 1)].id;
    }
    if (!ids.contains(_anchor)) _anchor = _cursor;
  }

  @override
  void initState() {
    super.initState();
    _fresh = {
      for (final item in _backend.items)
        if (item.isNew) item.id,
    };
    _refreshItems();
    _backend.addListener(_changed);
    _backend.removal.addListener(_changed);
    unawaited(_run(_backend.seen));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _backend.removeListener(_changed);
    _backend.removal.removeListener(_changed);
    unawaited(_run(_backend.closed));
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    var arrived = false;
    for (final item in _backend.items.where((item) => item.isNew)) {
      arrived = _fresh.add(item.id) || arrived;
    }
    _refreshItems();
    if (arrived) unawaited(_run(_backend.seen));
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted && _error != null) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  List<int> get _targets => _selected.isNotEmpty
      ? [
          for (final item in _ordered)
            if (_selected.contains(item.id)) item.id,
        ]
      : [?_cursor];

  ShelfItem? get _current =>
      _ordered.where((item) => item.id == _cursor).firstOrNull;

  void _select(int id, {bool extend = false, bool toggle = false}) {
    setState(() {
      if (toggle) {
        if (!_selected.remove(id)) _selected.add(id);
      } else if (extend) {
        final ids = [for (final item in _ordered) item.id];
        final from = ids.indexOf(_anchor ?? id);
        final to = ids.indexOf(id);
        _selected
          ..clear()
          ..addAll(
            ids.sublist(from < to ? from : to, (from < to ? to : from) + 1),
          );
      } else {
        _selected
          ..clear()
          ..add(id);
      }
      if (!extend) _anchor = id;
      _cursor = id;
    });
  }

  void _move(int step, {bool extend = false}) {
    final ids = [for (final item in _ordered) item.id];
    if (ids.isEmpty) return;
    final next = ids.indexOf(_cursor!) + step;
    _select(ids[next.clamp(0, ids.length - 1)], extend: extend);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_cursorKey.currentContext case final context?) {
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: step > 0 ? .keepVisibleAtEnd : .keepVisibleAtStart,
        );
      }
    });
  }

  void _remove(List<int> ids) {
    if (ids.isEmpty) return;
    unawaited(_run(() => _backend.remove(ids)));
  }

  void _undoRemove() {
    if (_backend.removal.take() != null) unawaited(_run(_backend.undo));
  }

  void _close() => unawaited(widget.onAction(const {'action': 'close'}));

  Future<void> _drag(ShelfItem item) async {
    final ids = _selected.contains(item.id) ? _targets : [item.id];
    final items = [
      for (final candidate in _ordered)
        if (ids.contains(candidate.id)) candidate,
    ];
    final paths = [
      for (final item in items)
        if (item.path.isNotEmpty) item.path,
    ];
    String? text;
    if (paths.isEmpty) {
      try {
        text = await _backend.text(ids);
      } catch (error) {
        debugPrint('Shelf drag: $error');
        return;
      }
      if (!mounted) return;
    }
    unawaited(
      widget
          .onAction({
            'action': 'shelf.drag-out',
            'items': {
              'ids': ids,
              if (paths.isNotEmpty) 'paths': paths else 'text': text!,
            },
          })
          .catchError((Object error) {
            debugPrint('Shelf drag: $error');
            return null;
          }),
    );
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keyboard.isControlPressed) {
      if (key == .keyV) {
        unawaited(_run(_backend.paste));
      } else if (key == .keyC) {
        _copy();
      } else if (key == .keyA) {
        setState(() => _selected.addAll(_ordered.map((item) => item.id)));
      } else {
        return .ignored;
      }
      return .handled;
    }
    if (keyboard.isAltPressed || keyboard.isMetaPressed) return .ignored;
    final shift = keyboard.isShiftPressed;
    switch (key) {
      case .escape:
        // Closing the view before the key reply would free its FlView.
        Timer.run(_close);
      case .arrowDown || .keyJ:
        _move(1, extend: shift);
      case .arrowUp || .keyK:
        _move(-1, extend: shift);
      case .enter || .numpadEnter:
        if (_cursor case final id?) unawaited(_run(() => _backend.open(id)));
      case .keyB:
        if (_current case final item?) {
          unawaited(_run(() => _backend.keep(item.id, !item.kept)));
        }
      case .keyX || .delete:
        _remove(_targets);
      case .keyU when _backend.removal.pending != null:
        _undoRemove();
      default:
        return .ignored;
    }
    return .handled;
  }

  void _copy() {
    final ids = _targets;
    if (ids.isNotEmpty) unawaited(_run(() => _backend.copy(ids)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fresh = _ordered.takeWhile((item) => _fresh.contains(item.id));
    final rest = _ordered.skip(fresh.length);
    Widget label(String text) => Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    );
    Widget row(ShelfItem item) => _ShelfRow(
      key: ValueKey(item.id),
      item: item,
      now: DateTime.now(),
      selected: _selected.isEmpty
          ? item.id == _cursor
          : _selected.contains(item.id),
      cursorKey: item.id == _cursor ? _cursorKey : null,
      onHover: () {
        // The preview follows the pointer without changing an explicit selection.
        if (_cursor == item.id || widget.dragging) return;
        setState(() => _cursor = item.id);
      },
      onSelect: () {
        _focus.requestFocus();
        final keyboard = HardwareKeyboard.instance;
        _select(
          item.id,
          extend: keyboard.isShiftPressed,
          toggle: keyboard.isControlPressed,
        );
      },
      onOpen: () => unawaited(_run(() => _backend.open(item.id))),
      onCopy: () => unawaited(_run(() => _backend.copy([item.id]))),
      onKeep: () => unawaited(_run(() => _backend.keep(item.id, !item.kept))),
      onRemove: () => _remove([item.id]),
      onDrag: () => unawaited(_drag(item)),
    );
    final error = _error ?? _backend.error;
    final list = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          if (error.isNotEmpty)
            Text(error, style: TextStyle(color: colors.error)),
          if (widget.dragging) const _DropZone(),
          if (fresh.isNotEmpty) ...[label('New downloads'), ...fresh.map(row)],
          if (rest.isNotEmpty) ...[
            if (fresh.isNotEmpty) label('Staged'),
            ...rest.map(row),
          ],
        ],
      ),
    );
    final close = BarPopupButton(
      const Icon(Icons.close_rounded, size: 20),
      'Close',
      _close,
    );
    final current = _current;
    final panel = current == null
        ? Column(
            mainAxisSize: .min,
            children: [
              Flexible(
                child: _EmptyShelf(
                  dragging: widget.dragging,
                  error: error,
                  close: close,
                ),
              ),
              if (_backend.removal.pending case final pending?)
                Padding(
                  padding: const .fromLTRB(12, 0, 12, 12),
                  child: BarUndoBar(
                    message: pending.message,
                    onUndo: _undoRemove,
                  ),
                ),
            ],
          )
        : Padding(
            padding: const .all(24),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Shelf',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: .bold,
                        ),
                      ),
                    ),
                    close,
                  ],
                ),
                Flexible(
                  child: SizedBox(
                    height: 448,
                    child: _ShelfBody(
                      list: list,
                      backend: _backend,
                      current: current,
                    ),
                  ),
                ),
                if (_backend.removal.pending case final pending?)
                  BarUndoBar(message: pending.message, onUndo: _undoRemove),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    ...const [
                      RemyaKeyHint(['Enter'], label: 'Open'),
                      RemyaKeyHint(['B'], label: 'Keep'),
                      RemyaKeyHint(['X'], label: 'Remove'),
                    ],
                    if (_backend.removal.pending != null)
                      const RemyaKeyHint(['U'], label: 'Undo'),
                  ],
                ),
              ],
            ),
          );
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Material(type: .transparency, child: panel),
    );
  }
}

class _ShelfBody extends StatelessWidget {
  const _ShelfBody({
    required this.list,
    required this.backend,
    required this.current,
  });

  final Widget list;
  final ShelfBackend backend;
  final ShelfItem current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final seed = BarPopupScope.themeOf(context).seedColor;
    return Theme(
      data: theme.copyWith(
        extensions: [...theme.extensions.values, RemyaSourceSeed(seed)],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return RemyaSplitBody.sideBySide(
            width: width,
            results: list,
            sidebar: _ShelfPreview(
              key: ValueKey((
                current.id,
                current.addedMs,
                current.path,
                current.size,
              )),
              item: current,
              backend: backend,
              compact: width < RemyaSplitBody.minSplitWidth,
            ),
          );
        },
      ),
    );
  }
}
