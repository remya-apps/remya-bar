import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/bar_pill.dart';
import '../popups/bar_popup.dart';
import 'time_backend.dart';
import 'time_style.dart';
import 'time_text.dart';
import 'time_ticker.dart';

const timeKind = 'time';

/// The most urgent countdown, or the stopwatch when there is none.
class BarTime extends StatelessWidget {
  const BarTime({super.key, required this.backend});

  final TimeBackend backend;

  void _act(int id, String action) => unawaited(
    backend
        .act(id, action)
        .catchError((Object error) => debugPrint('Time action: $error')),
  );

  void _stopwatch(String action) => unawaited(
    backend
        .stopwatchAct(action)
        .catchError((Object error) => debugPrint('Stopwatch action: $error')),
  );

  @override
  Widget build(BuildContext context) => TimeTicker(
    backend: backend,
    builder: (context, now) {
      final item = backend.primary;
      final colors = Theme.of(context).colorScheme;
      final stopwatch = backend.stopwatch;
      final running = stopwatch?.startedMs != null;
      final others = item == null
          ? 0
          : backend.items.length - 1 + (backend.stopwatchActive ? 1 : 0);
      final (container, onContainer) =
          item?.alertColors(colors) ?? (null, null);
      final icon =
          item?.icon ?? (running ? Icons.timer_outlined : Icons.pause_rounded);
      final text = switch (item?.status) {
        null => formatElapsed(stopwatchElapsed(stopwatch, now)),
        'running' when item!.alarm => dueLabel(context, item.dueMs, now),
        'running' || 'paused' => formatRemaining(item!.remaining(now)),
        _ => item!.title,
      };
      final late = item == null ? 0 : now.millisecondsSinceEpoch - item.dueMs;
      final (detail, actions) = switch (item?.status) {
        null => (
          running ? null : l10n.paused,
          [
            if (running) ...[
              (l10n.lap, Icons.flag_rounded, () => _stopwatch('lap')),
              (l10n.pause, Icons.pause_rounded, () => _stopwatch('toggle')),
            ] else ...[
              (l10n.reset, Icons.replay_rounded, () => _stopwatch('reset')),
              (
                l10n.resume,
                Icons.play_arrow_rounded,
                () => _stopwatch('toggle'),
              ),
            ],
          ],
        ),
        'ringing' => (
          l10n.rightNow,
          [
            (l10n.snooze, Icons.snooze_rounded, () => _act(item!.id, 'snooze')),
            (
              l10n.dismiss,
              Icons.check_rounded,
              () => _act(item!.id, 'dismiss'),
            ),
          ],
        ),
        'missed' => (
          l10n.timeAgo(time: formatDistance(late)),
          [
            (
              l10n.dismiss,
              Icons.check_rounded,
              () => _act(item!.id, 'dismiss'),
            ),
          ],
        ),
        'finished' => (
          l10n.done,
          [(l10n.repeat, Icons.replay_rounded, () => _act(item!.id, 'reset'))],
        ),
        'running' when item!.alarm => (
          l10n.inTime(time: formatDistance(item.remaining(now))),
          [(l10n.cancel, Icons.close_rounded, () => _act(item.id, 'cancel'))],
        ),
        _ => (
          item!.status == 'paused' ? l10n.paused : null,
          [
            if (item.status == 'paused')
              (
                l10n.resume,
                Icons.play_arrow_rounded,
                () => _act(item.id, 'resume'),
              )
            else
              (l10n.pause, Icons.pause_rounded, () => _act(item.id, 'pause')),
            (l10n.cancel, Icons.close_rounded, () => _act(item.id, 'cancel')),
          ],
        ),
      };
      final urgent = item?.needsDismiss ?? false;
      final counting = item?.status == 'running' && !item!.alarm;
      final timed = counting || item?.status == 'paused';
      // As media: running content in primary, paused content muted.
      final tint =
          onContainer ??
          (counting || (item == null && running)
              ? colors.primary
              : item?.status == 'paused' || (item == null && !running)
              ? colors.onSurfaceVariant
              : null);
      return BarPill(
        color: container,
        padding: const .symmetric(horizontal: 12),
        expandedPadding: .only(left: 12, right: actions.isEmpty ? 14 : 8),
        semanticsLabel: item == null ? l10n.stopwatch : item.title,
        semanticsHint: text,
        onSecondaryTap: () => item == null
            ? _stopwatch('toggle')
            : urgent
            ? _act(item.id, 'dismiss')
            : item.alarm
            ? null
            : _act(item.id, 'toggle'),
        card: const BarPillCard(
          kind: timeKind,
          size: Size(420, 640),
          openOnTap: true,
          hoverOpens: false,
        ),
        background: timed
            ? BarPillProgress(
                value: item!.elapsedFraction(now),
                active: counting,
              )
            : null,
        builder: (context, state) {
          final attached =
              BarPopup.maybeOf(context)?.openCard.value == timeKind;
          final foreground = state.pressed || attached || tint == null
              ? state.foreground
              : tint;
          final muted = foreground.withValues(alpha: .8);
          // The clock's type.
          final style = Theme.of(context).textTheme.labelLarge!.copyWith(
            color: foreground,
            fontSize: 15,
            fontWeight: .w500,
            height: 1.25,
            letterSpacing: 0,
          );
          final label = [
            if (state.expanded && counting && item.label.isNotEmpty) item.label,
            ?detail,
          ].join('  ');
          return Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              Icon(icon, size: 18, color: foreground),
              if (item == null ||
                  item.status == 'running' ||
                  item.status == 'paused')
                TimeText(text, style: style)
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: style,
                  ),
                ),
              if (label.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: style.copyWith(fontSize: 13, color: muted),
                  ),
                ),
              if (others > 0 && !urgent)
                Text(
                  '+$others',
                  style: style.copyWith(fontSize: 13, color: muted),
                ),
              if (state.expanded || urgent)
                Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    for (final (label, icon, onTap) in actions)
                      _PillAction(
                        label: label,
                        icon: icon,
                        onTap: onTap,
                        background: foreground,
                        foreground: container ?? colors.surfaceContainerHigh,
                      ),
                  ],
                ),
            ],
          );
        },
      );
    },
  );
}

class _PillAction extends StatelessWidget {
  const _PillAction({
    required this.label,
    required this.icon,
    required this.onTap,
    required this.background,
    required this.foreground,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 24,
          child: Icon(icon, size: 16, color: foreground),
        ),
      ),
    ),
  );
}
