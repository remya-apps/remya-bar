part of 'time_panel.dart';

class TimeStopwatch extends StatelessWidget {
  const TimeStopwatch({
    super.key,
    required this.backend,
    required this.onAction,
    required this.onPin,
  });

  final TimeBackend backend;
  final ValueChanged<String> onAction;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = backend.stopwatch;
    final running = state?.startedMs != null;
    final pinned = backend.pinned == 0;
    Widget button(String label, IconData icon, VoidCallback? onTap) =>
        IconButton.filledTonal(
          tooltip: label,
          onPressed: onTap,
          icon: Icon(icon),
          style: roundIconStyle(48),
        );
    return Container(
      padding: const .all(20),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: .circular(28),
      ),
      child: Column(
        spacing: 12,
        children: [
          FittedBox(
            fit: .scaleDown,
            child: _StopwatchValue(
              state: state,
              style: theme.textTheme.displayLarge!.copyWith(
                color: colors.onPrimaryContainer,
                fontSize: 64,
                height: 1.1,
                fontWeight: .w500,
              ),
            ),
          ),
          Row(
            mainAxisAlignment: .center,
            spacing: 8,
            children: [
              button(
                l10n.reset,
                Icons.replay_rounded,
                backend.stopwatchActive ? () => onAction('reset') : null,
              ),
              IconButton.filled(
                tooltip: running ? l10n.pause : l10n.start,
                onPressed: () => onAction('toggle'),
                icon: Icon(
                  running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                style: roundIconStyle(48),
              ),
              button(
                l10n.lap,
                Icons.flag_rounded,
                running ? () => onAction('lap') : null,
              ),
              button(
                pinned ? l10n.unpin : l10n.pin,
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                onPin,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Laps, newest first, as aligned columns.
class _Laps extends StatelessWidget {
  const _Laps({required this.laps});

  final List<int> laps;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        for (var index = laps.length - 1; index >= 0; index--)
          DefaultTextStyle.merge(
            // Columns of digits line up.
            style: const TextStyle(fontFeatures: [.tabularFigures()]),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Text(
                    l10n.lapNumber(number: index + 1),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                Text(
                  '+${formatElapsed(laps[index] - (index == 0 ? 0 : laps[index - 1]), tenths: true)}',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                Text(formatElapsed(laps[index], tenths: true)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Shows tenths, refreshing itself only while running and visible.
class _StopwatchValue extends StatefulWidget {
  const _StopwatchValue({required this.state, required this.style});

  final api.StopwatchState? state;
  final TextStyle style;

  @override
  State<_StopwatchValue> createState() => _StopwatchValueState();
}

class _StopwatchValueState extends State<_StopwatchValue> {
  Timer? _timer;

  void _sync() {
    final run =
        widget.state?.startedMs != null && TickerMode.valuesOf(context).enabled;
    if (!run) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_StopwatchValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TimeText(
    formatElapsed(stopwatchElapsed(widget.state, DateTime.now()), tenths: true),
    style: widget.style,
  );
}
