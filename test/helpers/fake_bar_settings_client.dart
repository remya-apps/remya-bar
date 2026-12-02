import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:remya_client/remya_client.dart';

Map<String, dynamic> loadBarRegistrationDefaults() => {
  for (final MapEntry(:key, :value)
      in (jsonDecode(
                File('linux/packaging/remya-bar.json').readAsStringSync(),
              )['settings']
              as Map<String, dynamic>)
          .entries)
    key: value['default'],
};

/// In-memory Core client stand-in for Bar preferences, revisions, and signals.
class FakeBarSettingsClient extends SettingsClient {
  FakeBarSettingsClient({
    Map<String, dynamic>? values,
    this.conflictMessage = 'Changed in another view. Reopen the editor.',
    this.emitOnReplace = false,
  }) : values = values ?? loadBarRegistrationDefaults();

  final Map<String, dynamic> values;
  final String conflictMessage;
  final bool emitOnReplace;
  final signals = StreamController<SettingsChange>.broadcast(sync: true);
  final versions = <String, int>{};
  final reads = <String>[];
  final writes = <List<String>>[];

  Completer<void>? blockRead;
  Completer<void>? blockWrite;
  bool conflict = false;
  Object? failure;
  Map<String, dynamic> formats = const FormatsConfig().toMap();
  ThemeConfig theme = const .new();
  String? accent;
  Map<String, String> aiProviders = const {'codex': 'Codex'};
  Map<String, dynamic> google = const {
    'configured': true,
    'pending': false,
    'email': null,
    'calendar': false,
    'tasks': false,
    'error': null,
  };
  Map<String, dynamic>? requestedGoogleAccess;

  String revision(String key) =>
      (versions[key] ?? 1).toRadixString(16).padLeft(64, '0');

  void bump(String key) => versions[key] = (versions[key] ?? 1) + 1;

  void external(String key, Object value) {
    values[key] = value;
    bump(key);
    signals.add((topic: 'remya-bar.$key', value: const {}));
  }

  void completeGoogleSignIn({required bool calendar, required bool tasks}) {
    google = {
      ...google,
      'pending': false,
      'email': 'bar@example.com',
      'calendar': calendar,
      'tasks': tasks,
    };
    signals.add((topic: googleAccountTopic, value: const {}));
  }

  @override
  Stream<SettingsChange> get changes => signals.stream;

  @override
  Stream<bool> get serviceAvailableChanges => const Stream.empty();

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    List<String> arguments = const [],
  ]) async {
    if (failure case final error?) throw error;
    if (arguments.first == googleAccountTopic) return google;
    if (arguments.first == 'formats') return formats;
    if (formatSettingIds.contains(arguments.first)) {
      final key = arguments.first.substring(8).replaceAll('-', '_');
      formats = {
        'version': 1,
        'formats': {
          ...formats['formats'] as Map,
          key: arguments[1],
          if (key.endsWith('_pattern'))
            key.replaceFirst('_pattern', '_format'): 'custom',
        },
      };
      return formats;
    }
    if (arguments.first == 'google-account.connect') {
      requestedGoogleAccess = jsonDecode(arguments[1]) as Map<String, dynamic>;
      return google = {...google, 'pending': true};
    }
    if (arguments.first == 'google-account.cancel') {
      return google = {...google, 'pending': false};
    }
    if (arguments.first == 'google-account.disconnect') {
      return google = {
        ...google,
        'pending': false,
        'email': null,
        'calendar': false,
        'tasks': false,
      };
    }
    if (arguments.first == aiProvidersSettingId) {
      return {
        'value': {
          'providers': [
            for (final MapEntry(:key, :value) in aiProviders.entries)
              {'id': key, 'name': value, 'kind': 'codexbar', 'enabled': true},
          ],
        },
      };
    }
    if (arguments.first == accountInformationKey) {
      return const {
        'api_version': 1,
        'username': 'test-user',
        'avatar_path': null,
        'avatar_revision': null,
        'error': null,
      };
    }
    if (arguments.first == 'theme') return theme.toMap();
    if (arguments.first == 'accent') {
      return {'source': 'custom', 'color': accent};
    }
    if (arguments.first == 'appearance') {
      return const {'saved': 'light', 'system': 'light', 'conflict': false};
    }
    if (arguments.first == 'system') {
      return const {'mode': 'light', 'targets': <Object?>[]};
    }
    if (!arguments.first.startsWith('remya-bar.')) {
      return {
        'id': arguments.first,
        'availability': 'available',
        'reason': '',
        'value': switch (arguments.first) {
          materialThemeModeSettingId => 'light',
          materialStyleSettingId => 'tonal_spot',
          materialContrastSettingId => 'standard',
          accentSourceSettingId => 'Custom',
          accentColorSettingId => ThemeConfig.defaultSeedColor,
          _ => null,
        },
      };
    }
    final key = arguments.first.substring('remya-bar.'.length);
    if (method == 'Get') {
      reads.add(key);
      final snapshot = {'value': values[key], 'revision': revision(key)};
      final gate = blockRead;
      blockRead = null;
      await gate?.future;
      return snapshot;
    }
    writes.add([method, ...arguments]);
    final gate = blockWrite;
    blockWrite = null;
    await gate?.future;
    if (method == 'Replace' && (conflict || arguments[2] != revision(key))) {
      throw StateError(conflictMessage);
    }
    final nextValue = jsonDecode(arguments[1]) as Object;
    if (emitOnReplace) {
      external(key, nextValue);
    } else {
      values[key] = nextValue;
      bump(key);
    }
    return {'value': values[key], 'revision': revision(key)};
  }

  @override
  Future<void> close() async {
    await signals.close();
    await super.close();
  }
}
