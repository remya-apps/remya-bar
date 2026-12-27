import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/data_freshness.dart';
import '../settings/bar_preferences.dart';
import '../settings/bar_settings_tiles.dart';
import 'tasks_integration.dart';
import 'tasks_preferences.dart';
import 'tasks_store.dart';

class TasksSettings extends StatelessWidget {
  const TasksSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final integration = TasksIntegration.shared;
    final settings = integration.settings;
    final store = integration.store;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, store]),
      builder: (context, _) {
        final preferences = integration.preferences;
        final status = store.account;
        final accountId = status?.accountId;
        final connecting = status?.pending == true;
        final connected = status?.tasks == true;
        final busy = settings.busy(tasksClockPreferenceKey);
        final lists = store.lists;
        final visible = preferences.visibleListsFor(accountId);
        final lastSync = store.lastSync;
        final local = MaterialLocalizations.of(context);

        void update(String field, Object value) =>
            settings.update(tasksClockPreferenceKey, field, value);
        Widget toggle(
          String title,
          String field,
          bool value, {
          String? detail,
        }) => settingSwitch(
          title,
          detail,
          value,
          busy ? null : (next) => update(field, next),
        );
        Widget choose(
          String title,
          int selected,
          Map<int, String> choices,
          ValueChanged<int> onSelected,
        ) => settingTile(
          title,
          control: SettingChoice<int>(
            selected: selected,
            choices: choices,
            onSelected: busy ? null : onSelected,
          ),
        );
        return Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            if (settings.error(tasksClockPreferenceKey) case final error?)
              SettingsErrorCard(
                message: error,
                actionLabel: l10n.reload,
                onRetry: busy
                    ? null
                    : () => settings.reloadKey(tasksClockPreferenceKey),
              ),
            SettingsGroup(
              title: l10n.googleAccount,
              children: [
                settingTile(
                  status?.email ?? l10n.googleTasks,
                  leading: Image.asset(
                    'assets/icons/google.png',
                    width: 20,
                    height: 20,
                    excludeFromSemantics: true,
                  ),
                  detail: switch (status) {
                    null => l10n.checkingTheGoogleConnection,
                    _ when connecting => l10n.continueInYourBrowser,
                    _ when !status.configured =>
                      l10n.googleSignInIsUnavailableOnThisInstallation,
                    _ when connected && store.state != .authRequired =>
                      l10n.googleTasksCanSyncWithThisAccount,
                    _ => l10n.allowRemyaToViewTasksAndUpdate,
                  },
                  control: Wrap(
                    spacing: 8,
                    children: [
                      if (status?.configured == true &&
                          !connecting &&
                          (!connected || store.state == .authRequired))
                        SettingsButton(
                          variant: .filled,
                          onPressed: () => _runTaskAction(
                            context,
                            l10n.couldntUpdateTheGoogleConnection,
                            store.connect,
                          ),
                          label: connected || store.state == .authRequired
                              ? l10n.reconnect
                              : l10n.connectGoogleTasks,
                        ),
                      if (connecting)
                        SettingsButton(
                          onPressed: () => _runTaskAction(
                            context,
                            l10n.couldntCancelGoogleSignIn,
                            store.cancelAuthorization,
                          ),
                          label: l10n.cancelSignIn,
                        ),
                      if (accountId != null)
                        SettingsButton(
                          variant: .destructive,
                          onPressed: connecting
                              ? null
                              : () async {
                                  if (!await confirmGoogleDisconnect(
                                    context,
                                    store,
                                  )) {
                                    return;
                                  }
                                  if (context.mounted) {
                                    await _runTaskAction(
                                      context,
                                      l10n.couldntUpdateTheGoogleConnection,
                                      () async {
                                        await store.disconnect();
                                      },
                                    );
                                  }
                                },
                          label: l10n.disconnect,
                        ),
                    ],
                  ),
                ),
                if ((status?.error ?? store.error) case final error?)
                  settingTile(error),
                if (lastSync != null)
                  settingTile(
                    l10n.lastSynced,
                    detail:
                        '${local.formatMediumDate(lastSync)} · '
                        '${RemyaFormats.of(context).time(lastSync)}',
                  ),
              ],
            ),
            if (settings.values[tasksClockPreferenceKey]
                case final Map raw) ...[
              SettingsGroup(
                title: l10n.listsAndView,
                children: [
                  settingTile(
                    l10n.visibleLists,
                    control: SettingsButton(
                      onPressed: busy || accountId == null || lists.isEmpty
                          ? null
                          : () async {
                              final revision = settings.preferences.revision(
                                tasksClockPreferenceKey,
                              );
                              final selected = await showDialog<List<String>>(
                                context: context,
                                builder: (_) => _VisibleLists(
                                  entries: {
                                    for (final row in lists) row.id: row.title,
                                  },
                                  selected: visible,
                                ),
                              );
                              if (selected == null ||
                                  store.account?.accountId != accountId) {
                                return;
                              }
                              await settings.write(tasksClockPreferenceKey, {
                                ...raw,
                                'visible-lists': selected,
                                'visible-lists-account': selected.isEmpty
                                    ? ''
                                    : accountId,
                              }, revision: revision);
                            },
                      label: visible.isEmpty
                          ? l10n.allLists
                          : l10n.selectedCount(count: visible.length),
                    ),
                  ),
                  choose(l10n.upcomingRange, preferences.upcomingDays, {
                    3: l10n.days(count: 3),
                    7: l10n.days(count: 7),
                    14: l10n.days(count: 14),
                  }, (value) => update('upcoming-days', value)),
                  toggle(
                    l10n.showAssignedTasks,
                    'show-assigned',
                    preferences.showAssigned,
                    detail: l10n.assignedTasksAreReadOnlyInRemya,
                  ),
                ],
              ),
              SettingsGroup(
                title: l10n.updates,
                children: [
                  settingTile(
                    staleAfterTitle,
                    detail: l10n.olderTasksShowANoticeInThe,
                    control: SettingChoice<int>(
                      selected: preferences.staleAfter,
                      choices: staleAfterLabels(syncStaleChoices),
                      onSelected: busy
                          ? null
                          : (value) => update('stale-after', value),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

Future<void> _runTaskAction(
  BuildContext context,
  String title,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on Object {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }
}

/// Save or explicitly discard pending operations before revoking Google access.
Future<bool> confirmGoogleDisconnect(
  BuildContext context,
  TasksStore store,
) async {
  final accountId = store.account?.accountId;
  final count = store.pendingCount;
  final action = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.disconnectGoogleAccount),
      content: Text(
        count == 0
            ? l10n.thisRemovesGoogleAccessForRemyaApps
            : l10n.thisRemovesGoogleAccessForRemyaAppsYouHaveTaskCompletionsWaiting,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(count == 0 ? l10n.cancel : l10n.keepSyncing),
        ),
        if (count > 0)
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(l10n.discardAndDisconnect),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, 'keep'),
          child: Text(
            count == 0 ? l10n.disconnect : l10n.keepLocalChangesAndDisconnect,
          ),
        ),
      ],
    ),
  );
  if (!context.mounted ||
      action == null ||
      accountId != store.account?.accountId) {
    return false;
  }
  if (action == 'discard') {
    try {
      await store.discardPendingChanges();
    } on Object {
      if (!context.mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.couldntDiscardLocalChanges),
          content: Text(l10n.waitForTheCurrentSyncToFinish),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.ok),
            ),
          ],
        ),
      );
      return false;
    }
  }
  return true;
}

class _VisibleLists extends StatefulWidget {
  const _VisibleLists({required this.entries, required this.selected});

  final Map<String, String> entries;
  final List<String> selected;

  @override
  State<_VisibleLists> createState() => _VisibleListsState();
}

class _VisibleListsState extends State<_VisibleLists> {
  late final _selected = widget.selected.isEmpty
      ? widget.entries.keys.toSet()
      : widget.selected.where(widget.entries.containsKey).toSet();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final rows = widget.entries.entries
        .where((row) => row.value.toLowerCase().contains(_query))
        .toList();
    return AlertDialog(
      title: Text(l10n.visibleLists),
      content: SizedBox(
        width: 360,
        height: 350,
        child: Column(
          spacing: 8,
          children: [
            TextField(
              decoration: InputDecoration(labelText: l10n.searchLists),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text(l10n.noMatchingLists))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        return CheckboxListTile(
                          title: Text(row.value),
                          value: _selected.contains(row.key),
                          onChanged: (selected) => setState(
                            () => selected == true
                                ? _selected.add(row.key)
                                : _selected.remove(row.key),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, <String>[]),
          child: Text(l10n.showAll),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  _selected.length == widget.entries.length
                      ? <String>[]
                      : _selected.toList(),
                ),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
