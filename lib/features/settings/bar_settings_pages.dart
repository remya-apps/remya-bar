import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../ai_usage/ai_usage_data.dart';
import '../ai_usage/ai_quota_ring.dart';
import '../../widgets/data_freshness.dart';
import '../weather/weather_settings.dart';
import 'bar_calendar_settings.dart';
import 'bar_disk_volumes.dart';
import 'bar_pill_layout.dart';
import 'bar_preferences.dart';
import 'bar_priority_apps.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_tiles.dart';
import 'bar_sidebar_settings.dart';

const _pageKeys = {
  'layout': [
    'position',
    'layout',
    'clock-seconds',
    'resources',
    'folded-apps',
    'keyboard-preview',
    'shelf-downloads',
  ],
  'sidebar': ['actions', 'keyboard-lock'],
  'osd': ['osd'],
  'calendar': ['calendar'],
  'notifications': [
    'notifications',
    'quiet-schedule',
    'priority-notifications',
  ],
  'ai-ring': ['ai-ring'],
};

/// Whether a value of page [id] is still loading without an error.
bool barSettingsPageLoading(BarSettingsController controller, String id) =>
    (_pageKeys[id] ?? const []).any(
      (key) =>
          !controller.values.containsKey(key) && controller.error(key) == null,
    );

/// The content of one registered page of the Bar settings window.
class BarSettingsPage extends StatelessWidget {
  const BarSettingsPage({
    super.key,
    required this.id,
    required this.controller,
  });

