import 'package:material_ui/material_ui.dart';

/// A ticking time in the normal interface digits. The box, not the font, keeps
/// its width: it fits the widest digit in every position.
class TimeText extends StatelessWidget {
  const TimeText(this.text, {super.key, required this.style, this.alignment});

  final String text;
  final TextStyle style;
  final AlignmentGeometry? alignment;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double measure(String value) {
      painter
        ..text = TextSpan(text: value, style: resolved)
        ..layout();
      return painter.width;
    }

    var widest = '0';
    var width = 0.0;
    for (var digit = 0; digit < 10; digit++) {
      final next = measure('$digit');
      if (next > width) (width, widest) = (next, '$digit');
    }
    final box = measure(text.replaceAll(RegExp(r'\d'), widest)).ceilToDouble();
    painter.dispose();
    return SizedBox(
      width: box,
      child: Align(
        alignment: alignment ?? .centerLeft,
        heightFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: .visible,
          style: style,
        ),
      ),
    );
  }
}
