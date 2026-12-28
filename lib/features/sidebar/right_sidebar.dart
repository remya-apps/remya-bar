import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart' show RemyaKeyHint;

import '../../l10n/l10n.dart';
import '../settings/bar_preferences.dart'
    show BarOsdPreferences, sidebarDefaultLayout;

import '../../widgets/bar_edit_motion.dart';
import '../../widgets/bar_edit_session.dart';
import '../../widgets/bar_pill.dart';
import '../../widgets/bar_refresh_button.dart';
import '../../widgets/bar_tooltip.dart';
import '../../widgets/level_track.dart';
import '../../widgets/percent_text.dart';
import '../../widgets/status_icons.dart';

import '../osd/osd_slider.dart';
import '../popups/bar_popup_button.dart';
import '../popups/popup_measure.dart';
import '../settings/remya_settings_installed.dart';
import '../time/bar_time.dart';
import '../time/time_backend.dart';
import '../time/time_panel.dart';

part 'sidebar_controls.dart';
part 'sidebar_detail.dart';
part 'sidebar_editor.dart';
part 'sidebar_slider.dart';
part 'sidebar_tiles.dart';
part 'sidebar_time.dart';

const sidebarSize = Size(420, 663);

/// The quick settings toggle: live network, Bluetooth and volume status icons.
/// States whose value is unknown are omitted rather than guessed.
class BarSidebarButton extends StatefulWidget {
  const BarSidebarButton({
    super.key,
    required this.onToggle,
    this.open = false,
    this.wifi,
    this.wired = false,
    this.bluetooth,
    this.volume,
    this.muted,
    this.outputKind,
  });

  final Future<void> Function(Rect anchor, double scale) onToggle;
  final bool open;
  final bool? wifi;

  /// The connection in use is wired, whatever the Wi-Fi radio does.
  final bool wired;
  final bool? bluetooth;
  final double? volume;
  final bool? muted;

  /// Core's `kind` of the default sound output.
  final String? outputKind;

  @override
  State<BarSidebarButton> createState() => _BarSidebarButtonState();
}

class _BarSidebarButtonState extends State<BarSidebarButton> {
  final _pill = GlobalKey();

  void _toggle() {
    final box = _pill.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    unawaited(
      widget.onToggle(
        box.localToGlobal(.zero) & box.size,
        MediaQuery.textScalerOf(context).scale(1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icons = [
      if (widget.wired)
        Icons.lan_rounded
      else if (widget.wifi case final on?)
        on ? Icons.wifi_rounded : Icons.wifi_off_rounded,
      if (widget.bluetooth case final on?)
        on ? Icons.bluetooth_rounded : Icons.bluetooth_disabled_rounded,
      if (widget.muted == true || widget.volume != null)
        soundOutputIcon(
          widget.outputKind,
          muted: widget.muted == true || widget.volume == 0,
          percent: widget.volume,
        ),
    ];
    return BarTooltip(
      message: l10n.quickSettings,
      child: BarPill(
        pillKey: _pill,
        semanticsLabel: l10n.quickSettings,
        toggled: widget.open,
        onTap: _toggle,
        padding: const .symmetric(horizontal: 12),
        builder: (context, state) => Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            for (final icon in icons.isEmpty ? [Icons.tune_rounded] : icons)
              Icon(icon, size: 18, color: state.foreground),
          ],
        ),
      ),
    );
  }
}

class RightSidebar extends StatefulWidget {
  const RightSidebar({
    super.key,
    required this.data,
    required this.onAction,
    required this.onHeight,
    this.editor,
  });

  final Map<String, Object?> data;
  final Future<void> Function(Map<String, Object?>) onAction;
  final ValueChanged<double> onHeight;
  final BarEditSession? editor;

  @override
  State<RightSidebar> createState() => _RightSidebarState();
}

class _RightSidebarState extends State<RightSidebar> {
  static Map<String, (String, IconData)> get _powerActions => {
    'lock': (l10n.lock, Icons.lock_rounded),
    'suspend': (l10n.suspend, Icons.bedtime_rounded),
    'logout': (l10n.logOut, Icons.logout_rounded),
    'restart': (l10n.restart, Icons.restart_alt_rounded),
    'shutdown': (l10n.shutDown, Icons.power_settings_new_rounded),
  };

