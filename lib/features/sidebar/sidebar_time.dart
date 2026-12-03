part of 'right_sidebar.dart';

class _SidebarTime extends StatelessWidget {
  const _SidebarTime({
    required this.pad,
    required this.focusRequest,
    required this.onClose,
  });

  final double pad;
  final int focusRequest;
  final VoidCallback onClose;

  @override
  // The panel scrolls itself and keeps its key hints at the bottom.
  Widget build(BuildContext context) => Padding(
    padding: .symmetric(horizontal: pad),
    child: TimePanel(
      backend: TimeBackend.instance,
      focusRequest: focusRequest,
      onClose: onClose,
      closeLabel: 'Back',
    ),
  );
}

// Counts instead of times: the tile is rebuilt with sidebar data, not seconds.
String sidebarTimeLabel() {
  final backend = TimeBackend.instance;
  final count = backend.items.length;
  if (count > 0) return count == 1 ? '1 countdown' : '$count countdowns';
  return backend.stopwatchActive ? 'Stopwatch' : 'None';
}
