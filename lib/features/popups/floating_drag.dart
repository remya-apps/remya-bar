import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

/// Moves the floating surface it sits on. Positions come from the compositor,
/// because the surface moves under the pointer.
class FloatingDrag extends StatefulWidget {
  const FloatingDrag({
    super.key,
    required this.action,
    required this.readCursor,
    required this.child,
    this.onCrossing,
  });

  final Future<Object?> Function(String, [Object?]) action;

  /// Whether the pointer is over another output, where a drop moves the
  /// surface. Layer surfaces cannot follow it there during the drag.
  final ValueChanged<bool>? onCrossing;
  final Future<Map<Object?, Object?>?> Function() readCursor;
  final Widget child;

  @override
  State<FloatingDrag> createState() => _FloatingDragState();
}

class _FloatingDragState extends State<FloatingDrag> {
  Future<void>? _update;
  Future<Offset?>? _origin;
  Offset _touchDelta = .zero;

  Future<Offset?> _cursor() async {
    try {
      final data = await widget.readCursor();
      return data == null
          ? null
          : Offset(
              (data['x'] as num).toDouble(),
              (data['y'] as num).toDouble(),
            );
    } catch (error) {
      debugPrint('Floating drag cursor: $error');
      return null;
    }
  }

  bool _crossing = false;

  void _cross(bool crossing) {
    if (crossing == _crossing) return;
    _crossing = crossing;
    widget.onCrossing?.call(crossing);
  }

  Future<void> _start(DragStartDetails details) async {
    _touchDelta = .zero;
    _origin = details.kind == PointerDeviceKind.touch ? null : _cursor();
    await widget.action('drag-start');
  }

  Future<void> _move({bool drop = false}) async {
    final request = _origin;
    final origin = await request;
    final cursor = origin == null ? null : await _cursor();
    if (!mounted || _origin != request) return;
    if (origin != null && cursor != null) {
      final delta = cursor - origin;
      final crossing = await widget.action(drop ? 'drag-end' : 'drag', [
        delta.dx.round(),
        delta.dy.round(),
        cursor.dx.round(),
        cursor.dy.round(),
      ]);
      if (mounted) _cross(!drop && crossing == true);
    } else if (drop) {
      await widget.action('drag-end');
    }
  }

  void _drag(DragUpdateDetails details) {
    if (_origin == null) {
      // shortcut: touch moves on release until the compositor supplies global touch coordinates.
      _touchDelta += details.delta;
      return;
    }
    _update ??= _move().whenComplete(() => _update = null);
  }

  Future<void> _end({bool canceled = false}) async {
    final request = _origin;
    final delta = _touchDelta;
    await _update;
    if (!mounted || _origin != request) return;
    _cross(false);
    if (canceled) {
      await widget.action('drag-end');
    } else if (request == null) {
      await widget.action('drag-end', [delta.dx.round(), delta.dy.round()]);
    } else {
      await _move(drop: true);
    }
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: GestureDetector(
      behavior: .opaque,
      onDoubleTap: () => widget.action('reset-position'),
      onPanStart: _start,
      onPanUpdate: _drag,
      onPanEnd: (_) => _end(),
      onPanCancel: () => _end(canceled: true),
      child: widget.child,
    ),
  );
}
