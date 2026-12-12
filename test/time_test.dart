import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/notifications/fullscreen_alerts.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/time/bar_time.dart';
import 'package:remya_bar/features/time/time_backend.dart';
import 'package:remya_bar/features/time/time_panel.dart';
import 'package:remya_bar/features/time/time_pinned.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart' as api;
import 'package:remya_ui/remya_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;

import 'support/fixed_formats.dart';

class _Backend extends TimeBackend {
  final calls = <String>[];

  void show(
    List<Countdown> items, {
    api.StopwatchState? stopwatch,
    int showRequests = 0,
    int? pinned,
  }) => update(
    api.TimeSnapshot(
      items: items,
      stopwatch:
          stopwatch ??
          api.StopwatchState(accumulatedMs: 0, lapsMs: Int64List(0)),
      primary: items.firstOrNull?.id,
      pinned: pinned,
      showRequests: showRequests,
      canUndo: false,
    ),
  );

  @override
  Future<api.TimePreview> preview(String text) async =>
      !text.startsWith(RegExp(r'\d'))
      ? throw 'Unknown time'
      : api.TimePreview(
          alarm: text.contains(':'),
          dueMs: DateTime.now().millisecondsSinceEpoch + 60000,
          label: '',
        );
  @override
  Future<void> add(String text, {bool? ring}) async =>
      calls.add('add $text $ring');
  @override
  Future<void> act(int id, String action) async => calls.add('$action $id');
  @override
  Future<void> undo() async => calls.add('undo');
  @override
  Future<void> stopwatchAct(String action) async =>
      calls.add('stopwatch $action');
  @override
  Future<void> pin(int? target) async => calls.add('pin $target');
}

