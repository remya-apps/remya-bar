import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:timezone/data/latest.dart' as zone_data;
import 'package:timezone/timezone.dart' as zone;

import 'weather_backend.dart';

const weatherSource = 'Weather data by Open-Meteo';

// Glyph, its largest accent and label per condition. The accent seeds the card;
// glyphs without one are drawn in the ambient colour and keep the app theme.
const _conditions = {
  WeatherCondition.clear: ('clear-day', WeatherAccent.sun, 'Clear sky'),
  WeatherCondition.partlyCloudy: (
    'partly-cloudy-day',
    WeatherAccent.sun,
    'Partly cloudy',
  ),
  WeatherCondition.cloudy: ('overcast', null, 'Cloudy'),
  WeatherCondition.fog: ('fog', null, 'Fog'),
  WeatherCondition.rain: ('rain', WeatherAccent.water, 'Rain'),
  WeatherCondition.storm: ('thunderstorm', WeatherAccent.bolt, 'Thunderstorm'),
  WeatherCondition.snow: ('snow', WeatherAccent.ice, 'Snow'),
  WeatherCondition.clearNight: (
    'clear-night',
    WeatherAccent.moon,
    'Clear night',
  ),
  WeatherCondition.partlyCloudyNight: (
    'partly-cloudy-night',
    WeatherAccent.moon,
    'Partly cloudy night',
  ),
};

Color? weatherSeed(WeatherCondition? condition) =>
    _conditions[condition]?.$2?.dark;

String weatherCondition(WeatherCondition? condition, int? code) =>
    switch (code) {
      48 => 'Rime fog',
      51 => 'Light drizzle',
      53 => 'Drizzle',
      55 => 'Heavy drizzle',
      56 => 'Light freezing drizzle',
      57 => 'Heavy freezing drizzle',
      61 => 'Light rain',
      65 => 'Heavy rain',
      66 => 'Light freezing rain',
      67 => 'Heavy freezing rain',
      71 => 'Light snow',
      75 => 'Heavy snow',
      77 => 'Snow grains',
      80 => 'Light rain showers',
      81 => 'Rain showers',
      82 => 'Heavy rain showers',
      85 => 'Light snow showers',
      86 => 'Heavy snow showers',
      97 => 'Heavy thunderstorm',
      96 || 99 => 'Thunderstorm with hail',
      _ => _conditions[condition]?.$3 ?? 'Weather condition unavailable',
    };

/// The bundled glyph for an Open-Meteo weather code, falling back to the
/// broad [condition] when the code is missing.
String weatherIconAsset(WeatherCondition? condition, int? code) {
  final night = condition == .clearNight || condition == .partlyCloudyNight;
  return switch (code) {
    0 => night ? 'clear-night' : 'clear-day',
    1 => night ? 'mostly-clear-night' : 'mostly-clear-day',
    2 => night ? 'partly-cloudy-night' : 'partly-cloudy-day',
    3 => 'overcast',
    45 || 48 => 'fog',
    51 || 53 || 55 => 'drizzle',
    56 || 57 || 66 || 67 => 'freezing-rain',
    61 || 80 => 'rain-light',
    63 || 81 => 'rain',
    65 || 82 => 'rain-heavy',
    71 || 85 => 'snow-light',
    73 => 'snow',
    75 || 86 => 'snow-heavy',
    77 => 'snow-grains',
    95 || 97 => 'thunderstorm',
    96 || 99 => 'thunderstorm-hail',
    _ => _conditions[condition]?.$1 ?? 'not-available',
  };
}

/// A two-tone weather glyph: structure follows the ambient icon colour and the
/// sun, moon, water, ice and bolt accents keep their own hue per brightness.
class WeatherIcon extends StatelessWidget {
  const WeatherIcon(
    this.condition, {
    super.key,
    this.code,
    required this.size,
    this.statusIcon,
    this.glyph,
    this.color,
  });

  final WeatherCondition? condition;
  final int? code;
  final double size;
  final IconData? statusIcon;

  /// A non-condition glyph such as `humidity` or `sunset`.
  final String? glyph;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (glyph == null &&
        statusIcon != null &&
        condition == null &&
        code == null) {
      return ExcludeSemantics(
        child: Icon(statusIcon, size: size * .83, color: color),
      );
    }
    final light = Theme.of(context).brightness == .light;
    return ExcludeSemantics(
      child: SvgPicture.asset(
        'assets/icons/weather/${glyph ?? weatherIconAsset(condition, code)}.svg',
        width: size,
        height: size,
        theme: SvgTheme(
          currentColor: color ?? IconTheme.of(context).color ?? Colors.black,
        ),
        colorMapper: light ? const _LightAccents() : null,
      ),
    );
  }
}

