import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/workspaces/workspace_captures.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_card.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_data.dart';

import 'helpers/hyprland_test_snapshot.dart';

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

  test('cards fill most of the output and fit every row', () {
    final wide = testHyprlandSnapshot.monitors.first;
    final size = workspacePreviewSize(8, wide);
    expect(size.width, 1728);
    expect(size.height, lessThanOrEqualTo(1080 * .85));
    expect(previewColumns(8, wide), 4);
    final tall = workspacePreviewSize(10, wide);
    expect(tall.height, lessThanOrEqualTo(1080 * .85));
    expect(previewColumns(8, testMonitor(width: 800, height: 600)), 3);
    expect(
      workspacePreviewSize(8, testMonitor(width: 800, height: 600)).width,
      lessThanOrEqualTo(800),
    );
  });

  testWidgets('tiles switch, windows focus, keys move and Esc closes', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'outputs': const [],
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
