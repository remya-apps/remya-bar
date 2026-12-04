part of 'right_sidebar.dart';

/// What [_SidebarSlider.threshold] separates, matching the OSD capsule.
enum _SliderZone { none, boost, software }

class _SidebarSlider extends StatefulWidget {
  const _SidebarSlider({
    super.key,
    required this.icon,
    required this.label,
    this.percent,
    this.min = 0,
    this.max = 100,
    this.threshold,
    this.zone = .none,
    this.valueLabel,
    this.muted = false,
    this.onChange,
    this.onIcon,
    this.onSecondary,
  });

  final IconData icon;
  final String label;
  final num? percent;
  final double min;
  final double max;

  /// Boundary on the track: Boost starts above a cut, software dimming lies
  /// below a tick on the continuous fill.
  final double? threshold;
  final _SliderZone zone;
  final String Function(double)? valueLabel;
  final bool muted;
  final ValueChanged<double>? onChange;
  final VoidCallback? onIcon;
  final VoidCallback? onSecondary;

  @override
  State<_SidebarSlider> createState() => _SidebarSliderState();
}

class _SidebarSliderState extends State<_SidebarSlider> {
  double? _draft;
  double? _pending;
  Timer? _pendingTimer;
  Timer? _liveTimer;
  double? _trailing;

