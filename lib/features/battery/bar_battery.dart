import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/bar_pill.dart';
import '../system/system_backend.dart';

const _width = 50.0;
const _height = 24.0;
// Fixed hues, never harmonized: the three states must stay apart under any
// primary color.
const _chargeSeed = 0xFF3FA34D;
const _saverSeed = 0xFFF2C200;
const _lowSeed = 0xFFD32F2F;

/// Seed color for the battery state. Fixed hues keep low, power saver and
/// normal distinct under any primary color, and also seed the battery card.
@visibleForTesting
Color batterySeedColor({required bool isLow, required bool isPowerSaver}) =>
    Color(
      isLow
          ? _lowSeed
          : isPowerSaver
          ? _saverSeed
          : _chargeSeed,
    );

/// Gauge colors from one tonal palette. One label tone reads on both the
/// fill and the track, so the number never changes color at the fill edge.
@visibleForTesting
({Color fill, Color label}) batteryColors(
  ColorScheme scheme, {
  required bool isLow,
  required bool isPowerSaver,
}) {
  final seed = batterySeedColor(isLow: isLow, isPowerSaver: isPowerSaver);
  final palette = TonalPalette.fromHct(Hct.fromInt(seed.toARGB32()));
  final dark = scheme.brightness == .dark;
  return (
    fill: Color(palette.get(dark ? 40 : 70)),
    label: Color(palette.get(dark ? 90 : 10)),
  );
}

Map<String, Object?> _batteryCardData(
  BatterySnapshot? battery,
  Map<String, Object?> power,
) => {
  'present': battery != null,
  'percent': battery?.percent,
  'status': battery?.state,
  'secondsRemaining': battery?.remainingSeconds,
  'powerWatts': battery?.powerWatts,
  'healthPercent': battery?.healthPercent,
  'cycleCount': battery?.cycleCount,
  'power': power,
};

class BarBattery extends StatelessWidget {
  const BarBattery({
    super.key,
    this.battery,
    this.cardSnapshot,
    this.level,
    this.isLow,
    this.isPowerSaver,
    this.isCharging,
    this.power = const {},
  });

  final BatterySnapshot? battery;
  final ValueListenable<SystemSnapshot?>? cardSnapshot;
  final int? level;
  final bool? isLow;
  final bool? isPowerSaver;
  final bool? isCharging;
  final Map<String, Object?> power;

  @override
  Widget build(BuildContext context) {
    final charge = level ?? battery?.percent?.round();
    if (charge == null) return const SizedBox.shrink();

    final charging = isCharging ?? (battery?.state == 'Charging');
    final percent = charge.clamp(0, 100);
    final low = isLow ?? (percent <= 20);
    final powerSaver = isPowerSaver ?? false;

    final scheme = Theme.of(context).colorScheme;
    final seed = batterySeedColor(isLow: low, isPowerSaver: powerSaver);
    final colors = batteryColors(scheme, isLow: low, isPowerSaver: powerSaver);
    final baseStyle =
        Theme.of(context).textTheme.labelLarge ?? const TextStyle();

    return Align(
      alignment: .center,
      widthFactor: 1,
      child: BarPill(
        // The same 4 px gap as above and below the capsule in the 32 px pill.
        padding: const .symmetric(horizontal: 4),
        card: BarPillCard(
          kind: 'battery',
          size: const Size(420, 560),
          seedColor: seed,
          data: _batteryCardData(battery, power),
          loadData: cardSnapshot == null
              ? null
              : () => _batteryCardData(
                  cardSnapshot!.value?.batteries.firstOrNull ?? battery,
                  power,
                ),
          dataChanges: cardSnapshot,
        ),
        builder: (context, state) => Center(
          widthFactor: 1,
          child: SizedBox(
            width: _width,
            height: _height,
            child: Semantics(
              label: charging
                  ? l10n.batteryCharging(percent: percent)
                  : l10n.batteryLevel(percent: percent),
              excludeSemantics: true,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: scheme.surfaceContainerHighest,
                  shape: const StadiumBorder(),
                ),
                child: Stack(
                  fit: .expand,
                  children: [
                    if (percent > 0)
                      // The fill follows the track's ends and keeps the level
                      // tracks' 4 px inner corner at its edge. A 6 px floor
                      // keeps low charge a visible cap, not a line.
                      ClipRRect(
                        borderRadius: .circular(_height / 2),
                        child: Align(
                          alignment: .centerLeft,
                          child: SizedBox(
                            width: math.max(_width * percent / 100, 6),
                            height: .infinity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.fill,
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Center(
                      child: FittedBox(
                        fit: .scaleDown,
                        child: Row(
                          mainAxisSize: .min,
                          children: [
                            if (charging)
                              // The glyph's side bearings would crowd "100".
                              Align(
                                widthFactor: 0.7,
                                child: Icon(
                                  Icons.bolt_rounded,
                                  size: 14,
                                  color: colors.label,
                                ),
                              ),
                            Text(
                              '$percent',
                              style: baseStyle.copyWith(
                                fontSize: 15,
                                height: 1,
                                fontFeatures: const [],
                                color: colors.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
