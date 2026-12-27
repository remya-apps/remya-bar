import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../settings/remya_settings_installed.dart';

import '../ai_usage/ai_usage_card.dart';
import '../ai_usage/ai_usage_data.dart';
import '../battery/battery_card.dart';
import '../clock/clock_card_controls.dart';
import '../clock/datetime_card.dart';
import '../media/media_preview.dart';
import '../notifications/notification_view.dart';
import '../resources/resource_card.dart';
import '../time/bar_time.dart';
import '../time/time_panel.dart';
import '../weather/weather_card.dart';
import 'bar_card_surface.dart';

typedef PopupAction = ValueChanged<Map<String, Object?>>;

class BarDetailCard extends StatelessWidget {
  const BarDetailCard({
    super.key,
    required this.kind,
    required this.data,
    required this.onAction,
    this.styleVariant = .tonalSpot,
    this.seedColor,
    this.emergence = const AlwaysStoppedAnimation(1),
  });

  final Animation<double> emergence;

  final DynamicSchemeVariant styleVariant;
  final Color? seedColor;
  final String kind;
  final Map<String, Object?> data;
  final PopupAction onAction;

  @override
  Widget build(BuildContext context) {
    if (kind == 'media') {
      return MediaPreview(
        data: data,
        onAction: onAction,
        styleVariant: styleVariant,
        seedColor: seedColor,
        pill: cardPill(data['pill']),
        bodyWidth: cardBodyWidth(data['cardWidth']),
        emergence: emergence,
      );
    }
    if (kind == 'datetime') {
      return LayoutBuilder(
        builder: (context, constraints) {
          // The runner supplies a narrow or wide surface for the owning output.
          final cardWidth = data['cardWidth'];
          final wide =
              (cardWidth is int ? cardWidth : constraints.maxWidth) >=
              clockCardWideWidth;
          return _surface(
            bodyWidth: wide ? clockCardWideWidth : clockCardNarrowWidth,
            child: DatetimeCard(
              wide: wide,
              onCalendarSettings: () =>
                  onAction(const {'action': 'calendar.settings'}),
              onTasksSettings: () =>
                  onAction(const {'action': 'tasks.settings'}),
              onClose: () => onAction(const {'action': 'close'}),
              onDateTimeSettings: remyaSettingsInstalled()
                  ? () => onAction(const {'action': 'datetime.settings'})
                  : null,
            ),
          );
        },
      );
    }
    return _surface(
      child: switch (kind) {
        'resources' => ResourceCard(
          data: data,
          onOpenMonitor: () => onAction(const {'action': 'resources.monitor'}),
        ),
        aiUsageKind => AiUsageCard(
          data: data,
          onRefresh: () => onAction(const {'action': 'ai-usage.refresh'}),
        ),
        'weather' => WeatherCard(
          onSettings: () => onAction(const {'action': 'weather.settings'}),
        ),
        timeKind => TimeCard(
          onClose: () => onAction(const {'action': 'close'}),
        ),
        'battery' => BatteryCard(data: data, onAction: onAction),
        'notifications' => BarCardSections(
          children: [NotificationCenterCard(data: data, onAction: onAction)],
        ),
        _ => BarCardSections(children: [Text(l10n.unavailable)]),
      },
    );
  }

  BarCardSurface _surface({required Widget child, double? bodyWidth}) =>
      BarCardSurface(
        seedColor: seedColor,
        pill: cardPill(data['pill']),
        emergence: emergence,
        styleVariant: styleVariant,
        bodyWidth: bodyWidth ?? cardBodyWidth(data['cardWidth']),
        child: child,
      );
}

/// The pill rect a card popup is anchored under, from its `pill` payload.
Rect? cardPill(Object? value) =>
    value is List &&
        value.length == 2 &&
        value[0] is int &&
        value[1] is int &&
        (value[1] as int) > 0
    ? Rect.fromLTWH(
        (value[0] as int).toDouble(),
        0,
        (value[1] as int).toDouble(),
        0,
      )
    : null;

/// The body width of a card whose window was requested [cardWidth] wide; the
/// runner may widen the window to cover a wider pill.
double? cardBodyWidth(Object? cardWidth) => cardWidth is int
    ? math.max(0, cardWidth - BarCardSurface.shadowInsets.horizontal)
    : null;
