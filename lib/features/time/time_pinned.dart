import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/floating_drag.dart';
import 'time_backend.dart';
import 'time_ticker.dart';

const timePinnedKind = 'time-pinned';
const timePinnedSize = Size(240, 112);

/// The pinned countdown or stopwatch, kept above other windows.
class TimePinned extends StatelessWidget {
  const TimePinned({super.key, required this.channel, required this.backend});

  final MethodChannel channel;
  final TimeBackend backend;

  Future<T?> _call<T>(String action, [Object? value]) => channel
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
      final (background, foreground) = switch (item?.status) {
        'ringing' => (colors.errorContainer, colors.onErrorContainer),
        'missed' => (colors.tertiaryContainer, colors.onTertiaryContainer),
        'finished' => (colors.primaryContainer, colors.onPrimaryContainer),
        _ => (colors.surfaceContainer, colors.onSurface),
      };
      final running = item == null
          ? backend.stopwatch?.startedMs != null
          : item.status == 'running';
      final value = switch (item?.status) {
        null => formatElapsed(stopwatchElapsed(backend.stopwatch, now)),
        'ringing' => 'Now',
        'missed' => 'Missed',
        'finished' => 'Done',
        _ => formatRemaining(item!.remaining(now)),
      };
      void act(String action) => _run(
        item == null
            ? backend.stopwatchAct(action)
            : backend.act(item.id, action),
      );
      final actions = <(String, IconData, String)>[
        if (urgent) ...[
          ('Snooze', Icons.snooze_rounded, 'snooze'),
          ('Dismiss', Icons.check_rounded, 'dismiss'),
        ] else ...[
          if (item == null) ('Reset', Icons.replay_rounded, 'reset'),
          if (item == null || !item.alarm && item.status != 'finished')
            running
                ? ('Pause', Icons.pause_rounded, 'toggle')
                : ('Resume', Icons.play_arrow_rounded, 'toggle'),
        ],
      ];
      return Padding(
        // The surface leaves room for the shadow.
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
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              FloatingDrag(
                action: _call<void>,
                readCursor: () => _call<Map<Object?, Object?>>('cursor'),
                child: Padding(
                  padding: const .fromLTRB(16, 6, 6, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item?.title ?? 'Stopwatch',
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: foreground,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Unpin',
                        onPressed: () => _run(backend.pin(null)),
                        iconSize: 16,
                        color: foreground,
                        icon: const Icon(Icons.close_rounded),
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(32),
                          minimumSize: const Size.square(32),
                          padding: .zero,
                          tapTargetSize: .shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const .fromLTRB(16, 0, 12, 6),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: .scaleDown,
                          alignment: .centerLeft,
                          child: Text(
                            value,
                            style: theme.textTheme.headlineLarge?.copyWith(
                              fontSize: 36,
                              fontWeight: .bold,
                              color: foreground,
                            ),
                          ),
                        ),
                      ),
                      for (final (label, icon, action) in actions)
                        IconButton.filled(
                          tooltip: label,
                          onPressed: () => act(action),
                          icon: Icon(icon),
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(40),
                            minimumSize: const Size.square(40),
                            padding: .zero,
                            backgroundColor: urgent
                                ? foreground
                                : colors.primary,
                            foregroundColor: urgent
                                ? background
                                : colors.onPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (item != null && !item.alarm && !urgent)
                LinearProgressIndicator(
                  value: 1 - item.elapsedFraction(now),
                  minHeight: 4,
                ),
            ],
          ),
        ),
      );
    },
  );
}
