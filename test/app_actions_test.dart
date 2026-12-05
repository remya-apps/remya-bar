import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/sidebar/sidebar_app_launcher.dart';

void main() {
  test('every action has a Remya app and a preference field', () {
    expect(appActionTargets.keys, barActionIds);
  });

  test('executables resolve from XDG, ~/.local/bin, then absolute PATH', () {
    final root = Directory.systemTemp.createTempSync('remya-actions');
    addTearDown(() => root.deleteSync(recursive: true));
    File touch(String path) =>
        File('${root.path}/$path')..createSync(recursive: true);
    final env = {
      'HOME': '${root.path}/home',
      'PATH': 'relative:${root.path}/bin',
    };
    expect(resolveRemyaExecutable('remya_launcher', environment: env), isNull);
    final onPath = touch('bin/remya_launcher');
    expect(
      resolveRemyaExecutable('remya_launcher', environment: env),
      onPath.path,
    );
    final local = touch('home/.local/bin/remya_launcher');
    expect(
      resolveRemyaExecutable('remya_launcher', environment: env),
      local.path,
    );
    final bundled = touch(
      'home/.local/share/remya/remya_launcher/remya_launcher',
    );
    expect(
      resolveRemyaExecutable('remya_launcher', environment: env),
      bundled.path,
    );
  });

  test('custom commands and keyboard lock minutes are validated', () {
    final valid = {for (final id in barActionIds) id: ''};
    BarPreferences.validate('actions', {...valid, 'qr': 'grim - | zbarimg -'});
    for (final value in [
      {...valid, 'qr': 'a\nb'},
      {...valid, 'qr': 'a' * 1025},
      {...valid, 'extra': ''},
      Map.of(valid)..remove('qr'),
    ]) {
      expect(
        () => BarPreferences.validate('actions', value),
        throwsFormatException,
      );
    }
    BarPreferences.validate('keyboard-lock', {'restore-minutes': 60});
    for (final minutes in [0, 61, 1.5]) {
      expect(
        () => BarPreferences.validate('keyboard-lock', {
          'restore-minutes': minutes,
        }),
        throwsFormatException,
      );
    }
  });
}
