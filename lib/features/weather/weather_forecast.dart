part of 'weather_card.dart';

class _ForecastTabs extends StatelessWidget {
  const _ForecastTabs({required this.daily, required this.onChange});
  final bool daily;
  final ValueChanged<bool> onChange;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      spacing: 3,
      children: [
        for (final (label, value, icon) in [
          (l10n.hourly, false, Icons.schedule_rounded),
          (l10n.n7Days, true, Icons.calendar_today_outlined),
        ])
          Expanded(
            child: Semantics(
              selected: value == daily,
              child: FilledButton.icon(
                onPressed: () => onChange(value),
                style: FilledButton.styleFrom(
                  padding: const .symmetric(horizontal: 8, vertical: 10),
                  tapTargetSize: .shrinkWrap,
                  visualDensity: .standard,
                  textStyle: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 13, fontWeight: .w400),
                  minimumSize: const Size(0, 40),
                  foregroundColor: value == daily
                      ? colors.onPrimary
                      : colors.onSurfaceVariant,
                  backgroundColor: value == daily
                      ? colors.primary
                      : colors.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: value == daily
                        ? .circular(18)
                        : BorderRadius.horizontal(
                            left: Radius.circular(value ? 6 : 18),
                            right: Radius.circular(value ? 18 : 6),
                          ),
                  ),
                ),
                icon: Icon(icon, size: 18),
                label: Text(label, textAlign: .center),
              ),
            ),
          ),
      ],
    );
  }
}

class _HourlyForecast extends StatefulWidget {
  const _HourlyForecast({
    super.key,
    required this.snapshot,
    required this.format,
    required this.lastConditions,
  });
  final WeatherSnapshot snapshot;
  final WeatherFormat format;
  final bool lastConditions;

  @override
  State<_HourlyForecast> createState() => _HourlyForecastState();
}