  static Map<String, String> get _detailTitles => {
    'internet': l10n.wiFi,
    'bluetooth': l10n.bluetooth,
    'audio': l10n.audio,
    timeKind: l10n.time,
  };

  late String? _detail = widget.data['detail'] as String?;
  bool _power = false;
  int _pendingActions = 0;
  bool get _busy => _pendingActions > 0;
  String? _error;
  String? _confirming;
  Timer? _confirmation;
  List<_Tile>? _original;
  // The stored layout as read, the Replace target; the editor reorders it.
  Object? _stored;
  List<_Tile>? _draft;
  String? _selected;
  Timer? _tick;
  final _scroll = ScrollController();

  Map get _network => _map(widget.data['network']);
  Map get _bluetooth => _map(widget.data['bluetooth']);
  Map get _sound => _map(widget.data['sound']);
  Map get _night => _map(widget.data['night-light']);
  bool? get _dnd => _map(widget.data['notification-dnd'])['value'] as bool?;
  Map get _powerState => _map(widget.data['power']);
  Map get _powerSystem => _map(_powerState['system']);
  List<_Tile>? get _saved => widget.data['layout'] is List
      ? _parseLayout(widget.data['layout'])
      : null;
  bool get _layoutInvalid => widget.data['layoutInvalid'] == true;
  List<_Tile> get _tiles =>
      _draft ?? _saved ?? _parseLayout(sidebarDefaultLayout);
  String? _adapterId;
  Map? get _adapter {
    final adapters = _rowsOf<Map>(_bluetooth['adapters']);
    return adapters.where((item) => item['id'] == _adapterId).firstOrNull ??
        adapters.where((item) => item['powered'] == true).firstOrNull ??
        adapters.firstOrNull;
  }

  Map? get _output => _audioDevice('output');
  Map? get _input => _audioDevice('input');

  Map? _audioDevice(String direction) {
    final system = _map(_sound['system']);
    final name = system['default_$direction'];
    return _rowsOf<Map>(system['devices'])
        .where(
          (device) =>
              device['direction'] == direction && device['name'] == name,
        )
        .firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _syncEditor();
    if (_detail != null) widget.onHeight(sidebarSize.height);
    _syncTick();
  }

  void _update(VoidCallback change) => setState(change);

