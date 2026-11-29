import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/settings/remya_settings_installed.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';

void main() {
  debugRemyaSettingsInstalled = true;
  tearDownAll(() => debugRemyaSettingsInstalled = null);

  Future<void> showSidebar(
    WidgetTester tester,
    List<Map<String, Object?>> actions, {
    Map<String, Object?> overrides = const {},
    Future<void> Function(Map<String, Object?>)? onAction,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 663);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: RightSidebar(
          data: {
            'account': {'username': 'Tester'},
            'uptimeSeconds': 3600,
            'layout': ['internet', 'power', 'dnd', 'audio', 'caffeine'],
            'brightness': {'output': 'eDP-1', 'percent': 50},
            'network': {
              'available': true,
              'wifi_hardware_enabled': true,
              'writable': true,
              'wifi_enabled': true,
              'adapter': 'wlan0',
              'devices': [
                {
                  'interface': 'wlan0',
                  'networks': [
                    {'ssid': 'Nearby', 'signal': 90, 'security': 'open'},
                    {
                      'ssid': 'Home',
                      'signal': 60,
                      'in_use': true,
                      'known_uuid': 'wifi-id',
                      'security': 'wpa2',
                    },
                  ],
                },
              ],
            },
            ...overrides,
          },
          onAction: onAction ?? (action) async => actions.add(action),
          onHeight: (_) {},
        ),
      ),
    );
  }

  testWidgets('configured controls appear together on the sidebar', (
    tester,
  ) async {
    await showSidebar(tester, []);

    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('Power'), findsNothing);
    expect(find.text('Do Not Disturb'), findsNothing);
    expect(find.byIcon(Icons.coffee_rounded), findsOneWidget);
    expect(find.text('Show all controls'), findsNothing);
    expect(find.text('Collapse controls'), findsNothing);
  });

  testWidgets('default sidebar can enable and disable Power Saver', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    final saver = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == 'Power Saver',
    );
    for (final profile in ['balanced', 'power-saver']) {
      await showSidebar(
        tester,
        actions,
        overrides: {
          'layout': null,
          'keyboardOpen': false,
          'power': {
            'system': {
              'profile': profile,
              'profiles': ['balanced', 'power-saver'],
            },
          },
        },
      );
      expect(find.byIcon(Icons.keyboard_rounded), findsNothing);
      await tester.ensureVisible(saver);
      await tester.tap(saver);
      await tester.pumpAndSettle();
    }
    expect(actions, [
      {'action': 'sidebar.profile', 'target': null, 'value': 'power-saver'},
      {'action': 'sidebar.profile', 'target': null, 'value': 'balanced'},
    ]);
  });

  testWidgets('compact toggles send the inverse of live Settings state', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'layout': ['caffeine', 'dark', 'mic-mute', 'dnd-quick', 'airplane'],
        'keep-awake': {'value': true},
        'notification-dnd': {'value': true},
        'airplane': {'available': true, 'enabled': false},
        'theme': {
          'theme': {'theme_mode': 'light'},
        },
        'sound': {
          'system': {
            'default_input': 'mic',
            'devices': [
              {
                'name': 'mic',
                'direction': 'input',
                'preferences': {'muted': true},
              },
            ],
          },
        },
      },
    );
    for (final title in [
      'Keep awake',
      'Dark mode',
      'Mic mute',
      'Do Not Disturb',
      'Airplane mode',
    ]) {
      await tester.tap(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == title),
      );
      await tester.pumpAndSettle();
    }
    expect(actions, [
      {'action': 'sidebar.keep-awake', 'target': null, 'value': false},
      {'action': 'sidebar.dark', 'target': null, 'value': true},
      {'action': 'sidebar.input-muted', 'target': 'mic', 'value': false},
      {'action': 'sidebar.dnd', 'target': null, 'value': false},
      {'action': 'sidebar.airplane', 'target': null, 'value': true},
    ]);
  });

  testWidgets('Wi-Fi sorts connected first and dispatches disconnect', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    await tester.tap(find.text('Internet'));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Home')).dy,
      lessThan(tester.getTopLeft(find.text('Nearby')).dy),
    );
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    expect(actions.map((action) => action['action']), [
      'sidebar.wifi-scan',
      'sidebar.wifi-disconnect',
    ]);
  });

  testWidgets('power actions expire and require a second click', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    await tester.tap(find.byTooltip('Power'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shut down'));
    await tester.pump();
    expect(find.text('Confirm?'), findsOneWidget);
    expect(actions, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Shut down'), findsOneWidget);
    await tester.tap(find.text('Shut down'));
    await tester.pump();
    await tester.tap(find.text('Confirm?'));
    await tester.pump();
    await tester.tap(find.text('Suspend'));
    await tester.pump();
    expect(actions, [
      {'action': 'sidebar.session', 'value': 'shutdown', 'target': null},
    ]);
    await tester.tap(find.text('Confirm?'));
    await tester.pump();
    expect(actions, [
      {'action': 'sidebar.session', 'value': 'shutdown', 'target': null},
      {'action': 'sidebar.session', 'value': 'suspend', 'target': null},
    ]);
  });

  testWidgets('editing sends previous and new tile order on Escape', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    expect(find.text('Esc to close'), findsNothing);
    await tester.tap(find.byTooltip('Edit layout'));
    await tester.pumpAndSettle();
    final smallTile = find
        .ancestor(
          of: find.byIcon(Icons.coffee_rounded),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(smallTile), const Size(68, 52));
    await tester.tap(find.byTooltip('Hide Internet').first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(actions.single, {
      'action': 'sidebar.layout',
      'target': ['internet', 'power', 'dnd', 'audio', 'caffeine'],
      'value': ['power', 'dnd', 'audio', 'caffeine'],
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(actions.last, {'action': 'close'});
  });

  testWidgets('drop a hidden tool after two filled rows', (tester) async {
    final actions = <Map<String, Object?>>[];
    const layout = [
      'caffeine',
      'record',
      'screenshot',
      'picker',
      'dark',
      'dnd-quick',
      'airplane',
      'power-saver',
      'clipboard',
      'mic-mute',
    ];
    await showSidebar(tester, actions, overrides: {'layout': layout});
    await tester.tap(find.byTooltip('Edit layout'));
    await tester.pumpAndSettle();
    final keyboard = find.byTooltip('Restore On-screen keyboard');
    final end = find.byTooltip('Drop at end');
    await tester.ensureVisible(keyboard);
    await tester.pumpAndSettle();
    final target = tester.getCenter(end);
    await tester.drag(keyboard, target - tester.getCenter(keyboard));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Restore On-screen keyboard'), findsNothing);
    expect(tester.getCenter(find.byIcon(Icons.keyboard_rounded)), target);
    await tester.tap(find.byTooltip('Finish editing'));
    await tester.pumpAndSettle();
    expect(actions.single, {
      'action': 'sidebar.layout',
      'target': layout,
      'value': [...layout, 'keyboard'],
    });
  });

  testWidgets(
    'slider throttles leading and trailing writes and holds release',
    (tester) async {
      final actions = <Map<String, Object?>>[];
      await showSidebar(tester, actions);
      Slider slider() => tester.widget<Slider>(find.byType(Slider).first);
      slider().onChangeStart!(50);
      slider().onChanged!(60);
      slider().onChanged!(70);
      expect(actions.map((action) => action['value']), [60]);
      await tester.pump(const Duration(milliseconds: 59));
      expect(actions, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(actions.map((action) => action['value']), [60, 70]);
      slider().onChanged!(80);
      slider().onChangeEnd!(85);
      await tester.pump();
      expect(actions.map((action) => action['value']), [60, 70, 85]);
      expect(slider().value, 85);
      await tester.pump(const Duration(milliseconds: 1499));
      expect(slider().value, 85);
      await tester.pump(const Duration(milliseconds: 1));
      expect(slider().value, 50);

      slider().onChangeStart!(50);
      slider().onChanged!(80);
      slider().onChangeEnd!(80);
      await tester.pump();
      expect(slider().value, 80);
      await showSidebar(
        tester,
        actions,
        overrides: {
          'brightness': {'output': 'eDP-1', 'percent': 79.6},
        },
      );
      expect(slider().value, 79.6);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('sidebar exposes boost and software brightness ranges', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'brightness': {'output': 'eDP-1', 'percent': 0, 'gamma': 75},
        'osd': const BarOsdPreferences(gammaMin: 15).toJson(),
        'sound': _sound(130),
      },
    );
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders[0].min, -85);
    expect(sliders[0].value, -25);
    expect(find.text('75%'), findsOneWidget);
    sliders[0].onChanged!(-85);
    expect(actions.last['value'], {'gamma': 15});
    expect(sliders[1].max, 150);
    expect(find.text('130%'), findsOneWidget);
    sliders[1].onChanged!(150);
    expect(actions.last['value'], 150);
  });

  testWidgets('brightness slider keeps an actionable hardware minimum', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'brightness': {'output': 'eDP-1', 'percent': 0, 'gamma': 100},
      },
    );
    final slider = tester.widget<Slider>(find.byType(Slider).first);
    expect(slider.value, 0);
    expect(find.text('Minimum backlight'), findsOneWidget);
    slider.onChanged!(-.4);
    expect(actions.last['value'], 0);
    slider.onChanged!(-.5);
    expect(actions.last['value'], {'gamma': 99});
    slider.onChanged!(.5);
    expect(actions.last['value'], 1);
  });

  testWidgets('software-only brightness keeps its full gamma range', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'brightness': {'output': 'DP-1', 'gamma': 75},
      },
    );
    final slider = tester.widget<Slider>(find.byType(Slider).first);
    expect(slider.value, 75);
    expect(slider.min, 10);
    expect(find.text('75%'), findsOneWidget);
    slider.onChanged!(100);
    expect(actions.last['target'], 'DP-1');
    expect(actions.last['value'], {'gamma': 100});
  });

  testWidgets('volume slider honors the ceiling and shows zero as muted', (
    tester,
  ) async {
    await showSidebar(
      tester,
      [],
      overrides: {
        'osd': const BarOsdPreferences(volumeMax: 120).toJson(),
        'sound': _sound(0),
      },
    );
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders[1].max, 120);
    // Speaker and microphone are both at 0.
    expect(find.text('Muted'), findsNWidgets(2));
  });

  testWidgets(
    'quick controls stay enabled while actions overlap and show errors',
    (tester) async {
      final writes = <Completer<void>>[];
      final actions = <Map<String, Object?>>[];
      await showSidebar(
        tester,
        actions,
        overrides: {
          'layout': ['caffeine', 'dark'],
          'keep-awake': {'value': false},
          'theme': {
            'theme': {'theme_mode': 'light'},
          },
        },
        onAction: (action) {
          actions.add(action);
          final result = Completer<void>();
          writes.add(result);
          return result.future;
        },
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'Keep awake',
        ),
      );
      await tester.pump();
      await tester.tap(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Dark mode'),
      );
      await tester.pump();
      expect(actions.map((action) => action['action']), [
        'sidebar.keep-awake',
        'sidebar.dark',
      ]);
      expect(
        tester.widget<Slider>(find.byType(Slider).first).onChanged,
        isNotNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Edit layout',
              ),
            )
            .onPressed,
        isNull,
      );
      writes.first.complete();
      await tester.pump();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Edit layout',
              ),
            )
            .onPressed,
        isNull,
      );
      writes.last.completeError(
        PlatformException(code: 'failed', message: 'Write failed'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Write failed'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Edit layout',
              ),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('app shortcut tiles send their sidebar actions', (tester) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'layout': ['screenshot', 'record', 'picker', 'clipboard'],
      },
    );
    for (final title in [
      'Screenshot',
      'Screen record',
      'Color picker',
      'Clipboard',
    ]) {
      await tester.tap(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == title),
      );
      await tester.pump();
    }
    expect(actions, [
      {'action': 'sidebar.capture', 'value': null, 'target': 'screenshot'},
      {'action': 'sidebar.capture', 'value': null, 'target': 'record'},
      {'action': 'sidebar.capture', 'value': null, 'target': 'picker'},
      {'action': 'sidebar.clipboard', 'value': null, 'target': null},
    ]);
  });

  testWidgets(
    'detail view pins top controls and bottom actions outside scrollable list',
    (tester) async {
      await showSidebar(
        tester,
        [],
        overrides: {
          'network': {
            'available': true,
            'wifi_hardware_enabled': true,
            'writable': true,
            'wifi_enabled': true,
            'adapter': 'wlan0',
            'devices': [
              {
                'interface': 'wlan0',
                'networks': [
                  for (var i = 1; i <= 15; i++)
                    {'ssid': 'Net-$i', 'signal': 90 - i, 'security': 'wpa2'},
                ],
              },
            ],
          },
        },
      );
      await tester.tap(find.text('Internet'));
      await tester.pump();
      final header = find.text('Available networks');
      final startX = tester.getTopLeft(header).dx;
      await tester.pump(const Duration(milliseconds: 100));
      final midX = tester.getTopLeft(header).dx;
      await tester.pumpAndSettle();
      final endX = tester.getTopLeft(header).dx;
      expect(startX, greaterThan(midX));
      expect(midX, greaterThan(endX));
      final headerBottom = tester
          .getBottomLeft(find.text('Available networks'))
          .dy;
      final listRect = tester.getRect(find.byType(SingleChildScrollView));
      final footerTop = tester.getTopLeft(find.text('Network settings')).dy;
      expect(headerBottom, lessThanOrEqualTo(listRect.top));
      expect(listRect.bottom, lessThanOrEqualTo(footerTop));
    },
  );
}

Map<String, dynamic> _sound(num percent) => {
  'system': {
    'default_output': 'speaker',
    'default_input': 'mic',
    'devices': [
      for (final direction in ['output', 'input'])
        {
          'direction': direction,
          'name': direction == 'output' ? 'speaker' : 'mic',
          'preferences': {
            'channels': [
              (percent * 65536 / 100).round(),
              (percent * 65536 / 200).round(),
            ],
            'muted': false,
          },
        },
    ],
  },
};
