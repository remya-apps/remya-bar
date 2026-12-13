import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/time/time_pinned.dart';
import 'package:remya_ui/remya_ui.dart';

import '../test/helpers/popup_test_helper.dart';
import '../test/support/fixed_formats.dart';
import 'samples.dart';
import 'showcase_bar.dart';

import 'support.dart';

void main() {
  testWidgets('hover cards', (tester) async {
    await tester.runAsync(loadAiIdentity);
    await writeShowcaseArtwork(tester);
    final formats = await fixedFormats();
    addTearDown(formats.dispose);
    final bar = await ShowcaseBar.create(tester, createTestPopup());
    addTearDown(bar.dispose);

    Future<void> capture(
      String name,
      Size size,
      Widget child, {
      int settleRounds = 6,
    }) => captureAdaptive(
      tester,
      name,
      size,
      (brightness) =>
          showcaseApp(brightness: brightness, formats: formats, child: child),
      settleRounds: settleRounds,
    );

    for (final card in bar.cards) {
      await capture(
        card.name,
        card.size,
        // The weather glyph loops; its static pose is the reproducible one.
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: card.name == 'card-weather'),
            child: card.build(null, const AlwaysStoppedAnimation(1)),
          ),
        ),
        // Palette extraction from album artwork needs real time.
        settleRounds: card.name == 'card-media' ? 20 : 6,
      );
    }
    expect(find.text('Design sprint'), findsOneWidget);
    await capture(
      'time-pinned',
      const Size(312, 148),
      TimePinned(
        channel: const MethodChannel('showcase/time-pinned'),
        backend: bar.time,
      ),
    );
    expect(find.textContaining('Focus', findRichText: true), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
