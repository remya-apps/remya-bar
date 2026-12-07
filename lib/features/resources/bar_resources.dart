import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../widgets/bar_pill.dart';
import '../../widgets/percent_text.dart';
import '../system/system_backend.dart';
import 'resource_data.dart';
import 'resource_style.dart';

class BarResources extends StatelessWidget {
  const BarResources({
    super.key,
    this.snapshot,
    this.cardSnapshot,
    this.compact = false,
    this.metrics,
  });

  final SystemSnapshot? snapshot;
  final ValueListenable<SystemSnapshot?>? cardSnapshot;
  final bool compact;

  /// Shown metric names (`cpu`, `memory`, `gpu`, `network`, `disk`); null
  /// shows all.
  final List<String>? metrics;

  static bool hasData(SystemSnapshot? snapshot, {List<String>? metrics}) =>
      _segments(snapshot, metrics).isNotEmpty;

  static double widthFor(
    BuildContext context, {
    bool compact = false,
    SystemSnapshot? snapshot,
    List<String>? metrics,
  }) {
    final segments = _segments(snapshot, metrics);
    if (segments.isEmpty) return 0;
    final gap = compact ? 6 : 10;
    return (compact ? 14 : 28) +
        gap * (segments.length - 1) +
        segments.fold(0.0, (width, segment) => width + segment.width(context));
  }

  @override
  Widget build(BuildContext context) {
    final segments = _segments(snapshot, metrics);
    if (segments.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: .centerRight,
      widthFactor: 1,
      child: BarPill(
        semanticsLabel: 'System resources',
        padding: compact
            ? const .fromLTRB(6, 0, 8, 0)
            : const .fromLTRB(6, 0, 12, 0),
        expandedPadding: compact
            ? const .fromLTRB(6, 0, 8, 0)
            : const .fromLTRB(12, 0, 16, 0),
        card: BarPillCard(
          kind: 'resources',
          size: Size(420, resourceCardHeight(snapshot?.disks.length ?? 0)),
          loadData: () => resourcePopupData(cardSnapshot?.value ?? snapshot),
          dataChanges: cardSnapshot,
          openOnTap: true,
        ),
        builder: (context, state) => Row(
          mainAxisSize: .min,
          spacing: compact
              ? 6
              : state.expanded
              ? 10
              : 8,
          children: [
            for (final segment in segments)
              _PillSegment(
                segment: segment,
                captions:
                    state.expanded &&
                    MediaQuery.textScalerOf(context).scale(1) <= 1.25,
                foreground: state.foreground,
              ),
          ],
        ),
      ),
    );
  }
}

class _Segment {
  const _Segment(
    this.metric,
    this.value, {
    this.upload,
    this.volumes = const [],
  });

  final ResourceMetric metric;
  final double? value;
  final double? upload;

  /// Watched volumes after one shared badge, in the order set in Settings.
  final List<({String path, double usage})> volumes;

  String get caption => metric.caption;

  bool get network => metric == .network;

  String get label => network
      ? resourceRate(value, compact: true)
      : resourcePercentLabel(value);

  double valueWidth(BuildContext context) =>
      _measure(context, network: network);

  double width(BuildContext context) =>
      26 +
      (network
          ? 32 + 2 * valueWidth(context)
          : volumes.isEmpty
          ? valueWidth(context)
          : _volumeGap * (volumes.length - 1) +
                volumes.fold(
                  0.0,
                  (sum, volume) =>
                      sum +
                      math.max(
                        valueWidth(context),
                        _captionWidth(context, resourceDiskLabel(volume.path)),
                      ),
                ));
}

List<_Segment> _segments(SystemSnapshot? snapshot, [List<String>? metrics]) => [
  for (final segment in _allSegments(snapshot))
    if (metrics?.contains(segment.metric.name) ?? true) segment,
];

List<_Segment> _allSegments(SystemSnapshot? snapshot) {
  final memory = resourceUsage(
    snapshot?.memoryUsedBytes,
    snapshot?.memoryTotalBytes,
  );
  final network = snapshot?.networkOverview;
  return [
    if (resourcePercent(snapshot?.cpuPercent) case final cpu?)
      _Segment(.cpu, cpu),
    if (memory != null) _Segment(.memory, memory),
    if (resourcePercent(resourceGpu(snapshot)?.utilizationPercent)
        case final gpu?)
      _Segment(.gpu, gpu),
    if ([
          for (final disk in snapshot?.disks ?? const <DiskSnapshot>[])
            if (resourceDiskUsage(disk) case final usage?)
              (path: disk.path, usage: usage),
        ]
        case final volumes when volumes.isNotEmpty)
      // The badge turns critical when any volume is.
      _Segment(
        .disk,
        volumes.map((v) => v.usage).reduce(math.max),
        volumes: volumes,
      ),
    if (resourceNumber(network?.downloadBytesPerSecond) case final download?)
      _Segment(
        .network,
        download,
        upload: resourceNumber(network?.uploadBytesPerSecond),
      )
    else if (resourceNumber(network?.uploadBytesPerSecond) case final upload?)
      _Segment(.network, null, upload: upload),
  ];
}

