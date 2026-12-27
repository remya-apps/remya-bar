import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../popups/bar_card_surface.dart';

import 'package:remya_ui/remya_ui.dart';

import '../../widgets/bar_refresh_button.dart';
import '../../widgets/data_freshness.dart';
import '../../widgets/percent_text.dart';
import 'ai_quota_ring.dart';
import 'ai_usage_data.dart';

part 'ai_banked_resets.dart';

class AiUsageCard extends StatelessWidget {
  const AiUsageCard({super.key, required this.data, required this.onRefresh});

  final Map<String, Object?> data;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final colors = Theme.of(context).colorScheme;
    final updated = aiDate(data['updatedAt']);
    final age = updated == null ? null : now.difference(updated);
    final refresh = data['refreshing'] == true ? null : onRefresh;
    final providers = aiVisibleProviders(data, now).toList();
    final stale = providers.where((provider) => provider.stale).toList();
    final oldest = stale
        .map((provider) => provider.updated!)
        .fold<DateTime?>(
          null,
          (oldest, time) =>
              oldest == null || time.isBefore(oldest) ? time : oldest,
        );
    return BarCardSections(
      header: Row(
        children: [
          Expanded(
            child: Text(
              l10n.aiUsage,
              style: _style(
                context,
                24,
                color: _headline(colors),
                weight: .w700,
              ),
            ),
          ),
          Padding(
            padding: const .only(right: 4),
            child: BarRefreshButton(
              busy: data['refreshing'] == true,
              onPressed: onRefresh,
            ),
          ),
        ],
      ),
      children: [
        if (oldest != null)
          BarStatusBanner(
            message: stale.length == providers.length
                ? l10n.showingSavedUsage
                : l10n.someUsageIsOutOfDate,
            detail: updatedAgo(now.difference(oldest)),
            icon: Icons.cloud_off_rounded,
            action: l10n.refresh,
            onAction: refresh,
          ),
        for (final (index, provider) in providers.indexed)
          _ProviderTile(
            key: ValueKey(provider.id),
            provider: provider,
            accent: aiProviderAccent(provider.id, colors, index: index),
            showUsed: data['showUsed'] == true,
            ringOrder: data['ringOrder'] as String? ?? '5h-inner',
          ),
        _SpendTile(rows: aiRows(data['cost']), now: now),
        if (age != null && oldest == null)
          Text(updatedAgo(age), style: _style(context, 12)),
      ],
    );
  }
}

Color _headline(ColorScheme scheme) =>
    scheme.brightness == .dark ? scheme.primaryFixed : scheme.primary;

TextStyle _style(
  BuildContext context,
  double size, {
  Color? color,
  FontWeight? weight,
}) => Theme.of(context).textTheme.bodySmall!.copyWith(
  fontSize: size,
  height: 1.25,
  fontWeight: weight,
  letterSpacing: 0,
  color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
);

class _Tile extends StatelessWidget {
  const _Tile({required this.children, this.spacing = 14, this.dim = false});

  final List<Widget> children;
  final double spacing;