  @override
  void didUpdateWidget(covariant _SidebarSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pending != null &&
        widget.percent != null &&
        (widget.percent! - _pending!).abs() <= 0.5) {
      _pending = null;
      _pendingTimer?.cancel();
    }
  }

  void _changed(double value) {
    setState(() => _draft = value);
    if (_liveTimer != null) {
      _trailing = value;
      return;
    }
    widget.onChange?.call(value);
    _liveTimer = Timer(const Duration(milliseconds: 60), _sendTrailing);
  }

  void _sendTrailing() {
    _liveTimer = null;
    final value = _trailing;
    _trailing = null;
    if (value == null) return;
    widget.onChange?.call(value);
    _liveTimer = Timer(const Duration(milliseconds: 60), _sendTrailing);
  }

  void _committed(double value) {
    _liveTimer?.cancel();
    _liveTimer = null;
    _trailing = null;
    _pendingTimer?.cancel();
    setState(() {
      _draft = null;
      _pending = value;
    });
    _pendingTimer = Timer(const Duration(milliseconds: 1500), () {
      setState(() => _pending = null);
    });
    widget.onChange?.call(value);
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    _liveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final min = widget.min;
    final max = widget.max;
    final percent = (_draft ?? _pending ?? widget.percent?.toDouble() ?? min)
        .clamp(min, max);
    final valueLabel =
        widget.valueLabel?.call(percent) ?? '${percent.round()}%';
    final muted = widget.muted && _draft == null && _pending == null;
    final label = muted
        ? 'Muted'
        : widget.percent == null
        ? '—'
        : valueLabel;
    final onChange = widget.onChange;
    final threshold = widget.threshold;
    final software =
        widget.zone == .software &&
        threshold != null &&
        percent.round() < threshold;
    final split = threshold != null && threshold > min && threshold < max
        ? threshold
        : null;
    final boost = OsdAccents.boost(colors);
    final gamma = OsdAccents.gamma(colors);
    final active = muted
        ? colors.onSurface.withValues(alpha: .12)
        : software
        ? gamma.color
        : colors.primary;
    final onActive = muted
        ? colors.onSurface
        : software
        ? gamma.onColor
        : colors.onPrimary;
    final inactive = muted
        ? colors.surfaceContainerHighest
        : colors.secondaryContainer;
    final boosting =
        !muted &&
        widget.zone == .boost &&
        threshold != null &&
        percent > threshold;
    final thumb = muted
        ? colors.outline
        : boosting
        ? boost.color
        : active;

    return Listener(
      onPointerSignal: (event) {
        if (onChange == null ||
            event is! PointerScrollEvent ||
            event.scrollDelta.dy == 0) {
          return;
        }
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          onChange(
            (percent + (event.scrollDelta.dy < 0 ? 5 : -5)).clamp(min, max),
          );
        });
      },
      child: GestureDetector(
        behavior: .opaque,
        onSecondaryTap: widget.onSecondary,
        child: SizedBox(
          height: 52,
          child: LayoutBuilder(
            builder: (context, constraints) {
              const inset = 2.0;
              final trackWidth = (constraints.maxWidth - inset * 2).clamp(
                1.0,
                double.infinity,
              );
              final fraction = (percent - min) / (max - min);
              final handle = inset + trackWidth * fraction;
              final readoutStyle = Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontSize: 12);
              final readoutPainter = TextPainter(
                text: TextSpan(text: label, style: readoutStyle),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final readoutWidth = readoutPainter.width;
              readoutPainter.dispose();
              final inactiveSpace = constraints.maxWidth - handle;
              // On the active track the readout ends before the Boost cut so
              // it stays on one fill color.
              final splitAt = split == null
                  ? null
                  : inset + trackWidth * (split - min) / (max - min);
              final readoutEnd = boosting ? splitAt! - 2 : handle;
              final onActiveTrack =
                  inactiveSpace < readoutWidth + 22 && fraction > .5;
              final gap = _draft == null ? levelTrackGap : 5.0;
              Widget icon(
                double start,
                Color onFill,
                Widget Function(Color color) builder,
              ) => InsetTrackIcon(
                start: start,
                handle: handle,
                gap: gap,
                active: onChange == null ? colors.onSurface : onFill,
                inactive: muted
                    ? colors.onSurface
                    : colors.onSecondaryContainer,
                builder: builder,
              );
              Widget ownIcon(Color color) => widget.onIcon == null
                  ? IgnorePointer(
                      child: Icon(widget.icon, size: 20, color: color),
                    )
                  : IconButton(
                      tooltip: muted
                          ? 'Unmute ${widget.label}'
                          : 'Mute ${widget.label}',
                      onPressed: widget.onIcon,
                      padding: .zero,
                      icon: Icon(widget.icon, size: 20, color: color),
                    );
              final dualZone = widget.zone == .software && splitAt != null;
              return Stack(
                children: [
                  Positioned.fill(
                    child: Semantics(
                      label: widget.label,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          padding: const .symmetric(horizontal: inset),
                          trackShape: _SidebarTrackShape(
                            split: split == null
                                ? null
                                : (split - min) / (max - min),
                            past: boosting ? boost.color : null,
                            tick: dualZone
                                ? (
                                    onFill: onChange == null
                                        ? colors.onSurface
                                        : onActive,
                                    onTrack: colors.onSecondaryContainer,
                                  )
                                : null,
                          ),
                          thumbShape: const HandleThumbShape(),
                          trackHeight: 40,
                          trackGap: gap,
                          thumbSize: WidgetStatePropertyAll(
                            Size(_draft == null ? 4 : 2, 52),
                          ),
                          activeTrackColor: active,
                          inactiveTrackColor: inactive,
                          thumbColor: thumb,
                          disabledActiveTrackColor:
                              colors.surfaceContainerHighest,
                          disabledInactiveTrackColor: inactive,
                          disabledThumbColor: colors.outline,
                          showValueIndicator: .onDrag,
                          valueIndicatorShape: const _SidebarValueIndicator(),
                          valueIndicatorColor: colors.inverseSurface,
                          valueIndicatorTextStyle: TextStyle(
                            color: colors.onInverseSurface,
                            fontSize: 14,
                            fontWeight: .w500,
                          ),
                        ),
                        child: Slider(
                          value: percent,
                          min: min,
                          max: max,
                          label: valueLabel,
                          overlayColor: .resolveWith(
                            (states) =>
                                states.contains(WidgetState.focused) &&
                                    !states.contains(WidgetState.dragged)
                                ? colors.primary.withValues(alpha: .12)
                                : Colors.transparent,
                          ),
                          semanticFormatterCallback: (_) => label,
                          onChangeStart: onChange == null
                              ? null
                              : (_) => setState(() => _draft = percent),
                          onChanged: onChange == null
                              ? null
                              : (value) {
                                  if (_draft != null) {
                                    _changed(value);
                                  } else {
                                    onChange(value);
                                  }
                                },
                          onChangeEnd: onChange == null ? null : _committed,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: onActiveTrack
                        ? constraints.maxWidth - readoutEnd + 12
                        : 14,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Center(
                          child: Builder(
                            builder: (_) {
                              final style = readoutStyle?.copyWith(
                                color: onActiveTrack
                                    ? onChange == null
                                          ? colors.onSurface
                                          : onActive
                                    : colors.onSecondaryContainer,
                              );
                              return label.endsWith('%')
                                  ? PercentText(
                                      label.substring(0, label.length - 1),
                                      style: style,
                                    )
                                  : Text(label, style: style);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (dualZone && splitAt >= InsetTrackIcon.extent + 4)
                    icon(
                      inset,
                      onActive,
                      (color) => IgnorePointer(
                        child: SvgPicture.asset(
                          'assets/icons/osd/gamma.svg',
                          width: InsetTrackIcon.size,
                          colorFilter: ColorFilter.mode(color, .srcIn),
                        ),
                      ),
                    ),
                  icon(dualZone ? splitAt : inset, onActive, ownIcon),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SidebarTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _SidebarTrackShape({this.split, this.past, this.tick});

  /// Track fraction of the threshold (100% volume, hardware floor).
  final double? split;

  /// Fill past a cut at [split]; the plain fill when null.
  final Color? past;

  /// Marks [split] on an uncut fill instead.
  final ({Color onFill, Color onTrack})? tick;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    Color blend(Color? disabled, Color? enabled) =>
        Color.lerp(disabled, enabled, enableAnimation.value)!;
    final active = blend(
      sliderTheme.disabledActiveTrackColor,
      sliderTheme.activeTrackColor,
    );
    final splitAt = split == null ? null : track.left + track.width * split!;
    final gap = sliderTheme.trackGap!;
    final tick = this.tick;
    paintLevelTrack(
      context.canvas,
      track,
      thumb: thumbCenter.dx,
      gap: gap,
      radius: 16,
      active: active,
      activePast: past,
      inactive: blend(
        sliderTheme.disabledInactiveTrackColor,
        sliderTheme.inactiveTrackColor,
      ),
      split: tick == null ? splitAt : null,
    );
    if (tick == null ||
        splitAt == null ||
        (thumbCenter.dx - splitAt).abs() < gap + 2) {
      return;
    }
    final onFill = splitAt < thumbCenter.dx;
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(splitAt, track.center.dy),
          width: 2,
          height: 20,
        ),
        const Radius.circular(1),
      ),
      Paint()
        ..color = (onFill ? tick.onFill : tick.onTrack).withValues(alpha: .6),
    );
  }
}

class _SidebarValueIndicator extends SliderComponentShape {
  const _SidebarValueIndicator();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(50, 41);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final width = labelPainter.width + 32;
    final height = labelPainter.height + 24;
    final halfWidth = width / 2;
    final globalX = parentBox.localToGlobal(center).dx;
    final x =
        center.dx +
        globalX.clamp(
          halfWidth,
          (sizeWithOverflow.width - halfWidth).clamp(
            halfWidth,
            double.infinity,
          ),
        ) -
        globalX;
    final rect = Rect.fromCenter(
      center: Offset(x, center.dy - 35 - height / 2),
      width: width,
      height: height,
    );
    final scale = activationAnimation.value;
    final canvas = context.canvas;
    canvas
      ..save()
      ..translate(rect.center.dx, rect.center.dy)
      ..scale(scale, scale)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: .zero, width: width, height: height),
          const Radius.circular(22),
        ),
        Paint()..color = sliderTheme.valueIndicatorColor!,
      );
    labelPainter.paint(
      canvas,
      Offset(-labelPainter.width / 2, -labelPainter.height / 2),
    );
    canvas.restore();
  }
}
