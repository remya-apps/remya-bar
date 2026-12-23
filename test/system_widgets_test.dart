import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/battery/bar_battery.dart';
import 'package:remya_bar/features/battery/battery_card.dart';
import 'package:remya_bar/features/media/media_preview.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/system/system_backend.dart';
import 'package:remya_bar/widgets/bar_pill.dart';
import 'package:remya_ui/remya_ui.dart';

Widget _host(Widget child, {double scale = 1}) => BarPopupScope(
  theme: RemyaTheme(),
  child: MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: .linear(scale)),
      child: Material(child: child),
    ),
  ),
);

Finder _batteryFill() => find.descendant(
  of: find.byType(ClipRRect),
  matching: find.byType(SizedBox),
);

Color _batteryFillColor(WidgetTester tester) =>
    (tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: _batteryFill(),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration)
        .color!;

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  testWidgets('power modes share one row in a standard card body', (
    tester,
  ) async {
    // A 420 px card window has a 340 px body.
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: .topCenter,
            child: SizedBox(
              width: 340,
              child: SingleChildScrollView(
                child: BatteryCard(
                  data: const {
                    'present': true,
                    'percent': 78,
                    'power': {
                      'available': true,
                      'profile': 'balanced',
                      'profiles': ['power-saver', 'balanced', 'performance'],
                    },
                  },
                  onAction: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final rows = {
      for (final label in ['Saver', 'Balanced', 'Performance'])
        tester.getCenter(find.text(label)).dy,
    };
    expect(rows, hasLength(1));
  });

  for (final seek in [true, false]) {
    testWidgets(
      '${seek ? 'seek' : 'volume'} holds a commit until match or timeout',
      (tester) async {
        Widget host(double value) => _mediaSliders((_) {}, value: value);
        Finder slider() =>
            seek ? find.byType(Slider).first : find.byType(Slider).last;
        Slider control() => tester.widget<Slider>(slider());

        await tester.pumpWidget(host(0.2));
        control().onChanged!(0.7);
        control().onChangeEnd!(0.7);
        await tester.pump();
        expect(control().value, 0.7);
        await tester.pumpWidget(host(0.2));
        expect(control().value, 0.7);
        await tester.pumpWidget(host(0.704));
        expect(control().value, closeTo(0.704, 0.0001));
        await tester.pumpWidget(host(0.2));
        expect(control().value, 0.2);
        control().onChanged!(0.8);
        control().onChangeEnd!(0.8);
        await tester.pump(const Duration(milliseconds: 1499));
        expect(control().value, 0.8);
        await tester.pump(const Duration(milliseconds: 1));
        expect(control().value, 0.2);
      },
    );
  }

  test('battery label reads on both the fill and the track', () {
    for (final seed in const [
      Color(0xFF6750A4),
      Color(0xFF00897B),
      Color(0xFFE65100),
      Color(0xFF1565C0),
    ]) {
      for (final brightness in Brightness.values) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
        );
        for (final (low, saver) in const [
          (false, false),
          (false, true),
          (true, false),
        ]) {
          final colors = batteryColors(scheme, isLow: low, isPowerSaver: saver);
          final reason = '$seed $brightness low=$low saver=$saver';
          expect(
            _contrast(colors.label, colors.fill),
            greaterThanOrEqualTo(4.5),
            reason: reason,
          );
          expect(
            _contrast(colors.label, scheme.surfaceContainerHighest),
            greaterThanOrEqualTo(4.5),
            reason: reason,
          );
          expect(
            _contrast(colors.fill, scheme.surfaceContainerHighest),
            greaterThanOrEqualTo(1.6),
            reason: reason,
          );
        }
        // Normal, saver and low must stay apart by hue, not tone alone.
        final hues = [
          for (final (low, saver) in const [
            (false, false),
            (false, true),
            (true, false),
          ])
            Hct.fromInt(
              batteryColors(
                scheme,
                isLow: low,
                isPowerSaver: saver,
              ).fill.toARGB32(),
            ).hue,
        ];
        for (var i = 0; i < hues.length; i++) {
          for (var j = i + 1; j < hues.length; j++) {
            final gap = (hues[i] - hues[j]).abs() % 360;
            expect(math.min(gap, 360 - gap), greaterThanOrEqualTo(45));
          }
        }
      }
    }
  });

  testWidgets('battery distinguishes charging, low power, unknown and absent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        BarBattery(
          battery: const BatterySnapshot(
            name: 'BAT0',
            percent: 100,
            state: 'Charging',
          ),
        ),
        scale: 2,
      ),
    );
    final scheme = Theme.of(tester.element(find.byType(BarBattery)))
        .colorScheme;
    Color fillFor({bool low = false, bool saver = false}) =>
        batteryColors(scheme, isLow: low, isPowerSaver: saver).fill;
    Color? cardSeed() =>
        tester.widget<BarPill>(find.byType(BarPill)).card?.seedColor;

    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(_batteryFillColor(tester), fillFor());
    expect(cardSeed(), batterySeedColor(isLow: false, isPowerSaver: false));
    final track = tester.getRect(find.byType(Stack).last);
    expect(track.size, const Size(50, 24));
    expect(
      tester.getRect(_batteryFill()),
      const Rect.fromLTWH(0, 0, 50, 24).shift(track.topLeft),
    );
    expect(track.contains(tester.getCenter(find.text('100'))), isTrue);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _host(const BarBattery(level: 80, isPowerSaver: true, isCharging: false)),
    );
    expect(_batteryFillColor(tester), fillFor(saver: true));
    expect(cardSeed(), batterySeedColor(isLow: false, isPowerSaver: true));
    expect(tester.getSize(_batteryFill()).width, closeTo(50 * 0.8, 0.01));

    await tester.pumpWidget(_host(const BarBattery(level: 3)));
    // Low charge keeps a visible cap instead of a hairline.
    expect(tester.getSize(_batteryFill()).width, 6);

    await tester.pumpWidget(
      _host(
        BarBattery(
          isPowerSaver: true,
          battery: const BatterySnapshot(
            name: 'BAT0',
            percent: 20,
            state: 'Charging',
          ),
        ),
      ),
    );
    // One label in a single color, whatever the fill level.
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(_batteryFillColor(tester), fillFor(low: true));
    expect(cardSeed(), batterySeedColor(isLow: true, isPowerSaver: true));

    await tester.pumpWidget(
      _host(
        BarBattery(
          battery: const BatterySnapshot(
            name: 'BAT0',
            percent: 0,
            state: 'Not charging',
          ),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);
    expect(_batteryFill(), findsNothing);

    await tester.pumpWidget(_host(const BarBattery()));
    expect(find.text('0'), findsNothing);

    await tester.pumpWidget(
      _host(
        const BarBattery(
          battery: BatterySnapshot(name: 'BAT0', state: 'Unknown'),
        ),
      ),
    );
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'media header hides selector for one player and aligns for many',
    (tester) async {
      await tester.pumpWidget(_mediaSliders((_) {}));
      expect(find.byTooltip('Select media player'), findsNothing);
      expect(find.text('Test player'), findsNothing);

      final selected = <Map<String, Object?>>[];
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 372,
            child: MediaPreview(
              data: const {
                'players': [
                  {
                    'name': 'p1',
                    'identity': 'Player One',
                    'title': 'Track 1',
                    'status': 'Playing',
                  },
                  {
                    'name': 'p2',
                    'identity': 'Player Two',
                    'title': 'Track 2',
                    'status': 'Paused',
                  },
                ],
              },
              onAction: selected.add,
            ),
          ),
        ),
      );
      final title = tester.getRect(find.text('Now playing'));
      final selectorFinder = find.byTooltip('Select media player');
      expect(selectorFinder, findsOneWidget);
      final selector = tester.getRect(selectorFinder);
      expect(selector.center.dy, closeTo(title.center.dy, 2));
      expect(selector.left, greaterThan(title.right));

      await tester.tap(selectorFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Player Two').last);
      await tester.pumpAndSettle();
      expect(selected, [
        {'action': 'media.select', 'player': 'p2'},
      ]);
    },
  );
}

Widget _mediaSliders(
  ValueChanged<Map<String, Object?>> onAction, {
  double value = 0.2,
}) => _host(
  MediaPreview(
    data: {
      'players': [
        {
          'name': 'test',
          'identity': 'Test player',
          'title': 'Track',
          'status': 'Paused',
          'positionSeconds': value * 100,
          'lengthSeconds': 100,
          'seekToken': ':1.2/track',
        },
      ],
      'output': {'name': 'speaker', 'percent': value * 100},
    },
    onAction: onAction,
  ),
);
