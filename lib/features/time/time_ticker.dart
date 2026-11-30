import 'package:material_ui/material_ui.dart';

import '../clock/bar_clock.dart';
import 'time_backend.dart';

/// Rebuilds with the backend, and on the clock only while a value is moving and
/// this part of the tree is visible.
class TimeTicker extends StatefulWidget {
  const TimeTicker({super.key, required this.backend, required this.builder});

  final TimeBackend backend;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<TimeTicker> createState() => _TimeTickerState();
}

class _TimeTickerState extends State<TimeTicker> {
  bool _visible = false;
  bool? _seconds;

  @override
  void initState() {
    super.initState();
    widget.backend.addListener(_changed);
  }

  @override
  void didUpdateWidget(TimeTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backend == widget.backend) return;
    oldWidget.backend.removeListener(_changed);
    widget.backend.addListener(_changed);
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  void _changed() {
    _sync();
    if (mounted) setState(() {});
  }

  void _sync() {
    final seconds = _visible ? widget.backend.tickSeconds : null;
    if (seconds == _seconds) return;
    _seconds = seconds;
    if (seconds == null) {
      barClockSource.detach(_tick);
    } else {
      barClockSource.attach(_tick, seconds: seconds);
    }
  }

  void _tick(DateTime _) => setState(() {});

  @override
  void dispose() {
    widget.backend.removeListener(_changed);
    barClockSource.detach(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}
