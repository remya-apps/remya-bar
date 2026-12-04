// DRAFT: hero video, not yet in the README. The name has no `_test` suffix,
// so `fvm flutter test showcase` skips it. Render with
// `python showcase/draft/render_hero.py` (parallel parts, about 1 minute).
//
// Open issues before publishing:
// - The bar is wider than 1904 logical px and clips the sidebar pill.
// - After the dark-to-light switch, cards get a ColorScheme whose
//   brightness is still dark while its colors are light, so text that
//   branches on brightness (the resources title, metric values) keeps
//   dark-theme tones. The stills rebuild per theme and don't show it.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/notifications/notification_view.dart';
import 'package:remya_bar/features/osd/osd_slider.dart';
import 'package:remya_bar/features/settings/remya_settings_installed.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../test/helpers/popup_test_helper.dart';
import '../../test/support/fixed_formats.dart';
import '../samples.dart';
import '../showcase_bar.dart';

import '../support.dart';

const _size = Size(1920, 1080);
const _fps = 30;
const _gap = 8.0;
const _barHeight = 40.0;

/// One timeline beat: what is open, from [start] for [length] seconds.
typedef _Beat = ({String what, double start, double length});

const _open = 0.35;

/// Card opens and closes, then the panels and the OSD, then a theme change.
final _beats = <_Beat>[
  for (final (index, name) in [
    'card-resources',
    'card-clock',
    'card-media',
    'card-ai-usage',
    'card-weather',
    'card-time',
  ].indexed)
    (what: name, start: 1.0 + index * 1.9, length: 1.9),
  (what: 'osd', start: 12.6, length: 1.8),
  (what: 'sidebar', start: 14.4, length: 2.4),
  (what: 'notifications', start: 16.8, length: 2.4),
  (what: 'card-resources', start: 19.9, length: 2.4),
];

const _length = 22.6;
const _frame = Duration(microseconds: 1000000 ~/ _fps);
const _themeSwitch = 19.4;

/// 0 → 1 while opening, 1 while held, 1 → 0 while closing.
double _progress(_Beat beat, double t) {
  final local = t - beat.start;
  if (local <= 0 || local >= beat.length) return 0;
  final edge = math.min(local, beat.length - local) / _open;
  return Curves.easeOutCubic.transform(edge.clamp(0, 1));
}

/// Timeline slices, each rendered by its own test. `render_hero.py` runs them
/// in parallel processes; a plain `flutter test` runs them in sequence.
const heroParts = 8;
final _frames = (_length * _fps).round();
Directory get _partsDir => Directory('${outDir.path}/hero');
File _part(int part) => File('${_partsDir.path}/part-$part.mp4');

