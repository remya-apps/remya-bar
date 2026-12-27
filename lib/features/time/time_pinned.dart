import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../popups/floating_drag.dart';
import 'time_backend.dart';
import 'time_style.dart';
import 'time_text.dart';
import 'time_ticker.dart';

const timePinnedKind = 'time-pinned';

/// Includes 20 logical pixels around the card for its shadow.
const timePinnedSize = Size(312, 148);

/// The pinned countdown or stopwatch, kept above other windows.
class TimePinned extends StatefulWidget {
  const TimePinned({super.key, required this.channel, required this.backend});

  final MethodChannel channel;
  final TimeBackend backend;

  @override
  State<TimePinned> createState() => _TimePinnedState();
}

class _TimePinnedState extends State<TimePinned> {
  /// A drop now moves the card to the output under the pointer.
  bool _crossing = false;

  TimeBackend get backend => widget.backend;

  Future<T?> _call<T>(String action, [Object? value]) => widget.channel
      .invokeMethod<T>('action', {'action': 'pinned.$action', 'value': ?value});

  void _run(Future<void> request) => unawaited(
    request.catchError((Object error) => debugPrint('Pinned time: $error')),
  );

  @override
  Widget build(BuildContext context) => TimeTicker(
    backend: backend,
    builder: (context, now) {
      final target = backend.pinned;
      if (target == null) return const SizedBox.shrink();
      final item = backend.items.where((item) => item.id == target).firstOrNull;
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final urgent = item?.needsDismiss ?? false;
      final status = item?.status;
      final (background, foreground) =
          item?.alertColors(colors) ??
          (colors.surfaceContainer, colors.onSurface);
      final stopwatch = backend.stopwatch;
      final running = item == null
          ? stopwatch?.startedMs != null
          : status == 'running';
      final laps = stopwatch?.lapsMs.length ?? 0;
      final due = item == null || item.dueMs == 0
          ? ''
          : dueLabel(context, item.dueMs, now);
      final value = switch (status) {
        null => formatElapsed(stopwatchElapsed(stopwatch, now)),
        'ringing' => l10n.now,
        'missed' => l10n.missed,
        'finished' => l10n.done,
        _ => formatRemaining(item!.remaining(now)),
      };
      final detail = switch (status) {
        null when laps > 0 => l10n.lapNumber(number: laps),
        null => running || !backend.stopwatchActive ? '' : l10n.paused,
        'paused' => l10n.paused,
        'running' when !item!.alarm => l10n.endsAt(time: due),
        'finished' => '',
        _ => l10n.atTime(time: due),
      };
      final icon = item?.icon ?? Icons.timer_outlined;
      void act(String action) => _run(
        item == null
            ? backend.stopwatchAct(action)
            : backend.act(item.id, action),
      );
      // The last action is the main one.
      final actions = <(String, IconData, String)>[
        if (urgent) ...[
          (l10n.snooze, Icons.snooze_rounded, 'snooze'),
          (l10n.dismiss, Icons.check_rounded, 'dismiss'),
        ] else if (status == 'finished') ...[
          (l10n.dismiss, Icons.check_rounded, 'dismiss'),
          (l10n.repeat, Icons.replay_rounded, 'reset'),
        ] else if (item == null) ...[
          if (running)
            (l10n.lap, Icons.flag_rounded, 'lap')
          else if (backend.stopwatchActive)
            (l10n.reset, Icons.replay_rounded, 'reset'),
          running
              ? (l10n.pause, Icons.pause_rounded, 'toggle')
              : (
                  backend.stopwatchActive ? l10n.resume : l10n.start,
                  Icons.play_arrow_rounded,
                  'toggle',
                ),
        ] else if (!item.alarm) ...[
          running
              ? (l10n.n1MinMore, Icons.more_time_rounded, 'add1')
              : (l10n.restart, Icons.replay_rounded, 'reset'),
          running
              ? (l10n.pause, Icons.pause_rounded, 'toggle')
              : (l10n.resume, Icons.play_arrow_rounded, 'toggle'),
        ],
      ];
      final muted = foreground.withValues(alpha: .75);
      ButtonStyle small() => roundIconStyle(32, foreground: muted);
      return Padding(
        padding: const .all(20),
        child: Material(
          color: background,
          elevation: 6,
          shadowColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: .circular(28),
            side: BorderSide(color: colors.surfaceContainerHighest),
          ),
          clipBehavior: .antiAlias,
          child: Stack(
            fit: .expand,
            children: [
              Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const .fromLTRB(0, 6, 6, 0),
                    child: Row(
                      children: [
                        // Buttons stay outside: the drag's double tap would delay them.
                        Expanded(
                          child: FloatingDrag(
                            action: _call<Object?>,
                            onCrossing: (crossing) =>
                                setState(() => _crossing = crossing),
                            readCursor: () =>
                                _call<Map<Object?, Object?>>('cursor'),
                            child: Padding(
                              padding: const .fromLTRB(16, 8, 6, 8),
                              child: Row(
                                spacing: 6,
                                children: [
                                  Icon(icon, size: 16, color: foreground),
                                  Expanded(
                                    child: Text.rich(
                                      TextSpan(
                                        text: item?.title ?? l10n.stopwatch,
                                        children: [
                                          if (detail.isNotEmpty)
                                            TextSpan(
                                              text: '  $detail',
                                              style: TextStyle(
                                                color: muted,
                                                fontWeight: .w400,
                                              ),
                                            ),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      style: theme.textTheme.labelLarge
                                          ?.copyWith(color: foreground),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.time,
                          onPressed: backend.requestShow,
                          iconSize: 16,
                          icon: const Icon(Icons.open_in_new_rounded),
                          style: small(),
                        ),
                        IconButton(
                          tooltip: l10n.unpin,
                          onPressed: () => _run(backend.pin(null)),
                          iconSize: 16,
                          icon: const Icon(Icons.push_pin_rounded),
                          style: small(),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const .fromLTRB(16, 0, 12, 8),
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: .scaleDown,
                              alignment: .centerLeft,
                              // Fixed digit width, so the scale does not pulse.
                              child: TimeText(
                                value,
                                style: theme.textTheme.headlineLarge!.copyWith(
                                  fontSize: 38,
                                  fontWeight: .bold,
                                  color: foreground,
                                ),
                              ),
                            ),
                          ),
                          for (final (index, (label, icon, action))
                              in actions.indexed)
                            _PinnedAction(
                              label: label,
                              icon: icon,
                              main: index == actions.length - 1,
                              urgent: urgent,
                              background: background,
                              foreground: foreground,
                              onPressed: () => act(action),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (item != null &&
                      !item.alarm &&
                      (running || status == 'paused'))
                    LinearProgressIndicator(
                      value: 1 - item.elapsedFraction(now),
                      minHeight: 4,
                    ),
                ],
              ),
              if (_crossing)
                // Stays under the pointer's path while the drop target is elsewhere.
                IgnorePointer(
                  child: ColoredBox(
                    color: colors.primary,
                    child: Column(
                      mainAxisAlignment: .center,
                      spacing: 6,
                      children: [
                        Icon(Icons.open_with_rounded, color: colors.onPrimary),
                        Text(
                          l10n.releaseToMove,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _PinnedAction extends StatelessWidget {
  const _PinnedAction({
    required this.label,
    required this.icon,
    required this.main,
    required this.urgent,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool main;
  final bool urgent;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (fill, ink) = switch ((urgent, main)) {
      (true, _) => (foreground, background),
      (false, true) => (colors.primary, colors.onPrimary),
      (false, false) => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
    };
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon),
      style: roundIconStyle(44, background: fill, foreground: ink),
    );
  }
}
