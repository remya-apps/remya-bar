import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/popups/bar_card_surface.dart';
import 'package:remya_bar/features/popups/bar_detail_card.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/popups/popup_measure.dart';
import 'package:remya_ui/remya_ui.dart';

void main() {
  const body = Rect.fromLTWH(40, 12, 420, 300);

  test('neck spans the pill and joins the body with concave fillets', () {
    final path = attachedCardPath(body, 180, 140);
    expect(path.getBounds(), const Rect.fromLTRB(40, 0, 460, 312));
    expect(path.contains(const Offset(181, 1)), isTrue);
    expect(path.contains(const Offset(319, 1)), isTrue);
    expect(path.contains(const Offset(179, 1)), isFalse);
    expect(path.contains(const Offset(321, 1)), isFalse);
    expect(path.contains(const Offset(177, 9)), isTrue);
    expect(path.contains(const Offset(169, 1)), isFalse);
    expect(path.contains(body.center), isTrue);
  });

  test('fillets shrink near a corner and necks merge at window edges', () {
    for (final left in [0.0, 41.0, 74.0, 318.0, 359.0, 360.0]) {
      final path = attachedCardPath(body, left, 140);
      expect(path.contains(Offset(math.max(left, 40) + 1, 1)), isTrue);
      expect(path.contains(Offset(math.min(left + 140, 460) - 1, 1)), isTrue);
      expect(path.contains(Offset(left + 70, 13)), isTrue);
      expect(path.contains(body.center), isTrue);
      expect(path.getBounds().left, greaterThanOrEqualTo(0));
      expect(path.getBounds().right, lessThanOrEqualTo(500));
      // No fillet may escape the window above the body's rounded corners.
      expect(path.contains(const Offset(-1, 11)), isFalse);
      expect(path.contains(const Offset(501, 11)), isFalse);
    }
    final clamped = attachedCardPath(body, 74, 140);
    expect(clamped.contains(const Offset(71, 10)), isFalse);
    expect(clamped.contains(const Offset(73.5, 11.5)), isTrue);
  });

  test('a body narrower than its pill flares out of the pill edge', () {
    final path = attachedCardPath(body, 20, 480);
    // The overhanging pill keeps its own corners; the card never reaches them.
    expect(path.contains(const Offset(21, 1)), isFalse);
    expect(path.contains(const Offset(499, 1)), isFalse);
    // Concave fillets flare from the pill edge into straight body sides.
    expect(path.contains(const Offset(38, 1)), isTrue);
    expect(path.contains(const Offset(30, 1)), isFalse);
    expect(path.contains(const Offset(462, 1)), isTrue);
    expect(path.contains(const Offset(470, 1)), isFalse);
    expect(path.contains(const Offset(461, 11)), isFalse);
    expect(path.contains(const Offset(459, 44)), isTrue);
    expect(path.contains(const Offset(461, 44)), isFalse);
    expect(path.contains(body.center), isTrue);
    // The body grows at its own width instead of shrinking from the pill.
    final opening = attachedCardPath(body, 20, 480, progress: .2);
    expect(opening.getBounds().left, greaterThanOrEqualTo(body.left - 12));
    expect(opening.getBounds().right, lessThanOrEqualTo(body.right + 12));
  });

  test('a pill rounds the corners overhanging its card body', () {
    expect(attachedPillOverhangRadius(430, 420), 0);
    expect(attachedPillOverhangRadius(480, 420), 18);
    expect(attachedPillOverhangRadius(900, 340), attachedPillRadius);
    expect(attachedPillOverhangRadius(300, 420), 0);
  });

  test('body shifts under a pill clamped at a screen edge', () {
    const width = 500.0;
    expect(BarCardSurface.insetsFor(null, width), BarCardSurface.shadowInsets);
    final centered = BarCardSurface.insetsFor(
      const Rect.fromLTWH(200, 0, 50, 0),
      width,
    );
    expect(centered, BarCardSurface.shadowInsets);
    final left = BarCardSurface.insetsFor(
      const Rect.fromLTWH(24, 0, 50, 0),
      width,
    );
    expect((left.left, left.right), (24, 56));
    final right = BarCardSurface.insetsFor(
      const Rect.fromLTWH(430, 0, 60, 0),
      width,
    );
    expect((left.horizontal, right.left, right.right), (80, 70, 10));
  });

  test('a window widened for its pill keeps the body centred under it', () {
    // A 900 px pill over a card requested 420 px wide (a 340 px body).
    final insets = BarCardSurface.insetsFor(
      const Rect.fromLTWH(0, 0, 900, 0),
      900,
      bodyWidth: 340,
    );
    expect((insets.left, insets.right), (280, 280));
    // An off-centre pill still gets a body under its middle, inside the window.
    final shifted = BarCardSurface.insetsFor(
      const Rect.fromLTWH(-200, 0, 900, 0),
      900,
      bodyWidth: 340,
    );
    expect((shifted.left, shifted.right), (80, 480));
    expect(cardBodyWidth(420), 340);
  });

  test('a bottom bar moves the neck under the body', () {
    const width = 500.0;
    final top = BarCardSurface.insetsFor(
      const Rect.fromLTWH(24, 0, 50, 0),
      width,
    );
    final bottom = BarCardSurface.insetsFor(
      const Rect.fromLTWH(24, 0, 50, 0),
      width,
      bottom: true,
    );
    expect(
      (bottom.left, bottom.right, bottom.top, bottom.bottom),
      (top.left, top.right, top.bottom, top.top),
    );
  });

  testWidgets(
    'card reveal fades over content without a full-card opacity layer',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BarPopupScope(
            theme: RemyaTheme(),
            child: BarCardSurface(
              pill: Rect.fromLTWH(200, 0, 100, 0),
              emergence: AlwaysStoppedAnimation(.725),
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      final surface = find.byType(BarCardSurface);
      expect(
        find.descendant(of: surface, matching: find.byType(Opacity)),
        findsNothing,
      );
      final cover = tester.widget<DecoratedBox>(
        find.descendant(of: surface, matching: find.byType(DecoratedBox)).first,
      );
      expect(cover.position, DecorationPosition.foreground);
      expect((cover.decoration as BoxDecoration).color!.a, closeTo(.5, .001));
      expect(
        surface,
        paints
          ..rrect(color: const Color(0x66000000))
          ..path(hasMaskFilter: false),
      );
    },
  );

  testWidgets('strips outer shadow padding from descendant MediaQuery', (
    tester,
  ) async {
    late EdgeInsets childPadding;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.fromLTRB(40, 36, 44, 76),
          ),
          child: BarPopupScope(
            theme: const RemyaTheme(),
            child: Center(
              child: SizedBox(
                width: 452,
                height: 674,
                child: BarCardSurface(
                  styleVariant: .tonalSpot,
                  child: Builder(
                    builder: (context) {
                      childPadding = MediaQuery.paddingOf(context);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(childPadding, EdgeInsets.zero);
  });

  testWidgets('reduced motion applies the next body height immediately', (
    tester,
  ) async {
    Future<void> show(double height) => tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(
            child: BarCardSections(children: [SizedBox(height: height)]),
          ),
        ),
      ),
    );
    await show(80);
    final card = find.byType(BarCardSections);
    final initial = tester.getSize(card).height;
    await show(200);
    expect(tester.getSize(card).height, initial + 120);
  });

  testWidgets('a clamped card scrolls its body under a fixed header', (
    tester,
  ) async {
    double? natural;
    await tester.pumpWidget(
      MaterialApp(
        home: BarPopupScope(
          theme: const RemyaTheme(),
          child: Align(
            alignment: .topCenter,
            child: SizedBox(
              width: 500,
              height: 400,
              child: PopupMeasure(
                onHeight: (height) => natural = height,
                child: BarCardSurface(
                  pill: const Rect.fromLTWH(200, 0, 100, 0),
                  child: BarCardSections(
                    header: const Text('Title'),
                    children: [
                      for (var i = 0; i < 20; i++)
                        SizedBox(height: 60, child: Text('Row $i')),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // The window asks for the whole content, but only the body scrolls.
    expect(natural, greaterThan(1200));
    final title = tester.getTopLeft(find.text('Title'));
    final row = tester.getTopLeft(find.text('Row 0'));
    await tester.drag(find.text('Row 2'), const Offset(0, -200));
    await tester.pump();
    expect(tester.getTopLeft(find.text('Title')), title);
    expect(tester.getTopLeft(find.text('Row 0')).dy, lessThan(row.dy - 100));
  });
}
