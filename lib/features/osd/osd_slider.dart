import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/level_track.dart';
import '../../widgets/percent_text.dart';
import '../../widgets/status_icons.dart';

const osdKind = 'osd';
const osdSize = Size(260, 76);

enum OsdType {
  volume,
  brightness,
  gamma;

  static OsdType? fromName(Object? name) => switch (name) {
    'volume' => .volume,
    'brightness' => .brightness,
    'gamma' => .gamma,
    _ => null,
  };
}

/// Default output volume ceiling when no preference has been read.
const osdVolumeMax = 150;

typedef OsdAccent = ({Color color, Color onColor});

/// Custom M3 accents shared by the OSD and the sidebar sliders: Boost marks
/// volume above 100%, Gamma marks software dimming.
abstract final class OsdAccents {
  static OsdAccent boost(ColorScheme scheme) => _harmonized(0xFFB16415, scheme);

  static OsdAccent gamma(ColorScheme scheme) => _harmonized(0xFF4677C2, scheme);

  static OsdAccent _harmonized(int seed, ColorScheme scheme) {
    final harmonized = Blend.harmonize(seed, scheme.primary.toARGB32());
    final palette = TonalPalette.fromHct(Hct.fromInt(harmonized));
    final dark = scheme.brightness == .dark;
    return (
      color: Color(palette.get(dark ? 80 : 40)),
      onColor: Color(palette.get(dark ? 20 : 100)),
    );
  }
}

class OsdCapsuleSlider extends StatelessWidget {
  const OsdCapsuleSlider({
    super.key,
    required this.type,
    required this.value,
    this.muted = false,
    this.preMuteValue,
    this.max = osdVolumeMax,
    this.kind,
    this.onDrag,
  });

  factory OsdCapsuleSlider.fromData(
    Map<String, Object?> data, {
    void Function(OsdType type, int? value, {bool start})? onDrag,
  }) {
    final type = OsdType.fromName(data['type']) ?? .volume;
    final rawValue = data['value'];
    final value = rawValue is num ? rawValue.round() : 0;
    final rawPreMute = data['preMuteValue'];
    final rawMax = data['max'];
    return OsdCapsuleSlider(
      type: type,
      value: value,
      muted: type == .volume && data['muted'] == true,
      preMuteValue: rawPreMute is num ? rawPreMute.round() : null,
      max: rawMax is num && rawMax >= 100 ? rawMax.round() : osdVolumeMax,
      kind: data['kind'] as String?,
      onDrag: onDrag,
    );
  }

  final OsdType type;
  final int value;
  final bool muted;
  final int? preMuteValue;

  /// Volume track end; values above 100 are Boost. Ignored for brightness.
  final int max;

  /// Core's `kind` of the volume's output.
  final String? kind;
  final void Function(OsdType type, int? value, {bool start})? onDrag;

  static const _capsuleHeight = 48.0;
  static const _tagHeight = 28.0;