Countdown _item(
  int id,
  String status, {
  bool alarm = false,
  String label = '',
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return Countdown(
    id: id,
    label: label,
    alarm: alarm,
    ring: alarm,
    status: status,
    dueMs: status == 'running' ? now + 600000 : now,
    leftMs: status == 'paused' ? 90000 : 0,
    totalMs: 1200000,
  );
}

void main() {
  late _Backend backend;
  late RemyaFormatsController formats;
  setUp(() async {
    backend = _Backend();
    formats = await fixedFormats();
  });
  tearDown(() {
    backend.dispose();
    formats.dispose();
  });

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: RemyaFormatsScope(
        controller: formats,
        child: BarPopupScope(
          theme: const RemyaTheme(),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Center(child: SizedBox(width: 372, child: child)),
            ),
          ),
        ),
      ),
    ),
  );

  test('formats remaining and elapsed time', () {
    expect(formatRemaining(0), '0:00');
    expect(formatRemaining(1), '0:01');
    expect(formatRemaining(3599001), '1:00:00');
    expect(formatElapsed(207400, tenths: true), '3:27.4');
    expect(formatDistance(42 * 60000), '42 min');
    expect(formatDistance(90 * 60000), '1 h 30 min');
  });

  test('duration steps grow with the duration and snap to them', () {
    expect(nudgeMinutes(1, -1), 1);
    expect(nudgeMinutes(9, 1), 10);
    expect(nudgeMinutes(10, 1), 15);
    expect(nudgeMinutes(12, -1), 10);
    expect(nudgeMinutes(10, -1), 9);
    expect(nudgeMinutes(60, 1), 75);
    expect(nudgeMinutes(60, -1), 55);
    expect(nudgeMinutes(99 * 60, 1), 99 * 60);
  });

  test('only a later show request opens the panel', () {
    backend.show(const [], showRequests: 4);
    expect(backend.showRequests.value, 0);
    backend.show(const [], showRequests: 5);
    expect(backend.showRequests.value, 1);
  });

  testWidgets('adds a countdown and switches its alert with Tab', (
    tester,
  ) async {
    backend.show(const []);
    var closed = 0;
    await pump(tester, TimePanel(backend: backend, onClose: () => closed++));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '15:30 standup');
    await tester.pump();
    expect(find.byTooltip('Rings'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(find.byTooltip('Notifies'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(backend.calls, ['add 15:30 standup false']);

    // Text without a time labels the chosen duration.
    await tester.tap(find.text('25m'));
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.enterText(find.byType(TextField), 'tea');
    await tester.pump();
    expect(find.text('30:00'), findsOneWidget);
    expect(find.textContaining('tea · ends'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(backend.calls.last, 'add 30m tea null');

    await tester.enterText(find.byType(TextField), 'x');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
  });

  testWidgets('countdown and stopwatch share a smooth card height', (
    tester,
  ) async {
    backend.show([_item(1, 'running', label: 'Tea')]);
    await pump(tester, TimeCard(backend: backend, onClose: () {}));
    await tester.pumpAndSettle();
    double height() => tester.getSize(find.byType(TimeCard)).height;
    final countdown = height();
    await tester.tap(find.text('Stopwatch'));
    await tester.pump();
    expect(height(), countdown);
    await tester.pump(const Duration(milliseconds: 100));
    final middle = height();
    await tester.pump(const Duration(milliseconds: 300));
    expect(middle, inExclusiveRange(height(), countdown));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('controls rows from the keyboard', (tester) async {
    backend.show([
      _item(1, 'ringing', alarm: true, label: 'Standup'),
      _item(2, 'running', label: 'Tea'),
      _item(3, 'running', alarm: true, label: 'Call'),
    ]);
    await pump(tester, TimePanel(backend: backend, onClose: () {}));
    await tester.pump();
    // An alert takes focus before the input.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    // Alarms keep their time.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(backend.calls, [
      'snooze 1',
      'dismiss 1',
      'toggle 2',
      'add1 2',
      'pin 2',
      'cancel 3',
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    expect(backend.calls.last, 'undo');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pointer actions keep the keyboard working', (tester) async {
    backend.show([
      _item(1, 'running', label: 'Tea'),
      _item(2, 'running', label: 'Bread'),
    ]);
    var closed = 0;
    await pump(tester, TimePanel(backend: backend, onClose: () => closed++));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '15:30 standup');
    await tester.pump();
    await tester.tap(find.byTooltip('Rings'));
    await tester.pump();
    expect(find.byTooltip('Notifies'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(backend.calls.last, 'add 15:30 standup false');

    // A click on a row selects it for the row keys.
    await tester.tap(find.textContaining('Bread'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(backend.calls.last, 'toggle 2');
    // A preset sets the duration and returns to the input.
    await tester.tap(find.text('5m'));
    await tester.pump();
    expect(find.text('5:00'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump();
    expect(backend.calls.last, 'add 5m null');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'holding a row keeps the input hints until release',
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
    (tester) async {
      backend.show([_item(1, 'running', label: 'Tea')]);
      await pump(tester, TimePanel(backend: backend, onClose: () {}));
      await tester.pump();
      expect(find.text('Start'), findsOneWidget);
      final gesture = await tester.startGesture(
        tester.getCenter(find.textContaining('Tea')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('New'), findsNothing);
      await gesture.up();
      await tester.pump();
      expect(find.text('New'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(backend.calls.last, 'toggle 1');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the pinned surface controls every state', (tester) async {
    const channel = MethodChannel('test/pinned');
    backend.show(
      const [],
      pinned: 0,
      stopwatch: api.StopwatchState(
        accumulatedMs: 5000,
        startedMs: DateTime.now().millisecondsSinceEpoch,
        lapsMs: Int64List(0),
      ),
    );
    await pump(
      tester,
      SizedBox.fromSize(
        size: timePinnedSize,
        child: TimePinned(channel: channel, backend: backend),
      ),
    );
    await tester.tap(find.byTooltip('Lap'));
    await tester.tap(find.byTooltip('Pause'));
    backend.show([_item(4, 'finished', label: 'Tea')], pinned: 4);
    await tester.pump();
    await tester.tap(find.byTooltip('Repeat'));
    await tester.tap(find.byTooltip('Time'));
    await tester.tap(find.byTooltip('Unpin'));
    expect(backend.calls, [
      'stopwatch lap',
      'stopwatch toggle',
      'reset 4',
      'pin null',
    ]);
    expect(backend.showRequests.value, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the pill shows urgent actions without hovering', (tester) async {
    backend.show([_item(1, 'ringing', alarm: true, label: 'Standup')]);
    await pump(
      tester,
      SizedBox(
        height: 40,
        child: Center(child: BarTime(backend: backend)),
      ),
    );
    expect(find.text('Standup'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.check_rounded));
    expect(backend.calls, ['dismiss 1']);

    backend.show([_item(2, 'paused', label: 'Tea'), _item(3, 'running')]);
    await tester.pump();
    expect(find.text('1:30'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('fullscreen shows one breakthrough alert and keeps alarms', () {
    api.NotificationSnapshot item(
      int id, {
      bool breakthrough = true,
      String desktopEntry = '',
      bool fullscreenAlarm = false,
      int sequence = 1,
    }) => api.NotificationSnapshot(
      id: id,
      appName: 'App',
      appIcon: '',
      desktopEntry: desktopEntry,
      summary: '',
      body: const [],
      actions: const [],
      defaultAction: false,
      urgency: 2,
      receivedUnixMs: 0,
      imageArgb: Uint8List(0),
      imageWidth: 0,
      imageHeight: 0,
      imagePath: '',
      popup: true,
      breakthrough: breakthrough,
      fullscreenAlarm: fullscreenAlarm,
      popupSequence: sequence,
      transient: false,
      resident: false,
      category: '',
    );
    final alerts = FullscreenAlerts();
    final start = DateTime(2026);
    Iterable<int> ids(List<api.NotificationSnapshot> items, int seconds) =>
        alerts
            .visible(items, start.add(Duration(seconds: seconds)))
            .map((item) => item.id);

    expect(ids([item(1, breakthrough: false)], 0), isEmpty);
    final critical = item(2, sequence: 5);
    expect(ids([item(1, breakthrough: false), critical], 0), [2]);
    expect(alerts.nextExpiry(start), FullscreenAlerts.duration);
    expect(ids([critical], 11), isEmpty);
    // A repeated alert shows again; an alarm outranks it and waits.
    final repeated = item(2, sequence: 6);
    expect(ids([repeated], 12), [2]);
    final appAlert = item(4, desktopEntry: 'top.remya.bar', sequence: 7);
    expect(ids([repeated, appAlert], 13), [4]);
    final alarm = item(3, fullscreenAlarm: true);
    expect(ids([appAlert, alarm], 14), [3]);
    expect(ids([appAlert, alarm], 600), [3]);
    expect(ids([appAlert], 600), isEmpty);
  });
}
