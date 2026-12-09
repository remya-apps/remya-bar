import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/ai_usage/ai_usage_backend.dart';
import 'package:remya_bar/features/ai_usage/ai_usage_data.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/features/tasks/tasks_store.dart';
import 'package:remya_bar/features/time/time_backend.dart';
import 'package:remya_bar/features/tray/tray_backend.dart';
import 'package:remya_bar/features/weather/weather_controller.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart' as api;
import 'package:remya_bar/widgets/bar_icon_cache.dart';
import 'package:remya_client/remya_client.dart';

import '../test/helpers/fake_bar_settings_client.dart';
import 'support.dart';

/// Pill order of the showcase bar: every pill, media included.
const showcaseLayout = BarLayout(
  groups: [
    ['notifications', 'window', 'resources', 'media'],
    ['workspaces', 'clock'],
    ['time', 'tray'],
    ['ai-usage', 'weather', 'battery', 'sidebar'],
  ],
  resources: ['cpu', 'memory', 'network'],
  center: 1,
);

/// Generated app icons, so pills and menus do not depend on the icon theme.
const showcaseApps = {
  'browser': (Color(0xFF3D7BE0), Icons.public_rounded),
  'terminal': (Color(0xFF3B3F46), Icons.terminal_rounded),
  'editor': (Color(0xFF7E57C2), Icons.code_rounded),
  'music': (Color(0xFFE0565B), Icons.music_note_rounded),
  'chat': (Color(0xFF2FA37A), Icons.chat_bubble_rounded),
  'files': (Color(0xFFE39B2C), Icons.folder_rounded),
  'sync': (Color(0xFF0E9CB5), Icons.cloud_sync_rounded),
  'mail': (Color(0xFFCC5A9E), Icons.mail_rounded),
};

/// Writes the generated app icons and album artwork to `showcase/out/`.
Future<Map<String, Uint8List>> writeShowcaseArtwork(WidgetTester tester) async {
  // The glyphs come from the icon font.
  await loadShowcaseFonts(tester);
  return (await tester.runAsync(_writeArtwork))!;
}

Future<Map<String, Uint8List>> _writeArtwork() async {
  final icons = <String, Uint8List>{
    for (final MapEntry(:key, value: (color, glyph)) in showcaseApps.entries)
      key: await paintIcon(color, glyph),
  };
  final dir = Directory('${outDir.path}/icons')..createSync(recursive: true);
  for (final MapEntry(:key, :value) in icons.entries) {
    File('${dir.path}/$key.png').writeAsBytesSync(value);
  }
  File(artworkPath).writeAsBytesSync(
    await paintIcon(
      const Color(0xFFE0565B),
      Icons.graphic_eq_rounded,
      size: 512,
    ),
  );
  return icons;
}

String get artworkPath => '${outDir.absolute.path}/album.png';

/// Answers the GTK icon channel with the generated icons.
void mockShowcaseIcons(Map<String, Uint8List> icons) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(barIconChannel, (call) async {
    final keys = (call.arguments as List).cast<Object?>();
    return switch (call.method) {
      'lookup' => {
        for (final key in keys.cast<String>())
          if (icons.containsKey(key))
            key: '${outDir.absolute.path}/icons/$key.png',
      },
      'lookupTray' => {
        for (final [name as String, path as String] in keys.cast<List>())
          trayIconKey(name, path): ?icons[name],
      },
      _ => null,
    };
  });
  addTearDown(() => messenger.setMockMethodCallHandler(barIconChannel, null));
}

const _gib = 1024.0 * 1024 * 1024;

List<double> _wave(double base, double swing, double phase) => [
  for (var i = 0; i < 60; i++)
    (base +
            swing *
                (0.6 * math.sin(i / 6 + phase) +
                    0.4 * math.sin(i / 2.3 + phase)))
        .clamp(0, 100),
];

