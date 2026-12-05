import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/keyboard/keyboard_lock.dart';

void main() {
  late Directory root;
  late String state;
  late List<String> commands;
  String? refuse;

  setUp(() {
    root = Directory.systemTemp.createTempSync('remya-lock');
    state = '${root.path}/remya-bar/keyboard-lock';
    commands = [];
    refuse = null;
  });
  tearDown(() => root.deleteSync(recursive: true));

  KeyboardLock lock() => KeyboardLock(
    stateFile: state,
    restoreAfter: () async => const Duration(milliseconds: 20),
    request: (command) async {
      if (command == 'j/devices') {
        return jsonEncode({
          'keyboards': [
            for (final name in [
              'power-button',
              'at-translated-set-2-keyboard',
              'hl-virtual-keyboard-fcitx5',
              'keyboard-k380-keyboard',
              'bad"keyboard',
            ])
              {'name': name},
          ],
        });
      }
      commands.add(command);
      return refuse != null && command.contains(refuse!) ? 'error' : 'ok';
    },
  );

  test('locks physical keyboards and restores them on time', () async {
    final keyboard = lock();
    await keyboard.lock();
    expect(commands, [
      'eval hl.device({ name = "at-translated-set-2-keyboard", enabled = false })',
      'eval hl.device({ name = "keyboard-k380-keyboard", enabled = false })',
    ]);
    expect(keyboard.until, isNotNull);
    expect(jsonDecode(File(state).readAsStringSync()), [
      'at-translated-set-2-keyboard',
      'keyboard-k380-keyboard',
    ]);
    commands.clear();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(commands, hasLength(2));
    expect(commands.every((c) => c.endsWith('enabled = true })')), isTrue);
    expect(keyboard.until, isNull);
    expect(File(state).existsSync(), isFalse);
  });

  test('a restarted bar restores what a crashed one left off', () async {
    File(state)
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(['keyboard-k380-keyboard']));
    await lock().start();
    expect(commands, [
      'eval hl.device({ name = "keyboard-k380-keyboard", enabled = true })',
    ]);
    expect(File(state).existsSync(), isFalse);
  });

  test('a refused device re-enables the ones already locked', () async {
    refuse = 'k380';
    final keyboard = lock();
    await expectLater(keyboard.lock(), throwsStateError);
    expect(commands.last, contains('at-translated-set-2-keyboard'));
    expect(commands.last, endsWith('enabled = true })'));
    expect(keyboard.until, isNull);
    expect(File(state).existsSync(), isFalse);
  });
}
