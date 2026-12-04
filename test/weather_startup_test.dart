import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/weather/weather_backend.dart';
import 'package:remya_bar/features/weather/weather_controller.dart';

import 'helpers/fake_bar_settings_client.dart';

class _WeatherBackend extends WeatherBackend {
  _WeatherBackend(FakeBarSettingsClient client)
    : super(BarPreferences(client: client));

  int cachedReads = 0;
  int requests = 0;

  @override
  Future<WeatherResult> cached(WeatherLocation location) async {
    cachedReads++;
    return const WeatherResult(status: .unavailable);
  }

  @override
  Future<WeatherResult> refresh(
    WeatherLocation location, {
    bool force = false,
  }) async {
    requests++;
    return const WeatherResult(status: .unavailable, error: 'Offline');
  }
}

void main() {
  for (final background in [false, true]) {
    testWidgets(
      'startup waits for saved background=$background before a forecast request',
      (tester) async {
        final gate = Completer<void>();
        final client = FakeBarSettingsClient()
          ..blockRead = gate
          ..values['weather'] = {...weatherDefaults, 'background': background}
          ..values[barWeatherLocationKey] = {
            'name': 'Test',
            'latitude': 1.0,
            'longitude': 2.0,
          };
        final backend = _WeatherBackend(client);
        final controller = WeatherController(client, backend: backend);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        expect(backend.cachedReads, 1);
        expect(backend.requests, 0);
        gate.complete();
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        expect(backend.requests, background ? 1 : 0);
        if (!background) {
          controller.showForecast();
          await tester.pump(const Duration(milliseconds: 1));
          expect(backend.requests, 1);
          controller.hideForecast();
        }
        client.external(barWeatherLocationKey, <String, Object>{});
        await tester.pump(const Duration(milliseconds: 1));
        await client.close();
      },
    );
  }
}
