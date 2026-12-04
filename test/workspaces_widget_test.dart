import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/bar_theme.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/window/bar_active_window.dart';
import 'package:remya_bar/features/workspaces/bar_workspaces.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/remya_ui.dart';

import 'helpers/hyprland_test_snapshot.dart';
import 'helpers/popup_test_helper.dart';

void main() {
  registerEmptyIconMock();

  testWidgets(
    'eight fixed slots show global occupancy and empty targets remain clickable',
    (tester) async {
      final activations = <(String, String)>[];
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async => testHyprlandSnapshot,
        activateWorkspace:
            ({
              required outputName,
              required workspaceAddress,
              required slotCount,
            }) async {
              activations.add((outputName, workspaceAddress));
            },
      );
      addTearDown(backend.dispose);
      await backend.refresh();
      await tester.pumpWidget(
        MaterialApp(
          theme: barTheme(ThemeData()),
          home: Scaffold(
            body: Align(
              alignment: .topLeft,
              child: SizedBox(
                height: 32,
                child: BarWorkspaces(backend: backend),
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.apps_rounded), findsNWidgets(2));
      expect(tester.getSize(find.byType(BarWorkspaces)), const Size(242, 32));
      expect(
        tester.getSize(find.byKey(const ValueKey('workspace-1'))),
        const Size(26, 26),
      );
      expect(
        tester.getSize(
          find.byKey(const ValueKey('workspace-active-indicator')),
        ),
        const Size(22, 22),
      );
      await tester.tap(find.byKey(const ValueKey('workspace-1')));
      await tester.pump();
      expect(activations, [('DP-1', '1')]);
      await tester.tap(find.byKey(const ValueKey('workspace-4')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('workspace-2')));
      await tester.pump();
      await backend.switchWorkspace('Notes');
      await backend.switchWorkspace('missing');
      await backend.switchWorkspace('42');
      expect(activations, [
        ('DP-1', '1'),
        ('DP-1', '4'),
        ('DP-1', '2'),
        ('DP-1', 'Notes'),
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unavailable workspaces do not fabricate a selected desktop', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BarWorkspaces())),
    );
    expect(find.byType(IconButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'hover shows the workspace tooltip and right click opens the overview',
    (tester) async {
      final calls = <MethodCall>[];
      final popup = createTestPopup(calls: calls);
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async => testHyprlandSnapshot,
      );
      addTearDown(backend.dispose);
      await backend.refresh();
      await tester.pumpWidget(
        BarPopupScope(
          popup: popup,
          theme: RemyaTheme.fromConfig(const ThemeConfig()),
          child: MaterialApp(
            theme: barTheme(ThemeData()),
            home: Scaffold(
              body: Align(
                alignment: .topLeft,
                child: SizedBox(
                  height: 32,
                  child: BarWorkspaces(backend: backend),
                ),
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(
        kind: .mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('workspace-3'))),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await mouse.down(
        tester.getCenter(find.byKey(const ValueKey('workspace-3'))),
      );
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 700));
      await mouse.moveTo(const Offset(400, 100));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        calls
            .where((call) => call.method == 'show')
            .map((call) => call.arguments['kind']),
        ['tooltip', workspaceOverviewKind],
      );
      final overview = calls.firstWhere(
        (call) => call.arguments['kind'] == workspaceOverviewKind,
      );
      final rows = overview.arguments['data']['workspaces'] as List;
      expect(rows.singleWhere((row) => row['address'] == 'Notes'), {
        'address': 'Notes',
        'name': 'Notes',
        'owner': 'DP-2',
        'count': 0,
        'active': false,
      });
      expect(
        calls.first.arguments['data']['message'],
        'Workspace Writing · Display 1 (DP-1)\neditor',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wheel and back button use the owner output actions', (
    tester,
  ) async {
    final directions = <(String, int)>[];
    final specials = <String>[];
    final backend = HyprlandBackend(
      outputName: 'DP-1',
      readSnapshot: ({required slotCount}) async => testHyprlandSnapshot,
      scrollWorkspace:
          ({
            required outputName,
            required direction,
            required slotCount,
          }) async {
            directions.add((outputName, direction));
          },
      toggleSpecialWorkspace: ({
        required outputName,
        required slotCount,
      }) async => specials.add(outputName),
    );
    addTearDown(backend.dispose);
    await backend.refresh();
    await tester.pumpWidget(
      MaterialApp(
        theme: barTheme(ThemeData()),
        home: Scaffold(
          body: Align(
            alignment: .topLeft,
            child: SizedBox(height: 32, child: BarWorkspaces(backend: backend)),
          ),
        ),
      ),
    );
    final position = tester.getCenter(find.byType(BarWorkspaces));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: position, scrollDelta: const Offset(0, 20)),
    );
    await tester.pump();
    await tester.sendEventToBinding(
      PointerScrollEvent(position: position, scrollDelta: const Offset(0, -20)),
    );
    await tester.pump();
    await tester.sendEventToBinding(
      PointerDownEvent(
        position: position,
        kind: .mouse,
        buttons: kBackMouseButton,
      ),
    );
    await tester.sendEventToBinding(
      PointerUpEvent(position: position, kind: .mouse),
    );
    await tester.pump();
    expect(directions, [('DP-1', 1), ('DP-1', -1)]);
    expect(specials, ['DP-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'active group changes keep slots fixed and animate the indicator',
    (tester) async {
      var snapshot = testHyprlandSnapshot;
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async => snapshot,
      );
      addTearDown(backend.dispose);
      await backend.refresh();
      await tester.pumpWidget(
        MaterialApp(
          theme: barTheme(ThemeData()),
          home: Scaffold(
            body: Align(
              alignment: .topLeft,
              child: SizedBox(
                height: 32,
                child: BarWorkspaces(backend: backend),
              ),
            ),
          ),
        ),
      );
      snapshot = HyprlandSnapshot(
        monitors: [
          HyprlandMonitor(
            fullscreen: false,
            name: 'DP-1',
            outputNumber: 1,
            x: 1920,
            y: 0,
            activeWorkspaceAddress: '14',
            workspaceSlots: [
              for (var id = 9; id <= 16; id++)
                HyprlandWorkspaceSlot(
                  id: id,
                  name: '$id',
                  active: id == 14,
                  occupied: false,
                  urgent: false,
                  apps: [],
                  windowCount: 0,
                ),
            ],
          ),
        ],
        workspaces: [],
      );
      await backend.refresh();
      await tester.pump();
      await tester.pumpAndSettle();
      final pill = tester.getTopLeft(find.byType(BarWorkspaces));
      final indicator = tester.getTopLeft(
        find.byKey(const ValueKey('workspace-active-indicator')),
      );
      expect(indicator.dx - pill.dx, 135);
      expect(find.byKey(const ValueKey('workspace-1')), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('workspace-14'))),
        const Size(26, 26),
      );
      expect(tester.getSize(find.byType(BarWorkspaces)).width, 214);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'multi-app slots expand, Super reveals IDs, and Special dims slots',
    (tester) async {
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async => HyprlandSnapshot(
          monitors: [
            HyprlandMonitor(
              fullscreen: false,
              name: 'DP-1',
              outputNumber: 1,
              x: 1920,
              y: 0,
              activeWorkspaceAddress: '3',
              specialWorkspaceAddress: 'special:scratchpad',
              specialWorkspaceName: 'special:scratchpad',
              workspaceSlots: [
                ...testHyprlandSlots.take(2),
                const HyprlandWorkspaceSlot(
                  id: 3,
                  name: '3',
                  active: true,
                  occupied: true,
                  windowCount: 4,
                  owner: 'DP-1',
                  apps: ['editor', 'browser', 'terminal', 'mail'],
                  urgent: true,
                ),
                ...testHyprlandSlots.skip(3),
              ],
            ),
            testHyprlandSnapshot.monitors[1],
          ],
          workspaces: testHyprlandSnapshot.workspaces,
        ),
      );
      addTearDown(backend.dispose);
      await backend.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: BarWorkspaces(backend: backend)),
        ),
      );
      expect(find.text('scratchpad'), findsOneWidget);
      expect(tester.getSize(find.byType(BarWorkspaces)), const Size(282, 32));
      expect(find.text('+2'), findsOneWidget);
      // Empty workspaces show their number instead of a dot.
      expect(find.text('8'), findsOneWidget);

      backend.superHeld = true;
      await backend.refresh();
      await tester.pumpAndSettle();
      expect(find.text('scratchpad'), findsNothing);
      expect(find.text('+2'), findsNothing);
      expect(find.text('8'), findsOneWidget);
      expect(tester.getSize(find.byType(BarWorkspaces)), const Size(242, 32));
    },
  );

  testWidgets('active window uses the output snapshot and fits large text', (
    tester,
  ) async {
    final backend = HyprlandBackend(
      outputName: 'DP-1',
      readSnapshot: ({required slotCount}) async => testHyprlandSnapshot,
    );
    addTearDown(backend.dispose);
    await backend.refresh();
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: barTheme(ThemeData()),
          home: MediaQuery(
            data: MediaQueryData(textScaler: .linear(scale)),
            child: Scaffold(
              body: Align(
                alignment: .topLeft,
                child: SizedBox(
                  width: 200,
                  height: 40,
                  child: BarActiveWindow(backend: backend),
                ),
              ),
            ),
          ),
        ),
      );
      if (scale == 1) expect(find.text('editor'), findsOneWidget);
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('UI preview'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}