/// The accent hues of the weather glyphs. The SVGs carry the dark-theme tones;
/// light themes need deeper ones.
enum WeatherAccent {
  sun(Color(0xFFFFB230), Color(0xFF9C6700)),
  moon(Color(0xFFC6C1F5), Color(0xFF6A6594)),
  water(Color(0xFF9AC3FF), Color(0xFF006CC1)),
  ice(Color(0xFF81D4DC), Color(0xFF11767E)),
  bolt(Color(0xFFFCD000), Color(0xFF887000));

  const WeatherAccent(this.dark, this.light);
  final Color dark;
  final Color light;

  Color resolve(Brightness brightness) => brightness == .light ? light : dark;
}

class _LightAccents extends ColorMapper {
  const _LightAccents();

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) =>
      WeatherAccent.values
          .where((accent) => accent.dark == color)
          .firstOrNull
          ?.light ??
      color;
}

final _zoneReady = (() {
  zone_data.initializeTimeZones();
  return true;
})();
final _datesReady = initializeDateFormatting();

class WeatherFormat {
  WeatherFormat(BuildContext context, Map<String, Object> settings)
    : this.forLocale(
        View.of(context).platformDispatcher.locale,
        settings,
        clock: RemyaFormats.of(context),
      );

  WeatherFormat.forLocale(Locale locale, this.settings, {required this.clock})
    : locale = Intl.canonicalizedLocale(locale.toLanguageTag()),
      fahrenheit =
          settings['temperature'] == 'f' ||
          (settings['temperature'] == 'system' &&
              const {
                'US',
                'BS',
                'BZ',
                'KY',
                'PW',
                'FM',
                'MH',
              }.contains(locale.countryCode));

  final String locale;
  final Map<String, Object> settings;
  final RemyaFormats clock;
  final bool fahrenheit;

  String get unit => fahrenheit ? '°F' : '°C';
  String get spokenUnit =>
      fahrenheit ? 'degrees Fahrenheit' : 'degrees Celsius';

  String number(num value, {bool precise = false}) => NumberFormat(
    precise ? '0.0' : '0',
    locale,
  ).format(precise ? (value * 10).round() / 10 : value.round());

  String temperature(
    double? celsius, {
    bool withUnit = false,
    bool precise = false,
  }) {
    if (celsius == null) return '—';
    final value = fahrenheit ? celsius * 9 / 5 + 32 : celsius;
    final formatted = number(value, precise: precise);
    return withUnit ? '$formatted $unit' : '$formatted°';
  }

  String probability(double? value) =>
      value == null ? '—' : '${number(value)}%';

  String precipitation(double? mm) {
    if (mm == null) return '—';
    final inches = settings['precipitation'] == 'in';
    final value = inches ? mm / 25.4 : mm;
    return "${NumberFormat(inches ? '0.00' : '0.0', locale).format(value)} ${inches ? 'in' : 'mm'}";
  }

  String wind(double? kmh, double? direction) {
    if (kmh == null) return '—';
    final unit = settings['wind'] as String;
    final multiplier = switch (unit) {
      'm/s' => 1 / 3.6,
      'mph' => 1 / 1.609344,
      'kn' => 1 / 1.852,
      _ => 1.0,
    };
    final bearing = direction == null ? '' : ' ${compass(direction)}';
    return '${number(kmh * multiplier)} $unit$bearing';
  }

  /// The eight-point compass name of a wind direction in degrees.
  String compass(double direction) => const [
    'N',
    'NE',
    'E',
    'SE',
    'S',
    'SW',
    'W',
    'NW',
  ][(direction / 45).round() % 8];

  DateTime localDateTime(int seconds, String timezone) {
    final utc = DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000,
      isUtc: true,
    );
    try {
      if (_zoneReady) {
        return zone.TZDateTime.from(utc, zone.getLocation(timezone));
      }
    } on zone.LocationNotFoundException {
      return utc;
    }
    return utc;
  }

  String time(int seconds, String timezone) =>
      clock.time(localDateTime(seconds, timezone));

  String forecastHour(int seconds, String timezone) =>
      clock.hour(localDateTime(seconds, timezone));

  String weekday(String date) =>
      _dateFormat('EEE').format(DateTime.parse(date));

  DateFormat _dateFormat(String pattern) {
    // This initializer installs bundled data synchronously.
    unawaited(_datesReady);
    return DateFormat(null, locale).addPattern(pattern);
  }
}
