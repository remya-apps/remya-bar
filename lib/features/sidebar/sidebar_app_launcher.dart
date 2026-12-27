import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:remya_client/remya_client.dart';

import '../../l10n/l10n.dart';
import '../settings/bar_preferences.dart';

/// Each action's Remya application, its arguments and its display name.
const appActionTargets = <String, (String, List<String>, String)>{
  'screenshot': ('remya_screen_capture', [], 'Screen Capture'),
  'record': ('remya_screen_capture', ['record'], 'Screen Capture'),
  'picker': ('remya_screen_capture', ['color'], 'Screen Capture'),
  'ruler': ('remya_screen_capture', ['ruler'], 'Screen Capture'),
  'qr': ('remya_screen_capture', ['qr'], 'Screen Capture'),
  'text': ('remya_screen_capture', ['text'], 'Screen Capture'),
  'clipboard': ('remya_launcher', ['--clipboard'], 'Launcher'),
  'characters': ('remya_launcher', ['--characters'], 'Launcher'),
};

/// Sidebar and keyboard-panel actions that start another application: the
/// user's custom command when one is set, otherwise the installed Remya app.
class AppActions {
  AppActions._();

  static final instance = AppActions._();

  /// The debug Screen Capture build, when the bar runs from its repository.
  File? debugScreenCapture;

  late final _settings = SettingsClient();
  late final _preferences = BarPreferences(client: _settings);
  Map<String, String> _commands = const {};
  final _installed = <String, (DateTime, bool)>{};

  /// Reads the commands again; errors keep the last valid ones.
  Future<void> refresh() async {
    try {
      _accept(
        await _preferences
            .read('actions')
            .timeout(const Duration(milliseconds: 500)),
      );
    } catch (error) {
      debugPrint('Bar actions Settings: $error');
    }
  }

  void _accept(Object commands) =>
      _commands = Map<String, String>.from(commands as Map);

  String? command(String id) =>
      _commands[id]?.trim().isNotEmpty == true ? _commands[id] : null;

  bool available(String id) {
    final (app, _, _) = appActionTargets[id]!;
    return command(id) != null || _appInstalled(app);
  }

  /// Whether the Remya app behind action [id] is installed.
  bool appInstalled(String id) => _appInstalled(appActionTargets[id]!.$1);

  /// Whether each action can run, after taking [commands] if given (as
  /// already read and validated by another preferences reader).
  Map<String, bool> availability([Object? commands]) {
    if (commands != null) _accept(commands);
    return {for (final id in appActionTargets.keys) id: available(id)};
  }

  Future<void> run(String id) async {
    final (app, arguments, name) =
        appActionTargets[id] ??
        (throw const FormatException('Invalid app action'));
    await refresh();
    final custom = command(id);
    try {
      if (custom != null) {
        // The user's own command, run as a Hyprland bind would run it.
        await Process.start('/bin/sh', ['-c', custom], mode: .detached);
      } else if (_resolve(app) case final executable?) {
        await Process.start(executable, arguments, mode: .detached);
      } else {
        throw PlatformException(
          code: 'app-unavailable',
          message: l10n.needsRemya(name: name),
        );
      }
    } on ProcessException catch (error) {
      throw PlatformException(
        code: 'app-failed',
        message: custom == null
            ? l10n.couldNotOpenRemya(name: name)
            : l10n.commandFailed,
        details: error.message,
      );
    }
  }

  // shortcut: cached for five seconds instead of watching install paths, as
  // for Remya Settings; switch to a file monitor if installs must show at once.
  bool _appInstalled(String app) {
    final now = DateTime.now();
    if (_installed[app] case (final checked, final installed)
        when now.difference(checked) < const Duration(seconds: 5)) {
      return installed;
    }
    final installed = _resolve(app) != null;
    _installed[app] = (now, installed);
    return installed;
  }

  String? _resolve(String app) => resolveRemyaExecutable(
    app,
    debugExecutable: app == 'remya_screen_capture' ? debugScreenCapture : null,
  );
}

/// The debug build, the XDG bundle, `~/.local/bin`, then `PATH`, or null.
/// Relative XDG, HOME and PATH entries are ignored.
@visibleForTesting
String? resolveRemyaExecutable(
  String name, {
  File? debugExecutable,
  Map<String, String>? environment,
}) {
  if (debugExecutable != null && debugExecutable.existsSync()) {
    return debugExecutable.path;
  }
  final env = environment ?? Platform.environment;
  final home = env['HOME'];
  final xdgDataHome = env['XDG_DATA_HOME'];
  final dataHome = xdgDataHome != null && xdgDataHome.startsWith('/')
      ? xdgDataHome
      : home != null && home.startsWith('/')
      ? '$home/.local/share'
      : null;
  return [
    if (dataHome != null) '$dataHome/remya/$name/$name',
    if (home != null && home.startsWith('/')) '$home/.local/bin/$name',
    for (final directory in (env['PATH'] ?? '').split(':'))
      if (directory.startsWith('/')) '$directory/$name',
  ].where((path) => File(path).existsSync()).firstOrNull;
}
