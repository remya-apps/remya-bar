import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../l10n/l10n.dart';
import '../popups/bar_card_surface.dart';

import '../settings/remya_settings_installed.dart';

import '../../widgets/percent_text.dart';
import '../../widgets/wave_progress.dart';

class BatteryCard extends StatelessWidget {
  const BatteryCard({super.key, required this.data, required this.onAction});

  final Map<String, Object?> data;
  final ValueChanged<Map<String, Object?>> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final power = data['power'] is Map ? data['power'] as Map : const {};
    final watts = _number(data['powerWatts']);
    final health = _number(data['healthPercent']);
    final cycles = data['cycleCount'];
    final present = data['present'];
    return BarCardSections(
      header: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              l10n.battery,
              style: theme.textTheme.headlineSmall?.copyWith(
                height: 1.25,
                fontWeight: .bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          if (remyaSettingsInstalled())
            IconButton.filledTonal(
              tooltip: l10n.powerSettings,
              onPressed: data['pending'] == true
                  ? null
                  : () => onAction(const {'action': 'battery.settings'}),
              icon: const Icon(Icons.settings_outlined),
            ),
        ],
      ),
      children: [
        if (data['error'] case final String error)
          Text(
            error,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        if (present == true) ...[
          _BatteryHero(data: data, onBattery: power['onBattery']),
          Row(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Expanded(
                child: _Stat(
                  data['status'] == 'Charging'
                      ? l10n.chargeRate
                      : l10n.drawLabel,
                  watts == null ? '—' : '${watts.toStringAsFixed(1)} W',
                ),
              ),
              Expanded(
                child: _Stat(
                  l10n.health,
                  health == null ? '—' : '${health.round()}%',
                  percent: health?.round(),
                ),
              ),
              Expanded(
                child: _Stat(
                  l10n.cycles,
                  cycles is int && cycles >= 0 ? '$cycles' : '—',
                ),
              ),
            ],
          ),
        ] else
          Text(
            present == false
                ? l10n.noBatteryDetected
                : l10n.batteryDataUnavailable,
          ),
        _PowerControls(
          power: power,
          pending: data['pending'] == true,
          onAction: onAction,
        ),
      ],
    );
  }
}

class _BatteryHero extends StatelessWidget {
  const _BatteryHero({required this.data, required this.onBattery});

