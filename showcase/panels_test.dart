import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/notifications/notification_view.dart';
import 'package:remya_bar/features/osd/osd_slider.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/features/settings/bar_settings_controller.dart';
import 'package:remya_bar/features/settings/bar_settings_entry.dart';
import 'package:remya_bar/features/settings/remya_settings_installed.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';
import 'package:remya_bar/features/tray/tray_menu_popup.dart';
import 'package:remya_bar/widgets/bar_edit_session.dart';
import 'package:remya_ui/remya_ui.dart';

import '../test/helpers/fake_bar_settings_client.dart';
import '../test/support/fixed_formats.dart';
import 'samples.dart';
import 'support.dart';

void main() {
  late RemyaFormatsController formats;
  setUp(() async {
    formats = await fixedFormats();
    addTearDown(formats.dispose);
  });

  Future<void> panel(
    WidgetTester tester,
    String name,
    Size size,
    Widget child, {
    String? expectText,
  }) async {
    await loadShowcaseFonts(tester);
    await captureAdaptive(
      tester,
      name,
      size,
      (brightness) => showcaseApp(
        brightness: brightness,
        formats: formats,
        child: Align(alignment: .topCenter, child: child),
      ),
      verify: expectText == null
          ? null
          : (tester, _) async => expect(find.text(expectText), findsWidgets),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }

  testWidgets('quick settings', (tester) async {
    debugRemyaSettingsInstalled = true;
    addTearDown(() => debugRemyaSettingsInstalled = null);
    final editor = BarEditSession();
    addTearDown(editor.dispose);
    final sidebar = RightSidebar(
      editor: editor,
      data: {
        ...sidebarData,
        'layout': [
          for (final tile in sidebarDefaultLayout)
            if (tile['id'] == 'ruler')
              {...tile, 'size': 'large'}
            else if (tile['id'] != 'dark')
              tile,
        ],
      },
      onAction: (_) async {},
      onHeight: (_) {},
    );
    await panel(
      tester,
      'sidebar',
      sidebarSize,
      sidebar,
      expectText: 'Screen ruler',
    );
    editor.begin();
    await panel(
      tester,
      'sidebar-edit',
      sidebarSize,
      sidebar,
      expectText: 'Edit tiles',
    );
  });

  testWidgets('notifications', (tester) async {
    final icons = await writeShowcaseArtwork(tester);
    await panel(
      tester,
      'notifications',
      const Size(420, 663),
      NotificationCenterCard(
        data: {'notifications': notificationItems(icons), 'dnd': false},
        onAction: (_) {},
        // A height callback marks the standalone panel, with its surface.
        onHeight: (_) {},
      ),
      expectText: 'Release checklist',
    );
  });

  testWidgets('osd', (tester) async {
    for (final (name, type, value) in [
      ('osd-volume', OsdType.volume, 62),
      ('osd-brightness', OsdType.brightness, 45),
    ]) {
      await panel(
        tester,
        name,
        osdSize,
        Material(
          type: .transparency,
          child: OsdCapsuleSlider(type: type, value: value),
        ),
      );
    }
  });

  testWidgets('tray menu', (tester) async {
    final icons = await writeShowcaseArtwork(tester);
    await panel(
      tester,
      'tray-menu',
      const Size(240, 330),
      TrayMenuPopup(
        data: {
          'token': 1,
          'parent': 0,
          'title': 'Cloud Sync',
          'artwork': {'png': icons['sync']},
          'canFold': true,
          'folded': false,
          'entries': const [
            {'id': 1, 'label': 'Open folder', 'enabled': true},
            {'id': 2, 'label': 'Pause syncing', 'enabled': true},
            {'id': 3, 'label': 'Preferences', 'enabled': true, 'submenu': true},
            {'id': 4, 'separator': true},
            {
              'id': 5,
              'label': 'Start at login',
              'enabled': true,
              'toggleType': 'checkmark',
              'toggleState': 1,
            },
            {'id': 6, 'label': 'Quit', 'enabled': true},
          ],
        },
        onAction: (_) async {},
      ),
      expectText: 'Cloud Sync',
    );
  });

  testWidgets('settings window', (tester) async {
    await loadShowcaseFonts(tester);
    final client = FakeBarSettingsClient();
    final controller = BarSettingsController(client: client);
    final preferences = SettingsThemeController.service(client: client);
    addTearDown(preferences.dispose);
    await tester.runAsync(controller.start);
    await captureAdaptive(tester, 'settings-layout', const Size(1100, 720), (
      brightness,
    ) {
      preferences.theme = showcaseTheme(brightness);
      return BarSettingsEntry(
        page: 'layout',
        request: brightness.index,
        preferences: preferences,
        controller: controller,
      );
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
