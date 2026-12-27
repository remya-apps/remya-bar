import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/data_freshness.dart';
import '../settings/bar_preferences.dart';
import '../settings/bar_settings_tiles.dart';
import 'weather_controller.dart';
import 'weather_location_picker.dart';
import 'weather_presentation.dart';

class WeatherSettings extends StatelessWidget {
  const WeatherSettings({super.key});

  void _pick(BuildContext context) => unawaited(
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const .all(24),
            child: WeatherLocationPicker(
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final weather = WeatherController.instance;
    return ListenableBuilder(
      listenable: weather,
      builder: (context, _) {
        final settings = weather.settings;
        final location = weather.location;
        final busy = weather.savingSettings || !weather.ready;
        final format = WeatherFormat(context, settings);
        final followWeather = settings['appearance'] == 'weather';
        Widget toggle(
          String title,
          String key, {
          String? detail,
          bool allowed = true,
        }) => settingTile(
          title,
          detail: detail,
          control: Switch(
            value: settings[key] == true,
            onChanged: busy || !allowed
                ? null
                : (value) => weather.writeSettings({key: value}),
          ),
        );
        Widget choice<T extends Object>(
          String title,
          String key,
          Map<T, String> options, {
          String? detail,
        }) => settingTile(
          title,
          detail: detail,
          control: SettingChoice<T>(
            selected: settings[key] as T,
            choices: options,
            onSelected: busy
                ? null
                : (value) => weather.writeSettings({key: value}),
          ),
        );

        return Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            for (final error in {
              weather.settingsError,
              weather.locationError,
            }.nonNulls)
              SettingsErrorCard(
                message: error,
                actionLabel: l10n.reload,
                onRetry: weather.reload,
              ),
            SettingsGroup(
              title: l10n.weather,
              children: [
                settingTile(
                  l10n.location,
                  detail: location == null
                      ? l10n.chooseALocation
                      : [
                          location.name,
                          weatherRegion(location),
                        ].where((label) => label.isNotEmpty).join(' · '),
                  control: SettingsButton(
                    onPressed:
                        weather.locationRevision == null ||
                            weather.savingLocation
                        ? null
                        : () => _pick(context),
                    label: location == null ? l10n.addLocation : l10n.change,
                  ),
                ),
              ],
            ),
            if (weather.saved.isNotEmpty)
              SettingsGroup(
                title: l10n.savedLocations,
                children: [
                  for (final entry in weather.saved)
                    settingTile(
                      entry.name,
                      detail: [
                        if (sameWeatherLocation(location, entry)) l10n.active,
                        if (weatherRegion(entry).isNotEmpty)
                          weatherRegion(entry),
                      ].join(' · '),
                      control: Wrap(
                        spacing: 4,
                        crossAxisAlignment: .center,
                        children: [
                          if (!sameWeatherLocation(location, entry))
                            SettingsButton(
                              onPressed: weather.savingLocation
                                  ? null
                                  : () => weather.select(
                                      entry,
                                      weather.locationRevision!,
                                    ),
                              label: l10n.useLocation,
                            ),
                          IconButton(
                            tooltip: l10n.removeWithName(name: entry.name),
                            onPressed: weather.savingLocation
                                ? null
                                : () => weather.remove(entry),
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            SettingsGroup(
              title: l10n.units,
              children: [
                choice(l10n.temperature, 'temperature', {
                  'system': l10n.system,
                  'c': '°C',
                  'f': '°F',
                }, detail: l10n.temperatureUnit(unit: format.unit)),
                choice(l10n.windSpeed, 'wind', const {
                  'km/h': 'km/h',
                  'm/s': 'm/s',
                  'mph': 'mph',
                  'kn': 'kn',
                }),
                choice(l10n.precipitation, 'precipitation', const {
                  'mm': 'mm',
                  'in': 'in',
                }, detail: l10n.precipitationProbabilityIsAlwaysShownAsA),
              ],
            ),
            SettingsGroup(
              title: l10n.appearance,
              children: [
                choice(l10n.weatherAppearance, 'appearance', {
                  'weather': l10n.followWeather,
                  'app': l10n.useAppTheme,
                }),
                toggle(
                  l10n.colorTheWeatherPill,
                  'color-pill',
                  allowed: followWeather,
                ),
                choice(l10n.pillContent, 'pill', {
                  'both': l10n.iconTemperature,
                  'icon': l10n.iconOnly,
                  'temperature': l10n.temperatureOnly,
                }),
                toggle(
                  l10n.showUnitInPill,
                  'show-unit',
                  allowed: settings['pill'] != 'icon',
                ),
                choice(l10n.defaultForecast, 'forecast', {
                  'hourly': l10n.hourly,
                  'daily': l10n.n7Days,
                }),
              ],
            ),
            SettingsGroup(
              title: l10n.updates,
              children: [
                settingTile(
                  l10n.refreshInterval,
                  control: SettingChoice<int>(
                    selected: settings['interval'] as int,
                    choices: {
                      15: l10n.minutes(minutes: 15),
                      30: l10n.minutes(minutes: 30),
                      60: l10n.minutes(minutes: 60),
                    },
                    onSelected: busy
                        ? null
                        : (value) => weather.writeSettings({
                            'interval': value,
                            // Keep at least one refresh before data is stale.
                            if (!weatherStaleValid({
                              ...settings,
                              'interval': value,
                            }))
                              'stale-after': weatherChoices['stale-after']!
                                  .cast<int>()
                                  .firstWhere((minutes) => minutes > value),
                          }),
                  ),
                ),
                choice(
                  staleAfterTitle,
                  'stale-after',
                  staleAfterLabels(
                    weatherChoices['stale-after']!.cast<int>().where(
                      (minutes) => minutes > (settings['interval'] as int),
                    ),
                  ),
                  detail: staleAfterDetail,
                ),
                toggle(
                  l10n.backgroundRefresh,
                  'background',
                  detail: l10n.updateTheForecastWhileTheWeatherCard,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
