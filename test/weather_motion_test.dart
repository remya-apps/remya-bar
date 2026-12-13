import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/weather/weather_motion.dart';
import 'package:remya_bar/features/weather/weather_presentation.dart';

// Antialiased edges alone differ in up to 0.6% of the pixels; one moved drop
// changes 0.9%.
const _edges = .007;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('every pass starts and ends on the static glyph '
        '(${brightness.name})', (tester) async {
      final static = GlobalKey(), start = GlobalKey(), end = GlobalKey();
      final middle = GlobalKey();
      for (final glyph in WeatherMotionIcon.glyphs) {
        Widget motion(double pass) => WeatherMotionIcon(
          glyph: glyph,
          pass: AlwaysStoppedAnimation(pass),
          size: 96,
          color: Colors.grey,
        );
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey(glyph),
              theme: ThemeData(brightness: brightness),
              themeAnimationDuration: .zero,
              home: Row(
                children: [
                  for (final (key, child) in [
                    (
                      static,
                      WeatherIcon(
                        null,
                        glyph: glyph,
                        size: 96,
                        color: Colors.grey,
                      ),
                    ),
                    (start, motion(0)),
                    (middle, motion(.3)),
                    (end, motion(1)),
                  ])
                    RepaintBoundary(key: key, child: child),
                ],
              ),
            ),
          );
          // The SVG decodes outside the fake clock.
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
          final expected = await _pixels(static);
          expect(expected.any((byte) => byte != 0), isTrue, reason: glyph);
          expect(
            _changed(expected, await _pixels(start)),
            lessThan(_edges),
            reason: '$glyph start',
          );
          expect(
            _changed(expected, await _pixels(end)),
            lessThan(_edges),
            reason: '$glyph end',
          );
          expect(
            _changed(expected, await _pixels(middle)),
            greaterThan(_edges),
            reason: '$glyph moves',
          );
        });
      }
    });
  }
}

Future<Uint8List> _pixels(GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

/// Share of pixels that differ by more than edge antialiasing.
double _changed(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var changed = 0;
  for (var pixel = 0; pixel < a.length; pixel += 4) {
    for (var channel = 0; channel < 4; channel++) {
      if ((a[pixel + channel] - b[pixel + channel]).abs() > 48) {
        changed++;
        break;
      }
    }
  }
  return changed / (a.length / 4);
}
