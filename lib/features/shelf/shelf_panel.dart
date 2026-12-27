import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_file_icons/remya_file_icons.dart';
import 'package:remya_ui/preview_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../l10n/l10n.dart';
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
  final _editorFocus = FocusNode();
  final _cursorKey = GlobalKey();
  List<ShelfItem> _ordered = const [];
  final _selected = <int>{};
  int? _cursor;
  int? _anchor;
  String? _error;

  /// The text being edited. Closing the panel saves it like finishing does.
  ({int id, String original})? _editing;
  String _draft = '';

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
    if (_editing case final editing? when !ids.contains(editing.id)) {
      _stopEditing();
    }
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
    unawaited(
      _saveDraft()
          .catchError((Object error) => debugPrint('Shelf edit: $error'))
          .whenComplete(() => _run(_backend.closed)),
    );
    _focus.dispose();
    _editorFocus.dispose();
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

  Future<void> _edit(ShelfItem item) async {
    if (_editing?.id == item.id || !await _finishEditing()) return;
    await _run(() async {
      final text = await _backend.text([item.id]);
      if (!mounted || !_ordered.any((other) => other.id == item.id)) return;
      _select(item.id);
      setState(() {
        _editing = (id: item.id, original: text);
        _draft = text;
      });
      // Autofocus would not take the focus from the panel.
      _editorFocus.requestFocus();
      _holdOpen(true);
    });
  }

  /// Blank text leaves the item as it was.
  Future<void> _saveDraft() async {
    final editing = _editing;
    if (editing == null ||
        _draft == editing.original ||
        _draft.trim().isEmpty) {
      return;
    }
    await _backend.editText(editing.id, _draft);
  }

  /// Returns false, and keeps the editor, when the text could not be saved.
  Future<bool> _finishEditing() async {
    if (_editing == null) return true;
    try {
      await _saveDraft();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
      return false;
    }
    if (!mounted) return false;
    setState(() {
      _error = null;
      _stopEditing();
    });
    return true;
  }

  void _stopEditing() {
    if (_editing == null) return;
    _editing = null;
    _focus.requestFocus();
    _holdOpen(false);
  }

  /// Keeps the card open while the pointer is elsewhere.
  void _holdOpen(bool active) => unawaited(
    widget.onAction({'action': 'shelf.editing', 'active': active}).catchError((
      Object error,
    ) {
      debugPrint('Shelf edit: $error');
      return null;
    }),
  );

  void _open(ShelfItem item) => unawaited(
    item.kind == 'text' ? _edit(item) : _run(() => _backend.open(item.id)),
  );

  void _openLocation(ShelfItem item) =>
      unawaited(_run(() => _backend.openLocation(item.id)));

  void _paste() => unawaited(
    _finishEditing().then((done) async {
      if (done) await _run(_backend.paste);
    }),
  );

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
    if (_editing != null) {
      if (event.logicalKey != .escape) return .ignored;
      unawaited(_finishEditing());
      return .handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    if (keyboard.isControlPressed) {
      if (key == .keyV) {
        _paste();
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
        if (_current case final item?) _open(item);
      case .keyE:
        if (_current case final item? when item.path.isEmpty) {
          unawaited(_edit(item));
        }
      case .keyL:
        if (_current case final item? when item.path.isNotEmpty) {
          _openLocation(item);
        }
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
        if (_cursor == item.id || widget.dragging || _editing != null) return;
        setState(() => _cursor = item.id);
      },
      onSelect: () async {
        if (_editing?.id == item.id) return;
        final keyboard = HardwareKeyboard.instance;
        if (!await _finishEditing()) return;
        _focus.requestFocus();
        _select(
          item.id,
          extend: keyboard.isShiftPressed,
          toggle: keyboard.isControlPressed,
        );
      },
      onOpen: () => _open(item),
      onEdit: () => unawaited(_edit(item)),
      onOpenLocation: () => _openLocation(item),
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
          if (fresh.isNotEmpty) ...[
            label(l10n.newDownloads),
            ...fresh.map(row),
          ],
          if (rest.isNotEmpty) ...[
            if (fresh.isNotEmpty) label(l10n.staged),
            ...rest.map(row),
          ],
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: .min,
      children: [
        BarPopupButton(
          const Icon(Icons.content_paste_rounded, size: 20),
          l10n.paste,
          _paste,
        ),
        BarPopupButton(
          const Icon(Icons.close_rounded, size: 20),
          l10n.close,
          _close,
        ),
      ],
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
                  actions: actions,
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
                        l10n.shelf,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: .bold,
                        ),
                      ),
                    ),
                    actions,
                  ],
                ),
                Flexible(
                  child: SizedBox(
                    height: 448,
                    child: _ShelfBody(
                      list: list,
                      backend: _backend,
                      current: current,
                      editorText: _editing?.original,
                      editorFocus: _editorFocus,
                      onEdited: (text) => _draft = text,
                    ),
                  ),
                ),
                if (_backend.removal.pending case final pending?)
                  BarUndoBar(message: pending.message, onUndo: _undoRemove),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    if (_editing != null)
                      RemyaKeyHint(const ['Esc'], label: l10n.done)
                    else ...[
                      if (current.kind != 'text')
                        RemyaKeyHint(const ['Enter'], label: l10n.open),
                      if (current.path.isEmpty)
                        RemyaKeyHint(const ['E'], label: l10n.edit)
                      else
                        RemyaKeyHint(const ['L'], label: l10n.openFileLocation),
                      RemyaKeyHint(const ['B'], label: l10n.keep),
                      RemyaKeyHint(const ['X'], label: l10n.remove),
                      RemyaKeyHint(const ['Ctrl', 'V'], label: l10n.paste),
                      if (_backend.removal.pending != null)
                        RemyaKeyHint(const ['U'], label: l10n.undo),
                    ],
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
    required this.editorText,
    required this.editorFocus,
    required this.onEdited,
  });

  final Widget list;
  final ShelfBackend backend;
  final ShelfItem current;

  /// The text [current] is edited from, or null while it is previewed.
  final String? editorText;
  final FocusNode editorFocus;
  final ValueChanged<String> onEdited;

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
          final compact = width < RemyaSplitBody.minSplitWidth;
          return RemyaSplitBody.sideBySide(
            width: width,
            results: list,
            sidebar: switch (editorText) {
              final text? => _ShelfEditor(
                key: ValueKey(('edit', current.id)),
                text: text,
                compact: compact,
                focusNode: editorFocus,
                onChanged: onEdited,
              ),
              null => _ShelfPreview(
                key: ValueKey((
                  current.id,
                  current.addedMs,
                  current.path,
                  current.size,
                )),
                item: current,
                backend: backend,
                compact: compact,
              ),
            },
          );
        },
      ),
    );
  }
}
