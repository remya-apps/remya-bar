import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../src/rust/system_bridge/api.dart' as api;
import '../clock/clock_card_controls.dart';
import '../popups/bar_card_surface.dart';
import 'time_backend.dart';
import 'time_text.dart';
import 'time_ticker.dart';

part 'time_stopwatch.dart';

/// The Time panel as a pill card.
class TimeCard extends StatelessWidget {
  const TimeCard({super.key, required this.onClose, this.backend});

  final VoidCallback onClose;
  final TimeBackend? backend;

  @override
  Widget build(BuildContext context) => BarCardSections(
    header: Text(
      'Time',
      style: Theme.of(context).textTheme.headlineSmall
          ?.copyWith(fontWeight: .bold),
    ),
    children: [
      TimePanel(backend: backend ?? TimeBackend.instance, onClose: onClose),
    ],
  );
}

/// Creates and controls countdowns and the stopwatch, in the pill card and on
/// the sidebar's Time page.
class TimePanel extends StatefulWidget {
  const TimePanel({
    super.key,
    required this.backend,
    required this.onClose,
    this.focusRequest = 0,
  });

  final TimeBackend backend;
  final VoidCallback onClose;

  /// Focuses the input again whenever this changes.
  final int focusRequest;

  @override
  State<TimePanel> createState() => _TimePanelState();
}

