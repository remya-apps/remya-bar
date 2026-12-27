part of 'ai_usage_card.dart';

/// The banked reset count and nearest expiry; tapping lists every card.
class _BankedResets extends StatefulWidget {
  const _BankedResets({
    required this.count,
    required this.next,
    required this.cards,
    required this.now,
  });

  final int count;
  final DateTime? next;
  final List<AiBankedReset> cards;
  final DateTime now;

  @override
  State<_BankedResets> createState() => _BankedResetsState();
}

class _BankedResetsState extends State<_BankedResets> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = _style(context, 12);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 300);
    final expandable = widget.cards.isNotEmpty;
    final expanded = expandable && _expanded;
    final next = widget.next;
    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: .circular(12),
      clipBehavior: .antiAlias,
      child: AnimatedSize(
        duration: duration,
        curve: Easing.emphasizedDecelerate,
        alignment: .topCenter,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              button: expandable,
              expanded: expandable ? expanded : null,
              child: InkWell(
                onTap: expandable
                    ? () => setState(() => _expanded = !expanded)
                    : null,
                child: Padding(
                  padding: const .symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    spacing: 8,
                    children: [
                      Text(
                        l10n.bankedResets,
                        style: small.copyWith(
                          color: colors.onSurface,
                          fontWeight: .w500,
                        ),
                      ),
                      _Chip(
                        '${widget.count}',
                        colors.secondaryContainer,
                        colors.onSecondaryContainer,
                      ),
                      Expanded(
                        child: next == null
                            ? const SizedBox.shrink()
                            : _NextExpiry(next, widget.now),
                      ),
                      if (expandable)
                        AnimatedRotation(
                          turns: expanded ? .5 : 0,
                          duration: duration,
                          curve: Easing.emphasizedDecelerate,
                          child: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (expanded)
              Padding(
                padding: const .all(12),
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    for (final card in widget.cards)
                      _BankedResetRow(card, widget.now),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NextExpiry extends StatelessWidget {
  const _NextExpiry(this.expires, this.now);

  final DateTime expires;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = _expiryColor(colors, expires, now) ?? colors.onSurfaceVariant;
    final left = aiDuration(expires.difference(now));
    return Row(
      mainAxisAlignment: .end,
      spacing: 4,
      children: [
        SvgPicture.asset(
          'assets/icons/ai_usage/schedule.svg',
          width: 14,
          height: 14,
          colorFilter: ColorFilter.mode(color, .srcIn),
        ),
        Flexible(
          child: Text(
            l10n.timeLeft(time: left),
            semanticsLabel: l10n.nextExpiresIn(time: left),
            maxLines: 1,
            overflow: .ellipsis,
            style: _style(context, 12, color: color),
          ),
        ),
      ],
    );
  }
}

/// A card that lapses within a day needs attention.
Color? _expiryColor(ColorScheme colors, DateTime expires, DateTime now) =>
    expires.difference(now) < const Duration(days: 1) ? colors.error : null;

class _BankedResetRow extends StatelessWidget {
  const _BankedResetRow(this.card, this.now);

  final AiBankedReset card;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final small = _style(context, 12);
    final formats = RemyaFormats.of(context);
    final expires = card.expires?.toLocal();
    final urgent = expires == null ? null : _expiryColor(colors, expires, now);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 2,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                card.title,
                maxLines: 1,
                overflow: .ellipsis,
                style: small.copyWith(color: colors.onSurface),
              ),
            ),
            Text(
              expires == null
                  ? l10n.noExpiry
                  : l10n.timeLeft(time: aiDuration(expires.difference(now))),
              style: small.copyWith(
                color: urgent ?? colors.onSurface,
                fontWeight: .w500,
              ),
            ),
          ],
        ),
        if (expires != null)
          Text(
            l10n.expiresAt(
              date: formats.shortDate(expires),
              time: formats.time(expires),
            ),
            style: _style(context, 11),
          ),
      ],
    );
  }
}
