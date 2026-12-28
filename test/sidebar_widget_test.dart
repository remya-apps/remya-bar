import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/settings/remya_settings_installed.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';
import 'package:remya_bar/widgets/bar_edit_session.dart';

void main() {
  debugRemyaSettingsInstalled = true;
  tearDownAll(() => debugRemyaSettingsInstalled = null);

  Future<void> showSidebar(
    WidgetTester tester,
    List<Map<String, Object?>> actions, {
    Map<String, Object?> overrides = const {},
    BarEditSession? editor,
    Future<void> Function(Map<String, Object?>)? onAction,
    // A window taller than the sidebar, which sits at its top as in popups.
    double? windowHeight,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(420, windowHeight ?? 663);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: windowHeight == null ? .center : .topRight,
          child: RightSidebar(
            editor: editor,
            data: {
              'account': {'username': 'Tester'},
              'uptimeSeconds': 3600,
              'layout': _layout(['internet', 'audio', 'caffeine']),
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
      ),
    );
  }

  testWidgets('a detail page keeps the sidebar height in a taller window', (
    tester,
  ) async {
    await showSidebar(tester, [], windowHeight: 1000);
    final panel = find.byType(RightSidebar);
    expect(tester.getSize(panel).height, lessThan(sidebarSize.height));
    await tester.tap(find.byIcon(Icons.chevron_right_rounded).first);
    await tester.pumpAndSettle();
    expect(tester.getSize(panel).height, sidebarSize.height);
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
      expect(find.byIcon(Symbols.keyboard_onscreen_rounded), findsNothing);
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
        'layout': _layout([
          'caffeine',
          'dark',
          'mic-mute',
          'dnd-quick',
          'airplane',
        ]),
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

  Future<void> tapEditorButton(WidgetTester tester, String name) async {
    await tester.tap(find.byTooltip(name));
    await tester.pumpAndSettle();
  }

  testWidgets('all tiles show remove buttons before and after selection', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    final editor = BarEditSession();
    await showSidebar(tester, actions, editor: editor);
    await tapEditorButton(tester, 'Edit tiles');
    expect(editor.active, isTrue);
    // Two large tiles or five small ones per row, large ones on top.
    final internet = tester.getRect(find.byKey(const ValueKey('internet')));
    final caffeine = tester.getRect(find.byKey(const ValueKey('caffeine')));
    expect(internet.width * 2 + 8, closeTo(caffeine.width * 5 + 32, 5));
    expect(caffeine.top, greaterThan(internet.bottom));
    final remove = find.byIcon(Icons.close_rounded);
    expect(remove, findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('audio')));
    await tester.pumpAndSettle();
    expect(remove, findsNWidgets(3));
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(remove, findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor.active, isFalse);
    expect(actions.single, {
      'action': 'sidebar.layout',
      'target': _layout(['internet', 'audio', 'caffeine']),
      'value': _layout(['audio', 'caffeine']),
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(actions.last, {'action': 'close'});
  });

  testWidgets('bar editing waits for tiles and shares undo and redo', (
    tester,
  ) async {
    final editor = BarEditSession()..begin();
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      editor: editor,
      overrides: {'layout': null},
    );
    expect(find.byTooltip('Done'), findsNothing);
    await showSidebar(tester, actions, editor: editor);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Done'), findsOneWidget);
    final tile = find.byKey(const ValueKey('internet'));
    await tester.tap(tile);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    var pill = true;
    editor.record(
      owner: actions,
      undo: () => pill = false,
      redo: () => pill = true,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();
    expect(pill, isFalse);
    expect(tile, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(tile, findsNothing);
    await tapEditorButton(tester, 'Done');
    expect(editor.active, isFalse);
    expect(actions.single['value'], _layout(['audio', 'caffeine']));
  });

  testWidgets('keys select, move, resize and remove tiles', (tester) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    await tapEditorButton(tester, 'Edit tiles');
    // The first arrow selects the first tile; Shift moves it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    await tapEditorButton(tester, 'Done');
    expect(actions.single['value'], [
      {'id': 'audio', 'size': 'large'},
      {'id': 'internet', 'size': 'small'},
    ]);
  });

  testWidgets('dragging the resize handle toward the other size', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    await tapEditorButton(tester, 'Edit tiles');
    final handle = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_ResizeHandle',
    );
    await tester.tap(find.byKey(const ValueKey('caffeine')));
    await tester.pumpAndSettle();
    // Dragging away from the larger size does nothing.
    await tester.drag(handle, const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('caffeine'))).width,
      lessThan(tester.getSize(find.byKey(const ValueKey('internet'))).width),
    );
    await tester.drag(handle, const Offset(40, 0));
    await tester.pumpAndSettle();
    await tapEditorButton(tester, 'Done');
    expect(actions.single['value'], [
      {'id': 'internet', 'size': 'large'},
      {'id': 'audio', 'size': 'large'},
      {'id': 'caffeine', 'size': 'large'},
    ]);
  });

  testWidgets('large tiles stay above small ones', (tester) async {
    final actions = <Map<String, Object?>>[];
    final layout = [
      {'id': 'caffeine', 'size': 'small'},
      {'id': 'internet', 'size': 'large'},
      {'id': 'record', 'size': 'small'},
      {'id': 'audio', 'size': 'large'},
    ];
    await showSidebar(tester, actions, overrides: {'layout': layout});
    await tapEditorButton(tester, 'Edit tiles');
    // A large tile made small becomes the first small tile.
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tapEditorButton(tester, 'Done');
    // The Replace target is the stored order, not the shown one.
    expect(actions.single['target'], layout);
    expect(actions.single['value'], [
      {'id': 'internet', 'size': 'large'},
      {'id': 'audio', 'size': 'small'},
      {'id': 'caffeine', 'size': 'small'},
      {'id': 'record', 'size': 'small'},
    ]);
  });

  testWidgets('available tiles are added by drag or click', (tester) async {
    final actions = <Map<String, Object?>>[];
    final layout = _layout(['time', 'audio', 'caffeine', 'record']);
    await showSidebar(tester, actions, overrides: {'layout': layout});
    await tapEditorButton(tester, 'Edit tiles');
    expect(find.text('Connectivity'), findsOneWidget);
    // Dropped on a tile, a new tile takes its place.
    final bluetooth = find.byIcon(Icons.bluetooth_rounded);
    final caffeine = find.byKey(const ValueKey('caffeine'));
    await tester.drag(
      bluetooth,
      tester.getCenter(caffeine) - tester.getCenter(bluetooth),
    );
    await tester.pumpAndSettle();
    final keyboard = find.bySemanticsLabel('Add On-screen keyboard');
    await tester.ensureVisible(keyboard);
    await tester.pumpAndSettle();
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    expect(find.text('On-screen keyboard'), findsNothing);
    await tapEditorButton(tester, 'Done');
    expect(actions.single, {
      'action': 'sidebar.layout',
      'target': layout,
      // Dropped on a small tile, a tile becomes small.
      'value': [
        {'id': 'time', 'size': 'large'},
        {'id': 'audio', 'size': 'large'},
        {'id': 'bluetooth', 'size': 'small'},
        {'id': 'caffeine', 'size': 'small'},
        {'id': 'record', 'size': 'small'},
        {'id': 'keyboard', 'size': 'small'},
      ],
    });
  });

  testWidgets('an outdated saved layout is replaced from the default', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {'layout': null, 'layoutInvalid': true},
    );
    await tapEditorButton(tester, 'Edit tiles');
    await tapEditorButton(tester, 'Done');
    expect(actions.single, {
      'action': 'sidebar.layout',
      'target': null,
      'value': sidebarDefaultLayout,
    });
  });

  testWidgets('Reset restores the default layout', (tester) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(tester, actions);
    await tapEditorButton(tester, 'Edit tiles');
    await tapEditorButton(tester, 'Reset');
    await tapEditorButton(tester, 'Done');
    expect(actions.single['value'], sidebarDefaultLayout);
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

  testWidgets('brightness icon toggles auto brightness only when usable', (
    tester,
  ) async {
    final actions = <Map<String, Object?>>[];
    Map<String, Object?> auto(bool enabled, bool available) => {
      'auto-brightness': {
        'enabled': enabled,
        'sources': [
          {'id': 'daylight', 'available': available},
        ],
      },
    };
    await showSidebar(tester, actions);
    expect(find.byTooltip('Auto brightness off'), findsNothing);
    await showSidebar(tester, actions, overrides: auto(false, false));
    expect(find.byTooltip('Auto brightness off'), findsNothing);

    await showSidebar(tester, actions, overrides: auto(false, true));
    expect(find.byIcon(Icons.brightness_6_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('Auto brightness off'));
    expect(actions.single, {
      'action': 'sidebar.auto-brightness',
      'value': true,
      'target': null,
    });

    actions.clear();
    await showSidebar(tester, actions, overrides: auto(true, false));
    expect(find.byIcon(Icons.brightness_auto_rounded), findsOneWidget);
    Focus.of(tester.element(find.byIcon(Icons.brightness_auto_rounded)))
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(.enter);
    expect(actions.single['value'], false);

    actions.clear();
    await tester.tap(find.byType(Slider).first, buttons: kSecondaryButton);
    expect(actions.single['target'], 'display');
    await tester.pumpWidget(const SizedBox());
  });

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
    // Both ranges share one continuous 1:1 scale.
    expect(sliders[0].min, -85);
    expect(sliders[0].value, -25);
    expect(find.text('Software 75%'), findsOneWidget);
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
    expect(find.text('Software 75%'), findsOneWidget);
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
          'layout': _layout(['caffeine', 'dark']),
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
      IconButton edit() => tester.widget(
        find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Edit tiles',
        ),
      );
      expect(edit().onPressed, isNull);
      writes.first.complete();
      await tester.pump();
      expect(edit().onPressed, isNull);
      writes.last.completeError(
        PlatformException(code: 'failed', message: 'Write failed'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Write failed'), findsOneWidget);
      expect(edit().onPressed, isNotNull);
    },
  );

  testWidgets('app shortcut tiles send their sidebar actions', (tester) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'layout': _layout([
          'screenshot',
          'record',
          'picker',
          'clipboard',
          'qr',
          'text',
        ]),
      },
    );
    for (final title in [
      'Screenshot',
      'Screen record',
      'Color picker',
      'Clipboard',
      'Scan QR code',
      'Copy text',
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
      {'action': 'sidebar.capture', 'value': null, 'target': 'qr'},
      {'action': 'sidebar.capture', 'value': null, 'target': 'text'},
    ]);
  });

  testWidgets('missing apps leave their tiles unavailable', (tester) async {
    final actions = <Map<String, Object?>>[];
    await showSidebar(
      tester,
      actions,
      overrides: {
        'layout': _layout(['qr', 'clipboard']),
        'actions': {'qr': false, 'clipboard': false},
      },
    );
    for (final hint in [
      'Scan QR code (Needs Screen Capture)',
      'Clipboard (Needs Launcher)',
    ]) {
      await tester.tap(
        find.byWidgetPredicate((w) => w is Tooltip && w.message == hint),
      );
    }
    await tester.pump();
    expect(actions, isEmpty);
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

const _large = {'internet', 'bluetooth', 'audio', 'night-light', 'time'};

List<Map<String, String>> _layout(List<String> ids) => [
  for (final id in ids)
    {'id': id, 'size': _large.contains(id) ? 'large' : 'small'},
];
