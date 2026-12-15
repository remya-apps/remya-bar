part of 'workspace_preview_card.dart';

/// The owning output, letterboxed into the viewport at its own aspect ratio.
class _ScreenCanvas extends StatelessWidget {
  const _ScreenCanvas({
    required this.workspace,
    required this.captures,
    required this.hoveredWindowAddress,
    required this.onWindowTap,
    required this.onWindowHover,
  });

  final PreviewWorkspace workspace;
  final WorkspaceCaptures captures;
  final String? hoveredWindowAddress;
  final ValueChanged<PreviewWindow> onWindowTap;
  final ValueChanged<PreviewWindow?> onWindowHover;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.max(1, workspace.width);
      final height = math.max(1, workspace.height);
      final k = math.min(
        constraints.maxWidth / width,
        constraints.maxHeight / height,
      );
      // grim scales buffer pixels: logical size x output scale.
      final capture =
          k *
          MediaQuery.devicePixelRatioOf(context) /
          math.max(workspace.scale, .1);
      return Center(
        child: SizedBox(
          width: width * k,
          height: height * k,
          child: Stack(
            clipBehavior: .none,
            children: [
              for (final window in workspace.windows)
                AnimatedPositioned(
                  key: ValueKey(window.address),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : _move,
                  curve: _moveCurve,
                  left: window.x * k,
                  top: window.y * k,
                  width: math.max(4, window.width * k),
                  height: math.max(4, window.height * k),
                  child: _WindowFrame(
                    window: window,
                    hovered: hoveredWindowAddress == window.address,
                    image: captures.image(
                      window.address,
                      stableId: window.stableId,
                      key: window.captureKey,
                      scale: capture,
                    ),
                    onTap: () => onWindowTap(window),
                    onHover: (inside) => onWindowHover(inside ? window : null),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _WindowFrame extends StatelessWidget {
  const _WindowFrame({
    required this.window,
    required this.hovered,
    required this.image,
    required this.onTap,
    required this.onHover,
  });

  final PreviewWindow window;
  final bool hovered;
  final ValueListenable<Uint8List?> image;
  final VoidCallback onTap;
  final ValueChanged<bool> onHover;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final thumbnail = _WindowThumbnail(window: window, image: image);

    return Semantics(
      button: true,
      label: window.displayName,
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final radius = math.min(
            _windowRadius,
            constraints.biggest.shortestSide / 3,
          );
          final borderColor = hovered
              ? colors.primary
              : window.focused
              ? colors.primary.withValues(alpha: .78)
              : window.floating
              ? colors.outline.withValues(alpha: .68)
              : colors.outlineVariant.withValues(alpha: .48);
          final borderWidth = hovered || window.focused ? 1.5 : 1.0;

          return Draggable<PreviewWindow>(
            data: window,
            feedback: Transform.scale(
              scale: 1.06,
              child: Material(
                elevation: 8,
                shadowColor: Colors.black.withValues(alpha: .45),
                borderRadius: .circular(radius + 2),
                clipBehavior: .antiAlias,
                child: DecoratedBox(
                  position: .foreground,
                  decoration: BoxDecoration(
                    borderRadius: .circular(radius + 2),
                    border: Border.all(color: colors.primary, width: 1.5),
                  ),
                  child: SizedBox.fromSize(
                    size: constraints.biggest,
                    child: thumbnail,
                  ),
                ),
              ),
            ),
            childWhenDragging: Opacity(opacity: .28, child: thumbnail),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => onHover(true),
              onExit: (_) => onHover(false),
              child: GestureDetector(
                excludeFromSemantics: true,
                onTap: onTap,
                child: AnimatedContainer(
                  duration: reduced ? Duration.zero : _fade,
                  curve: Easing.emphasizedDecelerate,
                  decoration: BoxDecoration(
                    borderRadius: .circular(radius),
                    boxShadow: window.floating
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .32),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  foregroundDecoration: BoxDecoration(
                    color: hovered
                        ? colors.primary.withValues(alpha: .12)
                        : Colors.transparent,
                    borderRadius: .circular(radius),
                    border: Border.all(color: borderColor, width: borderWidth),
                  ),
                  child: ClipRRect(
                    borderRadius: .circular(radius),
                    child: thumbnail,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WindowThumbnail extends StatefulWidget {
  const _WindowThumbnail({required this.window, required this.image});

  final PreviewWindow window;
  final ValueListenable<Uint8List?> image;

  @override
  State<_WindowThumbnail> createState() => _WindowThumbnailState();
}

class _WindowThumbnailState extends State<_WindowThumbnail> {
  bool _decoded = false;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Stack(
        fit: .expand,
        children: [
          ValueListenableBuilder(
            valueListenable: widget.image,
            builder: (context, bytes, _) {
              if (bytes == null) return const SizedBox.shrink();
              return Image.memory(
                bytes,
                fit: .fill,
                gaplessPlayback: true,
                filterQuality: .medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
                frameBuilder: (context, child, frame, synchronous) {
                  // A refresh resets frame to null while gapless playback keeps the old pixels.
                  _decoded |= frame != null;
                  if (synchronous || reduced) return child;
                  return AnimatedOpacity(
                    opacity: _decoded ? 1 : 0,
                    duration: _fade,
                    curve: Curves.easeOut,
                    child: child,
                  );
                },
              );
            },
          ),
          _AppBadge(widget.window.icon, focused: widget.window.focused),
        ],
      ),
    );
  }
}

class _AppBadge extends StatelessWidget {
  const _AppBadge(this.icon, {required this.focused});

  final String? icon;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        if (side < 40) return const SizedBox.shrink();
        final iconSize = side < 84
            ? 18.0
            : side < 140
            ? 22.0
            : 24.0;
        return Align(
          alignment: .bottomLeft,
          child: Container(
            margin: const .all(5),
            padding: const .all(3),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh.withValues(alpha: .88),
              borderRadius: .circular(7),
              border: focused
                  ? Border.all(
                      color: colors.primary.withValues(alpha: .65),
                      width: 1,
                    )
                  : null,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .2),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: WorkspaceAppIcon(
              path: icon,
              color: colors.onSurfaceVariant,
              size: iconSize,
              round: false,
            ),
          ),
        );
      },
    );
  }
}
