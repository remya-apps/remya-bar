import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/workspaces/workspace_captures.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_card.dart';
import 'package:remya_bar/features/workspaces/workspace_preview_data.dart';
import 'package:remya_bar/features/workspaces/workspace_slot.dart';

Map<String, Object?> _window(
  String address, {
  String title = 'T',
  String app = 'editor',
  bool floating = false,
  bool focused = false,
}) => {
  'address': address,
  'stableId': '1${address.substring(2)}',
  'title': title,
  'app': app,
  'icon': null,
  'x': 0,
  'y': 0,
  'width': 960,
  'height': 1080,
  'floating': floating,
  'focused': focused,
};

Map<String, Object?> _tile(
  int id, {
  bool active = false,
  bool urgent = false,
  int display = 1,
  List? windows,
}) => {
  'id': id,
  'name': '$id',
  'active': active,
  'urgent': urgent,
  'display': display,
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
    'frameless layout balances each group and fits its output including shadow',
    () {
      final wide = testMonitor(width: 1920, height: 1080);
      expect(workspacePreviewSize(6, wide), const Size(1156, 466));
      expect(
        [for (var i = 1; i <= 10; i++) previewColumns(i, wide)],
        [1, 2, 3, 2, 3, 3, 4, 4, 3, 5],
      );
      for (final monitor in [
        wide,
        testMonitor(width: 2304, height: 1296),
        testMonitor(width: 1600, height: 1000),
        testMonitor(width: 1440, height: 810),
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

  testWidgets(
    'frameless tiles overlay display-shape workspace badges, status dots and hover titles',
    (tester) async {
      final actions = <Map<String, Object?>>[];
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: WorkspacePreviewCard(
            data: {
              'columns': 3,
              'cell': [360, 202],
              'workspaces': [
                {
                  ..._tile(
                    1,
                    display: 2,
                    windows: [
                      _window(
                        '0xa',
                        title: 'Neovim — main.dart',
                        focused: true,
                      ),
                    ],
                  ),
                  'owner': 2,
                  'ownerName': 'eDP-1',
                  'visible': true,
                },
                _tile(2, active: true),
                _tile(3, urgent: true),
                {..._tile(4), 'name': 'Writing'},
                _tile(5),
                {..._tile(6, display: 3), 'owner': 3, 'ownerName': 'DP-3'},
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
      expect(find.text('eDP-1'), findsNothing);
      expect(find.text('DP-3'), findsNothing);
      expect(find.text('Neovim — main.dart'), findsNothing);
      expect(find.text('Writing'), findsOneWidget);
      // Status dots appear on active (2), remote-visible (1), and urgent (3) badges only.
      expect(find.byKey(const ValueKey('workspace-dot-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-dot-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-dot-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('workspace-dot-4')), findsNothing);
      expect(find.byKey(const ValueKey('workspace-dot-5')), findsNothing);
      expect(find.byKey(const ValueKey('workspace-dot-6')), findsNothing);
      expect(
        find.bySemanticsLabel('Workspace 1, Visible on eDP-1'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Workspace 3, Empty, Urgent'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Workspace 6, Empty, DP-3'), findsOneWidget);

      final first = tester.getRect(find.byKey(const ValueKey(1)));
      final last = tester.getRect(find.byKey(const ValueKey(6)));
      expect(last.top, first.bottom + previewGap);
      // Badge sits in the top-left corner directly over the tile.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('workspace-badge-1'))),
        first.topLeft + const Offset(10, 10),
      );

      // Hovering a window fades its title into a floating pill beside the corner badge.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(
        tester.getCenter(find.bySemanticsLabel('Neovim — main.dart')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Neovim — main.dart'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(find.text('Neovim — main.dart'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(actions, [
        {'action': 'workspace.switch', 'address': '5'},
      ]);

      await tester.dragFrom(
        tester.getCenter(find.bySemanticsLabel('Neovim — main.dart')),
        last.center -
            tester.getCenter(find.bySemanticsLabel('Neovim — main.dart')),
      );
      await tester.pumpAndSettle();
      expect(actions.last, {
        'action': 'window.move',
        'address': '0xa',
        'workspace': '6',
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cold preview keeps one stationary badge through first decode', (
    tester,
  ) async {
    final pending = Completer<Uint8List>();
    final bytes = Uint8List(1);
    final decoded = Completer<ImageInfo>();
    imageCache.putIfAbsent(
      MemoryImage(bytes),
      () => OneFrameImageStreamCompleter(decoded.future),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'columns': 1,
            'cell': [360, 202],
            'workspaces': [
              _tile(1, windows: [_window('0xa', floating: true)]),
            ],
          },
          onAction: (_) {},
          captures: WorkspaceCaptures(capture: (_, _) => pending.future),
        ),
      ),
    );
    final window = tester.getRect(find.bySemanticsLabel('T'));
    final icon = find.byType(WorkspaceAppIcon);
    final initial = tester.getRect(icon);
    final context = tester.element(icon);
    pending.complete(bytes);
    await tester.pump();
    expect(tester.getRect(icon), initial);
    final fade = find
        .ancestor(
          of: find.byType(RawImage),
          matching: find.byType(FadeTransition),
        )
        .first;
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    expect(opacity(), 0);
    decoded.complete(
      ImageInfo(image: (await tester.runAsync(createTestImage))!),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));
    expect(opacity(), inExclusiveRange(0, 1));
    expect(tester.element(icon), same(context));
    expect(tester.getRect(icon), initial);
    await tester.pumpAndSettle();
    expect(tester.getRect(icon), initial);
    expect(opacity(), 1);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(tester.getSize(icon).width, inInclusiveRange(18, 24));
    expect(tester.getBottomLeft(icon).dx, closeTo(window.left + 8, 1.5));
    expect(tester.getBottomLeft(icon).dy, closeTo(window.bottom - 8, 1.5));
  });

  testWidgets(
    'tiles switch, windows focus, arrow/digit keys jump and Esc closes',
    (tester) async {
      final actions = <Map<String, Object?>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: WorkspacePreviewCard(
            data: {
              'columns': 2,
              'workspaces': [
                _tile(1, active: true, windows: [_window('0xa')]),
                _tile(2),
                _tile(3),
              ],
            },
            onAction: actions.add,
            captures: WorkspaceCaptures(
              capture: (_, _) => Completer<Uint8List>().future,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey(2)));
      await tester.tap(find.bySemanticsLabel('T'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      expect(actions, [
        {'action': 'workspace.switch', 'address': '2'},
        {'action': 'window.focus', 'address': '0xa'},
        {'action': 'workspace.switch', 'address': '2'},
        {'action': 'workspace.switch', 'address': '3'},
        {'action': 'close'},
      ]);
    },
  );

  testWidgets('narrow portrait outputs render without overflow', (
    tester,
  ) async {
    final narrow = testMonitor(width: 360, height: 640);
    final cell = previewCell(10, narrow);
    final size = workspacePreviewSize(10, narrow);
    await tester.binding.setSurfaceSize(
      Size(size.width + 80, size.height + 64),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspacePreviewCard(
          data: {
            'columns': previewColumns(10, narrow),
            'cell': [cell.width, cell.height],
            'workspaces': [
              for (var i = 1; i <= 10; i++)
                {
                  ..._tile(
                    i,
                    active: i == 1,
                    display: i == 2 ? 2 : 1,
                    windows: i == 1
                        ? [_window('0xa', title: 'Long Window Title')]
                        : const [],
                  ),
                  if (i == 2) 'owner': 2,
                  if (i == 2) 'ownerName': 'DP-10',
                  if (i == 2) 'visible': true,
                },
            ],
          },
          onAction: (_) {},
          captures: WorkspaceCaptures(
            capture: (_, _) => Completer<Uint8List>().future,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
