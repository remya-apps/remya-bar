import '../../src/rust/system_bridge/api.dart' as api;

/// Chooses what shows above a fullscreen window: only the newest alert that
/// breaks through Do Not Disturb. It leaves by itself so it never covers the
/// window for long, except an alarm, which waits to be answered.
class FullscreenAlerts {
  static const duration = Duration(seconds: 10);

  final _shown = <int, ({int sequence, DateTime since})>{};

  List<api.NotificationSnapshot> visible(
    List<api.NotificationSnapshot> popups,
    DateTime now,
  ) {
    _shown.removeWhere((id, _) => !popups.any((item) => item.id == id));
    api.NotificationSnapshot? newest;
    for (final item in popups.where((item) => item.breakthrough)) {
      if (_shown[item.id]?.sequence != item.popupSequence) {
        _shown[item.id] = (sequence: item.popupSequence, since: now);
      }
      if (!_waits(item) &&
          !now.isBefore(_shown[item.id]!.since.add(duration))) {
        continue;
      }
      if (newest == null ||
          (_waits(item) == _waits(newest)
              ? item.popupSequence > newest.popupSequence
              : _waits(item))) {
        newest = item;
      }
    }
    return [?newest];
  }

  /// When the shown alerts next need another look.
  Duration? nextExpiry(DateTime now) {
    Duration? next;
    for (final (:since, sequence: _) in _shown.values) {
      final left = since.add(duration).difference(now);
      if (left > .zero && (next == null || left < next)) next = left;
    }
    return next;
  }

  void clear() => _shown.clear();

  static bool _waits(api.NotificationSnapshot item) =>
      item.urgency == 2 && item.desktopEntry == 'top.remya.bar';
}
