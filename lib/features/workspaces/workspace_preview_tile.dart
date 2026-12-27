part of 'workspace_preview_card.dart';

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({
    required this.workspace,
    required this.captures,
    required this.hovered,
    required this.focused,
    required this.hoveredWindow,
    required this.onTap,
    required this.onWindowTap,
    required this.onWindowHover,
    required this.onDrop,
  });

  final PreviewWorkspace workspace;
  final WorkspaceCaptures captures;
  final bool hovered;
  final bool focused;
  final PreviewWindow? hoveredWindow;
  final VoidCallback onTap;
  final ValueChanged<PreviewWindow> onWindowTap;
  final ValueChanged<PreviewWindow?> onWindowHover;
  final ValueChanged<PreviewWindow> onDrop;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final empty = workspace.windows.isEmpty;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      selected: workspace.active,
      focused: focused,
      label: [
        l10n.workspaceName(name: workspace.label),
        if (empty) l10n.empty,
        if (workspace.owner != null)
          workspace.visible
              ? l10n.visibleOn(display: workspace.ownerName)
              : workspace.ownerName,
        if (workspace.urgent) l10n.urgent,
      ].join(', '),
      onTap: onTap,
      child: DragTarget<PreviewWindow>(
        onWillAcceptWithDetails: (details) => !workspace.windows.any(
          (window) => window.address == details.data.address,
        ),
        onAcceptWithDetails: (details) => onDrop(details.data),
        builder: (context, candidates, _) {
          final drop = candidates.isNotEmpty;
          final canvasColor = _canvasColor(colors, drop: drop, empty: empty);
          final border = _tileBorder(
            colors,
            drop: drop,
            hovered: hovered,
            empty: empty,
          );
          final hoverTint = drop
              ? Colors.transparent
              : hovered
              ? colors.onSurface.withValues(alpha: .08)
              : Colors.transparent;

          return GestureDetector(
            behavior: .opaque,
            excludeFromSemantics: true,
            onTap: onTap,
            child: AnimatedScale(
              scale: drop ? 1.02 : 1.0,
              duration: reduced ? Duration.zero : _move,
              curve: _moveCurve,
              child: DecoratedBox(
                position: .foreground,
                decoration: BoxDecoration(
                  borderRadius: .circular(_tileRadius),
                  border: focused
                      ? Border.all(
                          color: colors.secondary,
                          width: 3,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        )
                      : null,
                ),
                child: AnimatedContainer(
                  duration: reduced ? Duration.zero : _stateDuration,
                  curve: Easing.emphasizedDecelerate,
                  decoration: BoxDecoration(
                    color: canvasColor,
                    borderRadius: .circular(_tileRadius),
                  ),
                  foregroundDecoration: BoxDecoration(
                    color: hoverTint,
                    borderRadius: .circular(_tileRadius),
                    border: border,
                  ),
                  child: ClipRRect(
                    borderRadius: .circular(_tileRadius),
                    child: Stack(
                      fit: .expand,
                      children: [
                        if (!empty)
                          _ScreenCanvas(
                            workspace: workspace,
                            captures: captures,
                            hoveredWindowAddress: hoveredWindow?.address,
                            onWindowTap: onWindowTap,
                            onWindowHover: onWindowHover,
                          ),
                        IgnorePointer(
                          child: ExcludeSemantics(
                            child: _CornerOverlay(
                              workspace: workspace,
                              hoveredWindow: hoveredWindow,
                              drop: drop,
                              cutoutColor: canvasColor,
                            ),
                          ),
                        ),
                        IgnorePointer(child: _DropOverlay(visible: drop)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Color _canvasColor(
    ColorScheme colors, {
    required bool drop,
    required bool empty,
  }) {
    if (drop) return colors.tertiaryContainer;
    if (!empty) return colors.surfaceContainerLowest;
    if (workspace.active) {
      return Color.alphaBlend(
        colors.primary.withValues(alpha: .08),
        colors.surfaceContainerLowest,
      );
    }
    if (workspace.urgent) {
      return Color.alphaBlend(
        colors.errorContainer.withValues(alpha: .45),
        colors.surfaceContainerLow,
      );
    }
    return colors.surfaceContainerHigh;
  }

  Border _tileBorder(
    ColorScheme colors, {
    required bool drop,
    required bool hovered,
    required bool empty,
  }) {
    if (drop) return Border.all(color: colors.tertiary, width: 2);
    if (workspace.active) return Border.all(color: colors.primary, width: 2);
    if (workspace.urgent) return Border.all(color: colors.error, width: 1.5);
    if (workspace.visible) {
      return Border.all(
        color: colors.tertiary.withValues(alpha: hovered ? .85 : .6),
        width: 1.5,
      );
    }
    return Border.all(
      color: hovered
          ? colors.outline.withValues(alpha: .6)
          : colors.outlineVariant.withValues(alpha: empty ? .45 : .35),
      width: 1,
    );
  }
}

/// Top-left overlay: workspace number inside its display's Material shape,
/// with an optional status dot on the shape's upper-right and an optional
/// custom-name or hovered-window pill beside it.
class _CornerOverlay extends StatelessWidget {
  const _CornerOverlay({
    required this.workspace,
    required this.hoveredWindow,
    required this.drop,
    required this.cutoutColor,
  });

  final PreviewWorkspace workspace;
  final PreviewWindow? hoveredWindow;
  final bool drop;
  final Color cutoutColor;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final label = hoveredWindow?.displayName ?? workspace.customName;

    return Padding(
      padding: const .fromLTRB(10, 10, 10, 0),
      child: Align(
        alignment: .topLeft,
        child: Row(
          mainAxisSize: .min,
          crossAxisAlignment: .center,
          spacing: 8,
          children: [
            _WorkspaceShapeBadge(
              workspace: workspace,
              drop: drop,
              cutoutColor: cutoutColor,
            ),
            if (label != null)
              Flexible(
                child: AnimatedSwitcher(
                  duration: reduced ? Duration.zero : _fade,
                  switchInCurve: Easing.emphasizedDecelerate,
                  switchOutCurve: Easing.emphasizedAccelerate,
                  child: _FloatingTitlePill(
                    key: ValueKey(
                      hoveredWindow != null
                          ? 'win-${hoveredWindow!.address}'
                          : 'name-$label',
                    ),
                    label: label,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceShapeBadge extends StatelessWidget {
  const _WorkspaceShapeBadge({
    required this.workspace,
    required this.drop,
    required this.cutoutColor,
  });

  final PreviewWorkspace workspace;
  final bool drop;
  final Color cutoutColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final empty = workspace.windows.isEmpty;
    final remote = workspace.owner != null;

    final (background, foreground) = drop
        ? (colors.tertiary, colors.onTertiary)
        : workspace.active
        ? (colors.primary, colors.onPrimary)
        : workspace.urgent
        ? (colors.error, colors.onError)
        : workspace.visible
        ? (colors.tertiary, colors.onTertiary)
        : remote
        ? (colors.tertiaryContainer, colors.onTertiaryContainer)
        : empty
        ? (colors.surfaceContainerHighest, colors.onSurfaceVariant)
        : (colors.secondaryContainer, colors.onSecondaryContainer);

    final Color? dotColor = drop
        ? null
        : workspace.urgent
        ? colors.error
        : workspace.active
        ? colors.primary
        : workspace.visible
        ? colors.tertiary
        : null;

    return SizedBox.square(
      key: ValueKey('workspace-badge-${workspace.id}'),
      dimension: 28,
      child: Stack(
        clipBehavior: .none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: background,
                shape: MaterialShapeBorder(
                  shape: outputShape(workspace.display),
                ),
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .28),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Align(
                // A triangle's visual centre sits below its box centre.
                alignment: Alignment(0, workspace.display == 3 ? .28 : 0),
                child: Padding(
                  padding: const .symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: .scaleDown,
                    child: Text(
                      workspace.badge,
                      maxLines: 1,
                      textScaler: .noScaling,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 12,
                        height: 1.0,
                        fontWeight:
                            workspace.active || workspace.visible || drop
                            ? .w700
                            : .w600,
                        color: foreground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (dotColor != null)
            Positioned(
              top: -2,
              right: -2,
              child: DecoratedBox(
                key: ValueKey('workspace-dot-${workspace.id}'),
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: .circle,
                  border: Border.all(
                    color: cutoutColor,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: const SizedBox.square(dimension: 8),
              ),
            ),
        ],
      ),
    );
  }
}

class _FloatingTitlePill extends StatelessWidget {
  const _FloatingTitlePill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(alpha: .92),
        borderRadius: .circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .22),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 9, vertical: 4),
        child: Text(
          label,
          maxLines: 1,
          overflow: .ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: .w500,
            color: colors.onSurface,
          ),
        ),
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: reduced ? Duration.zero : _fade,
      child: ColoredBox(
        color: colors.tertiaryContainer.withValues(alpha: .52),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(color: colors.tertiary, shape: .circle),
            child: Padding(
              padding: const .all(8),
              child: Icon(
                Icons.south_rounded,
                size: 18,
                color: colors.onTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
