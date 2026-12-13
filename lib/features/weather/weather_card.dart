import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../widgets/bar_setup_prompt.dart';
import '../../widgets/data_freshness.dart';
import '../popups/bar_card_surface.dart';

import '../settings/bar_settings_entry.dart';
import 'weather_backend.dart';
import 'weather_controller.dart';
import 'weather_location_menu.dart';
import 'weather_location_picker.dart';
import 'weather_motion.dart';
import 'weather_presentation.dart';

part 'weather_forecast.dart';

class WeatherCard extends StatefulWidget {
  const WeatherCard({super.key, this.onSettings, this.controller});
  final VoidCallback? onSettings;
  final WeatherController? controller;

  @override
  State<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends State<WeatherCard> {
  late final _weather = widget.controller ?? WeatherController.instance;
  bool? _daily;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _weather.showForecast();
  }

  @override
  void dispose() {
    _weather.hideForecast();
    super.dispose();
  }

  void _pick(bool value) => setState(() => _picking = value);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _weather,
    builder: (context, _) {
      if (_picking) {
        return WeatherLocationPicker(
          controller: _weather,
          onClose: () => _pick(false),
        );
      }
      final format = WeatherFormat(context, _weather.settings);
      final snapshot = _weather.snapshot;
      final daily = _daily ?? (_weather.settings['forecast'] == 'daily');
      return _body(context, snapshot, format, daily);
    },
  );

  Widget _body(
    BuildContext context,
    WeatherSnapshot? snapshot,
    WeatherFormat format,
    bool daily,
  ) {
    final location = _weather.location;
    final current = snapshot?.current;
    final age = _weather.age;
    final currentOld =
        current != null &&
        DateTime.now().millisecondsSinceEpoch ~/ 1000 - current.validAt >
            6 * 3600;
    final stale = snapshot != null && _weather.stale;
    final unavailable = _weather.result != null && snapshot == null;
    final today = snapshot == null
        ? ''
        : _dateLabel(
            format.localDateTime(
              DateTime.now().millisecondsSinceEpoch ~/ 1000,
              snapshot.timezone,
            ),
          );
    final todayWeather = snapshot?.daily
        .where((day) => day.date == today)
        .firstOrNull;
    final retry = _weather.canRefresh
        ? () => _weather.refresh(manual: true)
        : null;
    return BarCardSections(
      header: _WeatherHeader(
        location: location == null
            ? null
            : WeatherLocationMenu(
                weather: _weather,
                format: format,
                onAdd: () => _pick(true),
              ),
        refresh: location == null ? null : retry,
        busy: _weather.refreshing,
        settings:
            widget.onSettings ??
            () => unawaited(openBarSettings(page: 'weather')),
      ),
      children: [
        if (stale)
          BarStatusBanner(
            message: _weather.rateLimited
                ? 'Updates paused'
                : _weather.result?.error != null
                ? 'Couldn’t refresh'
                : 'Showing saved weather',
            detail: age == null ? null : updatedAgo(age),
            icon: Icons.cloud_off_rounded,
            action: 'Retry',
            onAction: retry,
          ),
        if (snapshot == null)
          if (location == null)
            BarSetupPrompt(
              icon: Icons.location_on_outlined,
              title: 'Choose a location',
              detail: 'Search by city or postal code.',
              action: 'Add location',
              actionIcon: Icons.add_rounded,
              onAction: () => _pick(true),
            )
          else if (unavailable)
            BarSetupPrompt(
              leading: WeatherIcon(
                null,
                glyph: 'not-available',
                size: 40,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              title: _weather.rateLimited
                  ? 'Updates paused'
                  : 'Weather unavailable',
              detail: _weather.rateLimited
                  ? 'Try again later.'
                  : 'Check your connection and try again.',
              action: 'Retry',
              tonal: true,
              onAction: retry,
            )
          else
            const _WeatherLoading()
        else ...[
          _WeatherHero(
            current: current,
            day: todayWeather,
            format: format,
            lastConditions: currentOld,
          ),
          _WeatherMetrics(current: current, format: format),
          _ForecastTabs(
            daily: daily,
            onChange: (value) => setState(() => _daily = value),
          ),
          if (daily)
            _DailyForecast(
              days: snapshot.daily,
              today: today,
              current: current?.temperatureC,
              format: format,
            )
          else
            _HourlyForecast(
              key: ValueKey(location),
              snapshot: snapshot,
              format: format,
              lastConditions: currentOld,
            ),
        ],
      ],
    );
  }
}