class _TimePanelState extends State<TimePanel> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _focus = FocusNode();
  bool _stopwatch = false;
  bool? _ring;
  int? _selectedId;
  api.TimePreview? _preview;
  int _previewRequest = 0;
  String? _error;
  Timer? _undoTimer;
  bool _undo = false;

  TimeBackend get _backend => widget.backend;
  List<Countdown> get _items => _backend.items;
  Countdown? get _selected =>
      _items.where((item) => item.id == _selectedId).firstOrNull ??
      _backend.primary;

  @override
  void initState() {
    super.initState();
    _stopwatch = _items.isEmpty && _backend.stopwatchActive;
    _inputFocus
      ..onKeyEvent = _inputKey
      ..addListener(_rebuild);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeFocus());
  }

  @override
  void didUpdateWidget(TimePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusRequest != widget.focusRequest) {
      setState(() => _stopwatch = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _takeFocus());
    }
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _input.dispose();
    _inputFocus.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// An alert is answered before anything new is typed.
  void _takeFocus() {
    if (!mounted) return;
    if (_stopwatch || _items.any((item) => item.needsDismiss)) {
      _focus.requestFocus();
    } else {
      _inputFocus.requestFocus();
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  String _message(Object error) => error is String ? error : '$error';

  Future<void> _textChanged(String text) async {
    final request = ++_previewRequest;
    if (text.trim().isEmpty) {
      setState(() {
        _preview = null;
        _error = null;
        _ring = null;
      });
      return;
    }
    api.TimePreview? preview;
    String? error;
    try {
      preview = await _backend.preview(text);
    } catch (failure) {
      error = _message(failure);
    }
    if (!mounted || request != _previewRequest) return;
    setState(() {
      _preview = preview;
      _error = error;
    });
  }

  Future<void> _add([String? text]) async {
    final value = text ?? _input.text;
    if (value.trim().isEmpty) return;
    final ring = text == null ? _ring : null;
    await _run(() => _backend.add(value, ring: ring));
    if (!mounted || _error != null || text != null) return;
    _previewRequest++;
    setState(() {
      _input.clear();
      _preview = null;
      _ring = null;
    });
  }

  void _act(Countdown item, String action) {
    unawaited(_run(() => _backend.act(item.id, action)));
    if (action != 'cancel') return;
    _undoTimer?.cancel();
    setState(() => _undo = true);
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _undo = false);
    });
  }

  void _undoCancel() {
    _undoTimer?.cancel();
    setState(() => _undo = false);
    unawaited(_run(_backend.undo));
  }

  void _stopwatchAct(String action) =>
      unawaited(_run(() => _backend.stopwatchAct(action)));

  void _pin(int target) => unawaited(
    _run(() => _backend.pin(_backend.pinned == target ? null : target)),
  );

  void _show(bool stopwatch) {
    setState(() => _stopwatch = stopwatch);
    if (stopwatch) {
      _focus.requestFocus();
    } else {
      _inputFocus.requestFocus();
    }
  }

  void _select(int step) {
    final items = _items;
    if (items.isEmpty) return;
    final index = items.indexWhere((item) => item.id == _selected?.id);
    setState(
      () => _selectedId = items[(index + step).clamp(0, items.length - 1)].id,
    );
  }

  /// Tab chooses the alert; arrows and Escape leave the input.
  KeyEventResult _inputKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final key = event.logicalKey;
    if (key == .tab && _preview != null) {
      setState(() => _ring = !(_ring ?? _preview!.alarm));
      return .handled;
    }
    if (key == .arrowDown && _items.isNotEmpty) {
      _focus.requestFocus();
      return .handled;
    }
    if (key == .escape) {
      if (_input.text.isNotEmpty) {
        _input.clear();
        unawaited(_textChanged(''));
      } else if (_items.isNotEmpty) {
        _focus.requestFocus();
      } else {
        widget.onClose();
      }
      return .handled;
    }
    return .ignored;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_focus.hasPrimaryFocus) return .ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return .ignored;
    }
    final key = event.logicalKey;
    if (key == .escape) {
      widget.onClose();
    } else if (key == .digit1 || key == .keyN || key == .slash) {
      _show(false);
    } else if (key == .digit2) {
      _show(true);
    } else if (key == .keyU && _undo) {
      _undoCancel();
    } else if (_stopwatch) {
      if (key == .space) {
        _stopwatchAct('toggle');
      } else if (key == .keyL) {
        _stopwatchAct('lap');
      } else if (key == .keyR) {
        _stopwatchAct('reset');
      } else if (key == .keyP) {
        _pin(0);
      } else {
        return .ignored;
      }
    } else if (key == .arrowDown || key == .keyJ) {
      _select(1);
    } else if (key == .arrowUp || key == .keyK) {
      if (_selected?.id == _items.firstOrNull?.id && key == .arrowUp) {
        _inputFocus.requestFocus();
      } else {
        _select(-1);
      }
    } else {
      final item = _selected;
      if (item == null) return .ignored;
      final action = switch (key) {
        .space when !item.alarm => 'toggle',
        .enter || .numpadEnter when item.needsDismiss => 'dismiss',
        .keyS when item.needsDismiss => 'snooze',
        .keyR when !item.alarm => 'reset',
        .keyX || .delete => item.needsDismiss ? 'dismiss' : 'cancel',
        .equal || .add || .numpadAdd => 'add1',
        .minus || .numpadSubtract => 'sub1',
        _ => null,
      };
      if (key == .keyP) {
        _pin(item.id);
      } else if (action == null) {
        return .ignored;
      } else {
        _act(item, action);
      }
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _key,
    child: TimeTicker(
      backend: _backend,
      builder: (context, now) => Column(
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          SettingsSegmentedButton<bool>.choices(
            choices: const {false: 'Countdown', true: 'Stopwatch'},
            selected: _stopwatch,
            onSelected: _show,
            expand: true,
          ),
          if (_stopwatch)
            TimeStopwatch(
              backend: _backend,
              onAction: _stopwatchAct,
              onPin: () => _pin(0),
            )
          else ...[
            _entry(context, now),
            for (final item in _items)
              CountdownRow(
                key: ValueKey(item.id),
                item: item,
                now: now,
                selected: _focus.hasPrimaryFocus && item.id == _selected?.id,
                pinned: item.id == _backend.pinned,
                onAction: (action) => _act(item, action),
                onPin: () => _pin(item.id),
              ),
          ],
          if (_error case final error? when _preview == null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_undo)
            ClockCardStatusBanner(
              message: 'Countdown cancelled',
              icon: Icons.undo_rounded,
              action: 'Undo',
              onAction: _undoCancel,
            ),
          TimeKeyHints(hints: _hints),
        ],
      ),
    ),
  );

  List<(List<String>, String)> get _hints {
    if (_inputFocus.hasFocus) {
      return [
        (const ['↵'], 'Add'),
        if (_preview case final preview?)
          (
            const ['Tab'],
            _ring ?? preview.alarm ? 'Notify instead' : 'Ring instead',
          ),
        if (_items.isNotEmpty) (const ['↓'], 'Choose'),
        (const ['Esc'], _input.text.isEmpty ? 'Back' : 'Clear'),
      ];
    }
    if (_stopwatch) {
      return const [
        (['Space'], 'Start or pause'),
        (['L'], 'Lap'),
        (['R'], 'Reset'),
        (['P'], 'Pin'),
      ];
    }
    final item = _selected;
    return [
      (const ['N'], 'New'),
      if (item != null) ...[
        if (item.needsDismiss) ...[
          (const ['↵'], 'Dismiss'),
          (const ['S'], 'Snooze'),
        ] else ...[
          if (!item.alarm)
            (const ['Space'], item.status == 'paused' ? 'Resume' : 'Pause'),
          (const ['+', '−'], '1 min'),
          (const ['P'], 'Pin'),
          (const ['X'], 'Cancel'),
        ],
      ],
      (const ['Esc'], 'Close'),
    ];
  }

  Widget _entry(BuildContext context, DateTime now) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final preview = _preview;
    final ring = _ring ?? preview?.alarm ?? false;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        TextField(
          controller: _input,
          focusNode: _inputFocus,
          maxLength: 240,
          textInputAction: .done,
          onChanged: _textChanged,
          // Keep focus in the input after adding.
          onEditingComplete: () {},
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            counterText: '',
            hintText: '25m tea, or 15:30 standup',
            filled: true,
            fillColor: colors.surfaceContainerHighest,
            contentPadding: const .symmetric(horizontal: 16, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: .circular(24),
              borderSide: .none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: .circular(24),
              borderSide: BorderSide(color: colors.primary, width: 2),
            ),
            suffixIcon: IconButton(
              tooltip: 'Add',
              onPressed: preview == null ? null : _add,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ),
        if (preview != null)
          Text(
            preview.alarm
                ? 'Alarm at ${_dueLabel(context, preview.dueMs, now)}, '
                      'in ${formatDistance(preview.dueMs - now.millisecondsSinceEpoch)}. '
                      '${ring ? 'Rings until dismissed.' : 'Notifies once.'}'
                : 'Timer until ${_dueLabel(context, preview.dueMs, now)}. '
                      '${ring ? 'Rings until dismissed.' : 'Notifies once.'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in const ['5m', '10m', '25m', '1h'])
                SettingsButton(label: preset, onPressed: () => _add(preset)),
            ],
          ),
      ],
    );
  }
}