  @override
  Widget build(BuildContext context) {
    final isMuted = type == .volume && (muted || value <= 0);
    final maxValue = type == .volume ? max : 100;
    final level = isMuted ? preMuteValue ?? value : value;
    // Glide the handle between quick successive values instead of snapping;
    // a new type starts in place.
    return TweenAnimationBuilder<double>(
      key: ValueKey(type),
      tween: Tween(end: level.clamp(0, maxValue).toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Easing.emphasizedDecelerate,
      builder: (context, shown, _) => LayoutBuilder(
        builder: (context, constraints) => _capsule(
          context,
          math.min(osdSize.width, constraints.maxWidth),
          shown,
        ),
      ),
    );
  }

  Widget _capsule(BuildContext context, double width, double shown) {
    final scheme = Theme.of(context).colorScheme;
    final isVolume = type == .volume;
    // Zero volume and mute are the same state.
    final isMuted = isVolume && (muted || value <= 0);
    final maxValue = isVolume ? max : 100;
    final percent = value.clamp(0, maxValue);
    final level = isMuted
        ? (preMuteValue ?? percent).clamp(0, maxValue)
        : percent;
    final isBoost = isVolume && !isMuted && level > 100;
    final isMax = !isMuted && level == maxValue;
    final dimming = type == .gamma && percent < 100;
    final boost = OsdAccents.boost(scheme);
    final gamma = OsdAccents.gamma(scheme);

    final track = Rect.fromLTWH(4, 4, 192 * width / osdSize.width, 40);
    // The whole track is the scale; the ends only keep the handle inside it.
    double position(num value) =>
        track.left + 2 + (track.width - 4) * value / maxValue;
    int levelAt(Offset offset) =>
        ((offset.dx - position(0)) /
                (position(maxValue) - position(0)) *
                maxValue)
            .round()
            .clamp(0, maxValue);
    final thumb = position(shown);
    // A full track has no handle, so its fill reaches the end.
    final fillEnd = isMax ? track.right + levelTrackGap : thumb;
    final filledColor = isMuted
        ? scheme.onSurface.withValues(alpha: 0.12)
        : dimming
        ? gamma.color
        : scheme.primary;
    final thumbColor = isMuted
        ? scheme.outline
        : isBoost
        ? boost.color
        : filledColor;
    final iconColor = isMuted
        ? scheme.onSurface
        : dimming
        ? gamma.onColor
        : scheme.onPrimary;
    final inactive = isMuted
        ? scheme.surfaceContainerHighest
        : scheme.secondaryContainer;
    final tag = switch (type) {
      .volume when isBoost => (
        text: l10n.boost,
        color: boost.color,
        foreground: boost.onColor,
      ),
      .brightness when percent == 0 => (
        text: l10n.minimumBacklight,
        color: scheme.secondaryContainer,
        foreground: scheme.onSecondaryContainer,
      ),
      .gamma when dimming => (
        text: l10n.softwareBrightness,
        color: gamma.color,
        foreground: gamma.onColor,
      ),
      .gamma => (
        text: l10n.dimmingOff,
        color: scheme.secondaryContainer,
        foreground: scheme.onSecondaryContainer,
      ),
      _ => null,
    };

    return SizedBox(
      width: width,
      height: osdSize.height,
      child: Stack(
        children: [
          if (tag != null)
            _OsdTag(
              text: tag.text,
              color: tag.color,
              foreground: tag.foreground,
              width: width,
              center: thumb,
            ),
          Positioned(
            top: _tagHeight,
            left: 0,
            right: 0,
            height: _capsuleHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: .circular(24),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _OsdTrackPainter(
                        track: track,
                        thumb: fillEnd,
                        split: isVolume && maxValue > 100
                            ? position(100)
                            : null,
                        active: filledColor,
                        past: isBoost ? boost.color : filledColor,
                        inactive: inactive,
                      ),
                    ),
                  ),
                  if (!isMax)
                    Positioned(
                      key: const ValueKey('osd-handle'),
                      left: thumb - 2,
                      top: 10,
                      width: 4,
                      height: 28,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: thumbColor,
                          borderRadius: .circular(2),
                        ),
                      ),
                    ),
                  InsetTrackIcon(
                    start: track.left,
                    handle: fillEnd,
                    active: iconColor,
                    inactive: isMuted
                        ? scheme.onSurface
                        : scheme.onSecondaryContainer,
                    builder: (color) => isVolume
                        ? Icon(
                            soundOutputIcon(
                              kind,
                              muted: isMuted,
                              percent: level,
                            ),
                            size: InsetTrackIcon.size,
                            color: color,
                          )
                        : SvgPicture.asset(
                            'assets/icons/osd/${type.name}.svg',
                            width: InsetTrackIcon.size,
                            colorFilter: ColorFilter.mode(color, .srcIn),
                          ),
                  ),
                  Positioned(
                    left: track.right + 4,
                    right: 16,
                    top: 10,
                    bottom: 10,
                    child: FittedBox(
                      alignment: .centerRight,
                      fit: .scaleDown,
                      child: Builder(
                        builder: (_) {
                          final style = TextStyle(
                            fontSize: 14,
                            fontWeight: .w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: scheme.onSurface,
                          );
                          return isMuted
                              ? Text(l10n.muted, style: style)
                              : PercentText(
                                  '$percent',
                                  style: style,
                                  unitFontSize: 11.6,
                                );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onDrag case final drag?)
            Positioned(
              key: ValueKey(type),
              top: _tagHeight,
              left: 0,
              right: 0,
              height: _capsuleHeight,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: .opaque,
                  dragStartBehavior: .down,
                  onHorizontalDragDown: (details) =>
                      drag(type, levelAt(details.localPosition), start: true),
                  onHorizontalDragUpdate: (details) =>
                      drag(type, levelAt(details.localPosition)),
                  onHorizontalDragEnd: (_) => drag(type, null),
                  onHorizontalDragCancel: () => drag(type, null),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OsdTrackPainter extends CustomPainter {
  const _OsdTrackPainter({
    required this.track,
    required this.thumb,
    required this.split,
    required this.active,
    required this.past,
    required this.inactive,
  });

  final Rect track;
  final double thumb;
  final double? split;
  final Color active;
  final Color past;
  final Color inactive;

  @override
  void paint(Canvas canvas, Size size) => paintLevelTrack(
    canvas,
    track,
    thumb: thumb,
    radius: 20,
    active: active,
    inactive: inactive,
    split: split,
    activePast: past,
  );

  @override
  bool shouldRepaint(_OsdTrackPainter oldDelegate) =>
      track != oldDelegate.track ||
      thumb != oldDelegate.thumb ||
      split != oldDelegate.split ||
      active != oldDelegate.active ||
      past != oldDelegate.past ||
      inactive != oldDelegate.inactive;
}

class _OsdTag extends StatelessWidget {
  const _OsdTag({
    required this.text,
    required this.color,
    required this.foreground,
    required this.width,
    required this.center,
  });

  final String text;
  final Color color;
  final Color foreground;
  final double width;
  final double center;

  @override
  Widget build(BuildContext context) {
    final font = Theme.of(context).textTheme.labelSmall;
    final style = TextStyle(
      fontFamily: font?.fontFamily,
      fontFamilyFallback: font?.fontFamilyFallback,
      fontSize: 11,
      fontWeight: .w500,
      color: foreground,
    );
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final tagWidth = math.min(width, painter.width.ceilToDouble() + 16);
    painter.dispose();
    return Positioned(
      left: (center - tagWidth / 2).clamp(0.0, width - tagWidth),
      top: 0,
      width: tagWidth,
      height: 22,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: .circular(10)),
        child: Padding(
          padding: const .symmetric(horizontal: 8, vertical: 3),
          child: FittedBox(
            fit: .scaleDown,
            child: Text(text, style: style),
          ),
        ),
      ),
    );
  }
}