  /// Dims the content, not the tile, for out-of-date values.
  final bool dim;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: .circular(20),
    ),
    child: Opacity(
      opacity: dim ? staleOpacity : 1,
      child: Padding(
        padding: const .all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: spacing,
          children: children,
        ),
      ),
    ),
  );
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    super.key,
    required this.provider,
    required this.accent,
    required this.showUsed,
    required this.ringOrder,
  });

  final AiQuotaProvider provider;
  final Color accent;
  final bool showUsed;
  final String ringOrder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final data = provider.data;
    final windows = provider.orderedWindows(ringOrder);
    final resets = provider.bankedResets;
    final nameStyle = _style(
      context,
      14,
      color: colors.onSurface,
      weight: .w500,
    );
    return _Tile(
      dim: provider.stale,
      children: [
        Row(
          spacing: 8,
          children: [
            AiProviderLogo(provider, size: 24, color: colors.onSurface),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: .center,
                children: [
                  Text(provider.name, style: nameStyle),
                  if (aiText(data['plan']) case final plan?)
                    _Chip(
                      plan,
                      colors.secondaryContainer,
                      colors.onSecondaryContainer,
                    ),
                  if (aiText(data['incident']) case final incident?)
                    _Chip(
                      incident,
                      colors.errorContainer,
                      colors.onErrorContainer,
                    ),
                ],
              ),
            ),
            if (aiText(data['source']) case final source? when source != 'auto')
              Text(switch (source) {
                'oauth' => 'OAuth',
                'cli' => 'CLI',
                'api' => 'API',
                'web' || 'openai-web' => 'Web',
                _ => source,
              }, style: _style(context, 12)),
          ],
        ),
        // Outer ring first, then the windows that no ring shows.
        for (final window in [
          ...windows,
          for (final slot in quotaSlots)
            if (!windows.any((window) => window.slot == slot))
              ?provider.window(slot),
        ])
          _WindowRow(window, accent: accent, showUsed: showUsed),
        if (aiNumber(data['credits']) case final credits? when credits > 0)
          _BalanceRow(
            l10n.credits,
            l10n.amountLeft(
              amount: credits.toStringAsFixed(
                credits == credits.round() ? 0 : 1,
              ),
            ),
          ),
        if (resets.count > 0)
          _BankedResets(
            count: resets.count,
            next: resets.next,
            cards: resets.cards,
            now: provider.now,
          ),
      ],
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label, style: _style(context, 12))),
      Text(
        value,
        style: _style(
          context,
          12,
          color: Theme.of(context).colorScheme.onSurface,
          weight: .w500,
        ),
      ),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.background, this.foreground);

  final String label;
  final Color background, foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: background, borderRadius: .circular(99)),
    child: Padding(
      padding: const .symmetric(horizontal: 8, vertical: 2),
      child: Text(
        label,
        maxLines: 1,
        overflow: .ellipsis,
        style: _style(context, 11, color: foreground, weight: .w500),
      ),
    ),
  );
}

class _WindowRow extends StatelessWidget {
  const _WindowRow(this.window, {required this.accent, required this.showUsed});

  final AiQuotaWindow window;
  final Color accent;
  final bool showUsed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final compact = window.slot == 'tertiary';
    final percentValue = window.percentValue(showUsed: showUsed);
    final caption = switch (window.cadence) {
      '1W' => compact ? l10n.weekly : l10n.allModels,
      final cadence when cadence != window.name => l10n.quotaWindow(
        period: cadence.toLowerCase(),
      ),
      _ => null,
    };
    final (beforePercent, afterPercent) = messageParts(
      showUsed
          ? (percent) => l10n.percentUsed(percent: percent)
          : (percent) => l10n.percentLeft(percent: percent),
    );
    final reset = window.resetLabel;
    final pace = window.paceLabel;
    final pacePercent = window.pacePercent;
    final small = _style(context, 12);
    final valueStyle = _style(
      context,
      compact ? 12 : 20,
      color: window.low
          ? colors.error
          : compact
          ? colors.onSurfaceVariant
          : _headline(colors),
      weight: compact ? .w500 : .w700,
    );
    final paceStyle = small.copyWith(
      fontWeight: .w500,
      color: window.runningOut ? colors.error : null,
    );
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        Row(
          crossAxisAlignment: .baseline,
          textBaseline: .alphabetic,
          spacing: 8,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: window.name,
                      style: _style(
                        context,
                        compact ? 12 : 14,
                        color: colors.onSurface,
                        weight: .w500,
                      ),
                    ),
                    if (caption != null) TextSpan(text: '  $caption'),
                  ],
                ),
                style: small,
              ),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: beforePercent),
                  PercentText.span(context, '$percentValue', style: valueStyle),
                  TextSpan(text: afterPercent),
                ],
              ),
              style: small,
            ),
          ],
        ),
        _QuotaMeter(
          window,
          accent: accent,
          compact: compact,
          showUsed: showUsed,
        ),
        if (!compact && (reset != null || pace != null))
          Row(
            spacing: 4,
            children: [
              if (reset != null)
                SvgPicture.asset(
                  'assets/icons/ai_usage/schedule.svg',
                  width: 14,
                  height: 14,
                  colorFilter: ColorFilter.mode(
                    colors.onSurfaceVariant,
                    .srcIn,
                  ),
                ),
              Expanded(child: Text(reset ?? '', style: small)),
              if (pace != null)
                Expanded(
                  child: pacePercent != null
                      ? PercentText(
                          '${pacePercent.delta}',
                          message: pacePercent.reserve
                              ? (percent) => l10n.paceReserve(percent: percent)
                              : (percent) => l10n.paceDeficit(percent: percent),
                          textAlign: .end,
                          style: paceStyle,
                        )
                      : Text(pace, textAlign: .end, style: paceStyle),
                ),
            ],
          ),
      ],
    );
  }
}

