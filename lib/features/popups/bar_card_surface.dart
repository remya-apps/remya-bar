import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';

import 'bar_popup.dart';

/// The concave seam between an attached pill and its card body.
const cardFillet = 12.0;

/// The corner radius of an attached pill, matching its corners on the bar side.
const attachedPillRadius = 20.0;

/// The radius of an attached pill's corners on its card side. A pill wider than
/// its card body keeps its capsule shape where it overhangs the body, leaving
/// room for the [cardFillet] that flares the body out of the pill.
double attachedPillOverhangRadius(double pillWidth, double bodyWidth) =>
    ((pillWidth - bodyWidth) / 2 - cardFillet).clamp(0.0, attachedPillRadius);

/// The body emerges from the pill without changing the popup's layout size.
///
/// One rule joins pill and body on each side: convex corners are [radius] on
/// the body, and every concave seam is a [fillet]. A pill narrower than the
/// body reaches down into it through a neck; a body narrower than the pill
/// flares out of the pill's edge, which rounds its own overhanging corners
/// with [attachedPillOverhangRadius]. Radii shrink continuously as the edges
/// near each other, so the outline never jumps while the card emerges.
Path attachedCardPath(
  Rect body,
  double pillLeft,
  double pillWidth, {
  double neckTop = 0,
  double radius = 32,
  double fillet = cardFillet,
  double progress = 1,
}) {
  final t = progress.clamp(0.0, 1.0);
  // The body grows from the part of the pill above it, at its own width.
  final footprint = Rect.fromLTRB(
    math.max(pillLeft, body.left),
    body.top,
    math.min(pillLeft + pillWidth, body.right),
    body.top,
  );
  if (t == 0) return Path()..addRect(footprint);
  final widthProgress = math.pow(t, .7).toDouble();
  final rect = Rect.fromLTRB(
    footprint.left + (body.left - footprint.left) * widthProgress,
    body.top,
    footprint.right + (body.right - footprint.right) * widthProgress,
    body.top + body.height * t,
  );
  final shape = _Shoulder(
    top: neckTop,
    radius: math.min(
      math.max(16, radius * t),
      math.min(rect.width, rect.height) / 2,
    ),
    fillet: math.min(fillet * t, rect.top - neckTop),
  );
  // Each half runs from the neck's middle to the body's bottom middle; the
  // left half is the right half built in mirrored coordinates.
  final pillMid = footprint.center.dx;
  final right = shape.half(rect, pillMid, pillLeft + pillWidth);
  final left = shape
      .half(
        Rect.fromLTRB(-rect.right, rect.top, -rect.left, rect.bottom),
        -pillMid,
        -pillLeft,
      )
      .transform(Matrix4.diagonal3Values(-1, 1, 1).storage);
  return Path.combine(.union, right, left);
}

class _Shoulder {
  const _Shoulder({
    required this.top,
    required this.radius,
    required this.fillet,
  });

  final double top;
  final double radius;
  final double fillet;

  /// The right half of the outline, joining the neck end [end] to the body.
  Path half(Rect rect, double pillMid, double end) {
    final r = radius;
    final f = fillet;
    final inset = rect.right - end;
    final path = Path()..moveTo(pillMid, top);
    if (inset < 0) {
      // The pill overhangs: the body flares out of the pill's edge.
      final c = math.min(f, -inset);
      path.lineTo(rect.right + c, top);
      if (c > 0) {
        path.arcToPoint(
          Offset(rect.right, top + c),
          radius: .circular(c),
          clockwise: false,
        );
      }
    } else if (inset < r) {
      // The pill ends over the body's rounded corner: an S-curve replaces it.
      final from = rect.top - f;
      final to = rect.top + r;
      final mid = (from + to) / 2;
      path
        ..lineTo(end, top)
        ..lineTo(end, from)
        ..cubicTo(end, mid, rect.right, mid, rect.right, to);
    } else {
      // The pill ends over the body's top: a fillet, then the body corner.
      final c = math.min(f, inset - r);
      path
        ..lineTo(end, top)
        ..lineTo(end, rect.top - c);
      if (c > 0) {
        path.arcToPoint(
          Offset(end + c, rect.top),
          radius: .circular(c),
          clockwise: false,
        );
      }
      path
        ..lineTo(rect.right - r, rect.top)
        ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r);
    }
    return path
      ..lineTo(rect.right, rect.bottom - r)
      ..quadraticBezierTo(rect.right, rect.bottom, rect.right - r, rect.bottom)
      ..lineTo(rect.center.dx, rect.bottom)
      ..close();
  }
}

