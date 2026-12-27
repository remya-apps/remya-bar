import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';

/// Opacity of pill content that shows out-of-date data.
const staleOpacity = .6;

/// Whether data retrieved at [updated] is older than [staleAfterMinutes].
bool isStale(DateTime? updated, DateTime now, int staleAfterMinutes) =>
    updated != null &&
    now.difference(updated) >= Duration(minutes: staleAfterMinutes);

/// Labels for `stale-after` setting choices, such as `30 min` or `2 hr`.
Map<int, String> staleAfterLabels(Iterable<int> minutes) => {
  for (final value in minutes)
    value: value < 60
        ? l10n.minutes(minutes: value)
        : l10n.hoursShort(hours: value ~/ 60),
};

/// Setting title and detail shared by every `stale-after` row.
String get staleAfterTitle => l10n.markAsOutOfDateAfter;
String get staleAfterDetail => l10n.dimmedInTheBarUntilTheNext;

/// A concise age of retrieved data, such as `Updated 42 min ago`.
String updatedAgo(Duration age) => switch (age) {
  _ when age.inMinutes < 1 => l10n.updatedJustNow,
  _ when age.inHours < 1 => l10n.updatedMinutesAgo(minutes: age.inMinutes),
  _ when age.inDays < 1 => l10n.updatedHoursAgo(hours: age.inHours),
  _ when age.inDays == 1 => l10n.updatedDaysAgo(count: 1),
  _ => l10n.updatedDaysAgo(count: age.inDays),
};

/// A status row at the top of a card: out-of-date data or a sync problem.
class BarStatusBanner extends StatelessWidget {
  const BarStatusBanner({
    super.key,
    required this.message,
    required this.icon,
    this.detail,
    this.action,
    this.onAction,
    this.error = false,
  });

  final String message;
  final String? detail;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  /// Errors use the error container; out-of-date data uses the secondary one.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background = error
        ? colors.errorContainer
        : colors.secondaryContainer;
    final foreground = error
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    final style = theme.textTheme.bodySmall?.copyWith(color: foreground);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: background,
        borderRadius: const .all(.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: .fromLTRB(14, 6, action == null ? 14 : 6, 6),
            child: Row(
              spacing: 8,
              children: [
                Icon(icon, size: 18, color: foreground),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: message),
                        if (detail != null)
                          TextSpan(
                            text: '\n$detail',
                            style: TextStyle(
                              color: foreground.withValues(alpha: .8),
                            ),
                          ),
                      ],
                    ),
                    style: style,
                  ),
                ),
                if (action != null)
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: foreground,
                      textStyle: style?.copyWith(fontWeight: .w500),
                    ),
                    child: Text(action!),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
