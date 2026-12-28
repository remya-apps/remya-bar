import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// A [Curve] that follows a spring over a fixed [duration].
class SpatialSpring extends Curve {
  SpatialSpring(this.duration, SpringDescription spring)
    : _spring = SpringSimulation(spring, 0, 1, 0);

  final Duration duration;
  final SpringSimulation _spring;

  @override
  double transformInternal(double t) =>
      _spring.x(t * duration.inMilliseconds / 1000).clamp(0.0, 1.0);
}