Color? currentWeatherSeed(WeatherController weather) =>
    weather.settings['appearance'] == 'weather'
    ? weatherSeed(weather.snapshot?.current?.condition)
    : null;

String _dateLabel(DateTime local) =>
    '${local.year.toString().padLeft(4, '0')}'
    '-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';

class _WeatherHeader extends StatelessWidget {
  const _WeatherHeader({
    this.location,
    this.refresh,
    required this.busy,
    required this.settings,
  });
  final Widget? location;
  final VoidCallback? refresh;
  final bool busy;
  final VoidCallback settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Room the title must leave: the 40 px actions, the 6 px gaps and the
    // location button's arrow and padding (42 px with an empty name).
    final reserved = location == null ? 52.0 : 140.0;
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        spacing: 6,
        children: [
          // The title keeps its whole line unless even an empty place name
          // would not fit; a long place name ellipsizes first.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, constraints.maxWidth - reserved),
            ),
            child: Text(
              'Weather',
              maxLines: 1,
              overflow: .ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: .bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: .centerRight,
              child: location ?? const SizedBox.shrink(),
            ),
          ),
          if (location != null)
            IconButton.filledTonal(
              tooltip: busy ? 'Refreshing' : 'Refresh',
              style: _actionStyle,
              onPressed: busy ? null : refresh,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 20),
            ),
          IconButton.filledTonal(
            tooltip: 'Settings',
            style: _actionStyle,
            onPressed: settings,
            icon: const Icon(Icons.settings_outlined, size: 20),
          ),
        ],
      ),
    );
  }

  static final _actionStyle = IconButton.styleFrom(
    fixedSize: const Size.square(40),
    minimumSize: const Size.square(40),
    tapTargetSize: .shrinkWrap,
  );
}

/// A weather glyph on an MD3E cookie, as in the hero and the loading state.
class _Cookie extends StatelessWidget {
  const _Cookie({required this.size, required this.color, required this.child});
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: color,
        shape: MaterialShapeBorder(shape: MaterialShapes.cookie12Sided),
      ),
      child: Center(child: child),
    ),
  );
}

class _WeatherLoading extends StatefulWidget {
  const _WeatherLoading();

  @override
  State<_WeatherLoading> createState() => _WeatherLoadingState();
}

