import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/workspaces/workspace_captures.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_card.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_data.dart';
import 'package:remya_bar/features/workspaces/workspace_slot.dart';

Map<String, Object?> _window(String address, {String title = 'T'}) => {
  'address': address,
  'stableId': '1${address.substring(2)}',
  'title': title,
  'app': 'editor',
  'icon': null,
  'x': 0,
  'y': 0,
  'width': 960,
  'height': 1080,
  'floating': false,
};

Map<String, Object?> _tile(int id, {bool active = false, List? windows}) => {
  'id': id,
  'name': '$id',
  'active': active,
  'urgent': false,
  'owner': null,
  'ownerName': 'DP-1',
  'visible': false,
  'width': 1920,
  'height': 1080,
  'scale': 1.0,
  'windows': windows ?? const [],
};

void main() {
  test('captures run two at a time, are reused and released', () async {
    final pending = <String, Completer<Uint8List>>{};
    final captures = WorkspaceCaptures(
      capture: (id, scale) => (pending[id] = Completer()).future,
    );
    for (final address in ['0xa', '0xb', '0xc']) {
      captures.image(address, stableId: 'f$address', key: 'k', scale: .1);
    }
    expect(pending.keys, ['f0xa', 'f0xb']);
    pending['f0xa']!.complete(Uint8List(1));
    await pumpEventQueue();
    expect(pending.keys, contains('f0xc'));
    // Fresh and unchanged: no new capture.
    final image = captures.image('0xa', stableId: 'f0xa', key: 'k', scale: .1);
    expect(image.value, isNotNull);
    pending.remove('f0xa');
    captures.image('0xa', stableId: 'f0xa', key: 'k', scale: .1);
    expect(pending.containsKey('f0xa'), isFalse);
    // A changed window is captured again.
    captures.image('0xa', stableId: 'f0xa', key: 'changed', scale: .1);
    expect(pending.containsKey('f0xa'), isFalse, reason: 'queued behind two');
    captures.release({'0xb'});
    pending['f0xb']!.complete(Uint8List(1));
    pending['f0xc']!.complete(Uint8List(1));
    await pumpEventQueue();
    expect(pending.containsKey('f0xa'), isFalse, reason: 'queue dropped');
  });

  test(
    'compact layout balances each group and fits its output including shadow',
    () {
      final wide = testMonitor(width: 1920, height: 1080);
      expect(workspacePreviewSize(6, wide), const Size(816, 412));
      expect(
        [for (var i = 1; i <= 10; i++) previewColumns(i, wide)],
        [1, 2, 3, 2, 3, 3, 4, 4, 3, 5],
      );
      for (final monitor in [
        wide,
        testMonitor(width: 800, height: 600),
        testMonitor(width: 640, height: 480),
        testMonitor(width: 360, height: 640),
        testMonitor(width: 540, height: 960),
        testMonitor(width: 1080, height: 1920),
      ]) {
        for (var count = 1; count <= 10; count++) {
          final size = workspacePreviewSize(count, monitor);
          expect(size.width + 80, lessThanOrEqualTo(monitor.width - 16));
          expect(size.height + 64, lessThanOrEqualTo(monitor.height - 56));
        }
      }
    },
  );

  testWidgets('empty and occupied tiles label their remote outputs directly', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'columns': 3,
            'cell': [200, 149],
            'workspaces': [
              {
                ..._tile(1, windows: [_window('0xa')]),
                'owner': 2,
                'ownerName': 'eDP-1',
                'visible': true,
              },
              _tile(2, active: true),
              _tile(3),
              {..._tile(4), 'name': 'Writing'},
              _tile(5),
              {..._tile(6), 'owner': 3, 'ownerName': 'DP-3'},
            ],
          },
          onAction: actions.add,
          captures: WorkspaceCaptures(
            capture: (_, _) => Completer<Uint8List>().future,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Workspaces'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4 Writing'), findsOneWidget);
    expect(find.byType(OutputMark), findsNWidgets(2));
    expect(
      find.bySemanticsLabel('Workspace 1, Visible on eDP-1'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Workspace 6, Empty, DP-3'), findsOneWidget);
    final first = tester.getRect(find.byKey(const ValueKey(1)));
    final last = tester.getRect(find.byKey(const ValueKey(6)));
    expect(last.top, first.bottom + previewGap);
    expect(tester.getTopLeft(find.text('1')).dx, first.left + 8);
    expect(tester.getTopRight(find.text('eDP-1')).dx, first.right - 8);
    expect(tester.getTopRight(find.text('DP-3')).dx, last.right - 8);
    expect(
      tester.getCenter(find.text('6')),
      last.center - const Offset(0, previewTileLabel / 2),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(actions, [
      {'action': 'workspace.switch', 'address': '5'},
    ]);
    await tester.dragFrom(
      tester.getCenter(find.bySemanticsLabel('T')),
      last.center - tester.getCenter(find.bySemanticsLabel('T')),
    );
    await tester.pump();
    expect(actions.last, {
      'action': 'window.move',
      'address': '0xa',
      'workspace': '6',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('app badge moves to the lower left only after capture decodes', (
    tester,
  ) async {
    final pending = Completer<Uint8List>();
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'columns': 1,
            'cell': [248, 176],
            'workspaces': [
              _tile(1, windows: [_window('0xa')]),
            ],
          },
          onAction: (_) {},
          captures: WorkspaceCaptures(capture: (_, _) => pending.future),
        ),
      ),
    );
    final window = tester.getRect(find.bySemanticsLabel('T'));
    final icon = find.byType(WorkspaceAppIcon);
    expect(tester.getCenter(icon), window.center);
    final context = tester.element(icon);
    await tester.runAsync(() => precacheImage(MemoryImage(bytes), context));
    pending.complete(bytes);
    await tester.pumpAndSettle();
    expect(tester.getSize(icon).width, inInclusiveRange(20, 24));
    expect(tester.getBottomLeft(icon), window.bottomLeft + const Offset(9, -9));
  });

  testWidgets('tiles switch, windows focus, keys move and Esc closes', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'columns': 2,
            'workspaces': [
              _tile(1, active: true, windows: [_window('0xa')]),
              _tile(2),
            ],
          },
          onAction: actions.add,
          captures: WorkspaceCaptures(
            capture: (_, _) => Completer<Uint8List>().future,
          ),
        ),
      ),
    );
    await tester.tap(find.text('2'));
    await tester.tap(find.bySemanticsLabel('T'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(actions, [
      {'action': 'workspace.switch', 'address': '2'},
      {'action': 'window.focus', 'address': '0xa'},
      {'action': 'workspace.switch', 'address': '2'},
      {'action': 'close'},
    ]);
  });
}

HyprlandMonitor testMonitor({required int width, required int height}) =>
    HyprlandMonitor(
      name: 'N',
      outputNumber: 1,
      x: 0,
      y: 0,
      width: width,
      height: height,
      scale: 1,
      fullscreen: false,
      activeWorkspaceAddress: '1',
      workspaceSlots: const [],
    );
