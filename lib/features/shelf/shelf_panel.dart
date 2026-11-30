import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/preview_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../src/rust/system_bridge/api.dart' as api;
import '../clock/clock_card_controls.dart';
import '../popups/bar_popup_button.dart';
import 'shelf_backend.dart';

part 'shelf_items.dart';

typedef ShelfAction = Future<Object?> Function(Map<String, Object?> action);

/// Staged items. It stays open until closed, so that it can be dragged to and
/// from like a window.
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
  final _thumbnails = <int, Future<api.ShelfThumbnail>>{};
  final _texts = <int, Future<String>>{};
  final _selected = <int>{};
  int? _cursor;
  int? _anchor;
  int? _preview;
  String? _error;
  Timer? _undoTimer;
  bool _undo = false;

  ShelfBackend get _backend => widget.backend;

  // Downloads stay in their section until the panel is opened again.
  late Set<int> _fresh;

  List<ShelfItem> get _freshItems => [
    ..._backend.items.where((item) => _fresh.contains(item.id)),
  ];
  List<ShelfItem> get _rest => [
    ..._backend.items.where((item) => !_fresh.contains(item.id)),
  ];
  List<ShelfItem> get _ordered => [..._freshItems, ..._rest];

  @override
  void initState() {
    super.initState();
    _fresh = {
      for (final item in _backend.items)
        if (item.isNew) item.id,
    };
    _backend.addListener(_changed);
    unawaited(_run(_backend.seen));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _backend.removeListener(_changed);
    unawaited(_run(_backend.closed));
    _undoTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    final ids = _backend.items.map((item) => item.id).toSet();
    _selected.retainAll(ids);
    _thumbnails.removeWhere((id, _) => !ids.contains(id));
    _texts.removeWhere((id, _) => !ids.contains(id));
    if (!ids.contains(_preview)) _preview = null;
    var arrived = false;
    for (final item in _backend.items.where((item) => item.isNew)) {
      arrived = _fresh.add(item.id) || arrived;
    }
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
      if (_preview != null) _preview = id;
    });
  }

  void _move(int step, {bool extend = false}) {
    final ids = [for (final item in _ordered) item.id];
    if (ids.isEmpty) return;
    final index = _cursor == null ? -1 : ids.indexOf(_cursor!);
    final next = index < 0 ? (step > 0 ? 0 : ids.length - 1) : index + step;
    _select(ids[next.clamp(0, ids.length - 1)], extend: extend);
  }

  void _remove(List<int> ids) {
    if (ids.isEmpty) return;
    unawaited(_run(() => _backend.remove(ids)));
    _undoTimer?.cancel();
    setState(() => _undo = true);
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _undo = false);
    });
  }

  void _undoRemove() {
    _undoTimer?.cancel();
    setState(() => _undo = false);
    unawaited(_run(_backend.undo));
  }

  void _close() => unawaited(widget.onAction(const {'action': 'close'}));

  void _togglePreview() {
    final id = _cursor ?? _ordered.firstOrNull?.id;
    if (id == null) return;
    setState(() {
      _cursor = id;
      _preview = _preview == id ? null : id;
    });
  }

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
        if (_preview != null) {
          setState(() => _preview = null);
        } else {
          _close();
        }
      case .arrowDown || .keyJ:
        _move(1, extend: shift);
      case .arrowUp || .keyK:
        _move(-1, extend: shift);
      case .space:
        _togglePreview();
      case .enter || .numpadEnter:
        if (_cursor case final id?) unawaited(_run(() => _backend.open(id)));
      case .keyC:
        _copy();
      case .keyB:
        if (_current case final item?) {
          unawaited(_run(() => _backend.keep(item.id, !item.kept)));
        }
      case .keyX || .delete:
        _remove(_targets);
      case .keyU when _undo:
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
    final fresh = _freshItems;
    final rest = _rest;
    final preview = _ordered.where((item) => item.id == _preview).firstOrNull;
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
      selected: _selected.contains(item.id) || item.id == _cursor,
      thumbnail: _isImage(item) ? _thumbnail(item) : null,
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
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Material(
        color: colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: .circular(32),
          side: BorderSide(
            color: widget.dragging
                ? colors.primary
                : colors.surfaceContainerHighest,
            width: widget.dragging ? 2 : 1,
          ),
        ),
        clipBehavior: .antiAlias,
        child: Padding(
          padding: const .symmetric(vertical: 24),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: 12,
            children: [
              Padding(
                padding: const .symmetric(horizontal: 24),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Shelf',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: .bold,
                        ),
                      ),
                    ),
                    BarPopupButton(
                      const Icon(Icons.content_paste_rounded, size: 20),
                      'Paste',
                      () => unawaited(_run(_backend.paste)),
                    ),
                    BarPopupButton(
                      const Icon(Icons.close_rounded, size: 20),
                      'Close',
                      _close,
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const .symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 8,
                    children: [
                      if (_error ?? _backend.error case final error
                          when error.isNotEmpty)
                        Text(error, style: TextStyle(color: colors.error)),
                      if (widget.dragging) const _DropZone(),
                      if (preview != null)
                        _ShelfPreview(
                          key: ValueKey(('preview', preview.id)),
                          item: preview,
                          thumbnail: _isImage(preview)
                              ? _thumbnail(preview)
                              : null,
                          text: _isImage(preview) ? null : _text(preview),
                        ),
                      if (fresh.isNotEmpty) ...[
                        label('New downloads'),
                        ...fresh.map(row),
                      ],
                      if (rest.isNotEmpty) ...[
                        if (fresh.isNotEmpty) label('Staged'),
                        ...rest.map(row),
                      ],
                      if (_ordered.isEmpty && !widget.dragging)
                        const _EmptyShelf(),
                    ],
                  ),
                ),
              ),
              if (_undo)
                Padding(
                  padding: const .symmetric(horizontal: 24),
                  child: ClockCardStatusBanner(
                    message: 'Removed from the shelf',
                    icon: Icons.undo_rounded,
                    action: 'Undo',
                    onAction: _undoRemove,
                  ),
                ),
              Padding(
                padding: const .symmetric(horizontal: 24),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    if (_ordered.isNotEmpty) ...const [
                      RemyaKeyHint(['Space'], label: 'Preview'),
                      RemyaKeyHint(['↵'], label: 'Open'),
                      RemyaKeyHint(['C'], label: 'Copy'),
                      RemyaKeyHint(['B'], label: 'Keep'),
                      RemyaKeyHint(['X'], label: 'Remove'),
                    ],
                    const RemyaKeyHint(['Ctrl', 'V'], label: 'Paste'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<api.ShelfThumbnail> _thumbnail(ShelfItem item) =>
      _thumbnails[item.id] ??= _backend.thumbnail(item.id);

  Future<String> _text(ShelfItem item) =>
      _texts[item.id] ??= _backend.textPreview(item.id);
}

final _imageName = RegExp(r'\.(png|jpe?g|webp)$', caseSensitive: false);

bool _isImage(ShelfItem item) =>
    item.kind == 'file' && _imageName.hasMatch(item.title);