void main() {
  for (var part = 0; part < heroParts; part++) {
    testWidgets('hero part $part/', (tester) => _render(tester, part));
  }
  test('hero video', () async {
    final list = File('${_partsDir.path}/parts.txt')
      ..writeAsStringSync(
        [
          for (var part = 0; part < heroParts; part++)
            "file '${_part(part).absolute.path}'",
        ].join('\n'),
      );
    final video = File('${outDir.path}/hero.mp4');
    // Parts share encoder settings, so the streams join without re-encoding.
    final result = await Process.run('ffmpeg', [
      ...['-y', '-loglevel', 'error', '-f', 'concat', '-safe', '0'],
      ...['-i', list.path, '-c', 'copy', '-movflags', '+faststart'],
      video.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(video.lengthSync(), lessThan(10 * 1024 * 1024));
  });
}

Future<void> _render(WidgetTester tester, int part) async {
  await tester.runAsync(loadAiIdentity);
  final icons = await writeShowcaseArtwork(tester);
  mockShowcaseIcons(icons);
  debugRemyaSettingsInstalled = true;
  addTearDown(() => debugRemyaSettingsInstalled = null);
  final formats = await fixedFormats();
  addTearDown(formats.dispose);
  final bar = await ShowcaseBar.create(tester, createTestPopup());
  addTearDown(bar.dispose);
  tester.view.physicalSize = _size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  Map<Type, Rect> pills = {};
  Widget scene(double t) {
    final light = t >= _themeSwitch;
    final brightness = light ? Brightness.light : Brightness.dark;
    final seed = light ? const Color(0xFF2E7D6B) : null;
    double open(String what) => _beats
        .where((beat) => beat.what == what)
        .map((beat) => _progress(beat, t))
        .fold(0, math.max);
    return showcaseBoundary(
      showcaseApp(
        brightness: brightness,
        formats: formats,
        popup: bar.popup,
        seed: seed,
        child: Stack(
          children: [
            Positioned.fill(child: _Wallpaper(brightness: brightness)),
            Positioned(
              left: _gap,
              right: _gap,
              top: _gap,
              height: _barHeight,
              child: ClipRRect(
                borderRadius: .circular(_barHeight / 2),
                child: Builder(
                  builder: (context) => Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: bar.build(
                      sidebarOpen: open('sidebar') > 0,
                      notificationsOpen: open('notifications') > 0,
                    ),
                  ),
                ),
              ),
            ),
            for (final card in bar.cards)
              if (pills[card.pill] case final pill?)
                _card(card, pill, open(card.name)),
            _slide(
              open('sidebar'),
              right: true,
              child: RightSidebar(
                data: sidebarData,
                onAction: (_) async {},
                onHeight: (_) {},
              ),
            ),
            _slide(
              open('notifications'),
              right: false,
              child: NotificationCenterCard(
                data: {'notifications': notificationItems(icons), 'dnd': false},
                onAction: (_) {},
                onHeight: (_) {},
              ),
            ),
            _osd(open('osd'), t - _beats[6].start),
          ],
        ),
      ),
    );
  }

  // Lay out once to find where each card's pill sits, then let assets,
  // fonts and the artwork palette load before recording.
  await tester.pumpWidget(scene(0));
  await settle(tester, rounds: 20);
  pills = {
    for (final card in bar.cards)
      card.pill: tester.getRect(find.byType(card.pill)),
  };

  _partsDir.createSync(recursive: true);
  final first = _frames * part ~/ heroParts;
  final last = _frames * (part + 1) ~/ heroParts;
  // Pre-roll a second so implicit animations reach their single-pass state;
  // replaying from zero would cost as much as rendering, since every pump
  // rasterizes. shortcut: looping artwork may shift phase at a part boundary.
  for (var frame = math.max(0, first - _fps); frame < first; frame++) {
    await tester.pumpWidget(scene(frame / _fps), duration: _frame);
  }
  final ffmpeg = (await tester.runAsync(
    () => Process.start('ffmpeg', [
      ...['-y', '-loglevel', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba'],
      ...['-s', '${_size.width.toInt()}x${_size.height.toInt()}'],
      ...['-r', '$_fps', '-i', '-', '-c:v', 'libx264', '-pix_fmt', 'yuv420p'],
      ...['-crf', '23', '-preset', 'slow', _part(part).path],
    ]),
  ))!;
  // flutter_test draws shadows as solid outlines; restore before tear-down.
  debugDisableShadows = false;
  try {
    for (var frame = first; frame < last; frame++) {
      await tester.pumpWidget(scene(frame / _fps), duration: _frame);
      final image = await captureFrame(tester, 1);
      await tester.runAsync(() async {
        final bytes = await image.toByteData(format: .rawRgba);
        ffmpeg.stdin.add(bytes!.buffer.asUint8List());
        await ffmpeg.stdin.flush();
      });
      image.dispose();
    }
  } finally {
    debugDisableShadows = true;
  }
  final code = await tester.runAsync(() async {
    await ffmpeg.stdin.close();
    return ffmpeg.exitCode;
  });
  expect(code, 0);
  await tester.pumpWidget(const SizedBox.shrink());
}

/// A card window centred under its pill, as the runner places it.
Widget _card(ShowcaseCard card, Rect pill, double open) {
  final left = (pill.center.dx - card.size.width / 2).clamp(
    0.0,
    _size.width - card.size.width,
  );
  return Positioned(
    left: left,
    top: _gap + _barHeight,
    width: card.size.width,
    height: math.min(card.size.height, _size.height - _gap - _barHeight),
    child: open == 0
        ? const SizedBox.shrink()
        : card.build([
            (pill.left - left).round(),
            pill.width.round(),
          ], AlwaysStoppedAnimation(open)),
  );
}

/// A side panel sliding in from its screen edge.
Widget _slide(double open, {required bool right, required Widget child}) =>
    Positioned(
      top: _gap * 2 + _barHeight,
      right: right ? _gap : null,
      left: right ? null : _gap,
      width: sidebarSize.width,
      height: sidebarSize.height,
      child: open == 0
          ? const SizedBox.shrink()
          : FractionalTranslation(
              translation: Offset((1 - open) * (right ? 1 : -1), 0),
              child: Opacity(opacity: open, child: child),
            ),
    );

/// The volume OSD under the bar, sweeping up and back.
Widget _osd(double open, double local) => Positioned(
  top: _gap * 2 + _barHeight,
  left: (_size.width - osdSize.width) / 2,
  width: osdSize.width,
  height: osdSize.height,
  child: open == 0
      ? const SizedBox.shrink()
      : Opacity(
          opacity: open,
          child: Material(
            type: .transparency,
            child: OsdCapsuleSlider(
              type: .volume,
              value: (40 + 45 * math.sin(local / 1.8 * math.pi)).round(),
            ),
          ),
        ),
);

/// A generated wallpaper in the theme's colors, so no image asset is needed.
class _Wallpaper extends StatelessWidget {
  const _Wallpaper({required this.brightness});

  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = brightness == .dark;
    Widget glow(Alignment at, Color color, double radius) => Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: at,
            radius: radius,
            colors: [
              color.withValues(alpha: dark ? .55 : .45),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: .topLeft,
                end: .bottomRight,
                colors: dark
                    ? [colors.surfaceContainerLowest, colors.primaryContainer]
                    : [colors.surfaceContainerLow, colors.tertiaryContainer],
              ),
            ),
          ),
        ),
        glow(const Alignment(-.7, .6), colors.tertiary, 1.1),
        glow(const Alignment(.8, -.3), colors.primary, .9),
      ],
    );
  }
}
