import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const _sample = 64;
const _maxBytes = 4 << 20;
const _maxEntries = 256;
// Shadows and anti-aliasing below this alpha do not count as art.
const _alphaFloor = 24;

final _bounds = <String, Rect>{};
final _futures = <String, Future<Rect>>{};

/// The part of an icon file that is drawn, as fractions of the image, so
/// icons with transparent margins appear as large as those without. Each
/// path keeps one future, measured once.
Future<Rect> barIconContent(String path) => _futures[path] ??= () {
  if (_futures.length >= _maxEntries) {
    final oldest = _futures.keys.first;
    _futures.remove(oldest);
    _bounds.remove(oldest);
  }
  return _measure(path).then((bounds) => _bounds[path] = bounds);
}();

/// The measured bounds of [path], once known.
Rect? barIconContentNow(String path) => _bounds[path];

Future<Rect> _measure(String path) async {
  const whole = Rect.fromLTWH(0, 0, 1, 1);
  try {
    final file = File(path);
    if (await file.length() > _maxBytes) return whole;
    final codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: _sample,
      targetHeight: _sample,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    final data = await frame.image.toByteData();
    frame.image.dispose();
    if (data == null) return whole;
    return iconContentBounds(data.buffer.asUint8List(), _sample, _sample);
  } catch (error) {
    debugPrint('Icon bounds: $error');
    return whole;
  }
}

/// The opaque bounds of straight RGBA [pixels], as fractions of the image;
/// the whole image when nothing is opaque.
@visibleForTesting
Rect iconContentBounds(Uint8List pixels, int width, int height) {
  var left = width, top = height, right = -1, bottom = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (pixels[(y * width + x) * 4 + 3] < _alphaFloor) continue;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
  }
  if (right < 0) return const Rect.fromLTWH(0, 0, 1, 1);
  return Rect.fromLTRB(
    left / width,
    top / height,
    (right + 1) / width,
    (bottom + 1) / height,
  );
}

/// An icon file drawn so its art, not its canvas, fills [size].
class BarTrimmedIcon extends StatelessWidget {
  const BarTrimmedIcon({
    super.key,
    required this.path,
    required this.size,
    required this.fallback,
  });

  final String path;
  final double size;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: barIconContent(path),
    initialData: barIconContentNow(path),
    builder: (context, snapshot) {
      final bounds = snapshot.data;
      // Wait for the bounds so an icon never jumps from its untrimmed size.
      if (bounds == null) return SizedBox.square(dimension: size);
      final scale = size / math.max(bounds.width, bounds.height);
      return SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: .none,
          children: [
            Positioned(
              left: size / 2 - bounds.center.dx * scale,
              top: size / 2 - bounds.center.dy * scale,
              width: scale,
              height: scale,
              child: Image.file(
                File(path),
                fit: .fill,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          ],
        ),
      );
    },
  );
}
