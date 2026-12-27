import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../tasks/tasks_settings.dart';
import 'bar_google_account.dart';
import '../formats/bar_formats.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_pages.dart';
import 'bar_settings_tiles.dart';

const barSettingsChannel = MethodChannel('top.remya.bar/settings');

Future<void> openBarSettings({String page = ''}) =>
    barSettingsChannel.invokeMethod<void>('open', page);

const _accountPage = 'account';
const _tasksPage = 'tasks';

/// Bar preference pages in navigation order.
List<({RemyaSettingsCategory category, IconData icon, String id, String title})>
get barSettingsPages => [
  (
    id: 'layout',
    title: l10n.layout,
    icon: Icons.view_agenda_rounded,
    category: RemyaSettingsCategory.personalization,
  ),
  (
    id: 'sidebar',
    title: l10n.sidebar,
    icon: Icons.view_sidebar_rounded,
    category: RemyaSettingsCategory.personalization,
  ),
  (
    id: 'osd',
    title: l10n.onScreenDisplay,
    icon: Icons.tune_rounded,
    category: RemyaSettingsCategory.system,
  ),
  (
    id: 'weather',
    title: l10n.weather,
    icon: Icons.cloud_outlined,
    category: RemyaSettingsCategory.system,
  ),
  (
    id: 'calendar',
    title: l10n.calendar,
    icon: Icons.calendar_month_rounded,
    category: RemyaSettingsCategory.system,
  ),
  (
    id: 'notifications',
    title: l10n.notifications,
    icon: Icons.notifications_rounded,
    category: RemyaSettingsCategory.system,
  ),
  (
    id: 'ai-ring',
    title: l10n.aiQuotaRings,
    icon: Icons.donut_large_rounded,
    category: RemyaSettingsCategory.system,
  ),
];

/// The Remya Bar settings window. [request]
/// changes on every `open`, so reopening the same page navigates again.
class BarSettingsEntry extends StatefulWidget {
  const BarSettingsEntry({
    super.key,
    required this.page,
    required this.request,
    required this.preferences,
    this.controller,
  });

  final String page;
  final int request;
  final SettingsThemeController preferences;

  /// Injected by tests; the window creates and owns its own otherwise.
  final BarSettingsController? controller;

  @override
  State<BarSettingsEntry> createState() => _BarSettingsEntryState();
}

class _BarSettingsEntryState extends State<BarSettingsEntry> {
  late final _controller = widget.controller ?? BarSettingsController();
  late final _version = remyaAppVersion();
  var _selected = barSettingsPages.first.id;

  void _open(String page) {
    if (page == remyaMaterialThemePageId ||
        page == remyaFormatsPageId ||
        page == remyaLanguagePageId ||
        page == _accountPage ||
        page == _tasksPage ||
        barSettingsPages.any((entry) => entry.id == page)) {
      _selected = page;
    }
  }

  @override
  void initState() {
    super.initState();
    _open(widget.page);
    if (widget.controller == null) {
      unawaited(_controller.start());
    }
  }

