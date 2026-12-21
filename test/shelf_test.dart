import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';
import 'package:remya_bar/features/shelf/bar_shelf.dart';
import 'package:remya_bar/features/shelf/shelf_backend.dart';
import 'package:remya_bar/features/shelf/shelf_panel.dart';
import 'package:remya_bar/src/rust/system_bridge/api.dart' as api;
import 'package:remya_bar/widgets/bar_pill.dart';
import 'package:remya_file_icons/remya_file_icons.dart';
import 'package:remya_ui/preview_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import 'helpers/fake_bar_settings_client.dart';
import 'helpers/popup_test_helper.dart';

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
  Future<void> openLocation(int id) async => calls.add('location $id');
  @override
  Future<void> editText(int id, String text) async {
    if (editError case final error?) throw error;
    calls.add('edit $id $text');
  }

  String? editError;
  @override
  Future<void> removeItems(List<int> ids) async => calls.add('remove $ids');
  @override
  Future<void> undo() async => calls.add('undo');
  @override
  Future<void> keep(int id, bool keep) async => calls.add('keep $id $keep');
  @override
  Future<void> seen() async => calls.add('seen');
  @override
  Future<void> closed() async => calls.add('closed');
  @override
  Future<Map<String, dynamic>> preview(int id) async {
    previews.add(id);
    if (pending[id] case final request?) return request.future;
    return {'kind': 'text', 'text': 'line one\nline two'};
  }

  final previews = <int>[];
  final pending = <int, Completer<Map<String, dynamic>>>{};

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
  path: kind == 'file' || kind == 'directory' ? '/home/user/$title' : '',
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

  Future<void> pump(WidgetTester tester, Widget child, {double width = 760}) =>
      tester.pumpWidget(
        MaterialApp(
          home: BarPopupScope(
            theme: const RemyaTheme(),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: width, child: child),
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

  Finder row(int id) => find.byKey(ValueKey(id));

  for (final width in [420.0, 760.0]) {
    testWidgets('centers empty state at width $width', (tester) async {
      backend.show([]);
      await pump(tester, panel(), width: width);
      final hint = find.text('Drop or paste here');
      expect(find.byType(RemyaPreviewFrame), findsNothing);
      final card = tester.getRect(find.byType(ShelfPanel));
      final icon = tester.getRect(find.byIcon(Icons.inbox_rounded));
      expect(card.height, emptyShelfSize.height);
      expect(icon.center.dx, card.center.dx);
      expect(tester.getCenter(hint).dx, card.center.dx);
      expect((icon.top + tester.getBottomLeft(hint).dy) / 2, card.center.dy);
      expect(shelfSize(backend), emptyShelfSize);
      final emptyCenter = tester.getCenter(hint);
      expect(backend.previews, isEmpty);
      final folder = _item(1, 'Downloads', kind: 'directory');
      backend.show([folder, _item(2, 'image.webp')]);
      await tester.pump();
      expect(hint, findsNothing);
      expect(shelfSize(backend).width, 760);
      final preview = find.byType(RemyaFilePreview);
      expect(
        tester.getTopLeft(preview).dx,
        greaterThan(tester.getTopRight(row(1)).dx),
      );
      expect(tester.widget<RemyaFilePreview>(preview).path, folder.path);
      expect(
        tester
            .widget<FileIconTile>(
              find.descendant(of: row(1), matching: find.byType(FileIconTile)),
            )
            .isDirectory,
        isTrue,
      );
      expect(find.text('Preview'), findsNothing);
      final position = tester.getTopLeft(row(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(backend.previews, [2]);
      expect(tester.getTopLeft(row(1)), position);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(preview, findsOneWidget);
      backend.show([folder]);
      await tester.pump();
      expect(tester.widget<RemyaFilePreview>(preview).path, folder.path);
      backend.show([]);
      await tester.pump();
      expect(tester.getCenter(hint), emptyCenter);
      expect(find.byType(RemyaPreviewFrame), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(backend.previews, [2]);
    });
  }

  testWidgets('shows rendered thumbnails for both PNG and SVG files', (
    tester,
  ) async {
    for (final (id, name) in [(1, 'cover.png'), (2, 'logo.svg')]) {
      final request = backend.pending[id] = Completer();
      backend.show([_item(id, name)]);
      await pump(tester, panel());
      await tester.pump(const Duration(milliseconds: 100));
      request.complete({
        'kind': 'image',
        'path': '/home/user/$name',
        'width': 1,
        'height': 1,
        'imageBase64': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      });
      await tester.pumpAndSettle();
      final image = find.descendant(
        of: find.byType(RemyaPreviewImageFrame),
        matching: find.byType(Image),
      );
      expect(tester.widget<Image>(image).semanticLabel, name);
      expect(find.byType(RemyaPreviewCode), findsNothing);
    }
  });

  testWidgets('hover keeps multiselection and rejects a late preview', (
    tester,
  ) async {
    final pending = backend.pending[1] = Completer();
    backend.show([
      _item(1, 'first.txt'),
      _item(2, 'next.txt'),
      _item(3, 'last.txt'),
    ]);
    await pump(tester, panel());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(row(3)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    pending.complete({'kind': 'text', 'text': 'outdated'});
    await tester.pump();
    final preview = tester.widget<RemyaFilePreview>(
      find.byType(RemyaFilePreview),
    );
    expect(preview.path, '/home/user/last.txt');
    expect(preview.data?['text'], contains('line two'));
    expect(backend.previews, [1, 3]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(backend.calls, contains('copy [1, 2]'));
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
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
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.keyB);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await key(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await key(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await key(LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(find.text('2 items removed'), findsOneWidget);
    await key(LogicalKeyboardKey.keyU);
    await tester.pump();
    expect(find.text('2 items removed'), findsNothing);
    // The offer is claimed once; a second U does nothing.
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

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.textContaining('line two', findRichText: true), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    // Closing waits for the key event's reply.
    expect(actions, isEmpty);
    await tester.idle();
    expect(actions.single, {'action': 'close'});
    await tester.pumpWidget(const SizedBox());
    expect(backend.calls.last, 'closed');
  });

  testWidgets('edits text in place and holds the card open', (tester) async {
    backend.show([_item(2, 'note', kind: 'text'), _item(1, 'b.txt')]);
    await pump(tester, panel());
    await tester.pump();
    Map<String, Object?> editing(bool active) => {
      'action': 'shelf.editing',
      'active': active,
    };
    Future<void> edit() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await edit();
    expect(actions, [editing(true)]);
    final field = find.byType(TextField);
    expect(find.text('text of [2]'), findsOneWidget);
    expect(
      tester
          .state<EditableTextState>(find.byType(EditableText))
          .widget
          .focusNode
          .hasFocus,
      isTrue,
    );
    // Shelf shortcuts and hover leave the editor alone.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: tester.getCenter(row(1)));
    await tester.pump();
    expect(field, findsOneWidget);

    backend.editError = 'disk full';
    await tester.enterText(field, 'changed');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(find.text('disk full'), findsOneWidget);
    backend.editError = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(find.text('disk full'), findsNothing);
    expect(actions, [editing(true), editing(false)]);

    // Blank text is not an edit, and the panel keys work again.
    await edit();
    await tester.enterText(field, ' ');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(field, findsNothing);

    // Closing the card saves what was typed.
    await edit();
    await tester.enterText(field, 'closing');
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    expect(backend.calls, [
      'seen',
      'edit 2 changed',
      'edit 2 closing',
      'closed',
    ]);
  });

  testWidgets('row buttons answer at once and double clicks open', (
    tester,
  ) async {
    backend.show([_item(1, 'a.txt')]);
    await pump(tester, panel());
    await tester.pump();
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: tester.getCenter(row(1)));
    await tester.pump();
    // Quick clicks on a button are two copies, not a double click on the row.
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump();
    expect(backend.calls, ['seen', 'copy [1]', 'copy [1]']);
    final title = find.descendant(of: row(1), matching: find.text('a.txt'));
    await tester.tap(title);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(title);
    await tester.pump();
    expect(backend.calls.last, 'open 1');
    await mouse.removePointer();
  });

  testWidgets('opens the location of files only', (tester) async {
    backend.show([_item(2, 'a.txt'), _item(1, 'note', kind: 'text')]);
    await pump(tester, panel());
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    final mouse = await tester.createGesture(kind: .mouse);
    await mouse.addPointer(location: tester.getCenter(row(2)));
    await tester.pump();
    await tester.tap(find.byTooltip('Open file location'));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(row(1)));
    await tester.pump();
    expect(find.byTooltip('Open file location'), findsNothing);
    expect(find.byTooltip('Edit'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.tap(find.byTooltip('Paste'));
    await tester.pump();
    expect(backend.calls, ['seen', 'location 2', 'location 2', 'paste']);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('item actions appear on hover', (tester) async {
    backend.show([_item(1, 'a.txt')]);
    await pump(tester, panel(), width: 360);
    expect(find.byTooltip('Copy'), findsNothing);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(row(1)));
    await tester.pump();
    expect(find.byTooltip('Copy'), findsOneWidget);
    expect(find.byTooltip('Keep'), findsOneWidget);
    expect(find.byTooltip('Remove'), findsOneWidget);
    await gesture.removePointer();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('drags an item, or the selection it belongs to', (tester) async {
    backend.show([_item(2, 'a.txt'), _item(1, 'b.txt')]);
    await pump(tester, panel());
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final gesture = await tester.startGesture(
      tester.getCenter(row(2)),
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
        child: BarShelf(backend: backend, dragging: dragging),
      ),
    );
    backend.show([]);
    await pump(tester, pill());
    expect(find.byIcon(Icons.inbox_rounded), findsOneWidget);
    expect(find.text('0'), findsNothing);
    backend.show([_item(1, 'b.txt')]);
    await tester.pump();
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

  testWidgets('the tinted pill still shows press feedback', (tester) async {
    backend.show([_item(1, 'b.txt')]);
    await pump(
      tester,
      BarPopupScope(
        theme: const RemyaTheme(),
        popup: createTestPopup(calls: []),
        child: Center(child: BarShelf(backend: backend, dragging: true)),
      ),
    );
    final colors = Theme.of(tester.element(find.byType(BarShelf))).colorScheme;
    Color surface() =>
        ((tester
                    .widget<AnimatedContainer>(
                      find
                          .descendant(
                            of: find.byType(BarPill),
                            matching: find.byType(AnimatedContainer),
                          )
                          .first,
                    )
                    .decoration!
                as ShapeDecoration)
            .color)!;
    expect(surface(), colors.tertiaryContainer);
    final press = await tester.startGesture(
      tester.getCenter(find.text('Drop to shelf')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(surface(), colors.primaryContainer);
    await press.up();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a click card shelf opens activated and closes on a click', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final popup = createTestPopup(calls: calls);
    await tester.pumpWidget(
      MaterialApp(
        home: BarPopupScope(
          theme: const RemyaTheme(),
          popup: popup,
          child: BarCardTriggers(
            clickKinds: const {shelfKind},
            child: Center(child: BarShelf(backend: backend, dragging: false)),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.inbox_rounded));
    await tester.pump();
    final show = calls.where((call) => call.method == 'show').single;
    expect(show.arguments, containsPair('kind', shelfKind));
    expect((show.arguments as Map)['size'], [368, 216]);
    expect(
      (show.arguments as Map)['data'],
      allOf(containsPair('activated', true), containsPair('dragging', false)),
    );
    popup.openCard.value = shelfKind;
    await tester.pump();
    await tester.tap(find.byIcon(Icons.inbox_rounded));
    await tester.pump();
    expect(calls.last.method, 'hide');
    expect(calls.last.arguments, containsPair('kind', shelfKind));
    popup.openCard.value = null;
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a hover card shelf takes focus on a click like other pills', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    final popup = createTestPopup(calls: calls);
    await tester.pumpWidget(
      MaterialApp(
        home: BarPopupScope(
          theme: const RemyaTheme(),
          popup: popup,
          child: Center(child: BarShelf(backend: backend, dragging: false)),
        ),
      ),
    );
    popup.openCard.value = shelfKind;
    await tester.pump();
    await tester.tap(find.byIcon(Icons.inbox_rounded));
    await tester.pump();
    final show = calls.where((call) => call.method == 'show').single;
    expect((show.arguments as Map)['data'], containsPair('activated', true));
    expect(calls.where((call) => call.method == 'hide'), isEmpty);
    popup.openCard.value = null;
    await tester.pumpWidget(const SizedBox());
  });
}
