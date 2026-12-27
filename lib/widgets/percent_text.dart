import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

/// Displays [number] followed by a `%` glyph styled like the clock's seconds
/// readout (slightly smaller and 70% foreground opacity).
class PercentText extends StatelessWidget {
  const PercentText(
    this.number, {
    super.key,
    this.style,
    this.unitFontSize,
    this.message,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String number;
  final TextStyle? style;
  final double? unitFontSize;

  /// The sentence around the percentage, such as `Signal: 80%`.
  final String Function(String percent)? message;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Builds a [TextSpan] for [number]`%` using the muted smaller `%` style.
  static TextSpan span(
    BuildContext context,
    String number, {
    TextStyle? style,
    double? unitFontSize,
    String Function(String percent)? message,
  }) {
    final (prefix, suffix) = message == null ? ('', '') : messageParts(message);
    final base = DefaultTextStyle.of(context).style.merge(style);
    final baseSize = base.fontSize ?? 14;
    final color = base.color;
    final unitStyle = TextStyle(
      fontSize: unitFontSize ?? baseSize * 0.8,
      color: color?.withValues(alpha: color.a * 0.7),
    );
    return TextSpan(
      style: base,
      children: [
        if (prefix.isNotEmpty) TextSpan(text: prefix),
        TextSpan(text: number),
        TextSpan(text: '%', style: unitStyle),
        if (suffix.isNotEmpty) TextSpan(text: suffix),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    return Text.rich(
      span(
        context,
        number,
        style: resolved,
        unitFontSize: unitFontSize,
        message: message,
      ),
      style: resolved,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
