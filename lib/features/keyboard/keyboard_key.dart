part of 'keyboard_panel.dart';

enum _KeyKind { character, modifier, accent, space }

class _KeySpec {
  const _KeySpec(
    this.code,
    this.label, {
    this.units = 1,
    this.icon,
    this.alternate,
    this.send,
    this.modifier,
    this.kind = .modifier,
    this.repeat = false,
  });

  final int code;
  final String label;
  final double units;
  final String? icon;
  final String? alternate;
  final int? send;
  final _Modifier? modifier;
  final _KeyKind kind;
  final bool repeat;
}

class _KeyboardIcon extends StatelessWidget {
  const _KeyboardIcon(this.name);
  final String name;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return SvgPicture.asset(
      'assets/icons/keyboard/$name.svg',
      colorFilter: color == null ? null : ColorFilter.mode(color, .srcIn),
    );
  }
}

class _KeyboardKey extends StatefulWidget {
  const _KeyboardKey({
    super.key,
    required this.spec,
    required this.state,
    required this.onActivate,
    this.onPreview,
  });

  final _KeySpec spec;
  final _KeyState state;
  final VoidCallback onActivate;
  final ValueChanged<bool>? onPreview;

  @override
  State<_KeyboardKey> createState() => _KeyboardKeyState();
}

class _KeyboardKeyState extends State<_KeyboardKey> {
  int? _pointer;
  bool _hovered = false;
  bool _repeated = false;
  Timer? _repeat;
  VoidCallback? _activate;
  ValueChanged<bool>? _preview;

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons != 1) return;
    setState(() => _pointer = event.pointer);
    _activate = widget.onActivate;
    _repeated = false;
    if (event.kind == .touch) {
      _preview = widget.onPreview;
      _preview?.call(true);
    }
    if (widget.spec.repeat) {
      _repeat = Timer(const Duration(milliseconds: 400), () {
        _repeated = true;
        _activate?.call();
        _repeat = Timer.periodic(
          const Duration(microseconds: 33333),
          (_) => _activate?.call(),
        );
      });
    }
  }

  void _finish(PointerEvent event, {bool activate = false}) {
    if (_pointer != event.pointer) return;
    _repeat?.cancel();
    _preview?.call(false);
    _preview = null;
    final box = context.findRenderObject() as RenderBox;
    if (activate &&
        !_repeated &&
        (Offset.zero & box.size).contains(event.localPosition)) {
      _activate?.call();
    }
    _activate = null;
    setState(() => _pointer = null);
  }

  void _move(PointerMoveEvent event) {
    if (_pointer != event.pointer) return;
    final box = context.findRenderObject() as RenderBox;
    if (!(Offset.zero & box.size).contains(event.localPosition)) _finish(event);
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.spec;
    final colors = Theme.of(context).colorScheme;
    final pressed = _pointer != null;
    final state = widget.state;
    final active = pressed || state != .idle;
    final (base, foreground) = switch ((pressed, state, key.kind)) {
      (true, _, .character) ||
      (_, .locked, _) => (colors.primary, colors.onPrimary),
      (_, .latched, _) => (colors.primaryContainer, colors.onPrimaryContainer),
      (_, _, .accent) => (colors.tertiaryContainer, colors.onTertiaryContainer),
      (_, _, .modifier) => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      _ => (colors.surfaceContainerHighest, colors.onSurface),
    };
    final color = Color.alphaBlend(
      foreground.withValues(
        alpha: pressed
            ? .16
            : _hovered
            ? .08
            : 0,
      ),
      base,
    );
    final text = Text(
      key.label,
      maxLines: 1,
      overflow: .ellipsis,
      style: TextStyle(
        color: key.kind == .space && !active
            ? colors.onSurfaceVariant
            : foreground,
        fontSize: switch (key.kind) {
          .character => 18,
          .space => 12,
          _ => 14,
        },
        fontWeight: key.kind == .space ? .w400 : .w500,
      ),
    );
    return Semantics(
      button: true,
      label: key.kind == .space ? 'Space' : key.label,
      toggled: key.modifier != null || key.code == 58 ? state != .idle : null,
      excludeSemantics: true,
      onTap: widget.onActivate,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          behavior: .opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: (event) => _finish(event, activate: true),
          onPointerCancel: _finish,
          child: RepaintBoundary(
            child: SizedBox(
              width: key.units * 62 - 6,
              height: 52,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: active ? 8 : 18),
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutBack,
                builder: (_, radius, child) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: .circular(radius),
                  ),
                  child: child,
                ),
                child: Stack(
                  alignment: .center,
                  children: [
                    if (key.icon case final icon?)
                      IconTheme(
                        data: IconThemeData(color: foreground),
                        child: Row(
                          mainAxisSize: .min,
                          spacing: 6,
                          children: [
                            _KeyboardIcon(
                              icon == 'shift' && state != .idle
                                  ? 'shift-active'
                                  : icon,
                            ),
                            if (const {
                              'Tab',
                              'Caps',
                              'Enter',
                              'Shift',
                            }.contains(key.label))
                              text,
                          ],
                        ),
                      )
                    else
                      Padding(
                        padding: const .symmetric(horizontal: 6),
                        child: text,
                      ),
                    if (key.alternate case final alternate?)
                      Positioned(
                        top: 5,
                        right: 6,
                        child: Text(
                          alternate,
                          style: TextStyle(
                            color: active
                                ? foreground
                                : colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    if (state == .locked)
                      Positioned(
                        bottom: 5,
                        child: Container(
                          width: 16,
                          height: 2,
                          decoration: BoxDecoration(
                            color: foreground,
                            borderRadius: .circular(1),
                          ),
                        ),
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
