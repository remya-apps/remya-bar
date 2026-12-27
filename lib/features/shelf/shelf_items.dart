part of 'shelf_panel.dart';

class _ShelfRow extends StatefulWidget {
  const _ShelfRow({
    super.key,
    required this.item,
    required this.now,
    required this.selected,
    required this.cursorKey,
    required this.onHover,
    required this.onSelect,
    required this.onOpen,
    required this.onEdit,
    required this.onOpenLocation,
    required this.onCopy,
    required this.onKeep,
    required this.onRemove,
    required this.onDrag,
  });

  final ShelfItem item;
  final DateTime now;
  final bool selected;
  final Key? cursorKey;
  final VoidCallback onHover;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onOpenLocation;
  final VoidCallback onCopy;
  final VoidCallback onKeep;
  final VoidCallback onRemove;
  final VoidCallback onDrag;

  @override
  State<_ShelfRow> createState() => _ShelfRowState();
}

class _ShelfRowState extends State<_ShelfRow> {
  bool _hovered = false;
  DateTime? _lastTap;

  /// A double-tap recognizer would hold the gesture arena and delay the
  /// action buttons, so double clicks are told apart by their timing here.
  void _tap() {
    final now = DateTime.now();
    final last = _lastTap;
    if (last != null && now.difference(last) < kDoubleTapTimeout) {
      _lastTap = null;
      widget.onOpen();
    } else {
      _lastTap = now;
      widget.onSelect();
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = item.kind == 'text' || item.kind == 'link';
    final dot = item.title.lastIndexOf('.');
    final type = switch (item.kind) {
      'directory' => l10n.folder,
      'link' => l10n.link,
      'text' => l10n.lineCount(count: item.lines),
      _ when dot > 0 && item.title.length - dot <= 6 =>
        item.title.substring(dot + 1).toUpperCase(),
      _ => l10n.file,
    };
    final subtitle = [
      type,
      if (item.kind == 'file') filesSize(item.size),
      if (item.kept) l10n.shelfKept else formatAge(item.addedMs, widget.now),
      if (item.used) l10n.shelfUsed,
    ].join(', ');
    Widget action(String label, IconData icon, VoidCallback onTap) =>
        IconButton(
          tooltip: label,
          onPressed: onTap,
          iconSize: 18,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            fixedSize: const Size.square(36),
            minimumSize: const Size.square(36),
            padding: .zero,
            tapTargetSize: .shrinkWrap,
          ),
        );
    final details = Row(
      spacing: 12,
      children: [
        if (text)
          CircleAvatar(
            child: Icon(
              item.kind == 'link' ? Icons.link_rounded : Icons.notes_rounded,
            ),
          )
        else
          FileIconTile(
            basename: item.title,
            isDirectory: item.kind == 'directory',
            selected: selected,
          ),
        Expanded(
          child: Column(
            key: widget.cursorKey,
            crossAxisAlignment: .start,
            spacing: 2,
            children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: .ellipsis,
                style: theme.textTheme.bodyLargeEmphasized,
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: .ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Row(
      mainAxisSize: .min,
      children: [
        if (item.kept || _hovered)
          action(
            item.kept ? l10n.stopKeeping : l10n.keep,
            item.kept ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded,
            widget.onKeep,
          ),
        if (_hovered) ...[
          if (text)
            action(l10n.edit, Icons.edit_rounded, widget.onEdit)
          else
            action(
              l10n.openFileLocation,
              Icons.folder_open_rounded,
              widget.onOpenLocation,
            ),
          action(l10n.copy, Icons.content_copy_rounded, widget.onCopy),
          action(l10n.remove, Icons.close_rounded, widget.onRemove),
        ],
      ],
    );
    return RemyaDragSource(
      onDrag: widget.onDrag,
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected
              ? colors.secondaryContainer
              : colors.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: .circular(20),
            side: selected
                ? BorderSide(color: colors.primary, width: 2)
                : .none,
          ),
          clipBehavior: .antiAlias,
          child: MouseRegion(
            hitTestBehavior: .translucent,
            onEnter: (_) => setState(() => _hovered = true),
            onHover: (_) => widget.onHover(),
            onExit: (_) => setState(() => _hovered = false),
            child: InkWell(
              canRequestFocus: false,
              onTap: _tap,
              child: Padding(
                padding: const .all(8),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (!_hovered && !item.kept) return details;
                    if (constraints.maxWidth < 240 && _hovered) {
                      return Stack(
                        alignment: .centerRight,
                        children: [
                          Opacity(opacity: 0, child: details),
                          Positioned.fill(
                            child: FittedBox(fit: .scaleDown, child: actions),
                          ),
                        ],
                      );
                    }
                    return Row(
                      spacing: 12,
                      children: [
                        Expanded(child: details),
                        actions,
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A changed item gets a new key, so a late result cannot replace its preview.
class _ShelfPreview extends StatefulWidget {
  const _ShelfPreview({
    required super.key,
    required this.item,
    required this.backend,
    required this.compact,
  });

  final ShelfItem item;
  final ShelfBackend backend;
  final bool compact;

  @override
  State<_ShelfPreview> createState() => _ShelfPreviewState();
}

class _ShelfPreviewState extends State<_ShelfPreview> {
  late final Timer _delay;
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _delay = Timer(const Duration(milliseconds: 80), () async {
      try {
        final data = await widget.backend.preview(widget.item.id);
        if (mounted) setState(() => _data = data);
      } catch (error) {
        debugPrint('Shelf preview: $error');
        if (mounted) setState(() => _data = {'note': l10n.previewUnavailable});
      }
    });
  }

  @override
  void dispose() {
    _delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (item.path.isNotEmpty) {
      return RemyaFilePreview(
        name: item.title,
        path: item.path,
        isDirectory: item.kind == 'directory',
        size: item.size,
        data: _data,
        loading: _data == null,
        compact: widget.compact,
        iconBuilder: FileIconTile.new,
      );
    }
    return RemyaPreviewFrame(
      compact: widget.compact,
      child: SingleChildScrollView(
        primary: false,
        child: switch (_data) {
          {'text': final String text} => RemyaPreviewCode(
            text,
            showRemainder: false,
            syntaxHighlight: false,
            lineNumbers: false,
            wrap: true,
          ),
          null => const SizedBox.shrink(),
          _ => Text(l10n.previewUnavailable),
        },
      ),
    );
  }
}

/// Edits a staged text in place of its preview.
class _ShelfEditor extends StatelessWidget {
  const _ShelfEditor({
    required super.key,
    required this.text,
    required this.compact,
    required this.focusNode,
    required this.onChanged,
  });

  final String text;
  final bool compact;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => RemyaPreviewFrame(
    compact: compact,
    child: TextFormField(
      initialValue: text,
      onChanged: onChanged,
      focusNode: focusNode,
      expands: true,
      maxLines: null,
      textAlignVertical: .top,
      inputFormatters: [
        // The shelf refuses larger texts, which would lose the edit on close.
        TextInputFormatter.withFunction(
          (old, next) =>
              utf8.encode(next.text).length > shelfTextLimit ? old : next,
        ),
      ],
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: InputDecoration.collapsed(hintText: l10n.text),
    ),
  );
}

class _DropZone extends StatelessWidget {
  const _DropZone();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 160,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: .circular(24),
      ),
      child: Column(
        mainAxisAlignment: .center,
        spacing: 8,
        children: [
          Icon(Icons.inbox_rounded, size: 36, color: colors.onPrimaryContainer),
          Text(
            l10n.dropToShelf,
            style: TextStyle(color: colors.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({
    required this.dragging,
    required this.error,
    required this.actions,
  });

  final bool dragging;
  final String error;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hint = Column(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Icon(Icons.inbox_rounded, size: 36, color: colors.onSurfaceVariant),
        Text(
          error.isEmpty ? l10n.dropOrPasteHere : error,
          textAlign: .center,
          maxLines: 2,
          overflow: .ellipsis,
          style: TextStyle(
            color: error.isEmpty ? colors.onSurfaceVariant : colors.error,
          ),
        ),
      ],
    );
    return SizedBox.fromSize(
      size: emptyShelfSize,
      child: Stack(
        alignment: .center,
        children: [
          if (dragging)
            const Positioned.fill(child: _DropZone())
          else
            Padding(
              padding: const .symmetric(horizontal: 24),
              child: FittedBox(
                fit: .scaleDown,
                child: SizedBox(width: emptyShelfSize.width - 48, child: hint),
              ),
            ),
          Positioned(top: 8, right: 8, child: actions),
        ],
      ),
    );
  }
}
