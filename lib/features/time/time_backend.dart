import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/system_bridge/api.dart' as api;

typedef Countdown = api.CountdownItem;

/// Countdowns and the stopwatch; Rust owns their state and deadlines.
class TimeBackend extends ChangeNotifier {
  TimeBackend();

  static TimeBackend instance = TimeBackend();

  StreamSubscription<api.TimeSnapshot>? _subscription;
  Timer? _retry;
  bool _disposed = false;

  api.TimeSnapshot? _snapshot;
  api.TimeSnapshot? get snapshot => _snapshot;
  int? _showRequests;

  /// Called when the command line asks for the panel.
  final showRequests = ValueNotifier(0);

  /// Whether the time pill should appear on the bar.
  final activity = ValueNotifier<bool>(false);

  List<Countdown> get items => _snapshot?.items ?? const [];
  Countdown? get primary =>
      items.where((item) => item.id == _snapshot?.primary).firstOrNull;
  int? get pinned => _snapshot?.pinned;
  api.StopwatchState? get stopwatch => _snapshot?.stopwatch;
  bool get stopwatchActive {
    final value = stopwatch;
    return value != null &&
        (value.startedMs != null || value.accumulatedMs > 0);
  }

  /// Whether the bar has something to show.
  bool get active => items.isNotEmpty || stopwatchActive;

  /// Whether shown values change every second, only every minute, or not.
  bool? get tickSeconds {
    if (stopwatch?.startedMs != null ||
        items.any((item) => item.status == 'running' && !item.alarm)) {
      return true;
    }
    return items.any(
          (item) => item.status == 'running' || item.status == 'missed',
        )
        ? false
        : null;
  }

  void start() {
    if (_disposed || _subscription != null) return;
    _subscribe();
  }

  void _subscribe() {
    if (_disposed) return;
    _subscription = api.subscribeTime().listen(
      update,
      onError: (Object error) => debugPrint('Time: $error'),
      onDone: () {
        if (_disposed) return;
        _retry = Timer(const Duration(seconds: 1), _subscribe);
      },
    );
  }

  @protected
  void update(api.TimeSnapshot next) {
    if (_disposed) return;
    _snapshot = next;
    activity.value = active;
    notifyListeners();
    final seen = _showRequests;
    _showRequests = next.showRequests;
    // Requests made before this view attached belong to an earlier process.
    if (seen != null && next.showRequests != seen) showRequests.value++;
  }

  /// Opens the Time page on the focused output, like `remya_bar timer show`.
  void requestShow() => showRequests.value++;

  Future<api.TimePreview> preview(String text) => api.timePreview(text: text);
  Future<void> add(String text, {bool? ring}) =>
      api.timeAdd(text: text, ring: ring);
  Future<void> act(int id, String action) =>
      api.timeAction(id: id, action: action);
  Future<void> undo() => api.timeUndo();
  Future<void> stopwatchAct(String action) =>
      api.stopwatchAction(action: action);

  /// Pins countdown [target], or the stopwatch when it is 0; null unpins.
  Future<void> pin(int? target) => api.timePin(target: target);

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    activity.dispose();
    showRequests.dispose();
    super.dispose();
  }
}

/// Time left as `M:SS` or `H:MM:SS`, rounded up so it reaches zero on time.
String formatRemaining(int milliseconds) =>
    formatElapsed(milliseconds <= 0 ? 0 : (milliseconds + 999) ~/ 1000 * 1000);

String formatElapsed(int milliseconds, {bool tenths = false}) {
  final value = Duration(milliseconds: milliseconds < 0 ? 0 : milliseconds);
  String two(int number) => '${number % 60}'.padLeft(2, '0');
  final base = value.inHours > 0
      ? '${value.inHours}:${two(value.inMinutes)}:${two(value.inSeconds)}'
      : '${value.inMinutes}:${two(value.inSeconds)}';
  return tenths ? '$base.${value.inMilliseconds % 1000 ~/ 100}' : base;
}

/// A rough distance such as `42 min`, for alarms.
String formatDistance(int milliseconds) {
  final minutes = (milliseconds.abs() / 60000).ceil();
  if (minutes < 60) return l10n.minutes(minutes: minutes);
  if (minutes < 48 * 60) {
    final rest = minutes % 60;
    return rest == 0
        ? l10n.hours(hours: minutes ~/ 60)
        : l10n.hoursMinutes(hours: minutes ~/ 60, minutes: rest);
  }
  return l10n.days(count: minutes ~/ (24 * 60));
}

int stopwatchElapsed(api.StopwatchState? state, DateTime now) => state == null
    ? 0
    : state.accumulatedMs +
          (state.startedMs == null
              ? 0
              : now.millisecondsSinceEpoch - state.startedMs!);

extension CountdownView on Countdown {
  String get title => label.isNotEmpty
      ? label
      : alarm
      ? l10n.alarm
      : l10n.timer;

  bool get needsDismiss => status == 'ringing' || status == 'missed';

  int remaining(DateTime now) => switch (status) {
    'paused' => leftMs,
    'running' => dueMs - now.millisecondsSinceEpoch,
    _ => 0,
  };

  double elapsedFraction(DateTime now) =>
      totalMs <= 0 ? 0 : (1 - remaining(now) / totalMs).clamp(0, 1).toDouble();
}