  final Map<String, Object?> data;
  final Object? onBattery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rawPercent = _number(data['percent']);
    final percent = rawPercent != null && rawPercent <= 100 ? rawPercent : null;
    final status = data['status'];
    final charging = status == 'Charging';
    final label = switch (status) {
      'Charging' => l10n.charging,
      'Discharging' => l10n.onBattery,
      'Full' => l10n.fullyCharged,
      _ when onBattery == false => l10n.pluggedIn,
      _ when onBattery == true => l10n.onBattery,
      'Not charging' => l10n.notCharging,
      _ => l10n.statusUnavailable,
    };
    final seconds = _number(data['secondsRemaining']);
    final estimate =
        seconds != null &&
            seconds >= 1 &&
            seconds <= 365 * Duration.secondsPerDay &&
            (charging || status == 'Discharging')
        ? Duration(seconds: seconds.round())
        : null;
    final finish = estimate == null
        ? null
        : RemyaFormats.of(context).time(DateTime.now().add(estimate));
    final big = theme.textTheme.displayLargeEmphasized?.copyWith(
      color: colors.onPrimaryContainer,
      fontSize: 64,
      height: 68 / 64,
      letterSpacing: -1.28,
    );
    final charge = percent == null
        ? Text('—', style: big)
        : PercentText('${percent.round()}', style: big);
    final details = Column(
      crossAxisAlignment: .end,
      spacing: 8,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: .circular(999),
          ),
          child: Padding(
            padding: const .fromLTRB(8, 4, 12, 4),
            child: Row(
              mainAxisSize: .min,
              spacing: 4,
              children: [
                Image.asset(
                  'assets/icons/battery-card-status.png',
                  width: 16,
                  height: 16,
                  color: colors.onPrimary,
                ),
                Flexible(
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 12,
                      height: 1.25,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (estimate != null) ...[
          Text(
            charging
                ? l10n.timeToFull(time: _durationLabel(estimate))
                : l10n.timeLeft(time: _durationLabel(estimate)),
            textAlign: .end,
            style: theme.textTheme.bodyLargeEmphasized?.copyWith(
              color: colors.onPrimaryContainer,
              height: 1.25,
            ),
          ),
          Text(
            l10n.untilAbout(finish: '$finish'),
            textAlign: .end,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onPrimaryContainer.withValues(alpha: .8),
              fontSize: 12,
              height: 1.25,
            ),
          ),
        ],
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: .circular(28),
      ),
      child: Padding(
        padding: const .all(20),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            LayoutBuilder(
              builder: (context, constraints) =>
                  constraints.maxWidth /
                          MediaQuery.textScalerOf(context).scale(1) <
                      230
                  ? Column(
                      crossAxisAlignment: .start,
                      spacing: 8,
                      children: [charge, details],
                    )
                  : Row(
                      mainAxisAlignment: .spaceBetween,
                      spacing: 12,
                      children: [
                        charge,
                        Flexible(child: details),
                      ],
                    ),
            ),
            if (percent != null)
              SizedBox(
                height: 14,
                child: CustomPaint(
                  painter: WaveProgressPainter(
                    fraction: percent / 100,
                    active: colors.primary,
                    track: colors.surfaceContainerLowest,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.percent});

  final String label;
  final String value;
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valueStyle = theme.textTheme.titleLargeEmphasized?.copyWith(
      fontSize: 20,
      height: 1.25,
      color: theme.colorScheme.onSurface,
    );
    return _BatteryTile(
      padding: const .symmetric(horizontal: 16, vertical: 12),
      child: _BatteryLabel(
        label: label,
        value: value,
        valueWidget: percent == null
            ? null
            : PercentText('$percent', style: valueStyle),
        valueStyle: valueStyle,
      ),
    );
  }
}

class _PowerControls extends StatelessWidget {
  const _PowerControls({
    required this.power,
    required this.pending,
    required this.onAction,
  });

  final Map power;
  final bool pending;
  final ValueChanged<Map<String, Object?>> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final threshold = power['threshold'];
    final available = power['available'] == true;
    final conflict = power['conflict'] == true;
    final editable = available && !conflict && !pending;
    final profiles = power['profiles'];
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Column(
          crossAxisAlignment: .stretch,
          children: [
            Text(
              l10n.powerMode,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 14,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 4),
            _PowerModes(
              selected: power['profile'],
              available: editable && profiles is List
                  ? profiles.whereType<String>().toSet()
                  : const {},
              onAction: onAction,
            ),
            if (conflict || !available)
              Text(
                conflict
                    ? l10n.reviewThePowerConfigurationInSettings
                    : l10n.powerControlsUnavailable,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
        _BatteryTile(
          padding: const .fromLTRB(16, 6, 12, 6),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Padding(
                  padding: const .symmetric(vertical: 6),
                  child: _BatteryLabel(
                    label: switch (threshold) {
                      0 => l10n.off,
                      100 => l10n.alwaysOn,
                      final int value when value > 0 => l10n.turnsOnAt(
                        percent: '$value%',
                      ),
                      _ => l10n.unavailable,
                    },
                    labelPercent:
                        threshold is int && threshold > 0 && threshold < 100
                        ? threshold
                        : null,
                    value: l10n.autoBatterySaver,
                    valueStyle: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontSize: 16,
                      height: 1.25,
                    ),
                    valueFirst: true,
                  ),
                ),
              ),
              Semantics(
                label: l10n.autoBatterySaver,
                child: Switch(
                  value: threshold is int && threshold > 0,
                  thumbIcon: .resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? const Icon(Icons.check, size: 16)
                        : null,
                  ),
                  onChanged: editable && threshold is int
                      ? (value) => onAction({
                          'action': 'battery.autoSaver',
                          'value': value,
                        })
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PowerModes extends StatelessWidget {
  const _PowerModes({
    required this.selected,
    required this.available,
    required this.onAction,
  });

  static Map<String, (String, IconData)> get modes => {
    'power-saver': (l10n.saver, Icons.energy_savings_leaf_rounded),
    'balanced': (l10n.balanced, Icons.balance_rounded),
    'performance': (l10n.batteryPerformanceShort, Icons.speed_rounded),
  };

  final Object? selected;
  final Set<String> available;
  final ValueChanged<Map<String, Object?>> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
            280;
        final buttons = [
          for (final mode in modes.entries)
            Semantics(
              selected: selected == mode.key,
              child: FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: selected == mode.key
                      ? colors.primary
                      : colors.surfaceContainerHigh,
                  foregroundColor: selected == mode.key
                      ? colors.onPrimary
                      : colors.onSurfaceVariant,
                  disabledBackgroundColor: selected == mode.key
                      ? colors.onSurface.withValues(alpha: .20)
                      : null,
                  minimumSize: const Size(0, 40),
                  visualDensity: .standard,
                  textStyle: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(fontSize: 14, height: 1.25),
                  padding: const .symmetric(horizontal: 4),
                  shape: RoundedRectangleBorder(
                    borderRadius: selected == mode.key || stacked
                        ? .circular(20)
                        : .horizontal(
                            left: Radius.circular(
                              mode.key == 'power-saver' ? 20 : 8,
                            ),
                            right: Radius.circular(
                              mode.key == 'performance' ? 20 : 8,
                            ),
                          ),
                  ),
                ),
                onPressed: !available.contains(mode.key)
                    ? null
                    : () {
                        if (selected != mode.key) {
                          onAction({
                            'action': 'battery.profile',
                            'value': mode.key,
                          });
                        }
                      },
                child: Row(
                  mainAxisSize: .min,
                  mainAxisAlignment: .center,
                  spacing: 4,
                  children: [
                    Icon(mode.value.$2, size: 16),
                    Flexible(
                      child: Text(
                        mode.value.$1,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ];
        return stacked
            ? Column(crossAxisAlignment: .stretch, children: buttons)
            : Row(
                spacing: 2,
                children: [
                  for (final button in buttons) Expanded(child: button),
                ],
              );
      },
    );
  }
}

class _BatteryTile extends StatelessWidget {
  const _BatteryTile({required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: .circular(20),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    ),
    child: Padding(padding: padding, child: child),
  );
}

class _BatteryLabel extends StatelessWidget {
  const _BatteryLabel({
    required this.label,
    required this.value,
    required this.valueStyle,
    this.valueFirst = false,
    this.valueWidget,
    this.labelPercent,
  });

  final String label;
  final String value;
  final TextStyle? valueStyle;
  final bool valueFirst;
  final Widget? valueWidget;
  final int? labelPercent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 12,
      height: 1.25,
    );
    final caption = labelPercent == null
        ? Text(label, style: labelStyle)
        : PercentText(
            '$labelPercent',
            message: (percent) => l10n.turnsOnAt(percent: percent),
            style: labelStyle,
          );
    final reading = valueWidget ?? Text(value, style: valueStyle);
    return Column(
      crossAxisAlignment: .start,
      spacing: 2,
      children: valueFirst ? [reading, caption] : [caption, reading],
    );
  }
}

double? _number(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value.toDouble() : null;

String _durationLabel(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  if (hours > 0) {
    return l10n.durationHoursMinutes(hours: hours, minutes: minutes);
  }
  return minutes > 0
      ? l10n.durationMinutes(minutes: minutes)
      : l10n.durationUnderAMinute;
}