/// A card's content: a [header] that stays put and [children] that scroll
/// below it once the popup reaches its maximum height.
class BarCardSections extends StatelessWidget {
  const BarCardSections({
    super.key,
    this.header,
    required this.children,
    this.spacing = 16,
  });

  final Widget? header;
  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: .stretch,
      spacing: spacing,
      children: children,
    );
    return _PinnedHeader(
      children: [
        if (header case final header?)
          Padding(padding: const .fromLTRB(24, 24, 24, 0), child: header)
        else
          const SizedBox.shrink(),
        MediaQuery(
          // Material scrollbars inset their track by the MediaQuery padding.
          data: MediaQuery.of(context)
              .copyWith(padding: const .only(right: 4, bottom: 24)),
          child: SingleChildScrollView(
            padding: .fromLTRB(24, header == null ? 24 : spacing, 24, 24),
            // Animate the unbounded body, never the viewport. PopupMeasure
            // can lay out the viewport twice (natural and clamped) per frame.
            child: MediaQuery.disableAnimationsOf(context)
                ? content
                : AnimatedSize(
                    alignment: .topCenter,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    child: content,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Lays out a fixed first child above a second child that gets the remaining
/// height, or its natural height under unbounded constraints.
class _PinnedHeader extends MultiChildRenderObjectWidget {
  const _PinnedHeader({required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPinnedHeader();
}

class _PinnedHeaderData extends ContainerBoxParentData<RenderBox> {}

class _RenderPinnedHeader extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PinnedHeaderData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PinnedHeaderData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PinnedHeaderData) {
      child.parentData = _PinnedHeaderData();
    }
  }

  @override
  void performLayout() {
    final header = firstChild!;
    final body = childAfter(header)!;
    final width = BoxConstraints.tightFor(width: constraints.maxWidth);
    header.layout(width, parentUsesSize: true);
    final top = header.size.height;
    body.layout(
      width.copyWith(maxHeight: math.max(0.0, constraints.maxHeight - top)),
      parentUsesSize: true,
    );
    (body.parentData! as _PinnedHeaderData).offset = Offset(0, top);
    size = constraints.constrain(
      Size(constraints.maxWidth, top + body.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

class BarCardSurface extends StatelessWidget {
  const BarCardSurface({
    super.key,
    required this.child,
    this.seedColor,
    this.styleVariant = .tonalSpot,
    this.pill,
    this.emergence = const AlwaysStoppedAnimation(1),
    this.bodyWidth,
  });

  final Widget child;
  final Color? seedColor;
  final DynamicSchemeVariant styleVariant;
  final Rect? pill;
  final Animation<double> emergence;
  final double? bodyWidth;

  // The top inset is the neck; the other insets reserve shadow room.
  static const shadowInsets = EdgeInsets.fromLTRB(40, 12, 40, 52);

  /// The body is [bodyWidth] wide, or the width less the side shadow room.
  /// It moves as little as possible to sit under its pill, centres under a
  /// pill wider than itself, and stays inside the window, which is clamped
  /// at screen edges while the pill is not. A bottom bar puts the neck at the
  /// bottom.
  static EdgeInsets insetsFor(
    Rect? pill,
    double width, {
    bool bottom = false,
    double? bodyWidth,
  }) {
    final body = math.min(width, bodyWidth ?? width - shadowInsets.horizontal);
    var left = (width - body) / 2;
    if (pill != null) {
      left = pill.width >= body
          ? pill.center.dx - body / 2
          : left.clamp(pill.right - body, pill.left);
    }
    left = left.clamp(0.0, width - body);
    final insets = shadowInsets.copyWith(
      left: left,
      right: width - body - left,
    );
    return bottom
        ? insets.copyWith(top: insets.bottom, bottom: insets.top)
        : insets;
  }

  static final _colorCache = <Object, ColorScheme>{};

  static ColorScheme colors(
    ThemeData theme,
    Color? seed,
    DynamicSchemeVariant variant, {
    double contrastLevel = 0,
  }) {
    if (seed == null) return theme.colorScheme;
    final key = (seed.toARGB32(), theme.brightness, variant, contrastLevel);
    final cached = _colorCache[key];
    if (cached != null) return cached;
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: theme.brightness,
      dynamicSchemeVariant: variant,
      contrastLevel: contrastLevel,
    );
    if (_colorCache.length >= 32) _colorCache.clear();
    _colorCache[key] = scheme;
    return scheme;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = colors(
      theme,
      seedColor,
      styleVariant,
      contrastLevel: BarPopupScope.contrastOf(context),
    );
    final bottom = BarPopupScope.bottomOf(context);
    return Theme(
      data: theme.copyWith(colorScheme: scheme),
      child: AnimatedBuilder(
        animation: emergence,
        child: LayoutBuilder(
          builder: (context, constraints) => Padding(
            padding: insetsFor(
              pill,
              constraints.maxWidth,
              bottom: bottom,
              bodyWidth: bodyWidth,
            ),
            // Strip the popup's shadow insets so scrollables inside the card
            // keep their scrollbars aligned with the content.
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              removeTop: true,
              removeRight: true,
              removeBottom: true,
              child: Material(type: .transparency, child: child),
            ),
          ),
        ),
        builder: (context, child) {
          final progress = emergence.value.clamp(0.0, 1.0);
          final clipper = _CardClipper(pill, progress, bottom, bodyWidth);
          return CustomPaint(
            painter: _CardPainter(clipper, scheme.surfaceContainer),
            child: ClipPath(
              clipper: clipper,
              // Fading the opaque surface over its contents avoids a full-size
              // offscreen texture for each intermediate clip size.
              child: DecoratedBox(
                position: .foreground,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer.withValues(
                    alpha: ((1 - progress) / .55).clamp(0.0, 1.0),
                  ),
                ),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CardClipper extends CustomClipper<Path> {
  const _CardClipper(this.pill, this.progress, this.bottom, this.bodyWidth);
  final Rect? pill;
  final double progress;
  final bool bottom;
  final double? bodyWidth;

  @override
  Path getClip(Size size) {
    // Built for a top bar, then mirrored so a bottom card grows upwards.
    final body = BarCardSurface.insetsFor(
      pill,
      size.width,
      bodyWidth: bodyWidth,
    ).deflateRect(Offset.zero & size);
    final anchor = pill;
    final path = anchor == null
        ? (Path()..addRRect(
            RRect.fromRectAndRadius(body, const Radius.circular(32)),
          ))
        : attachedCardPath(body, anchor.left, anchor.width, progress: progress);
    if (!bottom) return path;
    return path.transform(
      (Matrix4.translationValues(
        0,
        size.height,
        0,
      )..scaleByDouble(1, -1, 1, 1)).storage,
    );
  }

  @override
  bool shouldReclip(_CardClipper oldClipper) =>
      pill != oldClipper.pill ||
      progress != oldClipper.progress ||
      bottom != oldClipper.bottom ||
      bodyWidth != oldClipper.bodyWidth;
}

class _CardPainter extends CustomPainter {
  const _CardPainter(this.clipper, this.color);
  final _CardClipper clipper;
  final Color color;
  static const _shadow = BoxShadow(
    color: Color(0x66000000),
    offset: Offset(0, 12),
    blurRadius: 20,
    spreadRadius: 8,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (clipper.progress == 0) return;
    final path = clipper.getClip(size);
    // Keep the neck and bar seam free of shadow above the body.
    final seam = clipper.bottom
        ? Rect.fromLTRB(0, 0, size.width, size.height - 12)
        : Rect.fromLTRB(0, 12, size.width, size.height);
    canvas.save();
    canvas.clipRect(seam);
    // Only the body casts a shadow; a neck overhanging it belongs to the bar.
    final body = Path.combine(
      .intersect,
      path,
      Path()..addRect(seam),
    ).getBounds();
    if (!body.isEmpty) {
      // Impeller can blur a rounded rect without rasterizing a path mask.
      final radius = math.min(
        math.max(16.0, 32 * clipper.progress),
        body.shortestSide / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          body.shift(_shadow.offset),
          Radius.circular(radius),
        ).inflate(_shadow.spreadRadius),
        _shadow.toPaint(),
      );
    }
    canvas.restore();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CardPainter oldDelegate) =>
      color != oldDelegate.color || clipper.shouldReclip(oldDelegate.clipper);
}
