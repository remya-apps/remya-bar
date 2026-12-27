import 'package:material_ui/material_ui.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../../widgets/data_freshness.dart';
import '../clock/calendar_integration.dart';
import '../formats/bar_formats.dart';
import '../tasks/tasks_settings.dart';
import '../tasks/tasks_store.dart';
import 'bar_preferences.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_tiles.dart';

class BarCalendarSettings extends StatelessWidget {
  const BarCalendarSettings({super.key, required this.controller});

  final BarSettingsController controller;

  @override
  Widget build(BuildContext context) {
    final integration = CalendarIntegration.shared;
    return ListenableBuilder(
      listenable: integration,
      builder: (context, _) => _content(integration),
    );
  }

  Widget _content(CalendarIntegration integration) {
    final preferences = controller.values['calendar'] as Map?;
    final busy = controller.busy('calendar');
    final accountId = integration.account?.accountId;

    Widget choose<T extends Object>(
      String label,
      String field,
      Map<T, String> choices,
    ) => settingTile(
      label,
      control: SettingChoice<T>(
        selected: preferences![field] as T,
        choices: choices,
        onSelected: busy
            ? null
            : (value) => controller.update('calendar', field, value),
      ),
    );

    Widget toggle(String label, String field) => settingSwitch(
      label,
      null,
      preferences![field] as bool,
      busy ? null : (value) => controller.update('calendar', field, value),
    );

    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        _CalendarConnection(
          client: controller.client,
          integration: integration,
        ),
        if (preferences != null) ...[
          if (accountId != null && integration.calendars.isNotEmpty)
            SettingsGroup(
              title: l10n.calendars,
              children: [
                for (final calendar in integration.calendars)
                  settingSwitch(
                    calendar.name,
                    null,
                    barCalendarVisible(
                      preferences,
                      accountId,
                      calendar.id,
                      calendar.selected,
                    ),
                    busy
                        ? null
                        : (visible) {
                            if (accountId == integration.account?.accountId) {
                              _setVisible(accountId, calendar.id, visible);
                            }
                          },
                    leading: _CalendarDot(color: calendar.color),
                  ),
              ],
            ),
          SettingsGroup(
            title: l10n.view,
            children: [
              choose(l10n.defaultView, 'default-view', {
                'month': l10n.month,
                'week': l10n.week,
                'remember': l10n.rememberLast,
              }),
              RemyaFormatRow(controller: barFormats, id: firstWeekdaySettingId),
              toggle(l10n.showWeekNumbers, 'show-week-numbers'),
              toggle(l10n.showSeconds, 'show-seconds'),
            ],
          ),
          SettingsGroup(
            title: l10n.agenda,
            children: [
              choose(l10n.agendaRange, 'agenda-range', {
                7: l10n.n7Days,
                14: l10n.n14Days,
                30: l10n.n30Days,
              }),
              toggle(l10n.showDeclinedEvents, 'show-declined'),
              toggle(l10n.foldFinishedEvents, 'fold-finished'),
            ],
          ),
          SettingsGroup(
            title: l10n.updates,
            children: [
              settingTile(
                staleAfterTitle,
                detail: l10n.olderEventsShowANoticeInThe,
                control: SettingChoice<int>(
                  selected: preferences['stale-after'] as int,
                  choices: staleAfterLabels(syncStaleChoices),
                  onSelected: busy
                      ? null
                      : (value) =>
                            controller.update('calendar', 'stale-after', value),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  void _setVisible(String accountId, String id, bool visible) {
    final preferences = controller.values['calendar'] as Map;
    Set<String> overrides(String key) =>
        preferences['calendar-account'] == accountId
        ? Set<String>.from(preferences[key] as List)
        : {};
    final shown = overrides('shown-calendars');
    final hidden = overrides('hidden-calendars');
    if (visible) {
      shown.add(id);
      hidden.remove(id);
    } else {
      hidden.add(id);
      shown.remove(id);
    }
    controller.write('calendar', {
      ...preferences,
      'calendar-account': accountId,
      'shown-calendars': shown.toList(),
      'hidden-calendars': hidden.toList(),
    });
  }
}

class _CalendarConnection extends StatefulWidget {
  const _CalendarConnection({required this.client, required this.integration});

  final SettingsClient client;
  final CalendarIntegration integration;

  @override
  State<_CalendarConnection> createState() => _CalendarConnectionState();
}

class _CalendarConnectionState extends State<_CalendarConnection> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<GoogleAccountStatus> Function() request) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await request();
    } on Object catch (error) {
      _error = barSettingsError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect(String accountId) async {
    if (await confirmGoogleDisconnect(context, TasksStore.shared) &&
        mounted &&
        accountId == widget.integration.account?.accountId) {
      await _run(() => TasksStore.shared.disconnect(client: widget.client));
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.integration.account;
    final accountId = status?.accountId;
    final pending = status?.pending == true;
    final authorized = status?.calendar == true;
    final expired = widget.integration.authRequired;
    return SettingsGroup(
      title: l10n.googleAccount,
      children: [
        settingTile(
          status?.email ?? l10n.googleCalendar,
          leading: Image.asset(
            'assets/icons/google.png',
            width: 20,
            height: 20,
            excludeFromSemantics: true,
          ),
          detail: switch (status) {
            null =>
              widget.integration.accountRead
                  ? l10n.statusUnavailable
                  : l10n.checkingTheGoogleConnection,
            _ when pending => l10n.continueInYourBrowser,
            _ when !status.configured =>
              l10n.googleSignInIsUnavailableOnThisInstallation,
            _ when expired => l10n.googleSignInExpired,
            _ when authorized => l10n.googleCalendarIsConnected,
            _ => l10n.allowRemyaToViewYourGoogleCalendar,
          },
          control: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (status?.configured == true &&
                  !pending &&
                  (!authorized || expired))
                SettingsButton(
                  variant: .filled,
                  onPressed: _busy
                      ? null
                      : () => _run(widget.client.connectGoogleCalendar),
                  label: expired ? l10n.reconnect : l10n.connectGoogleCalendar,
                ),
              if (pending)
                SettingsButton(
                  onPressed: _busy
                      ? null
                      : () => _run(widget.client.cancelGoogleAuthorization),
                  label: l10n.cancelSignIn,
                ),
              if (accountId != null && !pending)
                SettingsButton(
                  variant: .destructive,
                  onPressed: _busy ? null : () => _disconnect(accountId),
                  label: l10n.disconnect,
                ),
            ],
          ),
        ),
        if ((_error ?? widget.integration.accountError) case final error?)
          settingTile(error),
      ],
    );
  }
}

class _CalendarDot extends StatelessWidget {
  const _CalendarDot({required this.color});

  final String color;

  @override
  Widget build(BuildContext context) {
    final rgb = color.startsWith('#') && color.length == 7
        ? int.tryParse(color.substring(1), radix: 16)
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: rgb == null
            ? Theme.of(context).colorScheme.primary
            : Color(0xff000000 | rgb),
        shape: .circle,
      ),
      child: const SizedBox.square(dimension: 12),
    );
  }
}
