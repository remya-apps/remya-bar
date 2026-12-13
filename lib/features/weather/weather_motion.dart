import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'weather_presentation.dart';

/// One pass of the hero glyph. It starts and ends on the static glyph, so it
/// repeats without a jump.
const weatherMotionPass = Duration(seconds: 4);

// cubic(0.37, 0, 0.63, 1) from the Weather motion design; symmetric in time.
const _sine = Cubic(.37, 0, .63, 1);

enum _Fall {
  dot(distance: 2.2, entry: .6),
  drop(distance: 2.6, entry: .65, slant: -.86),
  flake(distance: 1.7, entry: .85, turn: 60),
  grain(distance: 1.7, entry: .85, turn: 90),
  hail(distance: 1.7, entry: .85, turn: 90);

  const _Fall({
    required this.distance,
    required this.entry,
    this.slant = 0,
    this.turn = 0,
  });

  final double distance;

  /// Where a part reappears above its rest position, as a share of [distance].
  final double entry;
  final double slant;

  /// Degrees per fall; a symmetry of the shape, so every landing looks alike.
  final double turn;

  WeatherAccent get accent => switch (this) {
    dot || drop => .water,
    flake || grain || hail => .ice,
  };
}

// Falling parts: shape, position on the 24-unit grid and falls per pass.
// Different counts keep the parts out of step without any delay.
const _falls = {
  'drizzle': [
    (_Fall.dot, Offset(7.6, 18.6), 3),
    (_Fall.dot, Offset(12.4, 20.6), 2),
    (_Fall.dot, Offset(17.2, 18.6), 4),
  ],
  'rain-light': [(_Fall.drop, Offset(13.282, 16.271), 3)],
  'rain': [
    (_Fall.drop, Offset(10.082, 15.871), 4),
    (_Fall.drop, Offset(16.682, 15.871), 3),
  ],
  'rain-heavy': [
    (_Fall.drop, Offset(7.482, 15.571), 5),
    (_Fall.drop, Offset(13.382, 16.571), 4),
    (_Fall.drop, Offset(19.282, 15.571), 6),
  ],
  'freezing-rain': [(_Fall.drop, Offset(10.082, 15.871), 3)],
  'snow-light': [(_Fall.flake, Offset(12.2, 19.2), 2)],
  'snow': [
    (_Fall.flake, Offset(8.4, 19.2), 2),
    (_Fall.flake, Offset(16, 19.2), 3),
  ],
  'snow-heavy': [
    (_Fall.flake, Offset(5.8, 19), 3),
    (_Fall.flake, Offset(12.2, 20), 2),
    (_Fall.flake, Offset(18.6, 19), 4),
  ],
  'snow-grains': [
    (_Fall.grain, Offset(7.4, 19), 3),
    (_Fall.grain, Offset(12.2, 20.4), 2),
    (_Fall.grain, Offset(17, 19), 4),
  ],
  'thunderstorm': [(_Fall.drop, Offset(18.082, 16.271), 3)],
  'thunderstorm-hail': [(_Fall.hail, Offset(17, 19.4), 3)],
};

/// The layered hero version of a [WeatherIcon], drawn at [pass] (0 to 1).
/// Both ends match the static glyph asset.
class WeatherMotionIcon extends StatelessWidget {
  const WeatherMotionIcon({
    super.key,
    required this.glyph,
    required this.pass,
    required this.size,
    required this.color,
  });

  static const glyphs = {
    'clear-day',
    'clear-night',
    'mostly-clear-day',
    'mostly-clear-night',
    'partly-cloudy-day',
    'partly-cloudy-night',
    'overcast',
    'fog',
    'drizzle',
    'rain-light',
    'rain',
    'rain-heavy',
    'freezing-rain',
    'snow-light',
    'snow',
    'snow-heavy',
    'snow-grains',
    'thunderstorm',
    'thunderstorm-hail',
  };

  final String glyph;
  final Animation<double> pass;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: .square(size),
      painter: _MotionPainter(
        glyph: glyph,
        pass: pass,
        color: color,
        brightness: Theme.of(context).brightness,
      ),
    ),
  );
}

class _MotionPainter extends CustomPainter {
  _MotionPainter({
    required this.glyph,
    required this.pass,
    required this.color,
    required this.brightness,
  }) : super(repaint: pass);

