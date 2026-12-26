import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/tray/tray_backend.dart';
import 'package:remya_bar/features/tray/tray_menu_popup.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart';
import 'package:remya_bar/widgets/bar_icon_cache.dart';

TrayItem _trayItem({
  String id = 'test',
  String title = 'Test',
  String iconName = 'test-icon',
  String iconThemePath = '',
  int argb = 1,
}) => TrayItem(
  id: id,
  appId: 'app',
  iconThemePath: iconThemePath,
  title: title,
  iconName: iconName,
  iconArgb: Uint8List.fromList([argb, 0, 0, 0]),
  iconWidth: 1,
  iconHeight: 1,
  itemIsMenu: false,
  hasMenu: false,
  attention: false,
);

void main() {
  testWidgets(
    'tray subscribers share one stream and re-lookup icons only on key or theme changes',
    (tester) async {
      var subscriptions = 0;
      var cancellations = 0;
      var iconReads = 0;
      var png = 2;
      late StreamController<List<TrayItem>> controller;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(barIconChannel, (call) async {
        expectSync(call.method, 'lookupTray');
        iconReads++;
        final requests = call.arguments as List<Object?>;
        return {
          for (final entry in requests.cast<List<Object?>>())
            trayIconKey(entry[0]! as String, entry[1]! as String):
                Uint8List.fromList([png]),
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(barIconChannel, null),
      );
      final backend = TrayBackend(
        watchItems: () {
          subscriptions++;
          controller = StreamController<List<TrayItem>>(
            onCancel: () => cancellations++,
          );
          return controller.stream;
        },
      );
      var firstUpdates = 0;
      var secondUpdates = 0;
      void first() => firstUpdates++;
      void second() => secondUpdates++;
      backend.addListener(first);
      backend.addListener(second);
      expect(subscriptions, 1);

      controller.add([_trayItem(argb: 1)]);
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [1, 1, 1]);

      // Identical snapshot does not notify or re-lookup icons.
      controller.add([_trayItem(argb: 1)]);
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [1, 1, 1]);

      // Changing title or ARGB bytes notifies without re-running icon lookup.
      controller.add([_trayItem(title: 'Updated', argb: 2)]);
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [1, 2, 2]);
      expect(backend.items.single.title, 'Updated');

      // Changing icon name or theme path triggers a new icon lookup.
      controller.add([_trayItem(title: 'Updated', iconName: 'next-icon')]);
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [2, 3, 3]);

      // Theme invalidation re-runs lookup and notifies when icon bytes change.
      png++;
      await messenger.handlePlatformMessage(
        barIconChannel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('themeChanged'),
        ),
        (_) {},
      );
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [3, 4, 4]);
      expect(backend.iconFor(backend.items.single), Uint8List.fromList([png]));

      // Removing one listener keeps the shared stream active.
      backend.removeListener(first);
      controller.add([_trayItem(title: 'Final', iconName: 'next-icon')]);
      await tester.pump();
      expect([iconReads, firstUpdates, secondUpdates], [3, 4, 5]);

      // Removing the last listener cancels the subscription and clears state.
      backend.removeListener(second);
      await tester.pump();
      expect(cancellations, 1);
      expect(backend.items, isEmpty);

      // Re-attaching starts a fresh subscription.
      backend.addListener(first);
      expect(subscriptions, 2);
      backend.removeListener(first);
      await tester.pump();
      expect(cancellations, 2);
      backend.dispose();
    },
  );

  testWidgets('tray backend retries after stream closes while listened to', (
    tester,
  ) async {
    var subscriptions = 0;
    late StreamController<List<TrayItem>> controller;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(barIconChannel, (call) async => {});
    addTearDown(() => messenger.setMockMethodCallHandler(barIconChannel, null));

    final backend = TrayBackend(
      watchItems: () {
        subscriptions++;
        controller = StreamController<List<TrayItem>>();
        return controller.stream;
      },
    );
    var updates = 0;
    void listener() => updates++;
    backend.addListener(listener);
    expect(subscriptions, 1);

    await controller.close();
    await tester.pump();
    expect(subscriptions, 1);

    await tester.pump(const Duration(seconds: 1));
    expect(subscriptions, 2);
    controller.add([_trayItem(iconName: '')]);
    await tester.pump();
    expect(updates, 1);

    backend.removeListener(listener);
    await tester.pump();
    backend.dispose();
  });

  testWidgets('tray menu renders and routes actions to the owning tray', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            child: TrayMenuPopup(
              data: const {
                'token': 7,
                'parent': 0,
                'title': 'Test application',
                'artwork': <String, Object?>{},
                'canFold': true,
                'folded': false,
                'entries': [
                  {'id': 1, 'label': 'Open', 'enabled': true},
                  {'id': 2, 'label': 'Unavailable', 'enabled': false},
                  {
                    'id': 3,
                    'label': 'Options',
                    'enabled': true,
                    'submenu': true,
                  },
                  {'id': 4, 'separator': true},
                  {
                    'id': 5,
                    'label': 'Alerts',
                    'enabled': true,
                    'toggleType': 'checkmark',
                    'toggleState': 1,
                  },
                ],
              },
              onAction: (action) async => actions.add(action),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test application'), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
    expect(
      tester.getSize(find.widgetWithText(TextButton, 'Open')),
      const Size(192, 36),
    );
    expect(
      tester.getTopLeft(find.text('Move to overflow')).dy,
      greaterThan(tester.getTopLeft(find.text('Alerts')).dy),
    );
    await tester.tap(find.text('Unavailable'));
    expect(actions, isEmpty);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.tap(find.text('Options'));
    await tester.pump();
    await tester.tap(find.text('Move to overflow'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(actions, [
      {'action': 'tray.menu', 'token': 7, 'entry': 1, 'label': 'Open'},
      {'action': 'tray.submenu', 'token': 7, 'entry': 3, 'label': 'Options'},
      {'action': 'tray.fold', 'token': 7},
      {'action': 'close', 'token': 7},
    ]);
  });

  Future<List<Map<String, Object?>>> pumpMenu(
    WidgetTester tester,
    Map<String, Object?> data,
  ) async {
    final actions = <Map<String, Object?>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 280,
            child: TrayMenuPopup(
              data: {
                'token': 7,
                'parent': 0,
                'title': 'App',
                'artwork': const <String, Object?>{},
                'canFold': true,
                'folded': false,
                ...data,
              },
              onAction: (action) async => actions.add(action),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return actions;
  }

  Map<String, Object?> entry(int id, String label) => {
    'id': id,
    'label': label,
    'enabled': true,
  };
  bool focused(WidgetTester tester, String label) =>
      Focus.of(tester.element(find.text(label))).hasPrimaryFocus;

  testWidgets('long tray menu scrolls between a fixed header and footer', (
    tester,
  ) async {
    final long = 'A conversation title far too long ' * 3;
    final root = {
      'entries': [
        entry(1, long),
        for (var id = 2; id <= 40; id++) entry(id, 'Item $id'),
        {'id': 41, 'separator': true},
        entry(42, 'Quit'),
      ],
    };
    await pumpMenu(tester, root);
    final menu = tester.getRect(find.byType(TrayMenuPopup));
    expect(menu.height, trayMenuMaxHeight);
    expect(find.byTooltip(long), findsOneWidget);
    expect(find.byTooltip('Item 2'), findsNothing);
    expect(
      tester
          .getSize(
            find.ancestor(
              of: find.text(long),
              matching: find.byType(TextButton),
            ),
          )
          .height,
      36,
    );
    final header = tester.getRect(find.text('App'));
    final quit = tester.getRect(find.text('Quit'));
    expect(quit.bottom, lessThan(menu.bottom));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(tester, long), isTrue);
    for (var i = 0; i < 39; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    expect(focused(tester, 'Item 40'), isTrue);
    expect(find.text('Item 40').hitTestable(), findsOneWidget);
    expect(tester.getRect(find.text('App')), header);
    expect(tester.getRect(find.text('Quit')), quit);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focused(tester, 'Move to overflow'), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text(long).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(focused(tester, 'Quit'), isTrue);

    // A submenu starts at its top and keeps the keyboard; Back restores.
    await tester.drag(find.text('Item 2'), const Offset(0, -200));
    await tester.pumpAndSettle();
    final offset = tester.getTopLeft(find.text('Item 10'));
    final actions = await pumpMenu(tester, {
      'parent': 5,
      'canFold': false,
      'entries': [for (var id = 50; id < 90; id++) entry(id, 'Sub $id')],
    });
    expect(find.text('Sub 50').hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(actions.single['action'], 'tray.back');
    await pumpMenu(tester, root);
    expect(tester.getTopLeft(find.text('Item 10')), offset);
  });

  testWidgets('tray menu pins only a short trailing group that quits', (
    tester,
  ) async {
    await pumpMenu(tester, {
      'entries': [
        entry(1, 'Open'),
        {'id': 2, 'separator': true},
        for (var id = 3; id < 40; id++) entry(id, 'Item $id'),
        entry(40, 'Quit'),
      ],
    });
    expect(find.text('Quit').hitTestable(), findsNothing);
    expect(find.text('Move to overflow').hitTestable(), findsOneWidget);

    await pumpMenu(tester, {
      'entries': [entry(1, 'Quit')],
    });
    expect(find.text('Quit').hitTestable(), findsOneWidget);
    expect(find.byType(Divider), findsNWidgets(2));
  });

  testWidgets('tray menu width follows its labels without truncating them', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (value) {
            context = value;
            return const SizedBox();
          },
        ),
      ),
    );
    Map<String, Object?> page(String label) => {
      'token': 1,
      'parent': 0,
      'title': 'App',
      'artwork': const <String, Object?>{},
      'canFold': false,
      'entries': [
        {...entry(1, label), 'submenu': true},
      ],
    };
    final short = trayMenuWidth(context, page('Show'));
    final fitted = trayMenuWidth(context, page('Twelve chars'));
    expect(short, 160);
    expect(fitted, inExclusiveRange(160, 280));
    expect(trayMenuWidth(context, page('Long ' * 30)), 280);

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: fitted,
            child: TrayMenuPopup(
              data: page('Twelve chars'),
              onAction: (_) async {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Tooltip), findsNothing);
  });
}