  final String id;
  final BarSettingsController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      for (final key in _pageKeys[id] ?? const <String>[])
        if (controller.error(key) case final message?)
          SettingsErrorCard(
            message: message,
            actionLabel: l10n.reload,
            onRetry: controller.busy(key)
                ? null
                : () => controller.reloadKey(key),
          ),
      ...switch (id) {
        'layout' => _layout(context),
        'sidebar' => barSidebarSettings(context, controller),
        'osd' => _osd(),
        'weather' => const [WeatherSettings()],
        'calendar' => [BarCalendarSettings(controller: controller)],
        'notifications' => _notifications(context),
        _ => _aiRing(context),
      },
    ],
  );

  Map? _map(String key) => controller.values[key] as Map?;

  /// Null while [key] is being saved; edits wait for the readback.
  ValueChanged<T>? _edit<T>(String key, String field) => controller.busy(key)
      ? null
      : (value) => controller.update(key, field, value as Object);

  List<Widget> _layout(BuildContext context) {
    final json = controller.values['layout'];
    final layout = json == null ? null : BarLayout.fromJson(json);
    final seconds = controller.values['clock-seconds'] as bool?;
    final resources = controller.values['resources'] == null
        ? null
        : BarResourcePreferences.fromJson(controller.values['resources']);
    final folded = controller.values['folded-apps'] as List?;
    final preview = controller.values['keyboard-preview'] as bool?;
    final position = controller.values['position'] as String?;
    final layoutBusy = controller.busy('layout');
    void setLayout(BarLayout next) => controller.write('layout', next.toJson());
    return [
      if (layout != null)
        BarPillLayoutEditor(
          layout: layout,
          bottom: position == 'bottom',
          onChanged: layoutBusy ? null : setLayout,
          onBottom: position == null || controller.busy('position')
              ? null
              : (bottom) =>
                    controller.write('position', bottom ? 'bottom' : 'top'),
          options: (id) => _pillOptions(
            id,
            layout: layout,
            seconds: seconds,
            resources: resources,
            onLayout: layoutBusy ? null : setLayout,
            folded: folded,
          ),
        ),
      if (preview != null)
        SettingsGroup(
          title: l10n.onScreenKeyboard,
          children: [
            settingSwitch(
              l10n.showTouchKeyPreviews,
              l10n.showACharacterPreviewWhenPressingA,
              preview,
              controller.busy('keyboard-preview')
                  ? null
                  : (value) => controller.write('keyboard-preview', value),
            ),
          ],
        ),
    ];
  }

  /// Rows of pill [id]'s own options in its layout panel.
  List<Widget> _pillOptions(
    String id, {
    required BarLayout layout,
    required bool? seconds,
    required BarResourcePreferences? resources,
    required ValueChanged<BarLayout>? onLayout,
    required List? folded,
  }) => switch (id) {
    'clock' when seconds != null => [
      settingSwitch(
        l10n.showSeconds,
        null,
        seconds,
        controller.busy('clock-seconds')
            ? null
            : (value) => controller.write('clock-seconds', value),
      ),
    ],
    'shelf' when controller.values['shelf-downloads'] is bool => [
      settingSwitch(
        l10n.stageNewDownloads,
        l10n.theyLeaveWhenUsedOrAfterA,
        controller.values['shelf-downloads'] as bool,
        controller.busy('shelf-downloads')
            ? null
            : (value) => controller.write('shelf-downloads', value),
      ),
    ],
    'workspaces' => [
      settingTile(
        l10n.workspacesShown,
        control: SettingsNumberField(
          value: layout.workspaceCount,
          min: 1,
          max: 10,
          onChanged: onLayout == null
              ? null
              : (count) => onLayout(layout.copyWith(workspaceCount: count)),
        ),
      ),
    ],
    'resources' => [
      SettingRow(
        id: 'Shown metrics',
        label: Column(
          crossAxisAlignment: .start,
          spacing: 12,
          children: [
            SettingLabel(l10n.shownMetrics),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final metric in barResourceIds)
                  FilterChip(
                    label: Text(barResourceNames[metric]!),
                    selected: layout.resources.contains(metric),
                    // At least one metric stays; hide the pill to remove it.
                    onSelected:
                        onLayout == null ||
                            layout.resources.length == 1 &&
                                layout.resources.contains(metric)
                        ? null
                        : (selected) => onLayout(
                            layout.copyWith(
                              resources: [
                                for (final other in barResourceIds)
                                  if (other == metric
                                      ? selected
                                      : layout.resources.contains(other))
                                    other,
                              ],
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (resources != null) ...[
        settingTile(
          l10n.refreshRate,
          detail: l10n.howOftenUsageUpdates,
          control: SettingChoice<int>(
            selected: resources.refreshIntervalMs,
            choices: const {
              500: '0.5 s',
              1000: '1 s',
              2000: '2 s',
              5000: '5 s',
              10000: '10 s',
            },
            onSelected: controller.busy('resources')
                ? null
                : (value) => controller.write(
                    'resources',
                    resources.copyWith(refreshIntervalMs: value).toJson(),
                  ),
          ),
        ),
        settingTile(
          l10n.graphHistory,
          detail: l10n.timeRangeOfTheSystemCardGraphs,
          control: SettingChoice<int>(
            selected: resources.timeRangeSeconds,
            choices: {
              30: '30 s',
              60: l10n.n1Min,
              120: l10n.n2Min,
              300: l10n.n5Min,
              600: l10n.n10Min,
            },
            onSelected: controller.busy('resources')
                ? null
                : (value) => controller.write(
                    'resources',
                    resources.copyWith(timeRangeSeconds: value).toJson(),
                  ),
          ),
        ),
        BarDiskVolumes(
          disks: resources.disks,
          onChanged: controller.busy('resources')
              ? null
              : (disks) => controller.write(
                  'resources',
                  resources.copyWith(disks: disks).toJson(),
                ),
        ),
      ],
    ],
    'media' => [
      settingSwitch(
        l10n.scrollLongTitles,
        l10n.experimentalUsesMorePower,
        layout.mediaMarquee,
        onLayout == null
            ? null
            : (value) => onLayout(layout.copyWith(mediaMarquee: value)),
      ),
    ],
    'window' => [
      settingSwitch(
        l10n.showAppName,
        null,
        layout.windowAppName,
        onLayout == null
            ? null
            : (value) => onLayout(layout.copyWith(windowAppName: value)),
      ),
    ],
    'tray' when folded != null => [
      settingTile(l10n.foldedApps, detail: l10n.foldedAppsAreHiddenFromTheBar),
      if (folded.isEmpty)
        settingTile(l10n.noFoldedApps)
      else
        for (final id in [...folded.cast<String>()]..sort())
          settingTile(
            id,
            control: SettingsButton(
              onPressed: controller.busy('folded-apps')
                  ? null
                  : () => controller.write('folded-apps', [
                      for (final other in folded)
                        if (other != id) other,
                    ]),
              icon: const Icon(Icons.push_pin_outlined),
              label: l10n.pinToTray,
            ),
          ),
    ],
    _ => const [],
  };

  List<Widget> _osd() {
    final osd = _map('osd');
    if (osd == null) return const [];
    Widget slider(
      String field,
      String title,
      String detail,
      int min,
      int max,
    ) => SettingsSliderTile(
      key: ValueKey(field),
      title: title,
      detail: detail,
      value: osd[field] as int,
      min: min,
      max: max,
      onChanged: _edit<int>('osd', field),
    );
    return [
      SettingsGroup(
        title: l10n.shortcuts,
        children: [
          slider(
            'volume-step',
            l10n.volumeStepSize,
            l10n.percentageChangedByEachVolumeShortcutStep,
            1,
            25,
          ),
          slider(
            'volume-max',
            l10n.maximumVolume,
            l10n.highestOutputVolumeReachableFromTheBar,
            100,
            150,
          ),
          slider(
            'brightness-step',
            l10n.brightnessStepSize,
            l10n.percentageChangedByEachBrightnessOrGamma,
            1,
            25,
          ),
          slider(
            'gamma-min',
            l10n.minimumGamma,
            l10n.lowestSoftwareGammaLevelReachedAfterHardware,
            10,
            90,
          ),
        ],
      ),
    ];
  }

  List<Widget> _notifications(BuildContext context) {
    final notifications = _map('notifications');
    final quiet = _map('quiet-schedule');
    final priority = _map('priority-notifications');
    Widget toggle(
      Map value,
      String key,
      String field,
      String title,
      String detail,
    ) => settingSwitch(
      title,
      detail,
      value[field] as bool,
      _edit<bool>(key, field),
    );
    return [
      if (notifications != null)
        SettingsGroup(
          title: l10n.popupsAndSounds,
          children: [
            toggle(
              notifications,
              'notifications',
              'do-not-disturb',
              l10n.doNotDisturb,
              l10n.hideNotificationPopupsAndSoundsCriticalAnd,
            ),
            settingTile(
              l10n.popupDuration,
              detail: l10n.howLongPopupsStayWhenTheSender,
              control: SettingsNumberField(
                value: notifications['popup-duration'] as int,
                min: 1,
                max: 600,
                suffix: 's',
                onChanged: _edit<int>('notifications', 'popup-duration'),
              ),
            ),
            settingTile(
              l10n.popupPosition,
              detail: l10n.whichSideOfTheScreenShowsNotification,
              control: SettingChoice<String>(
                selected: notifications['toast-side'] as String? ?? 'left',
                choices: {'left': l10n.left, 'right': l10n.right},
                onSelected: _edit<String>('notifications', 'toast-side'),
              ),
            ),
            toggle(
              notifications,
              'notifications',
              'sounds',
              l10n.playSounds,
              l10n.playTheSoundANotificationRequestsOr,
            ),
            settingSwitch(
              l10n.clearAllAlsoRemovesCriticalNotifications,
              l10n.residentNotificationsMustBeDismissedIndividuallySentence,
              notifications['clear-critical'] as bool? ?? false,
              _edit<bool>('notifications', 'clear-critical'),
            ),
          ],
        ),
      if (quiet != null)
        SettingsGroup(
          title: l10n.automaticDoNotDisturb,
          children: [
            toggle(
              quiet,
              'quiet-schedule',
              'enabled',
              l10n.duringTheseTimes,
              l10n.turnOnDoNotDisturbBetweenThe,
            ),
            // Schedule details are hidden while the schedule is off.
            if (quiet['enabled'] == true) ...[
              SettingTimeTile(
                title: l10n.startTime,
                detail: l10n.n24HourTimeSuchAs2200,
                value: quiet['start'] as String,
                onChanged: _edit<String>('quiet-schedule', 'start'),
              ),
              SettingTimeTile(
                title: l10n.endTime,
                detail: l10n.n24HourTimeEarlierThanTheStart,
                value: quiet['end'] as String,
                onChanged: _edit<String>('quiet-schedule', 'end'),
              ),
              settingTile(
                l10n.repeat,
                detail: l10n.daysOnWhichTheScheduleStarts,
                control: SettingChoice<String>(
                  selected: quiet['repeat'] as String,
                  choices: {
                    'every-day': l10n.everyDay,
                    'weekdays': l10n.weekdays,
                    'weekends': l10n.weekends,
                  },
                  onSelected: _edit<String>('quiet-schedule', 'repeat'),
                ),
              ),
            ],
            toggle(
              quiet,
              'quiet-schedule',
              'fullscreen',
              l10n.whenAnAppIsFullScreen,
              l10n.turnOnDoNotDisturbWhileAny,
            ),
          ],
        ),
      if (priority != null)
        SettingsGroup(
          title: l10n.priorityNotifications,
          children: [
            toggle(
              priority,
              'priority-notifications',
              'calls',
              l10n.incomingCalls,
              l10n.showCallNotificationsDuringDoNotDisturb,
            ),
            BarPriorityApps(
              apps: [for (final Map app in priority['apps'] as List) app],
              client: controller.client,
              onChanged: _edit<List<Map>>('priority-notifications', 'apps'),
            ),
          ],
        ),
    ];
  }

  List<Widget> _aiRing(BuildContext context) {
    final ring = _map('ai-ring');
    if (ring == null) return const [];
    final busy = controller.busy('ai-ring');
    final providers = controller.aiProviders;
    final tracked = {
      for (final row in providers ?? const <Map<String, dynamic>>[])
        if (row['kind'] == 'codexbar' &&
            row['enabled'] == true &&
            row['id'] is String)
          row['id'] as String: (row['name'] as String?) ?? row['id'] as String,
    };
    // Pins of untracked providers stay stored but are not shown.
    final pinned = [
      for (final id in ring['pinned'] as List)
        if (tracked.containsKey(id)) id as String,
    ];
    final others = [
      for (final id in tracked.keys)
        if (!pinned.contains(id)) id,
    ];
    void pin(List<String> next) => controller.update('ai-ring', 'pinned', next);
    return [
      if (controller.aiError case final message?)
        SettingsErrorCard(
          message: message,
          actionLabel: l10n.reload,
          onRetry: controller.loadAi,
        ),
      if (providers != null) ...[
        SettingsGroup(
          title: l10n.shownInRemyaBar,
          children: [
            if (pinned.isEmpty)
              settingTile(l10n.noProvidersPinnedTheBarShowsAll)
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: pinned.length,
                onReorderItem: (from, to) {
                  if (busy) return;
                  final next = [...pinned];
                  next.insert(to, next.removeAt(from));
                  pin(next);
                },
                itemBuilder: (context, i) => _ProviderTile(
                  key: ValueKey('ai-pinned-${pinned[i]}'),
                  id: pinned[i],
                  name: tracked[pinned[i]]!,
                  leading: ReorderableDragStartListener(
                    index: i,
                    enabled: !busy,
                    child: const Icon(Icons.drag_indicator_rounded),
                  ),
                  actions: [
                    if (i > 0)
                      IconButton(
                        tooltip: l10n.moveUp,
                        onPressed: busy
                            ? null
                            : () => pin(
                                [...pinned]
                                  ..insert(i - 1, pinned[i])
                                  ..removeAt(i + 1),
                              ),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    IconButton(
                      tooltip: l10n.hideFromBar,
                      onPressed: busy
                          ? null
                          : () => pin([...pinned]..removeAt(i)),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (others.isNotEmpty)
          SettingsGroup(
            title: l10n.otherTrackedProviders,
            children: [
              for (final id in others)
                _ProviderTile(
                  key: ValueKey('ai-other-$id'),
                  id: id,
                  name: tracked[id]!,
                  actions: [
                    SettingsButton(
                      onPressed: busy ? null : () => pin([...pinned, id]),
                      icon: const Icon(Icons.push_pin_outlined),
                      label: l10n.showInBar,
                    ),
                  ],
                ),
            ],
          ),
      ],
      SettingsGroup(
        title: l10n.barDisplay,
        children: [
          settingTile(
            l10n.quotaMetric,
            detail: l10n.showRemainingOrUsedQuota,
            control: SettingChoice<bool>(
              selected: ring['show-used'] as bool,
              choices: {false: l10n.remaining, true: l10n.used},
              onSelected: busy
                  ? null
                  : (value) => controller.update('ai-ring', 'show-used', value),
            ),
          ),
          settingTile(
            l10n.quotaRings,
            detail: l10n.whichWindowSitsOnTheOuterRing,
            control: SettingChoice<String>(
              selected: ring['ring-order'] as String,
              choices: {'5h-outer': l10n.outer5h, '5h-inner': l10n.outer1w},
              onSelected: busy
                  ? null
                  : (value) =>
                        controller.update('ai-ring', 'ring-order', value),
            ),
          ),
          settingTile(
            staleAfterTitle,
            detail: staleAfterDetail,
            control: SettingChoice<int>(
              selected: ring['stale-after'] as int,
              choices: staleAfterLabels(aiStaleChoices),
              onSelected: busy
                  ? null
                  : (value) =>
                        controller.update('ai-ring', 'stale-after', value),
            ),
          ),
        ],
      ),
      SettingsGroup(
        title: l10n.alerts,
        children: [
          SettingsSliderTile(
            title: l10n.lowQuotaWarning,
            detail: l10n.warnWhenAWindowHasThisMuch,
            value: ring['low-percent'] as int,
            min: 1,
            max: 100,
            onChanged: _edit<int>('ai-ring', 'low-percent'),
          ),
        ],
      ),
      Padding(
        padding: const .only(top: 16),
        child: Text(
          l10n.usageComesFromCodexbarTrackProvidersIn,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ];
  }
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    super.key,
    required this.id,
    required this.name,
    required this.actions,
    this.leading,
  });

  final String id;
  final String name;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const .symmetric(horizontal: 20, vertical: 4),
    leading: Row(
      mainAxisSize: .min,
      spacing: 12,
      children: [
        ?leading,
        AiProviderLogo(
          AiQuotaProvider({'id': id, 'name': name}, DateTime.now(), 0),
          size: 32,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ],
    ),
    title: Text(name),
    trailing: Row(mainAxisSize: .min, children: actions),
  );
}