class _HourlyForecastState extends State<_HourlyForecast> {
  final _scroll = ScrollController();
  int? _selected;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollWithWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != .mouse ||
        event.scrollDelta.dx != 0 ||
        !_scroll.hasClients) {
      return;
    }
    final position = _scroll.position;
    final delta = axisDirectionIsReversed(position.axisDirection)
        ? -event.scrollDelta.dy
        : event.scrollDelta.dy;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    // At either edge, let the wheel continue scrolling the card vertically.
    if (target == position.pixels) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      position.pointerScroll(delta);
      event.respond(allowPlatformDefault: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final current = snapshot.current;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final hours = [
      if (current != null)
        WeatherHour(
          validAt: current.validAt,
          temperatureC: current.temperatureC,
          condition: current.condition,
          weatherCode: current.weatherCode,
          precipitationProbability: current.precipitationProbability,
        ),
      ...snapshot.hourly.where(
        (hour) =>
            hour.validAt > (current?.validAt ?? 0) &&
            (!widget.lastConditions || hour.validAt > now),
      ),
    ];
    if (hours.isEmpty) return Text(l10n.hourlyForecastUnavailable);
    final slots = _slots(hours, snapshot.daily);
    // A dry forecast leaves out the percentages under the chart too.
    final wet = slots.any(
      (slot) => slot.hour != null && !_dry(slot.hour!.precipitationProbability),
    );
    final format = widget.format;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = slots.any((slot) => slot.at == _selected)
        ? _selected
        : slots.first.at;
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final water = WeatherAccent.water.resolve(theme.brightness);
    final firstDay = _day(
      format.localDateTime(slots.first.at, snapshot.timezone),
    );
    // The wheel, keyboard focus and touch scroll the row; a bar adds only noise.
    final list = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        scrollDirection: .horizontal,
        controller: _scroll,
        child: Stack(
          children: [
            Row(
              children: [
                for (final slot in slots)
                  Builder(
                    builder: (context) {
                      final hour = slot.hour;
                      final active = slot.at == selected;
                      final time = hour?.validAt == current?.validAt
                          ? widget.lastConditions
                                ? l10n.last
                                : l10n.now
                          : slot.sun == null
                          ? format.forecastHour(slot.at, snapshot.timezone)
                          : format.time(slot.at, snapshot.timezone);
                      final precip = format.probability(
                        hour?.precipitationProbability,
                      );
                      final days = _day(
                        format.localDateTime(slot.at, snapshot.timezone),
                      ).difference(firstDay).inDays;
                      final when = days == 0
                          ? time
                          : l10n.timeNextDays(time: time, count: days);
                      final label = hour == null
                          ? '${slot.sun}, $when'
                          : l10n.hourForecastSpoken(
                              time: when,
                              condition: weatherCondition(
                                hour.condition,
                                hour.weatherCode,
                              ),
                              temperature: format.temperature(
                                hour.temperatureC,
                                withUnit: true,
                              ),
                              probability: precip,
                              amount: format.precipitation(
                                hour.precipitationMm,
                              ),
                            );
                      return Semantics(
                        selected: active,
                        button: true,
                        onTap: () => setState(() => _selected = slot.at),
                        label: label,
                        excludeSemantics: true,
                        child: Material(
                          color: active
                              ? colors.primaryContainer
                              : Colors.transparent,
                          borderRadius: .circular(24),
                          child: InkWell(
                            borderRadius: .circular(24),
                            onTap: () => setState(() => _selected = slot.at),
                            onFocusChange: (focused) {
                              if (focused) {
                                Scrollable.ensureVisible(
                                  context,
                                  alignmentPolicy: .keepVisibleAtEnd,
                                );
                              }
                            },
                            child: SizedBox(
                              width: _slotWidth,
                              child: Padding(
                                padding: const .symmetric(vertical: 10),
                                child: Column(
                                  spacing: 4,
                                  children: [
                                    _SlotTime(
                                      time: time,
                                      days: days,
                                      style: caption,
                                    ),
                                    WeatherIcon(
                                      hour?.condition,
                                      code: hour?.weatherCode,
                                      glyph: slot.sun?.toLowerCase(),
                                      size: 24,
                                      color: colors.onSurface,
                                    ),
                                    const SizedBox(height: _chartHeight),
                                    if (wet)
                                      Text(
                                        hour == null ||
                                                _dry(
                                                  hour.precipitationProbability,
                                                )
                                            ? ''
                                            : precip,
                                        style: caption,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              // Padding, time label and icon above the chart band.
              top: 10 + 16 + 4 + 24 + 4,
              height: _chartHeight,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _TemperatureLine(
                    temperatures: [
                      for (final slot in slots) slot.hour?.temperatureC,
                    ],
                    labels: [
                      for (final slot in slots)
                        slot.hour == null
                            ? null
                            : format.temperature(slot.hour!.temperatureC),
                    ],
                    chances: [
                      for (final slot in slots)
                        slot.hour?.precipitationProbability,
                    ],
                    line: colors.primary,
                    water: water,
                    marker: colors.outlineVariant,
                    label: theme.textTheme.bodyMedium!.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Listener(onPointerSignal: _scrollWithWheel, child: list);
  }
}

/// A local date as a UTC midnight, so day differences ignore DST.
DateTime _day(DateTime local) =>
    DateTime.utc(local.year, local.month, local.day);

/// An hour label with a superscript day offset (+1, +2) after the first day.
class _SlotTime extends StatelessWidget {
  const _SlotTime({
    required this.time,
    required this.days,
    required this.style,
  });
  final String time;
  final int days;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: time,
      children: [
        if (days > 0)
          WidgetSpan(
            alignment: .top,
            child: Transform.translate(
              offset: const Offset(1, -4),
              child: Text(
                '+$days',
                style: style?.copyWith(fontSize: 9, fontWeight: .w600),
              ),
            ),
          ),
      ],
    ),
    style: style,
    maxLines: 1,
    softWrap: false,
  );
}

const _slotWidth = 60.0;
const _chartHeight = 64.0;

/// A column of the hourly chart: a forecast hour or a sunrise or sunset.
typedef _Slot = ({int at, WeatherHour? hour, String? sun});

List<_Slot> _slots(List<WeatherHour> hours, List<WeatherDay> days) {
  final first = hours.first.validAt;
  final last = hours.last.validAt;
  return [
    for (final hour in hours) (at: hour.validAt, hour: hour, sun: null),
    for (final day in days)
      for (final (name, time) in [
        (l10n.sunrise, day.sunrise),
        (l10n.sunset, day.sunset),
      ])
        if (time != null && time > first && time < last)
          (at: time, hour: null, sun: name),
  ]..sort((a, b) => a.at.compareTo(b.at));
}

/// Whether a reading shows as 0%. A missing reading is unknown, not dry.
bool _dry(double? probability) =>
    probability != null && probability.round() == 0;

/// The temperature line across hourly columns. Sun events have no reading:
/// the line passes through them and a vertical marker shows their time.
/// Precipitation stands behind the line, so dry hours reserve no space for it.
class _TemperatureLine extends CustomPainter {
  _TemperatureLine({
    required this.temperatures,
    required this.labels,
    required this.chances,
    required this.line,
    required this.water,
    required this.marker,
    required this.label,
  });

  final List<double?> temperatures;
  final List<String?> labels;

  /// Precipitation probabilities in percent.
  final List<double?> chances;
  final Color line;
  final Color water;
  final Color marker;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 40.0, least = 12.0;
    final rain = Paint()..color = water.withValues(alpha: .28);
    for (final (i, chance) in chances.indexed) {
      if (chance == null || _dry(chance)) continue;
      // Grows from a short bar, so low chances still differ.
      final height = least + (size.height - least) * (chance / 100).clamp(0, 1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * _slotWidth + (_slotWidth - width) / 2,
            size.height - height,
            width,
            height,
          ),
          const Radius.circular(least / 2),
        ),
        rain,
      );
    }
    final known = temperatures.nonNulls;
    if (known.isEmpty) return;
    final low = known.reduce(math.min);
    final high = known.reduce(math.max);
    const top = 26.0, bottom = _chartHeight - 6;
    double y(double value) => high == low
        ? (top + bottom) / 2
        : bottom - (value - low) / (high - low) * (bottom - top);
    double x(int index) => index * _slotWidth + _slotWidth / 2;

    final points = <Offset>[];
    final markerPaint = Paint()
      ..color = marker
      ..strokeWidth = 1;
    for (var i = 0; i < temperatures.length; i++) {
      if (labels[i] == null) {
        canvas.drawLine(
          Offset(x(i), 0),
          Offset(x(i), size.height),
          markerPaint,
        );
      }
      if (temperatures[i] case final value?) points.add(Offset(x(i), y(value)));
    }
    // Segments, not a path: Impeller gives paths only 4x MSAA, which shows as
    // steps on a nearly level line.
    final stroke = Paint()
      ..color = line
      ..strokeWidth = 2
      ..strokeCap = .round;
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(points[i - 1], points[i], stroke);
    }
    final dot = Paint()..color = line;
    for (var i = 0, p = 0; i < temperatures.length; i++) {
      if (temperatures[i] == null) continue;
      final point = points[p++];
      canvas.drawCircle(point, 4, dot);
      final text = TextPainter(
        text: TextSpan(text: labels[i], style: label),
        textDirection: .ltr,
      )..layout();
      text.paint(canvas, point - Offset(text.width / 2, text.height + 6));
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_TemperatureLine old) =>
      !listEquals(old.temperatures, temperatures) ||
      !listEquals(old.labels, labels) ||
      !listEquals(old.chances, chances) ||
      old.line != line ||
      old.water != water ||
      old.marker != marker ||
      old.label != label;
}

class _DailyForecast extends StatelessWidget {
  const _DailyForecast({
    required this.days,
    required this.today,
    required this.current,
    required this.format,
  });
  final List<WeatherDay> days;
  final String today;
  final double? current;
  final WeatherFormat format;

  @override
  Widget build(BuildContext context) {
    final forecast = days
        .where((day) => day.date.compareTo(today) >= 0)
        .toList();
    if (forecast.isEmpty) return Text(l10n.dailyForecastUnavailable);
    final range = [
      for (final day in forecast) ...[?day.lowC, ?day.highC],
    ];
    final low = range.isEmpty ? 0.0 : range.reduce(math.min);
    final high = range.isEmpty ? 0.0 : range.reduce(math.max);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        for (final day in forecast)
          Builder(
            builder: (context) {
              final label = day.date == today
                  ? l10n.today
                  : format.weekday(day.date);
              final minTemp = format.temperature(day.lowC);
              final maxTemp = format.temperature(day.highC);
              final precip = format.probability(day.precipitationProbability);
              return Semantics(
                label: l10n.dayForecastSpoken(
                  day: label,
                  condition: weatherCondition(day.condition, day.weatherCode),
                  probability: precip,
                  low: format.temperature(day.lowC, withUnit: true),
                  high: format.temperature(day.highC, withUnit: true),
                  amount: format.precipitation(day.precipitationMm),
                ),
                excludeSemantics: true,
                child: Padding(
                  padding: const .symmetric(vertical: 6),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = MediaQuery.textScalerOf(context)
                          .scale(1);
                      final track = constraints.maxWidth / textScale >= 300;
                      final labelStyle = theme.textTheme.bodySmall;
                      return Row(
                        spacing: 6,
                        children: [
                          // Leave room for 100% and signed temperatures.
                          // The range track gives up space first.
                          Expanded(flex: 5, child: Text(label)),
                          WeatherIcon(
                            day.condition,
                            code: day.weatherCode,
                            size: 32,
                            color: colors.onSurface,
                          ),
                          Expanded(
                            flex: 3,
                            child: Tooltip(
                              message: day.precipitationMm == null
                                  ? l10n.precipitationAmountNotAvailable
                                  : l10n.precipitationAmount(
                                      amount: format.precipitation(
                                        day.precipitationMm,
                                      ),
                                    ),
                              child: FittedBox(
                                fit: .scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  precip,
                                  style: labelStyle,
                                  maxLines: 1,
                                ),
                              ),
                            ),
                          ),
                          _DailyTemperature(minTemp),
                          if (track)
                            Expanded(
                              flex: 10,
                              child: _RangeTrack(
                                start: day.lowC == null || high == low
                                    ? null
                                    : (day.lowC! - low) / (high - low),
                                end: day.highC == null || high == low
                                    ? null
                                    : (day.highC! - low) / (high - low),
                                marker:
                                    day.date != today ||
                                        current == null ||
                                        high == low
                                    ? null
                                    : ((current! - low) / (high - low)).clamp(
                                        0,
                                        1,
                                      ),
                                background: colors.surfaceContainerHigh,
                                foreground: colors.primary,
                              ),
                            ),
                          _DailyTemperature(maxTemp),
                        ],
                      );
                    },
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _DailyTemperature extends StatelessWidget {
  const _DailyTemperature(this.value);

  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    flex: 3,
    child: FittedBox(
      fit: .scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: Text(value, maxLines: 1),
    ),
  );
}

class _RangeTrack extends StatelessWidget {
  const _RangeTrack({
    this.start,
    this.end,
    this.marker,
    required this.background,
    required this.foreground,
  });
  final double? start;
  final double? end;

  /// Today's current temperature on the same scale.
  final double? marker;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Container(
      height: 6,
      decoration: BoxDecoration(color: background, borderRadius: .circular(3)),
      child: Stack(
        clipBehavior: .none,
        children: [
          if (start case final left? when end != null && end! >= left)
            Positioned(
              top: 0,
              bottom: 0,
              left: constraints.maxWidth * left,
              right: constraints.maxWidth * (1 - end!),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: foreground,
                  borderRadius: .circular(3),
                ),
              ),
            ),
          if (marker case final at?)
            Positioned(
              top: -3,
              left: constraints.maxWidth * at - 6,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: foreground,
                  shape: .circle,
                  border: .all(color: background, width: 2),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
