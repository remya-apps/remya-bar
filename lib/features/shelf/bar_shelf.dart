import 'package:material_ui/material_ui.dart';

import '../../widgets/bar_pill.dart';
import 'shelf_backend.dart';

const shelfKind = 'shelf';
const shelfSize = Size(420, 480);

/// Opens the shelf, and becomes a drop target while something is dragged.
class BarShelf extends StatefulWidget {
  const BarShelf({
    super.key,
    required this.backend,
    required this.open,
    required this.dragging,
    required this.onToggle,
  });

  final ShelfBackend backend;
  final bool open;
  final bool dragging;
  final void Function(Rect anchor, double scale) onToggle;

  @override
  State<BarShelf> createState() => BarShelfState();
}

class BarShelfState extends State<BarShelf> {
  final _pill = GlobalKey();

  Rect? get anchor {
    final box = _pill.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize
        ? null
        : box.localToGlobal(.zero) & box.size;
  }

  void _toggle() {
    final rect = anchor;
    if (rect == null) return;
    widget.onToggle(rect, MediaQuery.textScalerOf(context).scale(1));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.backend, widget.backend.arrival]),
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final arrival = widget.backend.arrival.value;
      final highlighted = widget.dragging || widget.open || arrival != null;
      final fresh = widget.backend.newCount;
      return BarPill(
        pillKey: _pill,
        color: highlighted
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        padding: .symmetric(horizontal: widget.dragging ? 48 : 12),
        semanticsLabel: 'Shelf',
        semanticsHint: '${widget.backend.items.length} items',
        onTap: _toggle,
        builder: (context, state) {
          final foreground = highlighted && !state.pressed
              ? colors.onPrimaryContainer
              : state.foreground;
          final style = Theme.of(context).textTheme.labelLarge?.copyWith(
            color: foreground,
            fontSize: 15,
            height: 1.25,
            letterSpacing: 0,
          );
          final text = widget.dragging
              ? 'Drop to shelf'
              : arrival?.title ?? '${widget.backend.items.length}';
          return Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              Icon(
                arrival != null && !widget.dragging
                    ? Icons.download_rounded
                    : Icons.inbox_rounded,
                size: 18,
                color: foreground,
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: style,
                ),
              ),
              if (state.expanded &&
                  fresh > 0 &&
                  arrival == null &&
                  !widget.dragging)
                Text('$fresh new', style: style?.copyWith(fontSize: 13)),
            ],
          );
        },
      );
    },
  );
}
