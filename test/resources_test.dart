import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/app.dart';
import 'package:remya_bar/bar_content.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/resources/bar_resources.dart';
import 'package:remya_bar/features/resources/resource_card.dart';
import 'package:remya_bar/features/resources/resource_data.dart';
import 'package:remya_bar/features/settings/bar_preference_models.dart';
import 'package:remya_bar/features/resources/resource_style.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/widgets/bar_pill.dart';
import 'package:remya_bar/widgets/percent_text.dart';
import 'package:remya_ui/remya_ui.dart';

import 'helpers/popup_test_helper.dart';

late BarPopup _popup;

const _snapshot = SystemSnapshot(
  batteries: [],
  disks: [],
  cpuPercent: 91,
  memoryUsedBytes: 8200000000,
  memoryTotalBytes: 32000000000,
  gpus: [GpuSnapshot(id: 'gpu0', name: 'GPU', utilizationPercent: 0)],
  networkOverview: NetworkOverview(uploadBytesPerSecond: 86000),
);

void main() {
  test('rates round to two significant figures and keep zero distinct from missing', () {
    expect(resourceRate(2400000, compact: true), '2.4M');
    expect(resourceRate(86400, compact: true), '86K');
    expect(resourceRate(999900, compact: true), '1.0M');
    expect(resourceRate(9960), '10 KB/s');
    expect(resourceRate(0), '0 B/s');
    expect(resourceRate(.1), '<1 B/s');
    expect(resourceRate(null), '—');
    expect(resourceCritical(90), isFalse);
    expect(resourceCritical(90.1), isTrue);
  });

  test('storage reports the fullest mounted volume like df', () {
    const disks = [
      DiskSnapshot(
        path: '/',
        usedBytes: 40,
        availableBytes: 50,
        totalBytes: 100,
      ),
      DiskSnapshot(path: '/mnt/usb'),
      DiskSnapshot(path: '/home', usedBytes: 30, availableBytes: 70),
    ];
    // Reserved blocks count as used: 40 / (40 + 50).
    expect(resourceDiskUsage(disks.first), closeTo(44.4, .1));
    expect(resourceDiskUsage(disks[1]), isNull);
    expect(resourceDiskLabel('/'), '/');
    expect(resourceDiskLabel('/mnt/share'), '/mnt/share');
    expect(resourceDiskLabel('/run/media/me/Backup'), 'Backup');
  });

  test('storage preferences keep the last valid list', () {
    final prefs = BarResourcePreferences.fromJson({
      'refresh-interval-ms': 1000,
      'time-range-seconds': 60,
    });
    expect(prefs.disks, ['/']);
    for (final disks in [
      ['relative'],
      ['/', '/'],
      List.generate(9, (i) => '/m$i'),
    ]) {
      expect(
        () => BarResourcePreferences.fromJson({
          ...prefs.toJson(),
          'disks': disks,
        }),
        throwsFormatException,
      );
    }
  });

  testWidgets('the pill shows watched volumes in order, paths on hover', (
    tester,
  ) async {
    const snapshot = SystemSnapshot(
      batteries: [],
      gpus: [],
      disks: [
        DiskSnapshot(path: '/', usedBytes: 96, availableBytes: 4),
        DiskSnapshot(path: '/mnt/share', usedBytes: 50, availableBytes: 50),
        DiskSnapshot(path: '/mnt/usb'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: BarPopupScope(
          popup: createTestPopup(),
          theme: RemyaTheme(),
          child: const Center(
            child: BarResources(snapshot: snapshot, metrics: ['disk']),
          ),
        ),
      ),
    );
    // At rest the pill shows only the percentages.
    expect(find.text('/'), findsNothing);
    expect(find.text('/mnt/share'), findsNothing);
    final percents = [
      for (final widget in tester.widgetList<PercentText>(
        find.byType(PercentText),
      ))
        widget.number,
    ];
    expect(percents, ['96', '50']);

    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(BarPill)));
    await tester.pumpAndSettle();
    expect(find.text('/'), findsOneWidget);
    expect(find.text('/mnt/share'), findsOneWidget);
    // Unmounted volumes leave the pill rather than showing a dash.
    expect(find.text('/mnt/usb'), findsNothing);
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
  });

  testWidgets('the System card lists watched volumes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: resourceCardHeight(2),
            child: ResourceCard(
              data: resourcePopupData(
                const SystemSnapshot(
                  batteries: [],
                  gpus: [],
                  disks: [
                    DiskSnapshot(
                      path: '/',
                      usedBytes: 95e9,
                      availableBytes: 5e9,
                      totalBytes: 100e9,
                    ),
                    DiskSnapshot(path: '/mnt/usb'),
                  ],
                ),
              ),
              onOpenMonitor: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Storage'), findsOneWidget);
    expect(find.text('95 / 100 GB  (95%)'), findsOneWidget);
    expect(find.text('Not mounted'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pill shows memory percentage and opens the live card on hover', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    _popup = createTestPopup(calls: calls);
    final samples = ValueNotifier<SystemSnapshot?>(_snapshot);
    addTearDown(samples.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: BarPopupScope(
          popup: _popup,
          theme: RemyaTheme(),
          child: Center(
            child: BarResources(snapshot: _snapshot, cardSnapshot: samples),
          ),
        ),
      ),
    );
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('26%'), findsOneWidget);
    expect(tester.widget<Text>(find.text('26%')).style!.fontFeatures, isNull);
    expect(find.text('86K'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('91%')).style!.color,
      Theme.of(tester.element(find.text('91%'))).colorScheme.error,
    );
    expect(calls, isEmpty);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('91%')));
    await tester.pump();
    expect(find.text('CPU'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 299));
    expect(calls.where((call) => call.method == 'show'), isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    final show = calls.firstWhere((call) => call.method == 'show');
    expect(show.arguments['kind'], 'resources');
    expect(show.arguments['data']['download'], isNull);
    expect(show.arguments['data']['upload'], 86000);
    final pill = tester.widget(find.byType(BarResources));
    _popup.openCard.value = 'resources';
    await tester.pump();
    samples.value = const SystemSnapshot(
      disks: [],
      cpuPercent: 42,
      gpus: [],
      batteries: [],
    );
    await tester.pump();
    final update = calls.lastWhere((call) => call.method == 'update');
    expect(update.arguments['data']['cpu'], 42);
    expect(tester.widget(find.byType(BarResources)), same(pill));
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
    await tester.pump();
    expect(calls.lastWhere((call) => call.method == 'leave').arguments, {
      'kind': 'resources',
    });
  });

  testWidgets(
    'pill waits three seconds while the card gets the latest sample',
    (tester) async {
      _popup = createTestPopup();
      tester.view.physicalSize = const Size(1440, 40);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final system = SystemBackend()..resourceSnapshot = _snapshot;
      final preferences = SettingsThemeController(
        () => File('/nonexistent/theme.toml'),
      );
      Widget app() =>
          RemyaBarApp(popup: _popup, preferences: preferences, system: system);
      BarResources pill() => tester.widget(find.byType(BarResources));
      await tester.pumpWidget(app());
      final materialApp = tester.widget(find.byType(MaterialApp));
      final content = tester.widget(find.byType(BarContent));
      final initialPill = pill();
      system.resourceSnapshot = const SystemSnapshot(
        disks: [],
        cpuPercent: 42,
        gpus: [],
        batteries: [],
      );
      await tester.pump(const Duration(seconds: 2));
      expect(pill().snapshot?.cpuPercent, 91);
      expect(pill(), same(initialPill));
      expect(pill().cardSnapshot?.value?.cpuPercent, 42);
      expect(tester.widget(find.byType(BarContent)), same(content));
      await tester.pump(const Duration(seconds: 1));
      expect(pill().snapshot?.cpuPercent, 42);
      expect(tester.widget(find.byType(MaterialApp)), same(materialApp));
      await tester.pumpWidget(const SizedBox.shrink());
      system.dispose();
      preferences.dispose();
    },
  );
}
