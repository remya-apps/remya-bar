import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/widgets/bar_undo.dart';

void main() {
  // testWidgets runs timers on the fake clock that `pump` advances.
  testWidgets(
    'an offer expires, is replaced by a newer one, and is taken once',
    (tester) async {
      {
        final window = BarUndoWindow<int>();
        var changes = 0;
        window.addListener(() => changes++);

        window.offer(1, 'Item removed');
        await tester.pump(barUndoDuration - const Duration(milliseconds: 1));
        expect(window.pending?.value, 1);
        // A newer offer makes the first final and restarts the timer.
        window.offer(2, '2 items removed');
        await tester.pump(const Duration(seconds: 5));
        expect(window.pending?.message, '2 items removed');
        await tester.pump(const Duration(seconds: 3));
        expect(window.pending, isNull);

        window.offer(3, 'Task completed');
        expect(window.take(), 3);
        expect(window.take(), isNull);
        expect(changes, 5);
        window.dispose();
      }
    },
  );
}
