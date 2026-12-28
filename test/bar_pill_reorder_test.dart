import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/clock/bar_clock.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/widgets/bar_pill.dart';
import 'package:remya_bar/widgets/bar_pill_reorder.dart';
import 'package:remya_ui/remya_ui.dart';

import 'helpers/fake_bar_settings_client.dart';
import 'helpers/popup_test_helper.dart';

void main() {
  group('BarPillReorderArea widget', () {
    Widget buildTestBar({
      required BarLayout layout,
      required ValueChanged<BarLayout> onChanged,
      VoidCallback? onEditStart,
      VoidCallback? onTapClock,
      bool disableAnimations = false,
      double height = 40,
      bool bottom = false,
    }) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(1200, 40),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          body: SizedBox(
            width: 1200,
            height: height,
            child: BarPillReorderArea(
              layout: layout,
              availableWidth: 1200 - 48,
              bottom: bottom,
              onLayoutChanged: onChanged,
              onEditStart: onEditStart,
              buildPill: (id) => switch (id) {
                'notifications' => BarPill(
                  padding: const .symmetric(horizontal: 12),
                  builder: (_, _) => const Text('Bell'),
                ),
                'resources' => BarPill(
                  padding: const .symmetric(horizontal: 12),
                  builder: (_, _) => const Text('CPU 12%'),
                ),
                'workspaces' => const BarPillGroup(
                  child: Padding(
                    padding: .symmetric(horizontal: 14),
                    child: Text('WS 1 2 3'),
                  ),
                ),
                'clock' => BarPill(
                  padding: const .symmetric(horizontal: 12),
                  onTap: onTapClock,
                  builder: (_, _) => const Text('12:34'),
                ),
                'sidebar' => BarPill(
                  padding: const .symmetric(horizontal: 12),
                  builder: (_, _) => const Text('Quick'),
                ),
                _ => null,
              },
            ),
          ),
        ),
      ),
    );

    for (final bottom in [false, true]) {
      testWidgets('center and move a group, bottom=$bottom', (tester) async {
        tester.view.physicalSize = const Size(1200, 96);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var layout = const BarLayout(
          groups: [
            ['notifications'],
            ['workspaces', 'clock'],
            ['media'],
            ['sidebar'],
          ],
        );
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, update) => buildTestBar(
              layout: layout,
              height: 96,
              bottom: bottom,
              onChanged: (next) => update(() => layout = next),
            ),
          ),
        );
        await tester.longPress(find.text('Bell'));
        await tester.pumpAndSettle();
        final center = find.byKey(const ValueKey('center-workspaces'));
        expect(tester.getCenter(center).dy, bottom ? 28 : 68);
        final handle = find.byKey(const ValueKey('move-workspaces'));
        expect(tester.getSize(center), const Size.square(40));
        expect(tester.getSize(handle), const Size.square(40));
        expect(tester.getRect(handle).left - tester.getRect(center).right, 8);
        await tester.tap(center);
        await tester.pumpAndSettle();
        expect(layout.center, 1);
        await tester.drag(handle, const Offset(580, 0));
        await tester.pumpAndSettle();
        expect(layout.groups.last, ['workspaces', 'clock']);
        expect(layout.groups[1], ['media']);
        expect(layout.center, 3);
        await tester.tap(center);
        await tester.pumpAndSettle();
        expect(layout.center, isNull);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(layout.center, 1);
        expect(layout.groups[1], ['workspaces', 'clock']);
      });
    }

    testWidgets('short tap runs normal onTap without entering reorder mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 40);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var tapped = 0;
      var started = 0;
      const initial = BarLayout(
        groups: [
          ['notifications', 'resources'],
          ['workspaces', 'clock'],
          ['sidebar'],
        ],
        center: 1,
      );
      await tester.pumpWidget(
        buildTestBar(
          layout: initial,
          onChanged: (_) {},
          onEditStart: () => started++,
          onTapClock: () => tapped++,
        ),
      );

      await tester.tap(find.text('12:34'));
      await tester.pumpAndSettle();
      expect(tapped, 1);
      expect(started, 0);
      expect(find.byKey(const ValueKey('reorder-placeholder')), findsNothing);
    });

    testWidgets(
      'long press only enters editing, then fresh drags reorder pills',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 40);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        var current = const BarLayout(
          groups: [
            ['notifications', 'resources'],
            ['workspaces', 'clock'],
            ['sidebar'],
          ],
          center: 1,
        );
        var starts = 0;
        var taps = 0;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => buildTestBar(
              layout: current,
              onChanged: (next) => setState(() => current = next),
              onEditStart: () => starts++,
              onTapClock: () => taps++,
            ),
          ),
        );

        final clockCenter = tester.getCenter(find.text('12:34'));
        final wsLeft = tester.getTopLeft(find.text('WS 1 2 3'));
        final hold = await tester.startGesture(clockCenter);
        await tester.pump(barPillReorderHoldDuration);
        expect(starts, 1);
        expect(find.byKey(const ValueKey('remove-clock')), findsOneWidget);
        expect(find.byKey(const ValueKey('reorder-floating')), findsNothing);
        await hold.moveTo(Offset(wsLeft.dx, clockCenter.dy));
        await tester.pump();
        expect(find.byKey(const ValueKey('reorder-placeholder')), findsNothing);
        await hold.up();
        await tester.pumpAndSettle();
        expect(current.groups[1], ['workspaces', 'clock']);
        final g1 = await tester.startGesture(
          tester.getCenter(find.text('12:34')),
        );
        await g1.moveTo(Offset(wsLeft.dx, clockCenter.dy));
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byKey(const ValueKey('reorder-placeholder')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('reorder-center-mark')),
          findsOneWidget,
        );
        await g1.up();
        await tester.pumpAndSettle();

        expect(taps, 0);
        expect(current.groups[1], ['clock', 'workspaces']);
        expect(current.center, 1);
        expect(find.byKey(const ValueKey('reorder-placeholder')), findsNothing);

        final resCenter = tester.getCenter(find.text('CPU 12%'));
        final g2 = await tester.startGesture(resCenter);
        await g2.moveTo(const Offset(330, 20));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const ValueKey('reorder-new-group')), findsOneWidget);
        await g2.up();
        await tester.pumpAndSettle();

        expect(current.groups, [
          ['notifications'],
          ['resources'],
          ['clock', 'workspaces'],
          ['sidebar'],
        ]);
        expect(current.center, 2);

        final resCenter2 = tester.getCenter(find.text('CPU 12%'));
        final quickCenter = tester.getCenter(find.text('Quick'));
        final g3 = await tester.startGesture(resCenter2);
        await g3.moveTo(Offset(quickCenter.dx - 12, 20));
        await tester.pump(const Duration(milliseconds: 50));
        await g3.up();
        await tester.pumpAndSettle();

        expect(current.groups, [
          ['notifications'],
          ['clock', 'workspaces'],
          ['resources', 'sidebar'],
        ]);
        expect(current.center, 1);
      },
    );

    testWidgets('edit persists across drags and removals until escape', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 40);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const initial = BarLayout(
        groups: [
          ['notifications', 'resources'],
          ['clock', 'workspaces'],
          ['sidebar'],
        ],
        center: 1,
      );
      var current = initial;
      var taps = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => buildTestBar(
            layout: current,
            onChanged: (next) => setState(() => current = next),
            onTapClock: () => taps++,
          ),
        ),
      );
      final clock = find.text('12:34');
      final remove = find.byKey(const ValueKey('remove-clock'));
      Future<void> shortcut(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await tester.longPress(clock);
      await tester.pumpAndSettle();
      expect(remove, findsOneWidget);
      expect(find.byKey(const ValueKey('remove-sidebar')), findsNothing);
      await tester.tapAt(tester.getCenter(clock));
      await tester.pumpAndSettle();
      expect(taps, 0);
      final mouse = await tester.startGesture(
        tester.getCenter(clock),
        kind: .mouse,
      );
      await mouse.moveTo(const Offset(350, 20));
      await tester.pump(const Duration(milliseconds: 50));
      await mouse.moveTo(const Offset(367, 20));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      final moved = current;
      expect(moved.groups[1], ['clock']);
      expect(moved.center, 2);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(clock, findsNothing);
      expect(current.center, 1);
      await shortcut(.keyZ);
      expect(current, moved);
      await shortcut(.keyZ);
      expect(current, initial);
      await shortcut(.keyY);
      expect(current, moved);
      await tester.tap(find.byKey(const ValueKey('remove-resources')));
      await tester.pumpAndSettle();
      await shortcut(.keyY);
      expect(current, moved.hidePill('resources'));
      await tester.sendKeyEvent(.escape);
      await tester.pumpAndSettle();
      expect(remove, findsNothing);
      await tester.tap(clock);
      await tester.pumpAndSettle();
      expect(taps, 1);
      await shortcut(.keyZ);
      expect(current, moved.hidePill('resources'));
    });

    testWidgets('secondary click cancels drag without changing layout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 40);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var changed = 0;
      const initial = BarLayout(
        groups: [
          ['notifications', 'resources'],
          ['sidebar'],
        ],
      );
      await tester.pumpWidget(
        buildTestBar(layout: initial, onChanged: (_) => changed++),
      );

      await tester.longPress(find.text('CPU 12%'));
      await tester.pumpAndSettle();
      final resCenter = tester.getCenter(find.text('CPU 12%'));
      final primary = await tester.startGesture(resCenter);
      await primary.moveTo(const Offset(500, 20));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(const ValueKey('reorder-new-group')), findsOneWidget);

      final secondary = await tester.startGesture(
        const Offset(500, 20),
        buttons: kSecondaryMouseButton,
      );
      await tester.pump();
      await secondary.up();
      await primary.up();
      await tester.pumpAndSettle();

      expect(changed, 0);
      expect(find.byKey(const ValueKey('reorder-new-group')), findsNothing);
    });

    testWidgets('reduced motion commits and settles without exceptions', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 40);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var current = const BarLayout(
        groups: [
          ['notifications', 'resources'],
          ['sidebar'],
        ],
      );
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => buildTestBar(
            layout: current,
            disableAnimations: true,
            onChanged: (next) => setState(() => current = next),
          ),
        ),
      );

      await tester.longPress(find.text('CPU 12%'));
      await tester.pumpAndSettle();
      final resCenter = tester.getCenter(find.text('CPU 12%'));
      final g = await tester.startGesture(resCenter);
      await g.moveTo(const Offset(500, 20));
      await tester.pump();
      await g.up();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(current.groups, [
        ['notifications'],
        ['resources'],
        ['sidebar'],
      ]);
    });

    testWidgets(
      'mouse long press works on a card pill even when its hover card is open',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 40);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final popup = createTestPopup();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          popup.channel,
          (call) async {
            if (call.method == 'show') {
              popup.openCard.value = (call.arguments as Map)['kind'] as String?;
            } else if (call.method == 'hide') {
              popup.openCard.value = null;
            }
            return null;
          },
        );

        var current = const BarLayout(
          groups: [
            ['notifications', 'resources'],
            ['clock'],
            ['sidebar'],
          ],
          center: 1,
        );
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => BarPopupScope(
              popup: popup,
              theme: const RemyaTheme(),
              child: MaterialApp(
                home: Scaffold(
                  body: SizedBox(
                    width: 1200,
                    height: 40,
                    child: BarPillReorderArea(
                      layout: current,
                      availableWidth: 1200 - 48,
                      bottom: false,
                      onLayoutChanged: (next) => setState(() => current = next),
                      onEditStart: () => popup.hide(),
                      buildPill: (id) => switch (id) {
                        'notifications' => BarPill(
                          padding: const .symmetric(horizontal: 12),
                          builder: (_, _) => const Text('Bell'),
                        ),
                        'resources' => BarPill(
                          padding: const .symmetric(horizontal: 12),
                          card: const BarPillCard(
                            kind: 'resources',
                            size: Size(420, 300),
                            openOnTap: true,
                          ),
                          builder: (_, _) => const Text('CPU'),
                        ),
                        'clock' => const BarClock(),
                        'sidebar' => BarPill(
                          padding: const .symmetric(horizontal: 12),
                          builder: (_, _) => const Text('Quick'),
                        ),
                        _ => null,
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final clockCenter = tester.getCenter(find.byType(BarClock));
        await mouse.addPointer(location: clockCenter);
        await tester.pump(const Duration(milliseconds: 350));
        expect(popup.openCard.value, 'datetime');

        await mouse.down(clockCenter);
        await tester.pump(
          barPillReorderHoldDuration + const Duration(milliseconds: 20),
        );
        expect(popup.openCard.value, isNull);
        expect(find.byKey(const ValueKey('remove-clock')), findsOneWidget);
        await mouse.moveTo(const Offset(300, 20));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(current.groups[1], ['clock']);
        await mouse.down(tester.getCenter(find.byType(BarClock)));
        final quickLeft = tester.getTopLeft(find.text('Quick'));
        await mouse.moveTo(Offset(quickLeft.dx + 4, 20));
        await tester.pump(const Duration(milliseconds: 50));
        await mouse.up();
        await tester.pumpAndSettle();
        await mouse.removePointer();

        expect(current.groups, [
          ['notifications', 'resources'],
          ['clock', 'sidebar'],
        ]);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'pressing down cancels a pending hover card so long-press triggers first',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 40);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final popup = createTestPopup();
        final shows = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          popup.channel,
          (call) async {
            if (call.method == 'show') {
              final kind = (call.arguments as Map)['kind'] as String;
              shows.add(kind);
              popup.openCard.value = kind;
            } else if (call.method == 'hide') {
              popup.openCard.value = null;
            }
            return null;
          },
        );

        var current = const BarLayout(
          groups: [
            ['clock', 'sidebar'],
          ],
        );
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => BarPopupScope(
              popup: popup,
              theme: const RemyaTheme(),
              child: MaterialApp(
                home: Scaffold(
                  body: SizedBox(
                    width: 1200,
                    height: 40,
                    child: BarPillReorderArea(
                      layout: current,
                      availableWidth: 1200 - 48,
                      bottom: false,
                      onLayoutChanged: (next) => setState(() => current = next),
                      onEditStart: () => popup.hide(),
                      buildPill: (id) => switch (id) {
                        'clock' => const BarClock(),
                        'sidebar' => BarPill(
                          padding: const .symmetric(horizontal: 12),
                          builder: (_, _) => const Text('Quick'),
                        ),
                        _ => null,
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final clockCenter = tester.getCenter(find.byType(BarClock));
        await mouse.addPointer(location: clockCenter);
        await tester.pump(const Duration(milliseconds: 100));
        await mouse.down(clockCenter);
        await tester.pump(
          barPillReorderHoldDuration + const Duration(milliseconds: 20),
        );

        expect(shows, isEmpty);
        expect(find.byKey(const ValueKey('remove-clock')), findsOneWidget);
        expect(find.byKey(const ValueKey('reorder-floating')), findsNothing);
        await mouse.up();
        await tester.pumpAndSettle();
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('SystemBackend.saveLayout', () {
    test(
      'persists with revision-checked Replace and rolls back on conflict',
      () async {
        final client = FakeBarSettingsClient();
        final backend = SystemBackend(settings: client);
        addTearDown(() {
          backend.dispose();
          return client.close();
        });

        backend.start();
        await pumpEventQueue();
        final initial = backend.layout;
        final reordered = initial.movePill('clock', 0, 0);

        await backend.saveLayout(reordered);
        expect(backend.layout, reordered);
        expect(client.writes, hasLength(1));
        expect(client.writes.single.first, 'Replace');
        expect(client.writes.single[1], barLayoutSettingId);

        client.conflict = true;
        final conflicting = reordered.insertGroup('clock', 2);
        await backend.saveLayout(conflicting);
        expect(backend.layout, reordered);
      },
    );
  });
}