final systemSnapshot = SystemSnapshot(
  disks: [
    DiskSnapshot(
      path: '/',
      usedBytes: 312 * _gib,
      availableBytes: 610 * _gib,
      totalBytes: 931 * _gib,
    ),
    DiskSnapshot(
      path: '/mnt/share',
      usedBytes: 1.62 * 1024 * _gib,
      availableBytes: 0.18 * 1024 * _gib,
      totalBytes: 1.8 * 1024 * _gib,
    ),
  ],
  cpuPercent: 23,
  memoryUsedBytes: 13.4 * _gib,
  memoryTotalBytes: 32 * _gib,
  swapUsedBytes: 0.4 * _gib,
  swapTotalBytes: 8 * _gib,
  gpus: const [
    GpuSnapshot(
      id: 'gpu0',
      name: 'GeForce RTX 4070',
      utilizationPercent: 41,
      memoryUsedBytes: 4.2 * _gib,
      memoryTotalBytes: 12 * _gib,
      temperatureCelsius: 54,
    ),
  ],
  batteries: const [
    BatterySnapshot(
      name: 'BAT0',
      percent: 78,
      state: 'Discharging',
      powerWatts: 9.6,
      healthPercent: 94,
      cycleCount: 212,
    ),
  ],
  networkOverview: const NetworkOverview(
    downloadBytesPerSecond: 2.4 * 1024 * 1024,
    uploadBytesPerSecond: 310 * 1024,
  ),
  resources: ResourceDetails(
    cpuCores: 16,
    cpuFrequencyGhz: 4.2,
    cpuTemperatureCelsius: 58,
    gpuId: 'gpu0',
    memoryCachedBytes: 6.1 * _gib,
    memoryFreeBytes: 12.5 * _gib,
    networkLabel: 'wlan0',
    networkTodayDownloadBytes: 3.7 * _gib,
    networkTodayUploadBytes: 0.6 * _gib,
    networkTodayPartial: false,
    cpuHistory: _wave(24, 14, 0),
    gpuHistory: _wave(38, 22, 1.7),
    downloadHistory: [for (final v in _wave(30, 25, .4)) v * 80 * 1024],
    uploadHistory: [for (final v in _wave(12, 10, 2.1)) v * 30 * 1024],
  ),
);

MediaPlayerSnapshot mediaPlayer({String status = 'Paused'}) =>
    MediaPlayerSnapshot(
      busName: 'org.mpris.MediaPlayer2.music',
      identity: 'Music',
      title: 'Northern Lights',
      artist: 'Aurora Ensemble',
      album: 'Polar Nights',
      artUrl: 'file://$artworkPath',
      artworkOwner: 'org.mpris.MediaPlayer2.music',
      playbackStatus: status,
      canControl: true,
      canGoNext: true,
      canGoPrevious: true,
      canPlay: true,
      canPause: true,
      seekToken: ':1.2/track/1',
      positionSeconds: 83,
      lengthSeconds: 241,
    );

const mediaOutput = {
  'name': 'speaker',
  'description': 'Speakers',
  'percent': 62,
  'muted': false,
  'kind': 'speaker',
};

HyprlandWorkspaceSlot _slot(
  int id,
  List<String> apps, {
  bool active = false,
  bool urgent = false,
}) => HyprlandWorkspaceSlot(
  id: id,
  name: '$id',
  active: active,
  occupied: apps.isNotEmpty,
  urgent: urgent,
  apps: apps,
  owner: apps.isEmpty ? null : 'DP-1',
  windowCount: apps.length,
);

const _window = HyprlandWindow(
  x: 0,
  y: 0,
  width: 800,
  height: 600,
  floating: false,
  stableId: '',
  address: '0xa',
  title: 'README.md',
  appId: 'editor',
  workspaceAddress: '2',
  monitorName: 'DP-1',
);