  final String glyph;
  final Animation<double> pass;
  final Color color;
  final Brightness brightness;

  @override
  bool shouldRepaint(_MotionPainter old) =>
      old.glyph != glyph ||
      old.pass != pass ||
      old.color != color ||
      old.brightness != brightness;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    _Glyph(
      canvas,
      pass.value * weatherMotionPass.inSeconds,
      color,
      brightness,
    ).draw(glyph);
  }
}

/// Draws one frame, [t] seconds into the pass, on the 24-unit icon grid.
class _Glyph {
  _Glyph(this.canvas, this.t, this.neutral, this.brightness);

  final Canvas canvas;
  final double t;
  final Color neutral;
  final Brightness brightness;

  void draw(String glyph) {
    switch (glyph) {
      case 'clear-day':
        _sun(const Offset(12, 12), disc: 4.6, rays: 7.4, end: 9);
      case 'clear-night':
        _moon(_clearMoon, const Offset(10.95, 12.83), 8);
        _star();
      case 'mostly-clear-day':
        _behind(
          _cloud(const Offset(8.44, 8.38), .6),
          _swing(.7),
          () => _sun(const Offset(10.2, 10.2), disc: 4, rays: 6.5, end: 7.9),
        );
      case 'mostly-clear-night':
        _behind(
          _cloud(const Offset(8.44, 8.38), .6),
          _swing(.7),
          () => _moon(_mostlyClearMoon, const Offset(10.37, 10.81), 6),
        );
      case 'partly-cloudy-day':
        _behind(
          _cloud(.zero, 1),
          _swing(.7),
          () => _sun(const Offset(8.4, 8.4), disc: 3.6, rays: 5.9, end: 7.2),
        );
      case 'partly-cloudy-night':
        _behind(
          _cloud(.zero, 1),
          _swing(.7),
          () => _moon(_partlyCloudyMoon, const Offset(7.99, 8.4), 6),
        );
      case 'overcast':
        _behind(
          _cloud(const Offset(-1.7, -.2), 1),
          _swing(.9),
          () => canvas.drawPath(
            _cloud(
              const Offset(7.978, -1.204),
              .62,
            ).shift(.new(-_swing(.9), 0)),
            _stroke(neutral),
          ),
        );
      case 'fog':
        canvas.drawPath(
          _cloud(const Offset(.734, -4.612), .86),
          _stroke(neutral),
        );
        final drift = _swing(1.4);
        canvas
          ..drawLine(
            .new(6.5 - drift, 17),
            .new(21 - drift, 17),
            _stroke(neutral),
          )
          ..drawLine(
            .new(3 + drift, 21),
            .new(15.5 + drift, 21),
            _stroke(neutral),
          );
      case 'thunderstorm' || 'thunderstorm-hail':
        _storm();
        _falling(glyph);
      default:
        canvas.drawPath(_rainCloud, _stroke(neutral));
        _falling(glyph);
        if (glyph == 'freezing-rain') _ice();
    }
  }

  /// Rest to [amount] and back over the whole pass.
  double _swing(double amount) =>
      amount * _sine.transform(1 - (t / 2 - 1).abs());

  /// Progress from [from] to [to] seconds.
  double _ramp(double from, double to, [Curve curve = Curves.linear]) =>
      curve.transform(((t - from) / (to - from)).clamp(0, 1));

  Paint _fill(WeatherAccent accent, [double opacity = 1]) =>
      Paint()..color = accent.resolve(brightness).withValues(alpha: opacity);

  Paint _stroke(Color color, [double width = 2]) => Paint()
    ..style = .stroke
    ..strokeWidth = width
    ..strokeCap = .round
    ..strokeJoin = .round
    ..color = color;

  void _around(
    Offset pivot,
    VoidCallback body, {
    double turn = 0,
    double scale = 1,
  }) {
    canvas
      ..save()
      ..translate(pivot.dx, pivot.dy)
      ..rotate(turn * math.pi / 180)
      ..scale(scale)
      ..translate(-pivot.dx, -pivot.dy);
    body();
    canvas.restore();
  }

