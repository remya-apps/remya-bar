import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:remya_client/remya_client.dart';

import '../../src/rust/hyprland_bridge/api.dart';
import '../settings/bar_preferences.dart';

/// Turns physical keyboards off, for example while cleaning them, and turns
/// them back on after a time limit, a second click, or the bar exiting.
///
/// Hyprland keeps the change only at runtime. The locked names also go to
/// `$XDG_RUNTIME_DIR/remya-bar/keyboard-lock`, so a restarted bar restores
/// keyboards a crashed one left off; the directory clears at logout.
class KeyboardLock extends ChangeNotifier {
  KeyboardLock({
    Future<String> Function(String command)? request,
    Future<Duration> Function()? restoreAfter,
    String? stateFile,
  }) : _request = request ?? ((command) => hyprlandRequest(command: command)),
       _restoreAfter = restoreAfter ?? _readRestoreAfter,
       _stateFile = stateFile ?? _defaultStateFile();

  static final instance = KeyboardLock();

  final Future<String> Function(String command) _request;
  final Future<Duration> Function() _restoreAfter;
  final String? _stateFile;
  List<String> _locked = const [];
  Timer? _timer;
  int? _until;
  bool _busy = false;

  /// When the keyboards unlock, in milliseconds since the epoch, or null.
  int? get until => _until;

  static String? _defaultStateFile() {
    final runtime = Platform.environment['XDG_RUNTIME_DIR'];
    return runtime != null && runtime.startsWith('/')
        ? '$runtime/remya-bar/keyboard-lock'
        : null;
  }

  static Future<Duration> _readRestoreAfter() async {
    final settings = SettingsClient();
    try {
      final minutes = await BarPreferences(client: settings)
          .readKeyboardLockMinutes()
          .timeout(const Duration(milliseconds: 500));
      return Duration(minutes: minutes);
    } catch (error) {
      debugPrint('Keyboard lock Settings: $error');
      return const Duration(minutes: 2);
    } finally {
      unawaited(settings.close());
    }
  }

  /// Restores keyboards a previous bar process left locked.
  Future<void> start() async {
    final path = _stateFile;
    if (path == null || !File(path).existsSync()) return;
    try {
      final names = (jsonDecode(await File(path).readAsString()) as List)
          .whereType<String>()
          .where(_validName)
          .toList();
      await _enable(names);
    } catch (error) {
      debugPrint('Keyboard lock recovery: $error');
    }
    _deleteState();
  }

  Future<void> setLocked(bool locked) => locked ? lock() : unlock();

  Future<void> lock() async {
    if (_busy || _until != null) return;
    _busy = true;
    try {
      final devices = jsonDecode(await _request('j/devices')) as Map;
      final names = [
        for (final device in (devices['keyboards'] as List? ?? const []))
          if (device case {'name': final String name}
              when name.contains('keyboard') &&
                  !name.startsWith('hl-virtual-keyboard') &&
                  _validName(name))
            name,
      ];
      if (names.isEmpty) throw StateError('No keyboard found');
      final restore = await _restoreAfter();
      // Written first: a crash between the two still restores the keyboards.
      _writeState(names);
      final disabled = <String>[];
      try {
        for (final name in names) {
          await _device(name, enabled: false);
          disabled.add(name);
        }
      } catch (_) {
        await _enable(disabled);
        _deleteState();
        rethrow;
      }
      _locked = names;
      _until = DateTime.now().add(restore).millisecondsSinceEpoch;
      _timer = Timer(restore, () => unawaited(unlock()));
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  Future<void> unlock() async {
    if (_until == null) return;
    _timer?.cancel();
    _timer = null;
    final names = _locked;
    _locked = const [];
    _until = null;
    notifyListeners();
    await _enable(names);
    _deleteState();
  }

  Future<void> _enable(List<String> names) async {
    for (final name in names) {
      try {
        await _device(name, enabled: true);
      } catch (error) {
        debugPrint('Keyboard unlock $name: $error');
      }
    }
  }

  Future<void> _device(String name, {required bool enabled}) async {
    final reply = await _request(
      'eval hl.device({ name = "$name", enabled = $enabled })',
    );
    if (reply.trim() != 'ok') throw StateError('Hyprland refused: $reply');
  }

  // Names go into a Lua string literal.
  static bool _validName(String name) =>
      RegExp(r'^[A-Za-z0-9._:()+-]+$').hasMatch(name);

  void _writeState(List<String> names) {
    final path = _stateFile;
    if (path == null) return;
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temporary = File('$path.tmp')..writeAsStringSync(jsonEncode(names));
    temporary.renameSync(file.path);
  }

  void _deleteState() {
    final path = _stateFile;
    if (path == null) return;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Already gone.
    }
  }

  @override
  void dispose() {
    unawaited(unlock());
    super.dispose();
  }
}
