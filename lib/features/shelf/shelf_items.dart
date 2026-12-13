part of 'shelf_panel.dart';

class _ShelfRow extends StatefulWidget {
  const _ShelfRow({
    super.key,
    required this.item,
    required this.now,
    required this.selected,
    required this.thumbnail,
    required this.onSelect,
    required this.onOpen,
    required this.onCopy,
    required this.onKeep,
    required this.onRemove,
    required this.onDrag,
  });

  final ShelfItem item;
  final DateTime now;
  final bool selected;
  final Future<api.ShelfThumbnail>? thumbnail;
  final VoidCallback onSelect;
  final VoidCallback onOpen;
  final VoidCallback onCopy;
  final VoidCallback onKeep;
  final VoidCallback onRemove;
  final VoidCallback onDrag;

  @override
  State<_ShelfRow> createState() => _ShelfRowState();
}

class _ShelfRowState extends State<_ShelfRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    final thumbnail = widget.thumbnail;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = item.kind == 'text' || item.kind == 'link';
    final dot = item.title.lastIndexOf('.');
    final type = switch (item.kind) {
      'directory' => 'Folder',
      'link' => 'Link',
      'text' => item.lines == 1 ? '1 line' : '${item.lines} lines',
      _ when dot > 0 && item.title.length - dot <= 6 =>
        item.title.substring(dot + 1).toUpperCase(),
      _ => 'File',
    };
    final subtitle = [
      type,
      if (item.kind == 'file') formatBytes(item.size),
      if (item.kept) 'kept' else formatAge(item.addedMs, widget.now),
      if (item.used) 'used',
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
            onExit: (_) => setState(() => _hovered = false),
            child: InkWell(
              canRequestFocus: false,
              onTap: widget.onSelect,
              onDoubleTap: text && item.kind == 'text' ? null : widget.onOpen,
              child: Padding(
                padding: const .all(8),
                child: Row(
                  spacing: 12,
                  children: [
                    _ShelfThumbnail(item: item, thumbnail: thumbnail),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        spacing: 2,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: .w500,
                            ),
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
                    Row(
                      mainAxisSize: .min,
                      children: [
                        if (item.kept || _hovered)
                          action(
                            item.kept ? 'Stop keeping' : 'Keep',
                            item.kept
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_outline_rounded,
                            widget.onKeep,
                          ),
                        if (_hovered) ...[
                          action(
                            'Copy',
                            Icons.content_copy_rounded,
                            widget.onCopy,
                          ),
                          action(
                            'Remove',
                            Icons.close_rounded,
                            widget.onRemove,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _shelfIcon(ShelfItem item) => switch (item.kind) {
  'directory' => Icons.folder_rounded,
  'link' => Icons.link_rounded,
  'text' => Icons.notes_rounded,
  _ when _isImage(item) => Icons.image_rounded,
  _ => Icons.description_rounded,
};

class _ShelfThumbnail extends StatelessWidget {
  const _ShelfThumbnail({required this.item, required this.thumbnail});

  final ShelfItem item;
  final Future<api.ShelfThumbnail>? thumbnail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (item.kind) {
      'text' ||
      'link' => (colors.secondaryContainer, colors.onSecondaryContainer),
      _ when _isImage(item) => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      _ => (colors.primaryContainer, colors.onPrimaryContainer),
    };
    final fallback = Icon(_shelfIcon(item), color: foreground);
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: background, borderRadius: .circular(14)),
      clipBehavior: .antiAlias,
      child: thumbnail == null
          ? fallback
          : FutureBuilder(
              future: thumbnail,
              builder: (context, snapshot) => snapshot.hasData
                  ? Image.memory(
                      snapshot.data!.png,
                      fit: .cover,
                      cacheWidth: 96,
                      errorBuilder: (_, _, _) => fallback,
                    )
                  : fallback,
            ),
    );
  }
}

class _ShelfPreview extends StatelessWidget {
  const _ShelfPreview({
    super.key,
    required this.item,
    required this.thumbnail,
    required this.text,
  });

  final ShelfItem item;
  final Future<api.ShelfThumbnail>? thumbnail;
  final Future<String>? text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    Widget unavailable(String message) => Padding(
      padding: const .all(24),
      child: Column(
        spacing: 8,
        children: [
          Icon(_shelfIcon(item), size: 40, color: colors.onSurfaceVariant),
          Text(message),
        ],
      ),
    );
    final folder = item.path.isEmpty
        ? null
        : item.path.substring(0, item.path.lastIndexOf('/'));
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        if (thumbnail != null)
          RemyaPreviewFrame(
            compact: true,
            child: FutureBuilder(
              future: thumbnail,
              builder: (context, snapshot) => snapshot.hasData
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ClipRRect(
                        borderRadius: .circular(12),
                        child: Image.memory(snapshot.data!.png, fit: .contain),
                      ),
                    )
                  : SizedBox(
                      height: 120,
                      child: snapshot.hasError
                          ? unavailable('No preview')
                          : null,
                    ),
            ),
          )
        else
          // Text draws its own code card; a frame around it would nest boxes.
          FutureBuilder(
            future: text,
            builder: (context, snapshot) => snapshot.hasData
                ? RemyaPreviewCode(
                    snapshot.data!,
                    showRemainder: false,
                    syntaxHighlight: item.kind == 'file',
                    path: item.title,
                  )
                : RemyaPreviewContent(
                    child: snapshot.hasError
                        ? unavailable('No preview')
                        : const SizedBox(height: 80),
                  ),
          ),
        Text(
          [
            item.title,
            if (item.kind == 'file') formatBytes(item.size),
            ?folder,
          ].join(', '),
          maxLines: 1,
          overflow: .ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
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
            'Drop to shelf',
            style: TextStyle(color: colors.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const .symmetric(vertical: 32),
      child: Column(
        spacing: 8,
        children: [
          Icon(Icons.inbox_rounded, size: 36, color: colors.onSurfaceVariant),
          const Text('Drop or paste here'),
        ],
      ),
    );
  }
}
