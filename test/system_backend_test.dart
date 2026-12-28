import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/src/rust/system_bridge/frb_generated.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';

import 'helpers/fake_bar_settings_client.dart';

MediaPlayerSnapshot _player(String status) => .new(
  busName: 'org.mpris.MediaPlayer2.test',
  identity: 'Test',
  title: 'Track',
  artist: 'Artist',
  album: 'Album',
  artUrl: '',
  artworkOwner: '',
  playbackStatus: status,
  canControl: true,
  canGoNext: true,
  canGoPrevious: true,
  canPlay: true,
  canPause: true,
  positionSeconds: 12,
  lengthSeconds: 100,
  seekToken: ':1.2/track',
);

Map<String, dynamic> _sound(double percent) => {
  'available': true,
  'system': {
    'default_output': 'speaker',
    'devices': [
      {
        'name': 'speaker',
        'description': 'Speakers',
        'direction': 'output',
        'preferences': {
          'channels': [(percent * 65536 / 100).round()],
          'muted': false,
        },
      },
    ],
  },
};

class _Settings extends SettingsClient {
  final updates = StreamController<SettingsChange>();
  final writes = <({double percent, Completer<Map<String, dynamic>> result})>[];
  Completer<Map<String, dynamic>>? read;
  Completer<Map<String, dynamic>>? layout;
  String position = 'top';
  Map<String, Object> resources = BarResourcePreferences.defaults.toJson();
  int reads = 0;
  final gets = <String>[];

  @override
  Stream<SettingsChange> get changes => updates.stream;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    List<String> arguments = const [],
  ]) async {
    if (method == 'Get') gets.add(arguments.single);
    if (method == 'Get' && arguments.single == 'sound') {
      reads++;
      return read?.future ?? Future.value(_sound(20));
    }
    if (method == 'Set' && arguments.first == soundOutputVolumeSettingId) {
      final request = jsonDecode(arguments[1]) as Map;
      expect(request['name'], 'speaker');
      final result = Completer<Map<String, dynamic>>();
      writes.add((
        percent: (request['percent'] as num).toDouble(),
        result: result,
      ));
      return result.future;
    }
    if (method == 'Get' && arguments.single == barClockSecondsSettingId) {
      return {'value': true, 'revision': 'a' * 64};
    }
    if (method == 'Get' && arguments.single == barPositionSettingId) {
      return {'value': position, 'revision': 'a' * 64};
    }
    if (method == 'Get' && arguments.single == barLayoutSettingId) {
      return layout?.future ??
          {'value': BarLayout.defaults.toJson(), 'revision': 'a' * 64};
    }
    if (method == 'Get' && arguments.single == barResourcesSettingId) {
      return {'value': resources, 'revision': 'a' * 64};
    }
    return {};
  }

  @override
  Future<void> close() async {
    await updates.close();
    await super.close();
  }
}

class _MediaApi implements SystemRustLibApi {
  var updates = StreamController<List<MediaPlayerSnapshot>>();
  Completer<void>? action;
  int subscriptions = 0;
  final hardwareCalls = <({int refreshIntervalMs, int timeRangeSeconds})>[];
  final samplingConfigs =
      <
        ({
          bool includeGpu,
          bool includeFullSensors,
          bool includeBatteries,
          bool fullBatteryRefresh,
        })
      >[];

  @override
  Stream<List<MediaPlayerSnapshot>> crateApiSubscribeMedia() {
    subscriptions++;
    return updates.stream;
  }

  @override
  Future<void> crateApiMediaAction({
    required String busName,
    required String action,
  }) => this.action?.future ?? Future.value();

  @override
  Future<void> crateApiConfigureHardwareSampling({
    required bool includeGpu,
    required bool includeFullSensors,
    required bool includeBatteries,
    required bool fullBatteryRefresh,
  }) async {
    samplingConfigs.add((
      includeGpu: includeGpu,
      includeFullSensors: includeFullSensors,
      includeBatteries: includeBatteries,
      fullBatteryRefresh: fullBatteryRefresh,
    ));
  }

