import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../sidebar/sidebar_app_launcher.dart';
import 'bar_preferences.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_tiles.dart';

Map<String, String> get _actionNames => {
  'screenshot': l10n.screenshot,
  'record': l10n.screenRecord,
  'picker': l10n.colorPicker,
  'ruler': l10n.screenRuler,
  'qr': l10n.scanQrCode,
  'text': l10n.copyText,
  'clipboard': l10n.clipboard,
  'characters': l10n.characters,
};

/// The Sidebar page: custom commands for app tiles and the keyboard lock.
List<Widget> barSidebarSettings(
  BuildContext context,
  BarSettingsController controller,
) {
  final actions = controller.values['actions'] as Map?;
  final lock = controller.values['keyboard-lock'] as Map?;
  return [
    if (actions != null)
      SettingsGroup(
        title: l10n.actions,
        children: [
          for (final id in barActionIds)
            _commandRow(context, controller, id, actions[id] as String? ?? ''),
        ],
      ),
    if (lock?['restore-minutes'] case final int minutes)
      SettingsGroup(
        title: l10n.keyboardLock,
        children: [
          settingTile(
            l10n.unlockAfter,
            detail: l10n.keyboardsAlsoUnlockWhenYouSelectThe,
            control: SettingsNumberField(
              value: minutes,
              min: 1,
              max: 60,
              suffix: l10n.min,
              onChanged: controller.busy('keyboard-lock')
                  ? null
                  : (value) => controller.update(
                      'keyboard-lock',
                      'restore-minutes',
                      value,
                    ),
            ),
          ),
        ],
      ),
  ];
}

Widget _commandRow(
  BuildContext context,
  BarSettingsController controller,
  String id,
  String command,
) {
  final (_, _, app) = appActionTargets[id]!;
  final installed = AppActions.instance.appInstalled(id);
  return settingTile(
    _actionNames[id]!,
    detail: command.isEmpty && !installed
        ? l10n.installRemyaOrSetACommand(app: app)
        : null,
    control: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: SettingsButton(
        label: command.isNotEmpty
            ? command
            : installed
            ? 'Remya $app'
            : l10n.notSet,
        onPressed: controller.busy('actions')
            ? null
            : () async {
                final next = await showDialog<String>(
                  context: context,
                  builder: (_) => _CommandDialog(
                    title: _actionNames[id]!,
                    app: app,
                    current: command,
                  ),
                );
                if (next != null && next != command) {
                  await controller.update('actions', id, next);
                }
              },
      ),
    ),
  );
}

class _CommandDialog extends StatefulWidget {
  const _CommandDialog({
    required this.title,
    required this.app,
    required this.current,
  });

  final String title;
  final String app;
  final String current;

  @override
  State<_CommandDialog> createState() => _CommandDialogState();
}

class _CommandDialogState extends State<_CommandDialog> {
  final _form = GlobalKey<FormState>();
  late String _text = widget.current;

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: TextFormField(
          autofocus: true,
          initialValue: _text,
          maxLength: 1024,
          decoration: InputDecoration(
            labelText: l10n.command,
            helperText: l10n.runsWithShCEmptyUsesRemya(app: widget.app),
            helperMaxLines: 2,
            counterText: '',
          ),
          onChanged: (value) => _text = value,
          onFieldSubmitted: (_) => _submit(),
          validator: (text) =>
              RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(text ?? '')
              ? l10n.useASingleLine
              : null,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(l10n.cancel),
      ),
      FilledButton(onPressed: _submit, child: Text(l10n.save)),
    ],
  );
}
