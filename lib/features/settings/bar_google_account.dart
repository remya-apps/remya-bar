import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../tasks/tasks_settings.dart';
import '../tasks/tasks_store.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_tiles.dart';

/// Connects the shared Remya account from Bar settings.
class BarGoogleAccount extends StatefulWidget {
  const BarGoogleAccount({
    super.key,
    required this.client,
    required this.pickAvatar,
  });

  final SettingsClient client;
  final Future<String?> Function() pickAvatar;

  @override
  State<BarGoogleAccount> createState() => _BarGoogleAccountState();
}

class _BarGoogleAccountState extends State<BarGoogleAccount> {
  late final StreamSubscription<SettingsChange> _changes;
  late final StreamSubscription<bool> _serviceChanges;
  GoogleAccountStatus? _status;
  String? _error;
  bool _busy = false;
  bool _refreshNeeded = false;

  @override
  void initState() {
    super.initState();
    _changes = widget.client.changes.listen((change) {
      if (change.topic == googleAccountTopic) unawaited(_refresh());
    }, onError: (Object _) {});
    _serviceChanges = widget.client.serviceAvailableChanges.listen((available) {
      if (available) unawaited(_refresh());
    }, onError: (Object _) {});
    unawaited(_refresh());
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    unawaited(_serviceChanges.cancel());
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) {
      _refreshNeeded = true;
      return;
    }
    await _run(widget.client.googleAccountStatus);
  }

  Future<void> _run(Future<GoogleAccountStatus> Function() request) async {
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      final status = await request();
      if (!mounted) return;
      _status = status;
      _error = null;
    } catch (error) {
      if (!mounted) return;
      _error = barSettingsError(error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshNeeded) {
          _refreshNeeded = false;
          unawaited(_refresh());
        }
      }
    }
  }

  Future<void> _disconnect() async {
    if (await confirmGoogleDisconnect(context, TasksStore.shared) && mounted) {
      await _run(() => TasksStore.shared.disconnect(client: widget.client));
    }
  }

  Future<void> _openPrivacyPolicy() async {
    try {
      final result = await Process.run('xdg-open', [
        'https://apps.remya.top/privacy',
      ]);
      if (result.exitCode == 0) return;
    } on ProcessException {
      // The desktop opener may be unavailable.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.unableToOpenThePrivacyPolicy)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final pending = status?.pending ?? false;
    final email = status?.email;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (_error case final error?)
          SettingsErrorCard(message: error, onRetry: _busy ? null : _refresh),
        SettingsSection(
          title: l10n.googleAccount,
          trailing: TextButton.icon(
            onPressed: _openPrivacyPolicy,
            icon: const Icon(Icons.open_in_new_rounded),
            label: Text(l10n.privacyPolicy),
          ),
          children: [
            if ((_error, status?.error) case (null, final String error))
              SettingsErrorCard(message: error, actionLabel: null),
            SettingsSurface(
              padding: .zero,
              child: settingsRows([
                settingTile(
                  email ?? l10n.connectAGoogleAccount,
                  leading: Image.asset(
                    'assets/icons/google.png',
                    width: 20,
                    height: 20,
                    excludeFromSemantics: true,
                  ),
                  detail: switch (status) {
                    null =>
                      _busy ? l10n.checkingConnection : l10n.statusUnavailable,
                    _ when pending => l10n.continueInYourBrowser,
                    _ when !status.configured =>
                      l10n.googleSignInIsUnavailableOnThisInstallation,
                    _ => null,
                  },
                  control: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (pending)
                        SettingsButton(
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  widget.client.cancelGoogleAuthorization,
                                ),
                          label: l10n.cancelSignIn,
                        ),
                      if (status?.configured == true &&
                          !pending &&
                          email == null)
                        SettingsButton(
                          variant: .filled,
                          onPressed: _busy
                              ? null
                              : () => _run(widget.client.connectGoogleAccount),
                          label: l10n.connect,
                        ),
                      if (email != null && !pending)
                        SettingsButton(
                          variant: .destructive,
                          onPressed: _busy ? null : _disconnect,
                          label: l10n.disconnect,
                        ),
                    ],
                  ),
                ),
              ]),
            ),
          ],
        ),
        SettingsGroup(
          title: l10n.profilePicture,
          children: [
            settingSwitch(
              l10n.syncWithGoogleAccount,
              email == null ? l10n.connectAGoogleAccountToSyncYour : null,
              status?.avatarSync ?? false,
              _busy || pending || email == null
                  ? null
                  : (enabled) =>
                        _run(() => widget.client.setGoogleAvatarSync(enabled)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        RemyaAvatarEditor(client: widget.client, pickImage: widget.pickAvatar),
      ],
    );
  }
}