class _WeatherLoadingState extends State<_WeatherLoading>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      label: 'Loading weather',
      excludeSemantics: true,
      child: Padding(
        padding: const .symmetric(vertical: 32),
        child: Column(
          spacing: 16,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: .circle,
              ),
              child: Padding(
                padding: const .all(8),
                child: RotationTransition(
                  turns: _spin,
                  child: _Cookie(
                    size: 32,
                    color: colors.onPrimaryContainer,
                    child: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            Text(
              'Loading weather',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeatherHero extends StatefulWidget {
  const _WeatherHero({
    required this.current,
    required this.day,
    required this.format,
    required this.lastConditions,
  });
  final WeatherCurrent? current;
  final WeatherDay? day;
  final WeatherFormat format;
  final bool lastConditions;

  String get glyph =>
      weatherIconAsset(current?.condition, current?.weatherCode);

  @override
  State<_WeatherHero> createState() => _WeatherHeroState();
}

class _WeatherHeroState extends State<_WeatherHero>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: weatherMotionPass,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 0;
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _WeatherHero(:current, :day, :format, :lastConditions, :glyph) =
        widget;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final condition = weatherCondition(
      current?.condition,
      current?.weatherCode,
    );
    final temperature = format.temperature(current?.temperatureC);
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onPrimaryContainer,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: .circular(28),
      ),
      child: Padding(
        padding: const .fromLTRB(24, 20, 20, 20),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  if (lastConditions) Text('Last conditions', style: small),
                  Semantics(
                    label: temperature == '—'
                        ? 'Temperature unavailable'
                        : '${temperature.replaceAll('°', '')} ${format.spokenUnit}',
                    excludeSemantics: true,
                    child: Text(
                      temperature,
                      style: theme.textTheme.displayLarge?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: .w400,
                        fontSize: 64,
                        height: 1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    condition,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    children: [
                      Text(
                        'Feels like ${format.temperature(current?.feelsLikeC)}',
                        style: small,
                      ),
                      Semantics(
                        label:
                            'High ${format.temperature(day?.highC)}, low ${format.temperature(day?.lowC)}',
                        excludeSemantics: true,
                        child: Text(
                          'H ${format.temperature(day?.highC)}   L ${format.temperature(day?.lowC)}',
                          style: small,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _Cookie(
              size: 96,
              color: colors.surfaceContainerLowest,
              child: WeatherMotionIcon.glyphs.contains(glyph)
                  ? WeatherMotionIcon(
                      glyph: glyph,
                      pass: _motion,
                      size: 56,
                      color: colors.onSurface,
                    )
                  : WeatherIcon(
                      null,
                      glyph: glyph,
                      size: 56,
                      color: colors.onSurface,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeatherMetrics extends StatelessWidget {
  const _WeatherMetrics({required this.current, required this.format});
  final WeatherCurrent? current;
  final WeatherFormat format;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final direction = current?.windDirection;
      final tiles = [
        _Metric(
          glyph: 'wind',
          value: format.wind(current?.windKmh, null),
          label: 'Wind',
          direction: direction,
          spoken:
              'Wind, ${current?.windKmh == null ? 'unavailable' : format.wind(current?.windKmh, direction)}',
          compass: direction == null ? null : format.compass(direction),
        ),
        _Metric(
          glyph: 'humidity',
          value: format.probability(current?.humidityPercent),
          label: 'Humidity',
        ),
        _Metric(
          glyph: 'rain-chance',
          value: format.probability(current?.precipitationProbability),
          label: 'Precipitation',
          spoken:
              'Precipitation probability, ${format.probability(current?.precipitationProbability)}',
        ),
      ];
      const gap = 8.0;
      final wide =
          constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) >=
          345;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final tile in tiles)
            SizedBox(
              width: wide
                  ? (constraints.maxWidth - 2 * gap) / 3
                  : constraints.maxWidth,
              child: tile,
            ),
        ],
      );
    },
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.glyph,
    required this.value,
    required this.label,
    this.direction,
    this.compass,
    this.spoken,
  });
  final String glyph;
  final String value;
  final String label;
  final double? direction;
  final String? compass;
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Semantics(
      label: spoken ?? '$label, ${value == '—' ? 'unavailable' : value}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: .circular(20),
          color: colors.surfaceContainerHigh,
        ),
        child: Padding(
          padding: const .all(16),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              WeatherIcon(
                null,
                glyph: glyph,
                size: 20,
                color: colors.onSurface,
              ),
              const SizedBox(height: 8),
              Text(value, style: theme.textTheme.titleLarge),
              Wrap(
                spacing: 4,
                crossAxisAlignment: .center,
                children: [
                  Text(label, style: caption),
                  if (direction case final degrees?) ...[
                    const SizedBox(width: 2),
                    // The glyph points north; wind blows away from [degrees].
                    Transform.rotate(
                      angle: (degrees + 180) * math.pi / 180,
                      child: WeatherIcon(
                        null,
                        glyph: 'wind-direction',
                        size: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(compass!, style: caption),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