  void _sun(
    Offset center, {
    required double disc,
    required double rays,
    required double end,
  }) {
    final turn = 90 * t / 4;
    final stroke = _stroke(WeatherAccent.sun.resolve(brightness));
    for (var ray = 0; ray < 8; ray++) {
      final angle = (ray * 45 + turn) * math.pi / 180;
      canvas.drawLine(
        center + .fromDirection(angle, rays),
        center + .fromDirection(angle, end),
        stroke,
      );
    }
    canvas.drawCircle(center, disc * (1 + _swing(.06)), _fill(.sun));
  }

  void _moon(Path moon, Offset pivot, double rock) => _around(
    pivot,
    turn: -_swing(rock),
    () => canvas.drawPath(moon, _fill(.moon)),
  );

  void _star() => _around(
    const Offset(18.4, 5.4),
    turn: 90 * _ramp(.8, 2.2, _sine),
    scale: 1 - .7 * (_ramp(.8, 1.4, _sine) - _ramp(1.4, 2.2, _sine)),
    () => canvas.drawPath(_starPath, _fill(.moon)),
  );

  /// Draws [back], cuts the moving cloud and its 1.5-unit gap out of it, then
  /// draws the cloud.
  void _behind(Path cloud, double drift, VoidCallback back) {
    final front = cloud.shift(.new(drift, 0));
    canvas.saveLayer(_layer, Paint());
    back();
    canvas
      ..drawPath(front, Paint()..blendMode = .dstOut)
      ..drawPath(front, _stroke(Colors.black, 5)..blendMode = .dstOut)
      ..restore()
      ..drawPath(front, _stroke(neutral));
  }

  void _storm() {
    canvas
      ..saveLayer(_layer, Paint())
      ..drawPath(_rainCloud, _stroke(neutral))
      ..drawPath(_bolt, Paint()..blendMode = .dstOut)
      ..drawPath(_bolt, _stroke(Colors.black, 3)..blendMode = .dstOut)
      ..restore();
    final opacity =
        1 -
        .8 * (_ramp(1.2, 1.28) - _ramp(1.28, 1.4, Curves.easeOut)) -
        .65 * (_ramp(1.4, 1.52) - _ramp(1.52, 1.8, Curves.easeOut));
    _around(
      const Offset(12.01, 16.58),
      scale:
          1 + .08 * (_ramp(1.28, 1.4, Curves.easeOut) - _ramp(1.4, 2, _sine)),
      () => canvas.drawPath(_bolt, _fill(.bolt, opacity)),
    );
  }

  void _ice() {
    const center = Offset(15.6, 19);
    final half = t % 2;
    _around(
      center,
      turn: 90 * _sine.transform(half / 2),
      scale: 1 - .3 * _sine.transform(1 - (half - 1).abs()),
      () => canvas.drawPath(_diamond(center, 2.015, 2.404), _fill(.ice)),
    );
  }

  void _falling(String glyph) {
    for (final (kind, rest, count)
        in _falls[glyph] ?? const <(_Fall, Offset, int)>[]) {
      _fall(kind, rest, count);
    }
  }

  /// Falls at constant speed, fades near the end, reappears under the cloud
  /// and passes the rest position.
  void _fall(_Fall kind, Offset rest, int count) {
    final falls = t / 4 * count;
    final progress = falls % 1;
    final split = 1 / (1 + kind.entry);
    final double along, opacity;
    if (progress < split) {
      along = progress / split;
      opacity = 1 - ((along - .55) / .45).clamp(0, 1);
    } else {
      final entering = (progress - split) / (1 - split);
      along = -kind.entry * (1 - entering);
      opacity = (entering / .6).clamp(0, 1);
    }
    final at = rest + Offset(kind.slant, kind.distance) * along;
    final paint = _fill(kind.accent, opacity);
    switch (kind) {
      case .dot:
        canvas.drawCircle(at, 1.35, paint);
      case .drop:
        canvas.drawPath(_drop.shift(at), paint);
      case .flake || .grain || .hail:
        _around(at, turn: kind.turn * falls, () {
          if (kind == .flake) {
            // One path, so the crossing arms do not darken while fading.
            canvas.drawPath(_flake.shift(at), _stroke(paint.color, 1.7));
          } else {
            canvas.drawPath(
              kind == .grain
                  ? _diamond(at, 1.732, 2.121)
                  : _diamond(at, 2.015, 2.404),
              paint,
            );
          }
        });
    }
  }
}

// Room for parts that drift past the grid while composited.
const _layer = Rect.fromLTRB(-4, -4, 28, 28);

