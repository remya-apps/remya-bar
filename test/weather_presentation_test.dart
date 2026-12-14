import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_bar/widgets/data_freshness.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/weather/bar_weather.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/weather/weather_backend.dart';
import 'package:remya_bar/features/weather/weather_card.dart';
import 'package:remya_bar/features/weather/weather_controller.dart';
import 'package:remya_bar/features/weather/weather_motion.dart';
import 'package:remya_bar/features/weather/weather_presentation.dart';

void main() {
  test(
    'uses location timezone through DST and formats units independently',
    () {
      final format = WeatherFormat.forLocale(const Locale('en', 'US'), {
        ...weatherDefaults,
        'wind': 'kn',
        'precipitation': 'in',
      }, clock: _clock('24h'));
      int at(String iso) => DateTime.parse(iso).millisecondsSinceEpoch ~/ 1000;
      expect(
        format.time(at('2026-03-08T06:59:00Z'), 'America/New_York'),
        '01:59',
      );
      expect(
        format.time(at('2026-03-08T07:00:00Z'), 'America/New_York'),
        '03:00',
      );
      expect(format.weekday('2026-03-08'), 'Sun');
      expect(format.temperature(40), '104°');
      expect(format.temperature(null), '—');
      expect(format.temperature(-40, withUnit: true), '-40 °F');
      expect(format.temperature(-17.8, precise: true), '0.0°');
      expect(format.wind(18.52, 45), '10 kn NE');
      expect(format.probability(0), '0%');
      expect(format.precipitation(25.4), '1.00 in');
      expect(weatherCondition(.storm, 97), 'Heavy thunderstorm');
      expect(weatherCondition(null, 255), 'Weather condition unavailable');
      expect(weatherSeed(null), isNull);
      expect(weatherIconAsset(.clearNight, 1), 'mostly-clear-night');
      expect(weatherIconAsset(.rain, 66), 'freezing-rain');
      expect(weatherIconAsset(.storm, 99), 'thunderstorm-hail');
      expect(weatherIconAsset(.snow, null), 'snow');
      expect(weatherIconAsset(null, null), 'not-available');
    },
  );

  test('forecast hours use a two-digit hour and the chosen clock format', () {
    final standard = WeatherFormat.forLocale(
      const Locale('zh', 'TW'),
      weatherDefaults,
      clock: _clock('12h'),
    );
    final military = WeatherFormat.forLocale(
      const Locale('zh', 'TW'),
      weatherDefaults,
      clock: _clock('24h'),
    );
    int utcHour(int hour) =>
        DateTime.utc(2026, 11, 21, hour).millisecondsSinceEpoch ~/ 1000;
    expect(standard.forecastHour(utcHour(16), 'Asia/Taipei'), '12 AM');
    expect(standard.forecastHour(utcHour(17), 'Asia/Taipei'), '1 AM');
    expect(standard.forecastHour(utcHour(4), 'Asia/Taipei'), '12 PM');
    expect(standard.forecastHour(utcHour(9), 'Asia/Taipei'), '5 PM');
    expect(military.forecastHour(utcHour(17), 'Asia/Taipei'), '01:00');
    expect(military.forecastHour(utcHour(9), 'Asia/Taipei'), '17:00');
  });

  testWidgets(
    'the weather pill reserves 28 pixels and lets longer temperatures grow',
    (tester) async {
      final weather = _CardWeather();
      await tester.pumpWidget(
        MaterialApp(
          home: BarPopupScope(
            theme: const RemyaTheme(),
            child: Material(
              child: Center(child: BarWeather(weather: weather)),
            ),
          ),
        ),
      );
      Finder temperature(String token) => find.text(token);
      final original = temperature('40°');
      final box = find.ancestor(
        of: original,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedBox && widget.constraints.minWidth == 28,
        ),
      );
      final originalWidth = tester.getSize(box).width;
      final text = tester.widget<Text>(original);
      expect(text.style?.fontWeight, FontWeight.w400);
      expect(text.textAlign, TextAlign.left);
      expect(text.overflow, TextOverflow.visible);
      expect(find.byType(SvgPicture), findsOneWidget);

      weather.changePill('f', true);
      await tester.pump();
      final fahrenheit = temperature('104 °F');
      expect(tester.getSize(fahrenheit).width, greaterThan(originalWidth));
      // Saved weather is dimmed instead of marked with an icon.
      expect(find.byIcon(Icons.history_rounded), findsNothing);
      expect(
        tester
            .widget<Opacity>(
              find
                  .ancestor(of: fahrenheit, matching: find.byType(Opacity))
                  .first,
            )
            .opacity,
        staleOpacity,
      );
    },
  );

  void expectSingleLine(WidgetTester tester, String value) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(value));
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: value.length),
    );
    expect(boxes.map((box) => box.top).toSet(), hasLength(1));
    expect(paragraph.didExceedMaxLines, isFalse);
  }

  testWidgets(
    'forecast switches keep the tabs anchored and interpolate height',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: 420,
                  child: WeatherCard(controller: _CardWeather()),
                ),
              ),
            ),
          ),
        ),
      );
      double height() => tester.getSize(find.byType(WeatherCard)).height;
      final tab = find.text('7 days');
      await tester.ensureVisible(tab);
      // The hero glyph loops, so the card never settles.
      await tester.pump(const Duration(seconds: 1));
      final anchor = tester.getTopLeft(tab);
      final hourly = height();
      await tester.tap(tab);
      await tester.pump();
      expect(height(), hourly);
      await tester.pump(const Duration(milliseconds: 90));
      final growing = height();
      expect(tester.getTopLeft(tab), anchor);
      await tester.pump(const Duration(seconds: 1));
      expectSingleLine(tester, '100%');
      expectSingleLine(tester, '-12°');
      final daily = height();
      expect(growing, inExclusiveRange(hourly, daily));
      await tester.tap(find.text('Hourly'));
      await tester.pump();
      expect(height(), daily);
      await tester.pump(const Duration(milliseconds: 90));
      expect(height(), inExclusiveRange(hourly, daily));
      await tester.pump(const Duration(seconds: 1));
      expect(height(), hourly);
      expect(tester.getTopLeft(tab), anchor);
    },
  );

  testWidgets(
    'hourly and daily forecasts fit large text and retain cache status',
    (tester) async {
      final weather = _CardWeather();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Material(
              child: Center(
                child: SizedBox(
                  width: 372,
                  height: 460,
                  child: SingleChildScrollView(
                    child: WeatherCard(controller: weather, onSettings: () {}),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Couldn’t refresh\nUpdated 42 min ago', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Heavy thunderstorm'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Open-Meteo'), findsNothing);
      // The forecast time lives in the pill tooltip, not in a card footer.
      expect(find.textContaining('Updated at '), findsNothing);
      expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(find.byType(SvgPicture), findsWidgets);
      final hourly = find.byWidgetPredicate(
        (widget) => widget is Scrollable && widget.axis == .horizontal,
      );
      await tester.ensureVisible(hourly);
      final position = tester.state<ScrollableState>(hourly).position;
      expect(position.pixels, 0);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: .mouse,
          position: tester.getCenter(hourly),
          scrollDelta: const Offset(0, 100),
        ),
      );
      await tester.pump();
      expect(position.pixels, 100);
      await tester.ensureVisible(find.text('7 days'));
      await tester.tap(find.text('7 days'));
      await tester.pump();
      expect(find.text('Today'), findsOneWidget);
      expectSingleLine(tester, '100%');
      expectSingleLine(tester, '-12°');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(weather.demand, 0);
    },
  );

  testWidgets('the hero loops unless motion is reduced', (tester) async {
    Widget card({required bool still}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Material(
          child: SingleChildScrollView(
            child: WeatherCard(controller: _CardWeather(), onSettings: () {}),
          ),
        ),
      ),
    );
    double pass() => tester
        .widget<WeatherMotionIcon>(find.byType(WeatherMotionIcon))
        .pass
        .value;

    await tester.pumpWidget(card(still: false));
    await tester.pump(const Duration(seconds: 1));
    expect(pass(), closeTo(.25, .01));
    await tester.pump(const Duration(seconds: 4));
    expect(pass(), closeTo(.25, .01));

    await tester.pumpWidget(card(still: true));
    await tester.pump();
    expect(pass(), 0);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(card(still: false));
    await tester.pump(const Duration(seconds: 1));
    expect(pass(), closeTo(.25, .01));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('hourly precipitation leaves out dry hours', (tester) async {
    Future<double> pump(List<double?> chances) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: SingleChildScrollView(
              child: WeatherCard(
                key: UniqueKey(),
                controller: _CardWeather(chances: chances),
                onSettings: () {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.getSize(find.byType(WeatherCard)).height;
    }

    final wet = await pump([10, 20, null, 0]);
    // Only the current conditions tile still reads 0%.
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('10%'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    // Unknown is not dry: two detail tiles and one hour.
    expect(find.text('—'), findsNWidgets(3));

    expect(await pump([0, 0.4, 0]), lessThan(wet));
    expect(find.text('0%'), findsOneWidget);
  });

  testWidgets('a long place name leaves the card title whole', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            // The test font is 1 em per glyph, wider than Inter, so the card
            // is wider than the real 420 px one.
            child: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: WeatherCard(
                  controller: _CardWeather(),
                  onSettings: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // The title keeps its natural single-line width: no wrap, no ellipsis.
    final title = tester.renderObject<RenderParagraph>(find.text('Weather'));
    expect(
      title.size.width,
      greaterThanOrEqualTo(title.getMaxIntrinsicWidth(.infinity)),
    );
    expect(tester.takeException(), isNull);
  });
}

class _CardWeather extends ChangeNotifier implements WeatherController {
  _CardWeather({this.chances = const [null]});

  /// Hourly precipitation probabilities; the last one repeats.
  final List<double?> chances;

  @override
  List<WeatherLocation> get saved => const [];
  @override
  List<WeatherLocation> get menuLocations => const [];
  @override
  final Map<WeatherLocation, WeatherResult> previews = {};
  int demand = 0;
  String _temperature = 'c';
  bool _showUnit = false;
  void changePill(String temperature, bool showUnit) {
    _temperature = temperature;
    _showUnit = showUnit;
    notifyListeners();
  }

  @override
  bool get ready => true;

  @override
  bool get enabled => true;
  @override
  void showForecast() => demand++;
  @override
  void hideForecast() => demand--;
  @override
  bool get canRefresh => true;
  @override
  bool get refreshing => false;
  @override
  bool get rateLimited => false;
  @override
  bool get stale => true;
  @override
  Duration get age => const Duration(minutes: 42);
  @override
  Map<String, Object> get settings => {
    ...weatherDefaults,
    'temperature': _temperature,
    'show-unit': _showUnit,
  };
  @override
  WeatherLocation get location => const WeatherLocation(
    name: 'Greater Taipei Metropolitan Area',
    latitude: 25,
    longitude: 121.5,
  );
  @override
  WeatherResult get result =>
      WeatherResult(status: .stale, snapshot: snapshot, error: 'Offline');
  @override
  WeatherSnapshot get snapshot {
    final now = DateTime.now().toUtc();
    final timestamp = now.millisecondsSinceEpoch ~/ 1000;
    return WeatherSnapshot(
      fetchedAt: timestamp - 2520,
      timezone: 'Asia/Taipei',
      current: WeatherCurrent(
        validAt: timestamp,
        temperatureC: 40,
        condition: .storm,
        weatherCode: 97,
        precipitationProbability: 0,
      ),
      hourly: [
        for (var hour = 1; hour <= 12; hour++)
          WeatherHour(
            validAt: timestamp + hour * 3600,
            temperatureC: 38,
            precipitationProbability: hour <= chances.length
                ? chances[hour - 1]
                : chances.last,
          ),
      ],
      daily: [
        for (var i = 0; i < 7; i++)
          WeatherDay(
            date: now
                .add(Duration(days: i, hours: 8))
                .toIso8601String()
                .split('T')
                .first,
            lowC: i == 0 ? -12 : 32,
            highC: 41,
            precipitationProbability: i == 0 ? 100 : 8,
            condition: .storm,
            weatherCode: 97,
          ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RemyaFormats _clock(String timeFormat) =>
    RemyaFormats(FormatsConfig(timeFormat: timeFormat), locale: 'en_US');
