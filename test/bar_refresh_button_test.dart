import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/widgets/bar_refresh_button.dart';
import 'package:remya_ui/remya_ui.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: const RemyaTheme().theme(.light),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('refresh swaps for a loading indicator of the same size', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      host(BarRefreshButton(busy: false, onPressed: () => taps++)),
    );
    final button = find.byType(IconButton);
    expect(tester.getSize(button), const Size.square(BarRefreshButton.extent));
    await tester.tap(button);
    expect(taps, 1);

    await tester.pumpWidget(
      host(BarRefreshButton(busy: true, onPressed: () {})),
    );
    expect(find.byType(IconButton), findsNothing);
    // Same layout box, so the header does not shift while refreshing.
    expect(
      tester.getSize(find.byType(BarRefreshButton)),
      const Size.square(BarRefreshButton.extent),
    );
    expect(
      tester.getSize(find.byType(LoadingIndicator)),
      const Size.square(BarRefreshButton.size),
    );
  });
}