/// The shared cloud outline; every glyph uses a moved and scaled copy.
Path _cloud(Offset origin, double scale) {
  Offset at(double x, double y) => origin + Offset(x, y) * scale;
  final start = at(8.3, 20.2);
  return Path()
    ..moveTo(start.dx, start.dy)
    ..arcToPoint(
      at(8.333, 13.4),
      radius: .circular(3.4 * scale),
      largeArc: true,
    )
    ..arcToPoint(
      at(19.095, 13.022),
      radius: .circular(5.4 * scale),
      largeArc: true,
    )
    ..arcToPoint(at(18.7, 20.2), radius: .circular(3.6 * scale))
    ..close();
}

final _rainCloud = _cloud(const Offset(.734, -4.312), .86);

Path _crescent(Offset from, Offset to, double outer, double inner) => Path()
  ..moveTo(from.dx, from.dy)
  ..arcToPoint(to, radius: .circular(outer), largeArc: true, clockwise: false)
  ..arcToPoint(from, radius: .circular(inner))
  ..close();

final _clearMoon = _crescent(
  const Offset(10.07, 4.854),
  const Offset(18.905, 14.029),
  8,
  6.9,
);
final _mostlyClearMoon = _crescent(
  const Offset(9.836, 3.422),
  const Offset(17.747, 11.685),
  7.4,
  6,
);
final _partlyCloudyMoon = _crescent(
  const Offset(8.83, 2.458),
  const Offset(13.98, 8.894),
  6,
  4.6,
);

final _starPath = Path()
  ..moveTo(18.4, 3)
  ..quadraticBezierTo(18.88, 4.92, 20.8, 5.4)
  ..quadraticBezierTo(18.88, 5.88, 18.4, 7.8)
  ..quadraticBezierTo(17.92, 5.88, 16, 5.4)
  ..quadraticBezierTo(17.92, 4.92, 18.4, 3)
  ..close();

// Relative to the tip.
final _drop = Path()
  ..lineTo(.515, 3.06)
  ..arcToPoint(
    const Offset(-2.216, 2.172),
    radius: const .circular(1.62),
    largeArc: true,
  )
  ..close();

final _flake = () {
  final path = Path();
  for (final arm in const [
    Offset(0, 2.35),
    Offset(2.035, 1.175),
    Offset(2.035, -1.175),
  ]) {
    path
      ..moveTo(arm.dx, arm.dy)
      ..lineTo(-arm.dx, -arm.dy);
  }
  return path;
}();

/// A square on its corner: [side] is where the rounding starts and [corner]
/// its control point, both measured from [center].
Path _diamond(Offset center, double side, double corner) {
  const cut = .389;
  final Offset(:dx, :dy) = center;
  return Path()
    ..moveTo(dx + cut, dy - side)
    ..lineTo(dx + side, dy - cut)
    ..quadraticBezierTo(dx + corner, dy, dx + side, dy + cut)
    ..lineTo(dx + cut, dy + side)
    ..quadraticBezierTo(dx, dy + corner, dx - cut, dy + side)
    ..lineTo(dx - side, dy + cut)
    ..quadraticBezierTo(dx - corner, dy, dx - side, dy - cut)
    ..lineTo(dx - cut, dy - side)
    ..quadraticBezierTo(dx, dy - corner, dx + cut, dy - side)
    ..close();
}

final _bolt = Path()
  ..moveTo(11.45, 11.6)
  ..lineTo(14.25, 11.6)
  ..quadraticBezierTo(14.8, 11.6, 14.549, 12.089)
  ..lineTo(13.051, 15.011)
  ..quadraticBezierTo(12.8, 15.5, 13.35, 15.5)
  ..lineTo(14.65, 15.5)
  ..quadraticBezierTo(15.2, 15.5, 14.846, 15.921)
  ..lineTo(10.254, 21.379)
  ..quadraticBezierTo(9.9, 21.8, 10.063, 21.275)
  ..lineTo(11.137, 17.825)
  ..quadraticBezierTo(11.3, 17.3, 10.75, 17.3)
  ..lineTo(9.45, 17.3)
  ..quadraticBezierTo(8.9, 17.3, 9.082, 16.781)
  ..lineTo(10.718, 12.119)
  ..quadraticBezierTo(10.9, 11.6, 11.45, 11.6)
  ..close();
