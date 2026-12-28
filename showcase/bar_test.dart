import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';
import 'package:remya_bar/widgets/bar_groups_layout.dart';
import 'package:remya_ui/ai_identity.dart';

import '../test/helpers/popup_test_helper.dart';
import '../test/support/fixed_formats.dart';
import 'samples.dart';
import 'showcase_bar.dart';

import 'support.dart';

void main() {
  testWidgets('bar and pills', (tester) async {
    await tester.runAsync(loadAiIdentity);
    await loadShowcaseFonts(tester);
    mockShowcaseIcons(await writeShowcaseArtwork(tester));
    final formats = await fixedFormats();
    addTearDown(formats.dispose);
    final bar = await ShowcaseBar.create(tester, createTestPopup());
    addTearDown(bar.dispose);

    // Wide enough for every pill; a 1920 canvas clips the right group.
    const size = Size(2560, 56);
    Widget scene(Brightness brightness, {required bool surface}) => showcaseApp(
      brightness: brightness,
      formats: formats,
      popup: bar.popup,
      child: Center(
        child: SizedBox(
          height: 40,
          child: ClipRRect(
            borderRadius: .circular(20),
            child: Builder(
              builder: (context) => Theme(
                data: surface
                    ? Theme.of(context)
                    : Theme.of(
                        context,
                      ).copyWith(scaffoldBackgroundColor: Colors.transparent),
                child: Material(type: .transparency, child: bar.build()),
              ),
            ),
          ),
        ),
      ),
    );

    await captureAdaptive(
      tester,
      'bar',
      size,
      (brightness) => scene(brightness, surface: true),
      verify: (tester, _) async {
        expect(find.text('README.md'), findsOneWidget);
        expect(find.text('Northern Lights'), findsWidgets);
        // The last pill must not be clipped by the bar's right end.
        final barRight = tester.getRect(find.byType(ClipRRect).first).right;
        expect(
          tester.getRect(find.byType(BarSidebarButton)).right,
          lessThanOrEqualTo(barRight),
        );
      },
    );
    // Each pill group alone on a transparent background, whole, since pills
    // in a group share spacing and read as one unit.
    final band = tester.getRect(find.byType(ClipRRect).first);
    final groups = find.byType(BarGroupPresence);
    await captureAdaptive(
      tester,
      'groups',
      size,
      (brightness) => scene(brightness, surface: false),
      whole: false,
      cropArea: (found) =>
          Rect.fromLTRB(found.left - 4, band.top, found.right + 4, band.bottom),
      crops: {
        for (final (index, name) in [
          'status',
          'workspaces',
          'time',
          'system',
        ].indexed)
          'group-$name': groups.at(index),
      },
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
