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
    final timeWidth = formats.customTime
        ? TextPainter.computeWidth(
            text: TextSpan(style: style, children: [clock]),
            textDirection: .ltr,
            textScaler: MediaQuery.textScalerOf(context),
          ).ceilToDouble()
        // The 12-hour day period needs room beside the digits.
        : period == null
        ? 60.0
        : 80.0;
    final minimumWidthWithDate =
        timeWidth + 2 * (_horizontalPadding + _spacing) + _separatorSize;

    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: .symmetric(
          horizontal: ((constraints.maxWidth - timeWidth) / 2).clamp(
            0.0,
            _horizontalPadding,
          ),
        ),
        child: Row(
          mainAxisSize: .min,
          spacing: _spacing,
          children: [
            SizedBox(
              width: timeWidth.clamp(0.0, constraints.maxWidth),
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
                  textAlign: .left,
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
