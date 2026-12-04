part of 'app.dart';

/// The Time page and the pinned surface of one output.
extension _TimeSurfaces on _RemyaBarAppState {
  void _syncPinned() {
    final pinned = widget.time?.pinned;
    if (pinned == null) {
      if (_RemyaBarAppState._pinnedOwner != this) return;
      _RemyaBarAppState._pinnedOwner = null;
      unawaited(
        _popup
            .hide(kind: timePinnedKind)
            .catchError((Object error) => debugPrint('Pinned time: $error')),
      );
    } else if (_RemyaBarAppState._pinnedOwner == null &&
        widget.hyprland?.isFocused == true) {
      _RemyaBarAppState._pinnedOwner = this;
      unawaited(_sendPinned(_popup.show));
    }
  }

  Future<void> _sendPinned(
    Future<void> Function({
      required String kind,
      required Rect anchor,
      required Size size,
      required Map<String, Object?> data,
      required RemyaTheme theme,
    })
    send,
  ) async {
    try {
      await send(
        kind: timePinnedKind,
        anchor: _RemyaBarAppState._popupAnchor,
        size: timePinnedSize,
        data: const {},
        theme: widget.preferences.theme,
      );
    } catch (error) {
      if (_RemyaBarAppState._pinnedOwner == this) {
        _RemyaBarAppState._pinnedOwner = null;
      }
      debugPrint('Pinned time: $error');
    }
  }

  void _showTime() => unawaited(_toggleFocusedSidebar(detail: timeKind));
}
