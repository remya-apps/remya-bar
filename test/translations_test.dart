import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/l10n/generated/app_localizations.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_ui/testing.dart';

void main() {
  test('every supported language has valid translations', () {
    expect(translationProblems(Directory('lib/l10n')), isEmpty);
    for (final locale in remyaSupportedLocales) {
      expect(
        lookupAppLocalizations(locale).weekdayColumns.split(' '),
        hasLength(7),
        reason: '$locale',
      );
    }
  });
}