  @override
  void didUpdateWidget(BarSettingsEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.request != oldWidget.request) _open(widget.page);
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _select(String id) => setState(() => _selected = id);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_controller, widget.preferences]),
    builder: (context, _) {
      final theme = widget.preferences.theme;
      return MaterialApp(
        title: _title,
        debugShowCheckedModeBanner: false,
        locale: remyaLocale,
        supportedLocales: remyaSupportedLocales,
        localizationsDelegates: remyaLocalizationsDelegates,
        theme: theme.theme(.light),
        darkTheme: theme.theme(.dark),
        themeMode: theme.mode,
        builder: (context, child) =>
            RemyaFormatsScope(controller: barFormats, child: child!),
        home: Column(
          children: [
            RemyaTitleBar(
              icon: SvgPicture.asset(_appIcon),
              title: _title,
              dragArea: (child) => GestureDetector(
                behavior: .opaque,
                onPanStart: (_) => barSettingsChannel.invokeMethod<void>(
                  'startMove',
                  View.of(context).viewId,
                ),
                child: child,
              ),
              onClose: () => barSettingsChannel.invokeMethod<void>(
                'close',
                View.of(context).viewId,
              ),
            ),
            Expanded(
              child: RemyaSettingsScaffold(
                selected: _selected,
                onSelected: _select,
                loading: barSettingsPageLoading(_controller, _selected),
                pages: [
                  for (final page in barSettingsPages)
                    RemyaSettingsPage(
                      id: page.id,
                      title: page.title,
                      icon: page.icon,
                      category: page.category,
                      builder: (context) =>
                          BarSettingsPage(id: page.id, controller: _controller),
                    ),
                  RemyaSettingsPage(
                    id: _tasksPage,
                    title: l10n.tasks,
                    icon: Icons.task_alt_rounded,
                    category: .system,
                    builder: (_) => const TasksSettings(),
                  ),
                  remyaMaterialThemePage(client: _controller.client),
                  remyaFormatsPage(client: _controller.client),
                  remyaLanguagePage(client: _controller.client),
                  RemyaSettingsPage(
                    id: _accountPage,
                    title: l10n.account,
                    icon: Icons.person_outline_rounded,
                    category: .privacy,
                    builder: (context) => BarGoogleAccount(
                      client: _controller.client,
                      pickAvatar: () => barSettingsChannel.invokeMethod<String>(
                        'pickAvatar',
                        View.of(context).viewId,
                      ),
                    ),
                  ),
                ],
                footerPages: [
                  RemyaSettingsPage(
                    id: 'about',
                    title: l10n.about,
                    icon: Icons.info_outline_rounded,
                    tabs: false,
                    children: [
                      RemyaSettingsPage(
                        id: 'about',
                        title: l10n.about,
                        icon: Icons.info_outline_rounded,
                        builder: (context) => _About(
                          version: _version,
                          onLicenses: () => _select('licenses'),
                        ),
                      ),
                      RemyaSettingsPage(
                        id: 'licenses',
                        title: l10n.licenses,
                        icon: Icons.description_outlined,
                        fill: true,
                        builder: (context) => const RemyaLicensesView(),
                      ),
                    ],
                  ),
                ],
                onBack: _selected == 'licenses' ? () => _select('about') : null,
              ),
            ),
          ],
        ),
      );
    },
  );
}

String get _title => l10n.remyaBarSettings;
const _appIcon = 'assets/icons/app_icon.svg';

class _About extends StatelessWidget {
  const _About({required this.version, required this.onLicenses});

  final Future<String?> version;
  final VoidCallback onLicenses;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      FutureBuilder(
        future: version,
        builder: (context, snapshot) => RemyaAboutHeader(
          icon: SvgPicture.asset(
            _appIcon,
            semanticsLabel: l10n.remyaBarApplicationIcon,
          ),
          name: "Remy'a Bar",
          version: snapshot.data,
        ),
      ),
      RemyaAboutLinks(
        repository: 'https://github.com/remya-apps/remya-bar',
        onLicenses: onLicenses,
      ),
      const SizedBox(height: 16),
      const _WeatherAttribution(),
    ],
  );
}

class _WeatherAttribution extends StatelessWidget {
  const _WeatherAttribution();

  Future<void> _open(String url) async {
    try {
      await Process.start('xdg-open', [url], mode: .detached);
    } on ProcessException catch (error) {
      debugPrint('Opening attribution: $error');
    }
  }

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: l10n.sourceAndLicence,
    children: [
      for (final (title, detail, url) in [
        (
          'Open-Meteo',
          l10n.weatherDataCcBy40Rounded,
          'https://open-meteo.com/en/licence',
        ),
        (
          'GeoNames',
          l10n.locationSearchViaOpenMeteo,
          'https://www.geonames.org/',
        ),
      ])
        settingTile(
          title,
          detail: detail,
          control: SettingsButton(
            onPressed: () => _open(url),
            label: l10n.view,
          ),
        ),
    ],
  );
}
