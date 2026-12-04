import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

const _horizontalPadding = 16.0;
const _spacing = 8.0;
const _separatorSize = 4.0;
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class ClockCapsule extends StatelessWidget {
  const ClockCapsule({
    super.key,
    required this.time,
    required this.showSeconds,
    this.foreground,
  });

  final DateTime time;
  final bool showSeconds;
  final Color? foreground;
  static final _widthCache = <Object, double>{};

  static double _measureZeroedWidth(
    TextStyle style,
    TextSpan clock,
    double textScale,
  ) {
    final zeroed = _zeroed(clock);
    final key = (
      style.fontFamily,
      style.fontFamilyFallback?.join(','),
      style.fontSize,
      style.fontWeight,
      textScale,
      _spanKey(zeroed),
    );
    final cached = _widthCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(style: style, children: [zeroed]),
      textDirection: .ltr,
      textScaler: .linear(textScale),
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    if (_widthCache.length >= 16) _widthCache.clear();
    _widthCache[key] = width;
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final color = foreground ?? Theme.of(context).colorScheme.primary;
    final font = Theme.of(context).textTheme.labelLarge;
    final style = TextStyle(
      fontFamily: font?.fontFamily,
      fontFamilyFallback: font?.fontFamilyFallback,
      fontSize: 15,
      fontWeight: .w500,
      height: 1.25,
      letterSpacing: 0,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final formats = RemyaFormats.of(context);
    final period = formats.customTime ? null : formats.dayPeriod(time);
    final secondary = TextStyle(
      fontSize: 12,
      color: color.withValues(alpha: 0.7),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // A custom pattern is shown whole and decides its own seconds.
    final clock = formats.customTime
        ? TextSpan(
            text: formats.time(time),
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          )
        : TextSpan(
            text: formats.hourMinute(time),
            children: [
              if (showSeconds)
                TextSpan(
                  text: ':${time.second.toString().padLeft(2, '0')}',
                  style: secondary,
                ),
              if (period != null) TextSpan(text: ' $period', style: secondary),
            ],
          );
    // Measured with every digit as 0: tabular digits share one width, so the
    // slot fits the text exactly and stays still as the time changes.
    final timeWidth = _measureZeroedWidth(
      style,
      clock,
      MediaQuery.textScalerOf(context).scale(1),
    );
    final minimumWidthWithDate =
        timeWidth + 2 * (_horizontalPadding + _spacing) + _separatorSize;

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = ((constraints.maxWidth - timeWidth) / 2).clamp(
          0.0,
          _horizontalPadding,
        );
        // A narrow pill scales the time down instead of overflowing.
        final slot = math.min(
          timeWidth,
          math.max(0.0, constraints.maxWidth - 2 * padding),
        );
        return Padding(
          padding: .symmetric(horizontal: padding),
          child: Row(
            mainAxisSize: .min,
            spacing: _spacing,
            children: [
              SizedBox(
                width: slot,
                child: FittedBox(
                  fit: .scaleDown,
                  alignment: .centerRight,
                  child: Text.rich(clock, style: style),
                ),
              ),
              if (constraints.maxWidth > minimumWidthWithDate) ...[
                SizedBox.square(
                  dimension: _separatorSize,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: color, shape: .circle),
                  ),
                ),
                Flexible(
                  child: Text(
                    '${formats.monthDay(time)} ${_weekdays[time.weekday - 1]}',
                    style: style,
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

final _digits = RegExp(r'\d');

TextSpan _zeroed(TextSpan span) => TextSpan(
  text: span.text?.replaceAll(_digits, '0'),
  style: span.style,
  children: [
    for (final child in span.children ?? const <InlineSpan>[])
      if (child is TextSpan) _zeroed(child) else child,
  ],
);

String _spanKey(TextSpan span) {
  final buffer = StringBuffer()
    ..write(span.text ?? '')
    ..write('|')
    ..write(span.style?.fontSize ?? '');
  for (final child in span.children ?? const <InlineSpan>[]) {
    if (child is TextSpan) {
      buffer
        ..write('(')
        ..write(_spanKey(child))
        ..write(')');
    }
  }
  return buffer.toString();
}