final hyprlandSnapshot = HyprlandSnapshot(
  monitors: [
    HyprlandMonitor(
      width: 1920,
      height: 1080,
      scale: 1,
      fullscreen: false,
      name: 'DP-1',
      outputNumber: 1,
      x: 0,
      y: 0,
      activeWorkspaceAddress: '2',
      currentWindow: _window,
      workspaceSlots: [
        _slot(1, ['browser']),
        _slot(2, ['editor', 'terminal'], active: true),
        _slot(3, ['chat'], urgent: true),
        _slot(4, ['music']),
        _slot(5, ['files']),
        for (var id = 6; id <= 8; id++) _slot(id, []),
      ],
    ),
  ],
  workspaces: const [],
);

/// A time backend fed with paused, deterministic timers.
class ShowcaseTime extends TimeBackend {
  ShowcaseTime() {
    final now = DateTime.now().millisecondsSinceEpoch;
    Countdown item(
      int id,
      String label,
      int left,
      int total, {
      bool alarm = false,
    }) => Countdown(
      id: id,
      label: label,
      alarm: alarm,
      ring: alarm,
      status: alarm ? 'running' : 'paused',
      dueMs: now + left,
      leftMs: left,
      totalMs: total,
    );
    update(
      api.TimeSnapshot(
        items: [
          item(1, 'Tea', 3 * 60000 + 24000, 5 * 60000),
          item(2, 'Focus', 18 * 60000, 25 * 60000),
          item(3, 'Standup', 95 * 60000, 120 * 60000, alarm: true),
        ],
        stopwatch: api.StopwatchState(
          accumulatedMs: 754300,
          lapsMs: Int64List.fromList([312400, 601800]),
        ),
        primary: 1,
        pinned: 2,
        showRequests: 0,
        canUndo: false,
      ),
    );
  }
}

/// AI usage rows for three providers, relative to now.
class ShowcaseAiUsage extends AiUsageBackend {
  ShowcaseAiUsage() : super(settings: FakeBarSettingsClient()) {
    final now = DateTime.now();
    Map<String, Object?> usage(num session, num weekly, int resetMinutes) => {
      'source': 'oauth',
      'usage': {
        'updatedAt': now.toIso8601String(),
        'identity': {'loginMethod': 'Pro'},
        'primary': {
          'usedPercent': session,
          'windowMinutes': 300,
          'resetsAt': now
              .add(Duration(minutes: resetMinutes))
              .toIso8601String(),
        },
        'secondary': {
          'usedPercent': weekly,
          'windowMinutes': 10080,
          'resetsAt': now
              .add(const Duration(days: 3, hours: 4))
              .toIso8601String(),
        },
      },
    };
    data = {
      'ringOrder': '5h-inner',
      'updatedAt': now.toIso8601String(),
      'cost': [
        for (final (index, id) in ['claude', 'codex'].indexed)
          {
            'id': id,
            'total': 41.8 - index * 17,
            'tokens': 18.2e6 - index * 7e6,
            'daily': {
              for (var day = 0; day < 30; day++)
                DateTime.utc(now.year, now.month, now.day)
                        .subtract(Duration(days: day))
                        .toIso8601String()
                        .substring(0, 10):
                    (1.2 + math.sin(day / 3 + index)).abs() *
                    (1.4 - index * .5),
            },
          },
      ],
      'providers': [
        aiProviderData({'id': 'claude', 'name': 'Claude'}, usage(46, 31, 132)),
        aiProviderData({'id': 'codex', 'name': 'Codex'}, usage(18, 52, 74)),
        aiProviderData({'id': 'gemini', 'name': 'Gemini'}, usage(7, 12, 260)),
      ],
    };
  }

  @override
  Future<void> refresh() async {}
}