  /// The keyboard lock counts down once a second, only while locked.
  void _syncTick() {
    final locked = widget.data['keyboardLock'] is int;
    if (locked == (_tick != null)) return;
    _tick?.cancel();
    _tick = locked
        ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}))
        : null;
  }

  @override
  void didUpdateWidget(RightSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTick();
    if (oldWidget.editor != widget.editor) {
      oldWidget.editor?.forget(this);
      _clearDraft();
    }
    _syncEditor();
    if (widget.editor?.active == true) return;
    final detail = widget.data['detail'];
    if (detail is String &&
        widget.data['detailRequest'] != oldWidget.data['detailRequest']) {
      _view(detail);
    }
  }

  @override
  void dispose() {
    widget.editor?.forget(this);
    _confirmation?.cancel();
    _tick?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _send(String action, {Object? value, Object? target}) async {
    if (_busy &&
        const {
          'sidebar.layout',
          'sidebar.session',
          'sidebar.wifi-connect',
          'sidebar.wifi-forget',
          'sidebar.bluetooth-pair',
          'sidebar.bluetooth-forget',
          'sidebar.bluetooth-respond',
        }.contains(action)) {
      return false;
    }
    setState(() {
      _pendingActions++;
      _error = null;
    });
    try {
      await widget.onAction({
        'action': action,
        'value': value,
        'target': target,
      });
      return true;
    } catch (error) {
      if (mounted) {
        final message = error is PlatformException ? error.message : null;
        setState(() => _error = message ?? l10n.couldNotCompleteThisAction);
      }
      return false;
    } finally {
      if (mounted) setState(() => _pendingActions--);
    }
  }

  void _view(String? detail) {
    setState(() {
      _detail = detail;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (detail != null) widget.onHeight(sidebarSize.height);
    if (detail == 'internet' &&
        _network['wifi_enabled'] == true &&
        _network['adapter'] is String) {
      unawaited(_send('sidebar.wifi-scan'));
    }
  }

  void _clearConfirmation() {
    _confirmation?.cancel();
    _confirming = null;
  }

  void _session(String id) {
    if (_busy) return;
    if (id == 'lock' || id == _confirming) {
      setState(_clearConfirmation);
      unawaited(_send('sidebar.session', value: id));
      return;
    }
    _confirmation?.cancel();
    setState(() => _confirming = id);
    _confirmation = Timer(
      const Duration(seconds: 3),
      () => setState(_clearConfirmation),
    );
  }

  // Escape returns the way the page was opened.
  void _closeTime() {
    if (widget.data['detail'] == timeKind) {
      unawaited(widget.onAction({'action': 'close'}));
    } else {
      _view(null);
    }
  }

  void _escape() {
    if (_draft != null) {
      unawaited(_edit());
    } else if (widget.editor?.active == true) {
      widget.editor!.finish();
    } else {
      unawaited(widget.onAction({'action': 'close'}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _escape,
        if (widget.editor case final editor? when editor.active && !_busy) ...{
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
              editor.undo,
          const SingleActivator(LogicalKeyboardKey.keyY, control: true):
              editor.redo,
        },
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) => _editorKey(event),
        // Bound detail pages inside the output-height transparent surface.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: _detail == null ? double.infinity : sidebarSize.height,
          ),
          child: Material(
            color: theme.colorScheme.surfaceContainer,
            shape: RoundedRectangleBorder(
              borderRadius: .circular(32),
              side: BorderSide(
                color: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            clipBehavior: .antiAlias,
            // Detail pages fill the panel and the overview fits its content;
            // the panel's height follows the page slide instead of jumping.
            child: AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              alignment: .topCenter,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final pad = constraints.maxWidth < 340 ? 12.0 : 24.0;
                  final headerHeight =
                      44.0 *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1, 2);
                  final page = Padding(
                    padding: .symmetric(vertical: pad),
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .stretch,
                      spacing: 16,
                      children: [
                        Padding(
                          padding: .symmetric(horizontal: pad),
                          child: SizedBox(
                            height: headerHeight,
                            child: _header(theme),
                          ),
                        ),
                        Flexible(
                          fit: _detail == null ? .loose : .tight,
                          child: _detail == null
                              ? SingleChildScrollView(
                                  controller: _scroll,
                                  padding: .symmetric(horizontal: pad),
                                  child: PopupMeasure(
                                    onHeight: (height) => widget.onHeight(
                                      height + pad * 2 + 16 + headerHeight,
                                    ),
                                    child: Column(
                                      crossAxisAlignment: .stretch,
                                      spacing: 16,
                                      children: [
                                        if (_error case final error?)
                                          _errorBanner(theme, error),
                                        ..._overview(theme),
                                      ],
                                    ),
                                  ),
                                )
                              : _detail == timeKind
                              ? _SidebarTime(
                                  pad: pad,
                                  focusRequest:
                                      widget.data['detailRequest'] as int? ?? 0,
                                  onClose: _closeTime,
                                )
                              : _SidebarDetail(
                                  key: ValueKey(_detail),
                                  kind: _detail!,
                                  data: widget.data,
                                  adapter: _adapter,
                                  onSelectAdapter: (id) =>
                                      setState(() => _adapterId = id),
                                  busy: _busy,
                                  send: _send,
                                  pad: pad,
                                  error: _error == null
                                      ? null
                                      : _errorBanner(theme, _error!),
                                ),
                        ),
                      ],
                    ),
                  );
                  return TweenAnimationBuilder<double>(
                    key: ValueKey(_detail),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: _detail == null ? 0 : 1, end: 0),
                    builder: (_, offset, child) => FractionalTranslation(
                      translation: Offset(offset, 0),
                      child: child,
                    ),
                    child: page,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorBanner(ThemeData theme, String error) => Row(
    children: [
      Expanded(
        child: Text(error, style: TextStyle(color: theme.colorScheme.error)),
      ),
      IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: l10n.dismissError,
        onPressed: () => setState(() => _error = null),
      ),
    ],
  );

  Widget _header(ThemeData theme) {
    if (_detail case final detail?) {
      final enabled = switch (detail) {
        'internet'
            when _network['wifi_hardware_enabled'] == true &&
                _network['writable'] == true =>
          _network['wifi_enabled'] as bool?,
        'bluetooth' when _adapter?['hardware_blocked'] != true =>
          _adapter?['powered'] as bool?,
        _ => null,
      };
      return Row(
        spacing: 8,
        children: [
          BarPopupButton(
            const Icon(Icons.arrow_back_rounded, size: 20),
            l10n.back,
            () => _view(null),
          ),
          Expanded(
            child: Text(
              _detailTitles[detail]!,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: .bold),
            ),
          ),
          if (detail == 'internet' || detail == 'bluetooth')
            Semantics(
              label: _detailTitles[detail],
              child: Switch(
                value: enabled ?? false,
                onChanged: enabled == null
                    ? null
                    : (value) async {
                        if (detail == 'bluetooth') {
                          await _send(
                            'sidebar.bluetooth',
                            value: {
                              'adapter': _adapter!['id'],
                              'enabled': value,
                            },
                          );
                        } else {
                          final success = await _send(
                            'sidebar.wifi',
                            value: value,
                          );
                          if (success &&
                              value &&
                              mounted &&
                              _detail == detail &&
                              _network['adapter'] is String) {
                            await _send('sidebar.wifi-scan');
                          }
                        }
                      },
              ),
            ),
        ],
      );
    }
    if (_draft != null) return _editHeader();
    final account = _map(widget.data['account']);
    final username = account['username'] as String? ?? '';
    return Row(
      spacing: 12,
      children: [
        _AccountAvatar(
          path: account['avatar_path'] as String?,
          key: ValueKey((account['avatar_path'], account['avatar_revision'])),
          initial: username.isEmpty
              ? null
              : username.characters.first.toUpperCase(),
        ),
        Expanded(
          child: _SidebarLabel(
            username.isEmpty ? l10n.account : username,
            _uptime(widget.data['uptimeSeconds']),
            titleSize: 20,
            bold: true,
          ),
        ),
        SizedBox(
          width: (MediaQuery.sizeOf(context).width - 148)
              .clamp(44, 160)
              .toDouble(),
          child: FittedBox(
            fit: .scaleDown,
            alignment: .centerRight,
            child: Row(
              mainAxisSize: .min,
              children: [
                BarPopupButton(
                  const Icon(Icons.edit_rounded, size: 20),
                  l10n.editTiles,
                  _busy || _saved == null && !_layoutInvalid ? null : _edit,
                ),
                BarPopupButton(
                  const Icon(Icons.close_rounded, size: 20),
                  l10n.quitRemyaBar,
                  () => _send('quit'),
                ),
                BarPopupButton(
                  const Icon(Icons.settings_outlined, size: 20),
                  l10n.settings,
                  () => _send('sidebar.settings', target: 'remya-bar'),
                ),
                BarPopupButton(
                  const Icon(Icons.power_settings_new_rounded, size: 20),
                  l10n.power,
                  () => setState(() {
                    _power = !_power;
                    _clearConfirmation();
                  }),
                  selected: _power,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _overview(ThemeData theme) {
    final colors = theme.colorScheme;
    final edit = _draft != null;
    final brightness = _map(widget.data['brightness']);
    return [
      if (_power)
        Row(
          spacing: 8,
          children: [
            for (final MapEntry(key: id, value: (label, icon))
                in _powerActions.entries)
              Expanded(
                child: _PowerButton(
                  label: label,
                  icon: icon,
                  confirm: id == _confirming,
                  onPressed: _busy ? null : () => _session(id),
                ),
              ),
          ],
        ),
      Opacity(
        opacity: edit ? .38 : 1,
        child: Column(
          spacing: 8,
          children: [
            _brightnessSlider(brightness, edit),
            _soundSlider(
              'output',
              _output,
              soundOutputIcon(_output?['kind']),
              soundOutputIcon(_output?['kind'], muted: true),
              l10n.outputVolume,
            ),
            _soundSlider(
              'input',
              _input,
              Icons.mic_rounded,
              Icons.mic_off_rounded,
              l10n.microphone,
            ),
          ],
        ),
      ),
      if (_tiles.isNotEmpty || edit) _tileGrid(_tiles),
      if (edit) ...[_available(theme), _editHints()],
      if (_power)
        Text(
          l10n.logOutRestartAndShutDownNeed,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontSize: 12,
            height: 1.2,
          ),
        ),
    ];
  }

  BarOsdPreferences get _osdPreferences {
    try {
      return BarOsdPreferences.fromJson(widget.data['osd']);
    } on FormatException {
      return const BarOsdPreferences();
    }
  }

  Widget _brightnessSlider(Map brightness, bool edit) {
    final hardware = brightness['percent'] as num?;
    final gamma = brightness['gamma'] as num?;
    final minimum = _osdPreferences.gammaMin;
    final offset = hardware == null ? 0 : 100;
    final automatic = _map(widget.data['auto-brightness']);
    final auto = automatic['enabled'] == true;
    final autoUsable =
        auto ||
        _rowsOf<Map>(automatic['sources'])
            .any((source) => source['available'] == true);
    final position =
        gamma != null && (hardware == null || hardware == 0 && gamma < 100)
        ? gamma - offset
        : hardware?.clamp(0, 100);
    bool software(double value) =>
        gamma != null && (hardware == null || value.round() < 0);
    return _SidebarSlider(
      key: ValueKey((brightness['output'], hardware != null)),
      icon: auto ? Icons.brightness_auto_rounded : Icons.brightness_6_rounded,
      label: l10n.brightness,
      percent: position,
      // One continuous 1:1 scale: software dimming sits below the hardware
      // floor, or below 100% alone.
      min: gamma == null ? 0 : (minimum - offset).toDouble(),
      threshold: gamma == null ? null : 100.0 - offset,
      zone: .software,
      valueLabel: (value) {
        if (software(value)) {
          final level = value.round() + offset;
          return level < 100
              ? l10n.softwareBrightnessLevel(percent: '$level%')
              : '$level%';
        }
        return value.round() == 0 ? l10n.minimumBacklight : '${value.round()}%';
      },
      onChange: edit || position == null || brightness['output'] == null
          ? null
          : (value) => _send(
              'sidebar.brightness',
              target: brightness['output'],
              value: software(value)
                  ? {'gamma': value.round() + offset}
                  : value.round(),
            ),
      iconTooltip: auto ? l10n.autoBrightnessOn : l10n.autoBrightnessOff,
      onIcon: edit || !autoUsable
          ? null
          : () => _send('sidebar.auto-brightness', value: !auto),
      onSecondary: edit || !remyaSettingsInstalled()
          ? null
          : () => _send('sidebar.settings', target: 'display'),
    );
  }

  Widget _soundSlider(
    String direction,
    Map? device,
    IconData icon,
    IconData mutedIcon,
    String label,
  ) {
    final preferences = _map(device?['preferences']);
    final values = _rowsOf<int>(preferences['channels']);
    final percent = values.isEmpty
        ? null
        : values.reduce((a, b) => a > b ? a : b) * 100 / 65536;
    // Zero volume and mute are one state, as in the OSD.
    final muted = preferences['muted'] == true || percent?.round() == 0;
    final output = direction == 'output';
    final maximum = output
        ? math.max(_osdPreferences.volumeMax, percent?.ceil() ?? 0)
        : 100;
    final enabled = _draft == null && device != null;
    return _SidebarSlider(
      key: ValueKey((direction, device?['name'])),
      icon: muted ? mutedIcon : icon,
      label: label,
      percent: percent,
      max: maximum.toDouble(),
      threshold: maximum > 100 ? 100 : null,
      zone: .boost,
      muted: muted,
      onChange: enabled && percent != null
          ? (value) => _send(
              'sidebar.$direction-volume',
              target: device['name'],
              value: value,
            )
          : null,
      onIcon: enabled
          ? () => _send(
              'sidebar.$direction-muted',
              target: device['name'],
              value: !muted,
            )
          : null,
      iconTooltip: muted
          ? l10n.unmuteDevice(device: label)
          : l10n.muteDevice(device: label),
      onSecondary: output && _draft == null ? () => _view('audio') : null,
    );
  }
}

Map _map(Object? value) => value is Map ? value : const {};
List<T> _rowsOf<T>(Object? value) =>
    value is List ? value.whereType<T>().toList() : [];

String _uptime(Object? seconds) {
  if (seconds is! num || !seconds.isFinite || seconds < 0) {
    return l10n.uptimeUnavailable;
  }
  final uptime = Duration(seconds: seconds.floor());
  final time = [
    if (uptime.inDays > 0) l10n.durationDays(days: uptime.inDays),
    if (uptime.inHours > 0) l10n.durationHours(hours: uptime.inHours % 24),
    l10n.durationMinutes(minutes: uptime.inMinutes % 60),
  ].join(' ');
  return l10n.uptime(time: time);
}
