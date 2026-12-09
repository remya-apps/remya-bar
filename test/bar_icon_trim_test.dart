import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/widgets/bar_icon_trim.dart';

void main() {
  test('content bounds skip transparent and faint margins', () {
    final pixels = Uint8List(10 * 10 * 4);
    void alpha(int x, int y, int value) => pixels[(y * 10 + x) * 4 + 3] = value;
    alpha(2, 3, 255);
    alpha(7, 8, 200);
    alpha(0, 0, 10); // a faint shadow pixel does not count
    expect(
      iconContentBounds(pixels, 10, 10),
      const Rect.fromLTRB(.2, .3, .8, .9),
    );
    expect(
      iconContentBounds(Uint8List(16), 2, 2),
      const Rect.fromLTWH(0, 0, 1, 1),
    );
  });
}