  @override
  Future<SystemSnapshot> crateApiHardwareSnapshot({
    required int refreshIntervalMs,
    required int timeRangeSeconds,
    required List<String> diskPaths,
  }) async {
    hardwareCalls.add((
      refreshIntervalMs: refreshIntervalMs,
      timeRangeSeconds: timeRangeSeconds,
    ));
    return const SystemSnapshot(batteries: [], gpus: [], disks: []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

Future<({_MediaApi api, _Settings settings, SystemBackend backend})>
_startTimedBackend(WidgetTester tester) async {
  final api = _MediaApi();
  if (SystemRustLib.instance.initialized) {
    SystemRustLib.dispose();
  }
  SystemRustLib.initMock(api: api);
  final settings = _Settings();
  final backend = SystemBackend(settings: settings)..start();
  addTearDown(() async {
    await api.updates.close();
    if (SystemRustLib.instance.initialized) {
      SystemRustLib.dispose();
    }
  });
  api.updates.add([_player('Paused')]);
  await tester.pump();
  settings.reads = 0;
  backend.mediaOutput = {'name': 'speaker', 'percent': 20.0};
  return (api: api, settings: settings, backend: backend);
}

void main() {
  group('layout edits', () {
    late FakeBarSettingsClient client;
    late SystemBackend backend;

    setUp(() async {
      final api = _MediaApi();
      SystemRustLib.initMock(api: api);
      client = FakeBarSettingsClient(emitOnReplace: true);
      backend = SystemBackend(settings: client)..start();
      addTearDown(() async {
        backend.dispose();
        await api.updates.close();
        await client.close();
        SystemRustLib.dispose();
      });
      await _flush();
    });

    test('deletion and undo serialize writes and ignore stale reads', () async {
      final initial = backend.layout;
      final stale = client.blockRead = Completer<void>();
      client.signals.add((topic: barLayoutSettingId, value: {}));
      final gate = client.blockWrite = Completer<void>();
      final deletion = backend.saveLayout(initial.hidePill('clock'));
      final undo = backend.saveLayout(initial);
      expect(backend.layout, initial);
      expect(client.writes, hasLength(1));
      gate.complete();
      await Future.wait([deletion, undo]);
      expect(client.writes, hasLength(2));
      expect(client.values['layout'], initial.toJson());
      final moved = initial.movePill('clock', 0);
      await backend.saveLayout(moved);
      final updates = <BarLayout>[];
      backend.addListener(() => updates.add(backend.layout));
      stale.complete();
      await _flush();
      expect(updates, isNot(contains(initial)));
      expect(backend.layout, moved);
      expect(client.values['layout'], moved.toJson());
    });

    test('a conflict drops queued edits without overwriting Core', () async {
      final initial = backend.layout;
      final gate = client.blockWrite = Completer<void>();
      final deletion = backend.saveLayout(initial.hidePill('clock'));
      final undo = backend.saveLayout(initial);
      final external = initial.movePill('clock', 0);
      client.external('layout', external.toJson());
      gate.complete();
      await Future.wait([deletion, undo]);
      await _flush();
      expect(client.writes, hasLength(1));
      expect(backend.layout, external);
      expect(client.values['layout'], external.toJson());
    });
  });

  group('playback and settings', () {
    late _MediaApi api;
    late _Settings settings;
    late SystemBackend backend;

    setUp(() async {
      api = _MediaApi();
      SystemRustLib.initMock(api: api);
      settings = _Settings();
      backend = SystemBackend(settings: settings)..start();
      api.updates.add([_player('Paused')]);
      await _flush();
      settings.reads = 0;
      backend.mediaOutput = {'name': 'speaker', 'percent': 20.0};
    });

    tearDown(() async {
      backend.dispose();
      await api.updates.close();
      SystemRustLib.dispose();
    });

    test('playback overrides stale snapshots, then drops on match', () async {
      api.action = Completer<void>();
      final action = backend.mediaAction(
        _player('Paused').busName,
        'playPause',
      );
      expect(backend.players.single, _player('Playing'));
      api.updates.add([_player('Paused')]);
      await _flush();
      expect(backend.players.single.playbackStatus, 'Playing');
      api.updates.add([_player('Playing')]);
      await _flush();
      api.updates.add([_player('Paused')]);
      await _flush();
      expect(backend.players.single.playbackStatus, 'Paused');
      api.action!.complete();
      await action;
    });

    test('playback expires without another snapshot', () async {
      await backend.mediaAction(_player('Paused').busName, 'playPause');
      expect(backend.players.single.playbackStatus, 'Playing');
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(backend.players.single.playbackStatus, 'Paused');
    });

    test('failed playback restores the most recent real snapshot', () async {
      api.action = Completer<void>();
      final action = backend.mediaAction(
        _player('Paused').busName,
        'playPause',
      );
      final failure = expectLater(action, throwsStateError);
      api.action!.completeError(StateError('failed'));
      await failure;
      expect(backend.players.single, _player('Paused'));
    });

    test('stream errors notify once, recovery clears the error', () async {
      var notifications = 0;
      backend.addListener(() => notifications++);
      api.updates.addError(StateError('disconnected'));
      await _flush();
      api.updates.addError(StateError('still disconnected'));
      await _flush();
      expect(backend.mediaError, 'Media status unavailable');
      expect(notifications, 1);
      api.updates.add([_player('Paused')]);
      await _flush();
      expect(backend.mediaError, isNull);
      expect(notifications, 2);
      api.updates.add([_player('Paused')]);
      await _flush();
      expect(notifications, 2);
    });

    test(
      'volume writes coalesce to the latest value without stale readback',
      () async {
        final first = backend.setMediaVolume('speaker', 30);
        await backend.setMediaVolume('speaker', 50);
        await backend.setMediaVolume('speaker', 80);
        expect(settings.writes.map((write) => write.percent), [30]);
        expect(backend.mediaOutput['percent'], 80);
        settings.writes.first.result.complete(_sound(30));
        await first;
        expect(settings.writes.map((write) => write.percent), [30, 80]);
        expect(backend.mediaOutput['percent'], 80);
        settings.writes.last.result.complete(_sound(79));
        await _flush();
        expect(backend.mediaOutput['percent'], closeTo(79, 0.002));
      },
    );

    test('volume failures propagate and force sound reconciliation', () async {
      final first = backend.setMediaVolume('speaker', 30);
      final failure = expectLater(first, throwsStateError);
      settings.writes.single.result.completeError(StateError('failed'));
      await failure;
      expect(settings.reads, 1);
      expect(backend.mediaOutput['percent'], closeTo(20, 0.002));
    });

    test(
      'a queued write still runs after failure and reconciles its own error',
      () async {
        final first = backend.setMediaVolume('speaker', 30);
        final failure = expectLater(first, throwsStateError);
        await backend.setMediaVolume('speaker', 90);
        settings.writes.first.result.completeError(StateError('first failed'));
        await failure;
        expect(settings.writes.map((write) => write.percent), [30, 90]);
        expect(backend.mediaOutput['percent'], 90);
        settings.writes.last.result.completeError(StateError('queued failed'));
        await _flush();
        expect(settings.reads, 1);
        expect(backend.mediaOutput['percent'], closeTo(20, 0.002));
      },
    );

    test(
      'a read started before a volume edit cannot replace its optimistic value',
      () async {
        settings.read = Completer<Map<String, dynamic>>();
        settings.updates.add((topic: 'sound', value: {}));
        await _flush();
        final write = backend.setMediaVolume('speaker', 75);
        settings.read!.complete(_sound(10));
        await _flush();
        expect(backend.mediaOutput['percent'], 75);
        settings.writes.single.result.complete(_sound(75));
        await write;
      },
    );

    test('sound reads on start and empty-to-non-empty player transition, not hardware ticks', () async {
      SystemRustLib.dispose();
      final localSettings = _Settings();
      final localApi = _MediaApi();
      SystemRustLib.initMock(api: localApi);
      final localBackend = SystemBackend(settings: localSettings)..start();
      addTearDown(() async {
        localBackend.dispose();
        await localApi.updates.close();
      });
      await _flush();
      expect(localSettings.reads, 1);

      // Transition from empty to non-empty triggers one read; subsequent player updates do not.
      localApi.updates.add([_player('Paused')]);
      await _flush();
      expect(localSettings.reads, 2);
      localApi.updates.add([_player('Playing')]);
      await _flush();
      expect(localSettings.reads, 2);
    });
  });

  group('timed', () {
    testWidgets('an ended stream resubscribes', (tester) async {
      final (:api, :settings, :backend) = await _startTimedBackend(tester);
      final old = api.updates;
      api.updates = StreamController<List<MediaPlayerSnapshot>>();
      await old.close();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(api.subscriptions, 2);
      expect(api.updates.hasListener, isTrue);
      backend.dispose();
    });

    testWidgets('Settings values follow signals instead of polling', (
      tester,
    ) async {
      final (:api, :settings, :backend) = await _startTimedBackend(tester);
      await tester.pump(const Duration(milliseconds: 2100));
      expect(
        settings.gets.where((id) => id != 'sound').toSet().length,
        settings.gets.where((id) => id != 'sound').length,
      );
      settings.gets.clear();
      settings.layout = Completer<Map<String, dynamic>>();
      settings.updates.add((topic: barLayoutSettingId, value: {}));
      await tester.pump();
      // A second change during the read must not be lost.
      settings.updates.add((topic: barLayoutSettingId, value: {}));
      await tester.pump();
      final layout = settings.layout!;
      settings.layout = null;
      layout.complete({
        'value': BarLayout.defaults.toJson(),
        'revision': 'a' * 64,
      });
      await tester.pump();
      await tester.pump();
      expect(settings.gets, [barLayoutSettingId, barLayoutSettingId]);
      expect(backend.bottom, isFalse);
      settings.position = 'bottom';
      settings.updates.add((topic: barPositionSettingId, value: {}));
      await tester.pump();
      await tester.pump();
      expect(backend.bottom, isTrue);
      backend.dispose();
    });

    testWidgets(
      'resources preference updates hardwareSnapshot interval and time range',
      (tester) async {
        final (:api, :settings, :backend) = await _startTimedBackend(tester);
        expect(api.hardwareCalls.last, (
          refreshIntervalMs: 1000,
          timeRangeSeconds: 60,
        ));
        settings.resources = const BarResourcePreferences(
          refreshIntervalMs: 500,
          timeRangeSeconds: 300,
        ).toJson();
        settings.updates.add((topic: barResourcesSettingId, value: {}));
        await tester.pump();
        await tester.pump();
        expect(api.hardwareCalls.last, (
          refreshIntervalMs: 500,
          timeRangeSeconds: 300,
        ));
        await tester.pump(const Duration(milliseconds: 550));
        expect(
          api.hardwareCalls
              .where(
                (call) =>
                    call == (refreshIntervalMs: 500, timeRangeSeconds: 300),
              )
              .length,
          greaterThanOrEqualTo(2),
        );
        backend.dispose();
      },
    );

    testWidgets(
      'hardware sampling gates on layout and holdHardware, and refreshes battery on power signal',
      (tester) async {
        final (:api, :settings, :backend) = await _startTimedBackend(tester);
        // Remove both resources and battery from layout: timer stops.
        settings.layout = Completer<Map<String, dynamic>>()
          ..complete({
            'value': const BarLayout(
              groups: [
                ['clock', 'sidebar'],
              ],
            ).toJson(),
            'revision': 'a' * 64,
          });
        settings.updates.add((topic: barLayoutSettingId, value: {}));
        await tester.pump();
        await tester.pump();
        api.hardwareCalls.clear();
        await tester.pump(const Duration(milliseconds: 1100));
        expect(api.hardwareCalls, isEmpty);

        // Holding hardware starts sampling; releasing stops it.
        final owner = Object();
        backend.holdHardware(owner);
        await tester.pump();
        expect(api.hardwareCalls, hasLength(1));
        backend.releaseHardware(owner);
        api.hardwareCalls.clear();
        await tester.pump(const Duration(milliseconds: 1100));
        expect(api.hardwareCalls, isEmpty);

        // Battery-only layout refreshes immediately on Core power change signal.
        settings.layout = Completer<Map<String, dynamic>>()
          ..complete({
            'value': const BarLayout(
              groups: [
                ['battery', 'sidebar'],
              ],
            ).toJson(),
            'revision': 'b' * 64,
          });
        settings.updates.add((topic: barLayoutSettingId, value: {}));
        await tester.pump();
        await tester.pump();
        api.hardwareCalls.clear();
        settings.updates.add((topic: 'power', value: {}));
        await tester.pump();
        expect(api.hardwareCalls, hasLength(1));
        backend.dispose();
      },
    );

    testWidgets(
      'keeps lightweight gpu utilization sampling enabled when idle and upgrades to full sensors on hold',
      (tester) async {
        final (:api, :settings, :backend) = await _startTimedBackend(tester);
        expect(api.samplingConfigs.last, (
          includeGpu: true,
          includeFullSensors: false,
          includeBatteries: true,
          fullBatteryRefresh: false,
        ));
        final owner = Object();
        backend.holdHardware(owner);
        await tester.pump();
        expect(api.samplingConfigs.last, (
          includeGpu: true,
          includeFullSensors: true,
          includeBatteries: true,
          fullBatteryRefresh: true,
        ));
        backend.releaseHardware(owner);
        await tester.pump();
        expect(api.samplingConfigs.last, (
          includeGpu: true,
          includeFullSensors: false,
          includeBatteries: true,
          fullBatteryRefresh: false,
        ));
        backend.dispose();
      },
    );
  });
}