TextStyle _valueStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .labelMedium!
    .copyWith(
      fontSize: 14,
      height: 18 / 14,
      fontWeight: .w500,
      letterSpacing: 0,
    );

TextStyle _captionStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .labelSmall!
    .copyWith(fontSize: 10, height: 1.2, letterSpacing: .4, fontWeight: .w600);

double _captionWidth(BuildContext context, String text) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: _captionStyle(context)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

const _volumeGap = 8.0;

/// One watched volume in the pill: its used share, with its path above it
/// while the pill is expanded.
class _Volume extends StatelessWidget {
  const _Volume({
    required this.volume,
    required this.width,
    required this.style,
    required this.caption,
  });

  final ({String path, double usage}) volume;
  final double width;
  final TextStyle style;

  /// The path caption style, or null while the pill rests.
  final TextStyle? caption;

  @override
  Widget build(BuildContext context) {
    final critical = resourceCritical(volume.usage);
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: width),
      child: FittedBox(
        fit: .scaleDown,
        alignment: .centerLeft,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            if (caption case final caption?)
              Text(resourceDiskLabel(volume.path), maxLines: 1, style: caption),
            PercentText(
              '${volume.usage.round()}',
              maxLines: 1,
              style: critical
                  ? style.copyWith(color: Theme.of(context).colorScheme.error)
                  : style,
            ),
          ],
        ),
      ),
    );
  }
}

final _measureCache = <Object, double>{};

double _measure(BuildContext context, {required bool network}) {
  final style = _valueStyle(context);
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final key = (
    style.fontFamily,
    style.fontFamilyFallback?.join(','),
    style.fontSize,
    direction,
    scaler.scale(1),
    network,
  );
  final cached = _measureCache[key];
  if (cached != null) return cached;
  final painter = TextPainter(
    text: network
        ? TextSpan(text: '444M', style: style)
        : PercentText.span(context, '100', style: style),
    textDirection: direction,
    textScaler: scaler,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  if (_measureCache.length >= 16) _measureCache.clear();
  _measureCache[key] = width;
  return width;
}

class _PillSegment extends StatelessWidget {
  const _PillSegment({
    required this.segment,
    required this.captions,
    required this.foreground,
  });

  final _Segment segment;
  final bool captions;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final critical = !segment.network && resourceCritical(segment.value);
    final colors = segment.metric.colors(scheme, critical: critical);
    final width = segment.valueWidth(context);
    final style = _valueStyle(context)
        .copyWith(color: critical ? scheme.error : foreground);
    Widget value(String text, {bool percent = false}) => SizedBox(
      width: width,
      child: percent && segment.value != null
          ? PercentText(
              '${segment.value!.round()}',
              maxLines: 1,
              overflow: .ellipsis,
              style: style,
            )
          : Text(text, maxLines: 1, overflow: .ellipsis, style: style),
    );
    final caption = segment.caption;
    final semantics = switch (segment.metric) {
      .network =>
        'Download ${resourceRate(segment.value)}, upload ${resourceRate(segment.upload)}',
      .memory => 'Memory ${segment.label}',
      .disk => [
        for (final volume in segment.volumes)
          '${volume.path} ${resourcePercentLabel(volume.usage)} used',
      ].join(', '),
      _ => '$caption ${segment.label}',
    };
    return Semantics(
      label: semantics,
      excludeSemantics: true,
      child: Row(
        spacing: 6,
        children: [
          ResourceBadge(metric: segment.metric, colors: colors),
          if (segment.volumes.isNotEmpty)
            Row(
              spacing: _volumeGap,
              children: [
                for (final volume in segment.volumes)
                  _Volume(
                    volume: volume,
                    width: width,
                    style: _valueStyle(context).copyWith(color: foreground),
                    caption: captions
                        ? _captionStyle(context)
                              .copyWith(color: _pressedCaptionColor(scheme))
                        : null,
                  ),
              ],
            )
          else
            FittedBox(
              fit: .scaleDown,
              alignment: .centerLeft,
              child: Column(
                mainAxisSize: .min,
                mainAxisAlignment: .center,
                crossAxisAlignment: .start,
                children: [
                  if (captions)
                    Text(
                      caption,
                      maxLines: 1,
                      style: _captionStyle(context)
                          .copyWith(color: _pressedCaptionColor(scheme)),
                    ),
                  if (segment.network)
                    Row(
                      spacing: 6,
                      children: [
                        for (final (icon, color, label) in [
                          ('down', scheme.primary, segment.label),
                          (
                            'up',
                            scheme.tertiary,
                            resourceRate(segment.upload, compact: true),
                          ),
                        ])
                          Row(
                            spacing: 1,
                            children: [
                              ResourceGlyph(icon, color: color),
                              value(label),
                            ],
                          ),
                      ],
                    )
                  else
                    value(segment.label, percent: true),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Color _pressedCaptionColor(ColorScheme scheme) =>
      foreground == scheme.onPrimaryContainer
      ? foreground
      : scheme.onSurfaceVariant;
}