/// Fresh forecast data without network access.
class ShowcaseWeather extends ChangeNotifier implements WeatherController {
  @override
  bool get ready => true;
  @override
  bool get enabled => true;
  @override
  void showForecast() {}
  @override
  void hideForecast() {}
  @override
  bool get canRefresh => true;
  @override
  bool get refreshing => false;
  @override
  bool get rateLimited => false;
  @override
  bool get stale => false;
  @override
  Duration get age => const Duration(minutes: 4);
  @override
  Map<String, Object> get settings => weatherDefaults;
  @override
  WeatherLocation get location =>
      const WeatherLocation(name: 'Lisbon', latitude: 38.72, longitude: -9.14);
  @override
  List<WeatherLocation> get menuLocations => [location];
  @override
  WeatherResult get result => WeatherResult(status: .fresh, snapshot: snapshot);
  @override
  WeatherSnapshot get snapshot {
    final now = DateTime.now().toUtc();
    final timestamp = now.millisecondsSinceEpoch ~/ 1000;
    const conditions = [
      WeatherCondition.clear,
      WeatherCondition.partlyCloudy,
      WeatherCondition.cloudy,
      WeatherCondition.rain,
      WeatherCondition.partlyCloudy,
      WeatherCondition.clear,
      WeatherCondition.clear,
    ];
    return WeatherSnapshot(
      fetchedAt: timestamp - 240,
      timezone: 'Europe/Lisbon',
      current: WeatherCurrent(
        validAt: timestamp,
        temperatureC: 21,
        feelsLikeC: 20,
        humidityPercent: 64,
        windKmh: 14,
        windDirection: 290,
        condition: .partlyCloudy,
        weatherCode: 2,
        precipitationProbability: 10,
      ),
      hourly: [
        for (var hour = 1; hour <= 12; hour++)
          WeatherHour(
            validAt: timestamp + hour * 3600,
            temperatureC: 21 + 3 * math.sin(hour / 4) - hour * .3,
            condition: hour < 6 ? .partlyCloudy : .cloudy,
            precipitationProbability: hour * 4.0,
          ),
      ],
      daily: [
        for (var day = 0; day < 7; day++)
          WeatherDay(
            date: now
                .add(Duration(days: day))
                .toIso8601String()
                .split('T')
                .first,
            lowC: 14 + day % 3,
            sunrise: timestamp - 3 * 3600 + day * 86400,
            sunset: timestamp + 9 * 3600 + day * 86400,
            highC: 22 + (day * 5) % 4,
            condition: conditions[day],
            weatherCode: 2,
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Example Google tasks with one marked as Working on.
class ShowcaseTasks extends TasksStore {
  ShowcaseTasks(DateTime now)
    : tasks = [
        for (final (index, title, due) in [
          (0, 'Review prototype', 0),
          (1, 'Send release notes', 0),
          (2, 'Plan next sprint', 2),
          (3, 'Collect references', null),
        ])
          GoogleTask(
            id: '$index',
            listId: 'example',
            title: title,
            scheduled: due == null
                ? null
                : DateTime(now.year, now.month, now.day + due),
          ),
      ];

  @override
  GoogleAccountStatus get account => const GoogleAccountStatus(
    configured: true,
    pending: false,
    email: null,
    accountId: 'example',
    calendar: true,
    tasks: true,
    error: null,
  );

  @override
  TasksSyncState get state => .ready;

  @override
  final List<GoogleTask> tasks;

  @override
  Set<String> get workingOnIds => const {'0'};
}

api.NotificationSnapshot _notification(
  int id,
  String app,
  String summary,
  String body, {
  int minutes = 0,
  int urgency = 1,
}) => api.NotificationSnapshot(
  id: id,
  appName: app,
  appIcon: app,
  desktopEntry: app,
  summary: summary,
  body: [
    api.NotificationText(
      text: body,
      bold: false,
      italic: false,
      underline: false,
      href: '',
    ),
  ],
  actions: const [],
  defaultAction: false,
  urgency: urgency,
  receivedUnixMs: DateTime.now().millisecondsSinceEpoch - minutes * 60000,
  imageArgb: Uint8List(0),
  imageWidth: 0,
  imageHeight: 0,
  imagePath: '',
  popup: false,
  breakthrough: false,
  fullscreenAlarm: false,
  popupSequence: 0,
  transient: false,
  resident: false,
  category: '',
);

final notificationCenter = api.NotificationCenter(
  notifications: [
    _notification(
      5,
      'chat',
      'Mia',
      'Lunch at 12:30? I booked the place by the river.',
    ),
    _notification(
      4,
      'mail',
      'Release checklist',
      'All builds are green. Ready for review.',
      minutes: 12,
    ),
    _notification(
      3,
      'chat',
      'Design team',
      'New mockups are in the shared folder.',
      minutes: 25,
    ),
    _notification(
      2,
      'sync',
      'Sync complete',
      '128 files are up to date.',
      minutes: 48,
      urgency: 0,
    ),
  ],
  quietReason: '',
  clearCritical: false,
);

/// The notification center payload, as the bar sends it to its popup.
List<Map<String, Object?>> notificationItems(Map<String, Uint8List> icons) => [
  for (final item in notificationCenter.notifications)
    {
      'id': item.id,
      'appName': switch (item.appName) {
        'chat' => 'Chat',
        'mail' => 'Mail',
        'sync' => 'Cloud Sync',
        final name => name,
      },
      'group': item.desktopEntry,
      'summary': item.summary,
      'body': [
        for (final run in item.body)
          {
            'text': run.text,
            'bold': run.bold,
            'italic': run.italic,
            'underline': run.underline,
            'href': run.href,
          },
      ],
      'actions': item.appName == 'chat'
          ? [
              ['reply', 'Reply'],
            ]
          : const [],
      'default': false,
      'urgency': item.urgency,
      'received': item.receivedUnixMs,
      'icon': icons[item.appIcon],
    },
];

final sampleTrayItems = [
  for (final (id, app, title) in [
    ('chat', 'chat', 'Chat'),
    ('sync', 'sync', 'Cloud Sync'),
    ('mail', 'mail', 'Mail'),
  ])
    api.TrayItem(
      id: id,
      appId: app,
      iconThemePath: '',
      title: title,
      iconName: app,
      iconArgb: Uint8List(0),
      iconWidth: 0,
      iconHeight: 0,
      itemIsMenu: false,
      hasMenu: true,
      attention: false,
    ),
];

/// The Quick Settings sidebar payload.
const sidebarData = {
  'account': {'username': 'Remy'},
  'uptimeSeconds': 3 * 3600 + 25 * 60,
  'brightness': {'output': 'eDP-1', 'percent': 64},
  'sound': {
    'system': {
      'default_output': 'speaker',
      'default_input': 'mic',
      'devices': [
        {
          'name': 'speaker',
          'description': 'Speakers',
          'direction': 'output',
          'preferences': {
            'muted': false,
            'channels': [40632, 40632],
          },
        },
        {
          'name': 'mic',
          'description': 'Microphone',
          'direction': 'input',
          'preferences': {
            'muted': false,
            'channels': [52429],
          },
        },
      ],
    },
  },
  'power': {
    'system': {
      'profile': 'balanced',
      'profiles': ['power-saver', 'balanced', 'performance'],
    },
  },
  'network': {
    'available': true,
    'wifi_hardware_enabled': true,
    'writable': true,
    'wifi_enabled': true,
    'adapter': 'wlan0',
    'primary_uuid': 'wifi-id',
    'active': [
      {'uuid': 'wifi-id', 'name': 'Home'},
    ],
    'devices': [
      {
        'interface': 'wlan0',
        'networks': [
          {
            'ssid': 'Home',
            'signal': 82,
            'in_use': true,
            'known_uuid': 'wifi-id',
            'security': 'wpa2',
          },
        ],
      },
    ],
  },
  'bluetooth': {
    'adapters': [
      {'id': 'hci0', 'powered': true},
    ],
    'devices': [
      {'name': 'Headphones', 'connected': true},
    ],
  },
  'night-light': {'enabled': true, 'temperature': 4500},
};