String _dueLabel(BuildContext context, int dueMs, DateTime now) {
  final due = DateTime.fromMillisecondsSinceEpoch(dueMs);
  final formats = RemyaFormats.of(context);
  final time = formats.time(due);
  return DateUtils.isSameDay(due, now)
      ? time
      : '${formats.shortDate(due)} $time';
}

/// Keys as outlined caps, matching the launcher.
class TimeKeyHints extends StatelessWidget {
  const TimeKeyHints({super.key, required this.hints});

  final List<(List<String>, String)> hints;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 6,
    children: [
      for (final (keys, label) in hints) RemyaKeyHint(keys, label: label),
    ],
  );
}

class CountdownRow extends StatelessWidget {
  const CountdownRow({
    super.key,
    required this.item,
    required this.now,
    required this.selected,
    required this.pinned,
    required this.onAction,
    required this.onPin,
  });

  final Countdown item;
  final DateTime now;
  final bool selected;
  final bool pinned;
  final ValueChanged<String> onAction;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground, muted) = switch (item.status) {
      'ringing' => (
        colors.errorContainer,
        colors.onErrorContainer,
        colors.onErrorContainer,
      ),
      'missed' => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
        colors.onTertiaryContainer,
      ),
      _ => (
        colors.surfaceContainerHigh,
        colors.onSurface,
        colors.onSurfaceVariant,
      ),
    };
    final due = item.dueMs == 0 ? '' : _dueLabel(context, item.dueMs, now);
    final late = now.millisecondsSinceEpoch - item.dueMs;
    final (title, subtitle) = switch (item.status) {
      'ringing' => (item.title, '$due, now'),
      'missed' => (item.title, '$due, ${formatDistance(late)} ago'),
      'finished' => (item.title, 'Done'),
      'running' when item.alarm => (
        due,
        '${item.title}, in ${formatDistance(item.remaining(now))}',
      ),
      'paused' => (
        formatRemaining(item.remaining(now)),
        '${item.title}, paused',
      ),
      _ => (formatRemaining(item.remaining(now)), '${item.title}, until $due'),
    };
    final icon = switch (item.status) {
      'ringing' => Icons.notifications_active_rounded,
      'paused' => Icons.pause_rounded,
      'finished' => Icons.check_rounded,
      _ when item.alarm => Icons.alarm_rounded,
      _ => Icons.hourglass_bottom_rounded,
    };
    final actions = <(String, IconData, VoidCallback)>[
      if (item.needsDismiss) ...[
        ('Snooze', Icons.snooze_rounded, () => onAction('snooze')),
        ('Dismiss', Icons.check_rounded, () => onAction('dismiss')),
      ] else if (item.status != 'finished') ...[
        (
          pinned ? 'Unpin' : 'Pin',
          pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
          onPin,
        ),
        if (!item.alarm)
          item.status == 'paused'
              ? ('Resume', Icons.play_arrow_rounded, () => onAction('resume'))
              : ('Pause', Icons.pause_rounded, () => onAction('pause')),
        ('Cancel', Icons.close_rounded, () => onAction('cancel')),
      ],
    ];
    return Semantics(
      container: true,
      selected: selected,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const .fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: .circular(20),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: .circular(20),
          border: selected ? .all(color: colors.primary, width: 2) : null,
        ),
        child: Row(
          spacing: 12,
          children: [
            Icon(icon, color: foreground),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      height: 1.2,
                      fontWeight: .w500,
                      color: foreground,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: .min,
              children: [
                for (final (label, icon, onTap) in actions)
                  IconButton(
                    tooltip: label,
                    onPressed: onTap,
                    iconSize: 20,
                    color: foreground,
                    icon: Icon(icon),
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(40),
                      minimumSize: const Size.square(40),
                      padding: .zero,
                      tapTargetSize: .shrinkWrap,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
