import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/shelf/bar_shelf.dart';
import 'package:remya_bar/features/shelf/shelf_backend.dart';
import 'package:remya_bar/features/shelf/shelf_panel.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart' as api;
import 'package:remya_ui/remya_ui.dart';

import 'helpers/fake_bar_settings_client.dart';

class _Backend extends ShelfBackend {
  _Backend() : super(settings: FakeBarSettingsClient());

  final calls = <String>[];

  void show(List<ShelfItem> items) => update(
    api.ShelfSnapshot(items: items, canUndo: false, showRequests: 0, error: ''),
  );

  @override
  Future<void> paste() async => calls.add('paste');
  @override
  Future<void> copy(List<int> ids) async => calls.add('copy $ids');
  @override
  Future<void> open(int id) async => calls.add('open $id');
  @override
  Future<void> remove(List<int> ids) async => calls.add('remove $ids');
  @override
  Future<void> undo() async => calls.add('undo');
  @override
  Future<void> keep(int id, bool keep) async => calls.add('keep $id $keep');
  @override
  Future<void> seen() async => calls.add('seen');
  @override
  Future<void> closed() async => calls.add('closed');
  @override
  Future<String> textPreview(int id) async => 'line one\nline two';
  @override
  Future<String> text(List<int> ids) async => 'text of $ids';
}

ShelfItem _item(
  int id,
  String title, {
  String kind = 'file',
  bool fresh = false,
}) => ShelfItem(
  id: id,
  kind: kind,
  title: title,
  path: kind == 'file' ? '/home/user/$title' : '',
  size: 1200000,
  lines: 3,
  addedMs: DateTime.now().millisecondsSinceEpoch,
  autoStaged: fresh,
  kept: false,
  isNew: fresh,
  used: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Backend backend;
  final actions = <Map<String, Object?>>[];

  setUp(() {
    actions.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('top.remya.bar/recent'),
          (_) async => null,
        );
    backend = _Backend();
  });
  tearDown(() => backend.dispose());

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: BarPopupScope(
        theme: const RemyaTheme(),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 420, child: child),
          ),
        ),
      ),
    ),
  );

  Widget panel({bool dragging = false}) => ShelfPanel(
    backend: backend,
    dragging: dragging,
    onAction: (action) async {
      actions.add(action);
      return null;
    },
  );

  test('formats sizes', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(999), '999 B');
    expect(formatBytes(1200000), '1.2 MB');
    expect(formatBytes(250000000), '250 MB');
  });

  testWidgets('controls items from the keyboard', (tester) async {
    backend.show([
      _item(3, 'a.txt'),
      _item(2, 'note', kind: 'text'),
      _item(1, 'c.txt'),
    ]);
    await pump(tester, panel());
    await tester.pump();
    Future<void> key(LogicalKeyboardKey key) => tester.sendKeyEvent(key);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.keyB);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await key(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await key(LogicalKeyboardKey.keyC);
    await key(LogicalKeyboardKey.keyX);
    await tester.pump();
    await key(LogicalKeyboardKey.keyU);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await key(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(backend.calls, [
      'seen',
      'open 3',
      'keep 3 true',
      'copy [3, 2]',
      'remove [3, 2]',
      'undo',
      'paste',
    ]);

    // Escape closes the preview before the panel.
    await key(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.textContaining('line two', findRichText: true), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(actions, isEmpty);
    await key(LogicalKeyboardKey.escape);
    expect(actions.single, {'action': 'close'});
    await tester.pumpWidget(const SizedBox());
    expect(backend.calls.last, 'closed');
  });

  testWidgets('drags an item, or the selection it belongs to', (tester) async {
    backend.show([_item(2, 'a.txt'), _item(1, 'b.txt')]);
    await pump(tester, panel());
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('a.txt')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(30, 0));
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(actions.single, {
      'action': 'shelf.drag-out',
      'items': {
        'ids': [2, 1],
        'paths': ['/home/user/a.txt', '/home/user/b.txt'],
      },
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('groups new downloads and accepts drags', (tester) async {
    backend.show([_item(2, 'paper.pdf', fresh: true), _item(1, 'b.txt')]);
    await pump(tester, panel(dragging: true));
    expect(find.text('New downloads'), findsOneWidget);
    expect(find.text('Drop to shelf'), findsOneWidget);
    // Being seen does not move an item while the panel is open.
    backend.show([_item(2, 'paper.pdf'), _item(1, 'b.txt')]);
    await tester.pump();
    expect(find.text('New downloads'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the pill names a new download briefly', (tester) async {
    Widget pill({bool dragging = false}) => SizedBox(
      height: 40,
      child: Center(
        child: BarShelf(
          backend: backend,
          open: false,
          dragging: dragging,
          onToggle: (_, _) {},
        ),
      ),
    );
    backend.show([_item(1, 'b.txt')]);
    await pump(tester, pill());
    expect(find.text('1'), findsOneWidget);
    backend.show([_item(2, 'paper.pdf', fresh: true), _item(1, 'b.txt')]);
    await tester.pump();
    expect(find.text('paper.pdf'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('2'), findsOneWidget);
    await pump(tester, pill(dragging: true));
    expect(find.text('Drop to shelf'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
