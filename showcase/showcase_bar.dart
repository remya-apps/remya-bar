import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/bar_content.dart';
import 'package:remya_bar/features/ai_usage/ai_usage_data.dart';
import 'package:remya_bar/features/ai_usage/bar_ai_quota.dart';
import 'package:remya_bar/features/battery/bar_battery.dart';
import 'package:remya_bar/features/clock/bar_clock.dart';
import 'package:remya_bar/features/clock/clock_card_controls.dart';
import 'package:remya_bar/features/media/bar_media.dart';
import 'package:remya_bar/features/popups/bar_card_surface.dart';
import 'package:remya_bar/features/popups/bar_detail_card.dart';
import 'package:remya_bar/features/resources/bar_resources.dart';
import 'package:remya_bar/features/resources/resource_data.dart';
import 'package:remya_bar/features/system/system_popup_data.dart';
import 'package:remya_bar/features/time/bar_time.dart';
import 'package:remya_bar/features/time/time_panel.dart';
import 'package:remya_bar/features/weather/bar_weather.dart';
import 'package:remya_bar/features/weather/weather_card.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/notifications/notification_backend.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/features/tray/bar_tray.dart';
import 'package:remya_bar/features/tray/tray_backend.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart' as api;

import '../test/helpers/fake_bar_settings_client.dart';
import 'clock_card.dart';

import 'samples.dart';

typedef ShowcaseCard = ({
  String name,
  Type pill,
  Size size,
  Widget Function(List<int>? pill, Animation<double> emergence) build,
});

/// Every bar backend, filled with sample data and no system access.
class ShowcaseBar {
  ShowcaseBar._(this.popup);

  final BarPopup popup;
  late final system = SystemBackend(settings: FakeBarSettingsClient())
    ..layout = showcaseLayout
    ..showClockSeconds = false
    ..resourceSnapshot = systemSnapshot
    ..players = [mediaPlayer()]
    ..mediaOutput = mediaOutput
    ..quickStatus = (wifi: true, wired: false, bluetooth: true);
  final hyprland = HyprlandBackend(
    outputName: 'DP-1',
    readSnapshot: ({required slotCount}) async => hyprlandSnapshot,
  );
  final time = ShowcaseTime();
  final aiUsage = ShowcaseAiUsage();
  final weather = ShowcaseWeather();
  late final notifications = NotificationBackend(
    settings: FakeBarSettingsClient(),
  )..center = notificationCenter;
  // A single-subscription controller buffers the items until the pill listens.
  final _traySettings = FakeBarSettingsClient();
  late final tray = TrayBackend(
    watchItems: () =>
        (StreamController<List<api.TrayItem>>()..add(sampleTrayItems)).stream,
  );

  late final tasks = ShowcaseTasks(DateTime.now());

  /// Every hover card: its pill, popup window size, and a builder given the
  /// pill's span inside the window (for the neck) and the opening progress.
  late final List<ShowcaseCard> cards = [
    (
      name: 'card-resources',
      pill: BarResources,
      size: const Size(420, 880),
      build: (pill, emergence) => _detail(
        'resources',
        resourcePopupData(systemSnapshot),
        pill,
        emergence,
      ),
    ),
    (
      name: 'card-media',
      pill: BarMedia,
      size: const Size(420, 560),
      build: (pill, emergence) => _detail(
        'media',
        {
          ...mediaPopupData([mediaPlayer()]),
          'output': mediaOutput,
        },
        pill,
        emergence,
      ),
    ),
    (
      name: 'card-battery',
      pill: BarBattery,
      size: const Size(420, 560),
      build: (pill, emergence) {
        final battery = systemSnapshot.batteries.single;
        return _detail(
          'battery',
          {
            'present': true,
            'percent': battery.percent,
            'status': battery.state,
            'powerWatts': battery.powerWatts,
            'healthPercent': battery.healthPercent,
            'cycleCount': battery.cycleCount,
            'power': {
              'available': true,
              'profile': 'balanced',
              'profiles': ['power-saver', 'balanced', 'performance'],
              'onBattery': true,
              'threshold': 20,
            },
          },
          pill,
          emergence,
        );
      },
    ),
    (
      name: 'card-ai-usage',
      pill: BarAiQuota,
      size: const Size(420, 1030),
      build: (pill, emergence) =>
          _detail(aiUsageKind, aiUsage.data, pill, emergence),
    ),
    (
      name: 'card-weather',
      pill: BarWeather,
      size: const Size(420, 820),
      build: (pill, emergence) =>
          _surface(WeatherCard(controller: weather), pill, emergence),
    ),
    (
      name: 'card-time',
      pill: BarTime,
      size: const Size(420, 760),
      build: (pill, emergence) =>
          _surface(TimeCard(onClose: () {}, backend: time), pill, emergence),
    ),
    (
      name: 'card-clock',
      pill: BarClock,
      size: const Size(clockCardWideWidth + 80, 628),
      build: (pill, emergence) => _surface(
        ShowcaseClockCard(now: DateTime.now(), store: tasks),
        pill,
        emergence,
        bodyWidth: clockCardWideWidth,
      ),
    ),
  ];

  Widget _detail(
    String kind,
    Map<String, Object?> data,
    List<int>? pill,
    Animation<double> emergence,
  ) => BarDetailCard(
    kind: kind,
    data: {...data, 'cardWidth': 420, 'pill': ?pill},
    onAction: (_) {},
    emergence: emergence,
  );

  Widget _surface(
    Widget child,
    List<int>? pill,
    Animation<double> emergence, {
    double bodyWidth = 340,
  }) => BarCardSurface(
    bodyWidth: bodyWidth,
    pill: cardPill(pill),
    emergence: emergence,
    child: child,
  );

  static Future<ShowcaseBar> create(WidgetTester tester, BarPopup popup) async {
    final bar = ShowcaseBar._(popup);
    await tester.runAsync(bar.hyprland.refresh);
    return bar;
  }

  Widget build({bool sidebarOpen = false, bool notificationsOpen = false}) =>
      BarContent(
        error: null,
        pillSnapshot: systemSnapshot,
        sidebarOpen: sidebarOpen,
        notificationsOpen: notificationsOpen,
        onToggleSidebar: (_, _) async {},
        onToggleNotifications: (_, _) async {},
        hyprland: hyprland,
        system: system,
        weather: weather,
        notifications: notifications,
        aiUsage: aiUsage,
        time: time,
        tray: BarTray(popup: popup, backend: tray, settings: _traySettings),
      );

  void dispose() {
    system.dispose();
    hyprland.dispose();
    time.dispose();
    aiUsage.dispose();
    weather.dispose();
    notifications.dispose();
    tray.dispose();
    tasks.dispose();
  }
}
