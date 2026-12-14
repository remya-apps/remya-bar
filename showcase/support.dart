import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/bar_theme.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_ui/remya_ui.dart';

/// Committed README images.
final imagesDir = Directory('showcase/images');

/// Gitignored intermediate output (generated icons, artwork, video).
final outDir = Directory('showcase/out');

const _boundary = ValueKey('showcase');

/// Loads Inter from the system and the bundled Material icon font, so text
/// renders with real glyphs instead of the test font's boxes.
Future<void> loadShowcaseFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final inter = await Process.run('env', [
      '-u',
      'FONTCONFIG_FILE',
      'fc-match',
      '--format=%{family}\n%{file}',
      'Inter',
    ]);
    final [family, path] = (inter.stdout as String).split('\n');
    expect(family.split(','), contains('Inter'), reason: 'Install Inter');
    final bytes = ByteData.sublistView(await File(path).readAsBytes());
    await (FontLoader('Inter')..addFont(Future.value(bytes))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
          ..addFont(
            rootBundle.load(
              'packages/material_symbols_icons/lib/fonts/'
              'MaterialSymbolsRounded.ttf',
            ),
          ))
        .load();
  });
}

/// The Remya theme a scene renders with.
RemyaTheme showcaseTheme(Brightness brightness, {Color? seed}) => RemyaTheme(
  mode: brightness == .dark ? .dark : .light,
  seedColor: seed ?? RemyaTheme.defaultSeed,
);

/// Wraps [child] like a bar or popup view: themed, with fixed formats and a
/// popup scope.
Widget showcaseApp({
  required Brightness brightness,
  required RemyaFormatsController formats,
  required Widget child,
  BarPopup? popup,
  Color? seed,
}) {
  final theme = showcaseTheme(brightness, seed: seed);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: barTheme(theme.theme(brightness)),
    home: RemyaFormatsScope(
      controller: formats,
      child: BarPopupScope(theme: theme, popup: popup, child: child),
    ),
  );
}

/// Lets asset loads (SVG, images) finish on the real event loop and entry
/// animations end. Fixed pumps, because looping Lottie icons never settle.
Future<void> settle(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Renders [build] in light and dark at [size] and writes
/// `showcase/images/<name>.svg` (unless [whole] is false), plus one SVG per
/// entry of [crops] cut from the same frame at [cropArea] of the found widget.
Future<void> captureAdaptive(
  WidgetTester tester,
  String name,
  Size size,
  Widget Function(Brightness brightness) build, {
  Map<String, Finder> crops = const {},
  Rect Function(Rect found)? cropArea,
  bool whole = true,
  double pixelRatio = 2,
  int settleRounds = 6,
  Future<void> Function(WidgetTester tester, Brightness brightness)? verify,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // flutter_test draws shadows as solid outlines; the README wants real blur.
  // The test checks the flag is restored before its tear-downs run.
  debugDisableShadows = false;
  try {
    await _capture(
      tester,
      name,
      size,
      build,
      crops,
      cropArea ?? (found) => found,
      whole,
      pixelRatio,
      settleRounds,
      verify,
    );
  } finally {
    debugDisableShadows = true;
  }
}

Future<void> _capture(
  WidgetTester tester,
  String name,
  Size size,
  Widget Function(Brightness brightness) build,
  Map<String, Finder> crops,
  Rect Function(Rect found) cropArea,
  bool whole,
  double pixelRatio,
  int settleRounds,
  Future<void> Function(WidgetTester tester, Brightness brightness)? verify,
) async {
  final shots = <String, Map<Brightness, Uint8List>>{};
  final areas = <String, Rect>{};
  for (final brightness in Brightness.values) {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        // A fresh subtree per theme, so no state carries over between renders.
        child: KeyedSubtree(
          key: ValueKey(brightness),
          child: build(brightness),
        ),
      ),
    );
    await settle(tester, rounds: settleRounds);
    await verify?.call(tester, brightness);
    final regions = {
      if (whole) name: Offset.zero & size,
      for (final MapEntry(:key, :value) in crops.entries)
        key: cropArea(tester.getRect(value)).intersect(Offset.zero & size),
    };
    final frame = await captureFrame(tester, pixelRatio);
    for (final MapEntry(:key, value: rect) in regions.entries) {
      areas[key] = rect;
      (shots[key] ??= {})[brightness] = (await tester.runAsync(
        () => _png(frame, rect, pixelRatio),
      ))!;
    }
    frame.dispose();
  }
  imagesDir.createSync(recursive: true);
  for (final MapEntry(:key, value: pair) in shots.entries) {
    File('${imagesDir.path}/$key.svg').writeAsStringSync(
      adaptiveSvg(
        pair[Brightness.light]!,
        pair[Brightness.dark]!,
        areas[key]!.size,
      ),
    );
  }
}

/// The current frame of the showcase boundary at [pixelRatio].
Future<ui.Image> captureFrame(WidgetTester tester, double pixelRatio) async {
  final boundary =
      tester.renderObject(find.byKey(_boundary)) as RenderRepaintBoundary;
  return (await tester.runAsync(
    () => boundary.toImage(pixelRatio: pixelRatio),
  ))!;
}

/// Any widget that should be captured: [captureFrame] reads this boundary.
Widget showcaseBoundary(Widget child) =>
    RepaintBoundary(key: _boundary, child: child);

Future<Uint8List> _png(ui.Image frame, Rect rect, double ratio) async {
  final source = Rect.fromLTRB(
    rect.left * ratio,
    rect.top * ratio,
    rect.right * ratio,
    rect.bottom * ratio,
  );
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    frame,
    source,
    Offset.zero & source.size,
    Paint()..filterQuality = .none,
  );
  final image = await recorder.endRecording().toImage(
    source.width.round(),
    source.height.round(),
  );
  final bytes = await image.toByteData(format: .png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// One SVG holding both renders; the viewer's color scheme picks the visible
/// one. Embedded data URIs are required because SVG images cannot load files.
String adaptiveSvg(Uint8List light, Uint8List dark, Size size) {
  final w = size.width.round();
  final h = size.height.round();
  String image(String theme, Uint8List png) =>
      '<image class="$theme" width="$w" height="$h" '
      'href="data:image/png;base64,${base64Encode(png)}"/>';
  return '<svg xmlns="http://www.w3.org/2000/svg" width="$w" height="$h" '
      'viewBox="0 0 $w $h">'
      '<style>.d{display:none}@media (prefers-color-scheme:dark)'
      '{.l{display:none}.d{display:inline}}</style>'
      '${image('l', light)}${image('d', dark)}</svg>\n';
}

/// Paints a rounded app-style icon so pills and menus show artwork without
/// depending on the machine's icon theme.
Future<Uint8List> paintIcon(
  Color color,
  IconData glyph, {
  int size = 64,
  bool round = false,
  ui.ImageByteFormat format = .png,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  final bounds = Offset.zero & Size.square(s);
  canvas.drawRRect(
    RRect.fromRectAndRadius(bounds, Radius.circular(round ? s / 2 : s * .24)),
    Paint()
      ..shader = ui.Gradient.linear(bounds.topLeft, bounds.bottomRight, [
        Color.lerp(color, Colors.white, .25)!,
        color,
      ]),
  );
  final text = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(glyph.codePoint),
      style: TextStyle(
        fontFamily: glyph.fontFamily,
        fontSize: s * .6,
        color: Colors.white,
      ),
    ),
    textDirection: .ltr,
  )..layout();
  text.paint(canvas, bounds.center - text.size.center(Offset.zero));
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: format);
  image.dispose();
  return bytes!.buffer.asUint8List();
}
