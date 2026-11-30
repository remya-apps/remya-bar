part of 'app.dart';

/// The shelf panel of one output and drags over it.
extension _ShelfSurface on _RemyaBarAppState {
  void _showShelf() => unawaited(
    Future(() async {
      final hyprland = widget.hyprland;
      if (hyprland == null) return;
      final output = await hyprland.focusedOutput();
      if (mounted && output != null && output == hyprland.output?.name) {
        await _openShelf(activated: true);
      }
    }).catchError((Object error) => debugPrint('Shelf: $error')),
  );

  Future<void> _toggleShelf() =>
      _shelfOpen ? _popup.hide(kind: shelfKind) : _openShelf(activated: true);

  Map<String, Object?> get _shelfData => {'dragging': _shelfDrags.isNotEmpty};

  Future<void> _openShelf({bool activated = false}) async {
    if (widget.shelf == null || _fullscreen || !mounted) return;
    _shelfTimer?.cancel();
    if (activated) _shelfTransient = false;
    _shelfOpen = true;
    _rebuildShelf();
    final view = View.of(context);
    final width = view.physicalSize.width / view.devicePixelRatio;
    try {
      await _popup.show(
        kind: shelfKind,
        // Without a pill the panel opens at the middle of the bar.
        anchor:
            _shelfPill.currentState?.anchor ??
            Rect.fromLTWH(width / 2, 0, 1, 1),
        size: shelfSize,
        data: {
          ..._shelfData,
          'activated': activated,
          'scale': MediaQueryData.fromView(view).textScaler.scale(1),
        },
        theme: widget.preferences.theme,
      );
    } catch (error) {
      _shelfOpen = false;
      _rebuildShelf();
      debugPrint('Shelf: $error');
    }
  }

  void _updateShelf() {
    if (!_shelfOpen) return;
    unawaited(
      _popup
          .update(
            kind: shelfKind,
            anchor: _RemyaBarAppState._popupAnchor,
            size: shelfSize,
            data: _shelfData,
            theme: widget.preferences.theme,
          )
          .catchError((Object error) => debugPrint('Shelf update: $error')),
    );
  }

  void _shelfDrag(String place, bool active) {
    final changed = active ? _shelfDrags.add(place) : _shelfDrags.remove(place);
    if (!changed) return;
    _rebuildShelf();
    _updateShelf();
    _shelfTimer?.cancel();
    if (_shelfDrags.isNotEmpty) {
      if (_shelfOpen) return;
      // A drag that only passes over the bar does not open anything.
      _shelfTimer = Timer(const Duration(milliseconds: 300), () {
        _shelfTransient = true;
        unawaited(_openShelf());
      });
    } else {
      _closeTransientShelf(const Duration(milliseconds: 800));
    }
  }

  void _closeTransientShelf(Duration delay) {
    if (!_shelfTransient || !_shelfOpen) return;
    _shelfTimer?.cancel();
    _shelfTimer = Timer(
      delay,
      () => unawaited(
        _popup
            .hide(kind: shelfKind)
            .catchError((Object error) => debugPrint('Shelf: $error')),
      ),
    );
  }

  Future<void> _shelfAction(String action, Map args) async {
    final shelf = widget.shelf;
    if (shelf == null) throw StateError('Shelf unavailable');
    switch (action) {
      case 'shelf.drag' when args['place'] is String && args['active'] is bool:
        _shelfDrag(args['place'] as String, args['active'] as bool);
      case 'shelf.drop':
        final paths = args['paths'];
        final text = args['text'];
        try {
          if (args['tooLarge'] == true) throw 'Text is larger than 256 KiB';
          if (paths is List && paths.isNotEmpty) {
            await shelf.addFiles(paths.cast<String>());
          }
          if (text is String && text.isNotEmpty) await shelf.addText(text);
        } catch (error) {
          shelf.reportDropError(error);
          if (!_shelfOpen) {
            _shelfTransient = true;
            await _openShelf();
          }
        }
        _closeTransientShelf(const Duration(seconds: 2));
      case 'shelf.dragged':
        final items = args['items'];
        final ids = items is Map ? items['ids'] : null;
        if (args['dropped'] == true && ids is List) {
          await shelf.markUsed(ids.cast<int>());
        }
      case 'shelf.closed':
        _shelfTimer?.cancel();
        _shelfOpen = false;
        _shelfTransient = false;
        _shelfDrags.remove('panel');
        _rebuildShelf();
      default:
        throw const FormatException('Invalid shelf action');
    }
  }
}
