import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/bar_pill.dart';
import '../popups/bar_card_surface.dart';
import 'shelf_backend.dart';

const shelfKind = 'shelf';
const emptyShelfSize = Size(288, 152);

/// 760 leaves the list about as wide as its 344-wide preview.
Size shelfSize(ShelfBackend backend) =>
    backend.items.isEmpty ? emptyShelfSize : const Size(760, 588);

/// The card window for [shelfSize], with room for the card's shadow.
Size shelfWindowSize(ShelfBackend backend) =>
    BarCardSurface.shadowInsets.inflateSize(shelfSize(backend));

/// Opens the shelf card, and becomes a drop target while something is dragged.
class BarShelf extends StatefulWidget {
  const BarShelf({super.key, required this.backend, required this.dragging});

  final ShelfBackend backend;
  final bool dragging;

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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.backend, widget.backend.arrival]),
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final arrival = widget.backend.arrival.value;
      final tinted = widget.dragging || arrival != null;
      final fresh = widget.backend.newCount;
      final count = widget.backend.items.length;
      return BarPill(
        pillKey: _pill,
        color: tinted ? colors.tertiaryContainer : null,
        foreground: tinted ? colors.onTertiaryContainer : null,
        padding: .symmetric(horizontal: widget.dragging ? 48 : 12),
        semanticsLabel: l10n.shelf,
        semanticsHint: l10n.itemCount(count: count),
        card: BarPillCard(
          kind: shelfKind,
          size: shelfSize(widget.backend),
          data: {'dragging': widget.dragging},
          openOnTap: true,
        ),
        builder: (context, state) {
          final style = Theme.of(context).textTheme.labelLarge?.copyWith(
            color: state.foreground,
            fontSize: 15,
            height: 1.25,
            letterSpacing: 0,
          );
          final text = widget.dragging
              ? l10n.dropToShelf
              : arrival?.title ?? (count > 0 ? '$count' : null);
          return Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              Icon(
                arrival != null && !widget.dragging
                    ? Icons.download_rounded
                    : Icons.inbox_rounded,
                size: 18,
                color: state.foreground,
              ),
              if (text != null)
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
                Text(
                  l10n.newCount(count: fresh),
                  style: style?.copyWith(fontSize: 13),
                ),
            ],
          );
        },
      );
    },
  );
}
