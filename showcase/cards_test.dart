import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/popups/bar_card_surface.dart';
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

    for (final card in bar.cards) {
      // The clock has two independently scrolling columns. Other cards
      // shrink to their content, including the shadow around the surface.
      final canvas = card.name == 'card-clock'
          ? card.size
          : Size(card.size.width, 1600);
      final surface = find.byType(BarCardSurface);
      await captureAdaptive(
        tester,
        card.name,
        canvas,
        (brightness) => showcaseApp(
          brightness: brightness,
          formats: formats,
          child: Align(
            alignment: .topCenter,
            child: card.build(null, const AlwaysStoppedAnimation(1)),
          ),
        ),
        whole: false,
        crops: {card.name: surface},
        verify: (tester, brightness) async {
          final scrollables = find.descendant(
            of: surface,
            matching: find.byType(Scrollable),
          );
          for (final scroll in tester.stateList<ScrollableState>(scrollables)) {
            if (scroll.position.axis == Axis.vertical) {
              expect(
                scroll.position.maxScrollExtent,
                0,
                reason: '${card.name} ($brightness) has hidden content',
              );
            }
          }
          if (card.name == 'card-media') {
            expect(find.text('Speakers'), findsOneWidget);
          } else if (card.name == 'card-weather') {
            expect(find.text('Hourly'), findsOneWidget);
          } else if (card.name == 'card-clock') {
            expect(find.text('Design sprint'), findsOneWidget);
            expect(find.text('Later'), findsOneWidget);
          }
        },
        // Palette extraction from album artwork needs real time.
        settleRounds: card.name == 'card-media' ? 20 : 6,
      );
    }
    await captureAdaptive(
      tester,
      'time-pinned',
      const Size(312, 148),
      (brightness) => showcaseApp(
        brightness: brightness,
        formats: formats,
        child: TimePinned(
          channel: const MethodChannel('showcase/time-pinned'),
          backend: bar.time,
        ),
      ),
      verify: (tester, _) async {
        expect(find.textContaining('Run', findRichText: true), findsWidgets);
      },
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
