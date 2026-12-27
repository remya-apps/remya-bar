import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/bar_pill.dart';
import '../../widgets/bar_tooltip.dart';
import '../../widgets/data_freshness.dart';
import '../popups/bar_card_surface.dart';
import '../popups/bar_popup.dart';
import 'weather_card.dart';
import 'weather_controller.dart';
import 'weather_presentation.dart';

class BarWeather extends StatelessWidget {
  const BarWeather({super.key, required this.weather});
  final WeatherController weather;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: weather,
      builder: (context, _) {
        final theme = Theme.of(context);
        final remya = BarPopupScope.themeOf(context);
        final seed = currentWeatherSeed(weather);
        final colorPill = weather.settings['color-pill'] == true;
        final colors = BarCardSurface.colors(
          theme,
          colorPill ? seed : null,
          remya.styleVariant,
          contrastLevel: remya.contrast.level,
        );
        final format = WeatherFormat(context, weather.settings);
        final current = weather.snapshot?.current;
        final location = weather.location;
        final condition = weatherCondition(
          current?.condition,
          current?.weatherCode,
        );
        final unavailable = weather.result != null && weather.snapshot == null;
        final stale = weather.snapshot != null && weather.stale;
        final temperature = current?.temperatureC == null
            ? '—°'
            : format.temperature(
                current?.temperatureC,
                withUnit: weather.settings['show-unit'] == true,
              );
        final details = [
          if (location == null)
            l10n.chooseALocation
          else if (current == null && weather.snapshot == null)
            '${location.name}: ${unavailable ? l10n.weatherUnavailable : l10n.loadingWeather}'
          else
            '${location.name}: $condition',
          if (current != null)
            l10n.temperatureFeelsLike(
              temperature: format.temperature(
                current.temperatureC,
                withUnit: true,
                precise: true,
              ),
              feelsLike: format.temperature(
                current.feelsLikeC,
                withUnit: true,
                precise: true,
              ),
            ),
          if (weather.age case final age? when stale) updatedAgo(age),
          weatherSource,
        ].join('\n');

        final content = weather.settings['pill'];
        return BarTooltip(
          message: details,
          suppressWhenCardOpen: 'weather',
          showOnFocus: true,
          child: BarPill(
            scheme: colors,
            color: colors.surfaceContainerHigh,
            padding: const .symmetric(horizontal: 7),
            semanticsLabel: l10n.weatherWithDetails(details: details),
            semanticsHint: l10n.openForecast,
            card: BarPillCard(
              kind: 'weather',
              size: const Size(420, 610),
              seedColor: seed,
              openOnTap: true,
              hoverOpens: false,
            ),
            builder: (context, state) => ExcludeSemantics(
              child: Opacity(
                opacity: stale ? staleOpacity : 1,
                child: Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    if (content != 'temperature')
                      IconTheme.merge(
                        data: IconThemeData(color: state.foreground),
                        // The glyphs fill their grid, so a 20 px glyph in the
                        // 24 px slot keeps the pill's breathing room.
                        child: SizedBox.square(
                          dimension: 24,
                          child: Center(
                            child: WeatherIcon(
                              current?.condition,
                              code: current?.weatherCode,
                              size: 20,
                              color: state.foreground,
                              statusIcon: location == null
                                  ? Icons.location_on_outlined
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    if (content != 'icon')
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 28),
                        child: Text(
                          temperature,
                          maxLines: 1,
                          softWrap: false,
                          overflow: .visible,
                          textAlign: .left,
                          style: TextStyle(
                            fontWeight: .w400,
                            fontSize: 14,
                            color: state.foreground,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