class _QuotaMeter extends StatelessWidget {
  const _QuotaMeter(
    this.window, {
    required this.accent,
    required this.compact,
    required this.showUsed,
  });

  final AiQuotaWindow window;
  final Color accent;
  final bool compact, showUsed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final used = window.used / 100;
    final pace = window.expectedUsedFraction;
    final height = compact ? 4.0 : 8.0;
    final highlight = window.low ? colors.error : accent;
    final usedColor = showUsed ? highlight : colors.secondaryContainer;
    final remainingColor = showUsed ? colors.secondaryContainer : highlight;
    final outer = Radius.circular(height / 2);
    final inner = Radius.circular(height / 4);
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final usedWidth = width * used;
            final gap = used == 0 || used == 1
                ? 0.0
                : 4.0.clamp(0.0, width - usedWidth);
            return Stack(
              clipBehavior: .none,
              children: [
                if (used > 0)
                  Positioned(
                    left: 0,
                    width: usedWidth,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: usedColor,
                        borderRadius: .horizontal(
                          left: outer,
                          right: used == 1 ? outer : inner,
                        ),
                      ),
                    ),
                  ),
                if (used < 1)
                  Positioned(
                    left: usedWidth + gap,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: remainingColor,
                        borderRadius: .horizontal(
                          left: used == 0 ? outer : inner,
                          right: outer,
                        ),
                      ),
                    ),
                  ),
                if (!compact && width - usedWidth - gap >= 6)
                  Positioned(
                    right: 2,
                    top: 2,
                    child: SvgPicture.asset(
                      'assets/icons/ai_usage/stop.svg',
                      width: 4,
                      height: 4,
                      colorFilter: ColorFilter.mode(
                        showUsed ? highlight : colors.surfaceContainer,
                        .srcIn,
                      ),
                    ),
                  ),
                if (pace != null && width >= 2)
                  Positioned(
                    left: (width * pace - 1).clamp(0.0, width - 2),
                    top: compact ? -3 : -4,
                    bottom: compact ? -3 : -4,
                    width: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.onSurface,
                        borderRadius: .circular(1),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SpendTile extends StatelessWidget {
  const _SpendTile({required this.rows, required this.now});

  final List<Map<String, Object?>> rows;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = _style(context, 12);
    // Calendar arithmetic must not skip a date when the local offset changes.
    final date = DateTime.utc(now.year, now.month, now.day);
    final dates = [
      for (var i = 29; i >= 0; i--)
        date.subtract(Duration(days: i)).toIso8601String().substring(0, 10),
    ];
    final days = [
      for (final day in dates)
        [for (final row in rows) aiNumber(aiMap(row['daily'])[day]) ?? 0.0],
    ];
    final peak = days.map(_sum).fold(0.0, math.max);
    final total = rows.map((row) => aiNumber(row['total'])).nonNulls.toList();
    final tokens = rows.map((row) => aiNumber(row['tokens'])).nonNulls.toList();
    final (beforeToday, afterToday) = messageParts(
      (amount) => l10n.spendToday(amount: amount),
    );
    final (beforeMonth, afterMonth) = messageParts(
      (amount) => l10n.spendThirtyDays(amount: amount),
    );
    final hasToday = rows.any(
      (row) => aiMap(row['daily']).containsKey(dates.last),
    );
    final partial = rows.any((row) => row['partial'] == true);
    Color seriesColor(Map<String, Object?> row) =>
        aiProviderAccent('${row['id']}', colors, index: rows.indexOf(row));
    String dollars(double value) => '\$${value.toStringAsFixed(2)}';
    return _Tile(
      spacing: 10,
      children: [
        Row(
          spacing: 8,
          children: [
            Text(
              l10n.spend,
              style: _style(context, 14, color: colors.onSurface),
            ),
            Expanded(
              child: Text(
                partial
                    ? l10n.partialLocalEstimate
                    : l10n.localEstimateApiRates,
                textAlign: .end,
                style: small,
              ),
            ),
          ],
        ),
        if (rows.isEmpty)
          Text(l10n.spendUnavailable, style: small)
        else ...[
          Wrap(
            alignment: .spaceBetween,
            crossAxisAlignment: .end,
            spacing: 8,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: beforeToday, style: _style(context, 16)),
                    TextSpan(
                      text: hasToday ? dollars(_sum(days.last)) : '—',
                      style: _style(
                        context,
                        32,
                        color: _headline(colors),
                        weight: .w700,
                      ),
                    ),
                    TextSpan(text: afterToday, style: _style(context, 16)),
                  ],
                ),
              ),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: beforeMonth),
                    TextSpan(
                      text: total.isEmpty ? '—' : dollars(_sum(total)),
                      style: _style(
                        context,
                        16,
                        color: colors.onSurface,
                        weight: .w700,
                      ),
                    ),
                    TextSpan(text: afterMonth),
                  ],
                ),
                style: small,
              ),
            ],
          ),
          Semantics(
            label: l10n.dailyEstimatedSpendLast30Days,
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  for (final (day, values) in days.indexed)
                    Expanded(
                      child: Align(
                        alignment: .bottomCenter,
                        child: SizedBox(
                          width: 6,
                          child: Column(
                            mainAxisAlignment: .end,
                            children: [
                              if (_sum(values) == 0)
                                _bar(colors.outlineVariant, 2)
                              else
                                for (final (index, value)
                                    in values.indexed.toList().reversed)
                                  if (value > 0)
                                    _bar(
                                      seriesColor(
                                        rows[index],
                                      ).withValues(alpha: .45 + .55 * day / 29),
                                      value / peak * 40,
                                    ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Wrap(
            alignment: .spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final row in rows)
                if (aiNumber(row['total']) case final amount?)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '● ',
                          style: small.copyWith(color: seriesColor(row)),
                        ),
                        TextSpan(
                          text:
                              '${row['id'] == 'codex' ? 'Codex' : 'Claude'} ${dollars(amount)}',
                        ),
                      ],
                    ),
                    style: small,
                  ),
              if (tokens.isNotEmpty)
                Text(
                  l10n.tokenCount(count: _tokenLabel(_sum(tokens))),
                  style: small,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

Widget _bar(Color color, double height) => Container(
  height: height,
  decoration: BoxDecoration(color: color, borderRadius: .circular(3)),
);

double _sum(Iterable<double> values) =>
    values.fold(0, (sum, value) => sum + value);

String _tokenLabel(double value) => switch (value) {
  >= 1000000000 => '${(value / 1000000000).toStringAsFixed(1)}B',
  >= 1000000 => '${(value / 1000000).toStringAsFixed(1)}M',
  >= 1000 => '${(value / 1000).toStringAsFixed(1)}K',
  _ => value.round().toString(),
};
