part of 'time_panel.dart';

/// One countdown: a status badge with progress, the time, and quick actions.
class CountdownRow extends StatelessWidget {
  const CountdownRow({
    super.key,
    required this.item,
    required this.now,
    required this.selected,
    required this.pinned,
    required this.onAction,
    required this.onPin,
    required this.onTap,
  });

  final Countdown item;
  final DateTime now;
  final bool selected;
  final bool pinned;
  final ValueChanged<String> onAction;
  final VoidCallback onPin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final urgent = item.needsDismiss;
    final alert = item.alertColors(colors);
    final (background, foreground) =
        alert ?? (colors.surfaceContainerHigh, colors.onSurface);
    final muted = alert?.$2 ?? colors.onSurfaceVariant;
    final (badge, onBadge) = switch (item.status) {
      _ when urgent => (foreground, background),
      'paused' => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
      'finished' => (colors.primary, colors.onPrimary),
      _ => (colors.primaryContainer, colors.onPrimaryContainer),
    };
    final due = item.dueMs == 0 ? '' : dueLabel(context, item.dueMs, now);
    final late = now.millisecondsSinceEpoch - item.dueMs;
    // Only an override is worth the width: timers notify, alarms ring.
    final mode = item.ring == item.alarm
        ? ''
        : item.ring
        ? l10n.ringsLower
        : l10n.notifiesLower;
    final ticking =
        !item.alarm && (item.status == 'running' || item.status == 'paused');
    final (title, details) = switch (item.status) {
      'ringing' => (item.title, [due, l10n.rightNow]),
      'missed' => (item.title, [due, l10n.timeAgo(time: formatDistance(late))]),
      'finished' => (item.title, [l10n.done]),
      'running' when item.alarm => (
        due,
        [
          item.title,
          l10n.inTime(time: formatDistance(item.remaining(now))),
          mode,
        ],
      ),
      'paused' => (
        formatRemaining(item.remaining(now)),
        [item.title, l10n.pausedLower],
      ),
      _ => (
        formatRemaining(item.remaining(now)),
        [item.title, l10n.endsAt(time: due), mode],
      ),
    };
    final actions = <(String, IconData, VoidCallback, bool)>[
      if (urgent) ...[
        (l10n.snooze, Icons.snooze_rounded, () => onAction('snooze'), false),
        (l10n.dismiss, Icons.check_rounded, () => onAction('dismiss'), false),
      ] else if (item.status == 'finished') ...[
        (l10n.repeat, Icons.replay_rounded, () => onAction('reset'), false),
        (l10n.dismiss, Icons.check_rounded, () => onAction('dismiss'), false),
      ] else ...[
        (
          pinned ? l10n.unpin : l10n.pin,
          pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
          onPin,
          pinned,
        ),
        if (!item.alarm)
          item.status == 'paused'
              ? (
                  l10n.resume,
                  Icons.play_arrow_rounded,
                  () => onAction('resume'),
                  false,
                )
              : (
                  l10n.pause,
                  Icons.pause_rounded,
                  () => onAction('pause'),
                  false,
                ),
        (l10n.cancel, Icons.close_rounded, () => onAction('cancel'), false),
      ],
    ];
    final titleStyle = theme.textTheme.titleLarge!.copyWith(
      fontSize: 20,
      height: 1.2,
      fontWeight: .w500,
      color: foreground,
    );
    return Semantics(
      container: true,
      selected: selected,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: .circular(20),
          side: selected ? BorderSide(color: colors.primary, width: 2) : .none,
        ),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          // Focus stays on the panel, which owns the row shortcuts.
          canRequestFocus: false,
          child: Padding(
            padding: const .fromLTRB(10, 10, 10, 10),
            child: Row(
              spacing: 12,
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: Stack(
                    alignment: .center,
                    children: [
                      if (ticking)
                        SizedBox.expand(
                          child: CircularProgressIndicator(
                            value: 1 - item.elapsedFraction(now),
                            strokeWidth: 3,
                            color: colors.primary,
                            backgroundColor: colors.surfaceContainerHighest,
                          ),
                        ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: badge, shape: .circle),
                        child: Icon(item.icon, size: 18, color: onBadge),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 2,
                    children: [
                      if (ticking)
                        TimeText(title, style: titleStyle)
                      else
                        Text(
                          title,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: titleStyle,
                        ),
                      Text(
                        details.where((part) => part.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    for (final (label, icon, onTap, active) in actions)
                      IconButton(
                        tooltip: label,
                        onPressed: onTap,
                        iconSize: 18,
                        icon: Icon(icon),
                        style: roundIconStyle(
                          36,
                          background: urgent
                              ? foreground
                              : active
                              ? colors.secondaryContainer
                              : colors.surfaceContainerHighest,
                          foreground: urgent
                              ? background
                              : active
                              ? colors.onSecondaryContainer
                              : colors.onSurface,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
