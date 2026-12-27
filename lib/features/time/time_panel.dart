import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/system_bridge/api.dart' as api;
import '../../widgets/bar_empty_state.dart';
import '../popups/bar_card_surface.dart';
import 'time_backend.dart';
import 'time_style.dart';
import 'time_text.dart';
import 'time_ticker.dart';

part 'time_composer.dart';
part 'time_row.dart';
part 'time_stopwatch.dart';

/// The Time panel as a pill card.
class TimeCard extends StatelessWidget {
  const TimeCard({super.key, required this.onClose, this.backend});

  final VoidCallback onClose;
  final TimeBackend? backend;

  @override
  Widget build(BuildContext context) => BarCardSections(
    header: Text(
      l10n.time,
      style: Theme.of(context).textTheme.headlineSmall
          ?.copyWith(fontWeight: .bold),
    ),
    children: [
      TimePanel(backend: backend ?? TimeBackend.instance, onClose: onClose),
    ],
  );
}

/// Creates and controls countdowns and the stopwatch, in the pill card and on
/// the sidebar's Time page. Given a bounded height, it scrolls its content and
/// keeps the key hints at the bottom.
class TimePanel extends StatefulWidget {
  const TimePanel({
    super.key,
    required this.backend,
    required this.onClose,
    this.closeLabel,
    this.focusRequest = 0,
  });

  final TimeBackend backend;
  final VoidCallback onClose;

  /// What Escape does when nothing is left to clear, such as `Back`.
  final String? closeLabel;

  /// Focuses the input again whenever this changes.
  final int focusRequest;

  @override
  State<TimePanel> createState() => _TimePanelState();
}

class _TimePanelState extends State<TimePanel> {
  String get _closeLabel => widget.closeLabel ?? l10n.close;

  // shortcut: the last duration lives for the process, not across restarts.
  static int _lastMinutes = 10;

  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _focus = FocusNode();
  bool _stopwatch = false;
  bool? _ring;
  int? _selectedId;
  int _minutes = _lastMinutes;

  /// The text parsed on its own: it sets the time, not only the label.
  api.TimePreview? _preview;
  int _previewTotal = 0;
  int _previewRequest = 0;
  String? _error;
  Timer? _undoTimer;
  bool _undo = false;

  TimeBackend get _backend => widget.backend;
  List<Countdown> get _items => _backend.items;
  Countdown? get _selected =>
      _items.where((item) => item.id == _selectedId).firstOrNull ??
      _backend.primary;
  bool get _alarm => _preview?.alarm ?? false;
  bool get _ringing => _ring ?? _alarm;

  @override
  void initState() {
    super.initState();
    _stopwatch = _items.isEmpty && _backend.stopwatchActive;
    _inputFocus
      ..onKeyEvent = _inputKey
      ..addListener(_rebuild);
    _focus.addListener(_rebuild);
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
      if (mounted) setState(() => _error = error is String ? error : '$error');
    }
  }

  /// Text that does not start with a time is the label for the duration.
  Future<void> _textChanged(String text) async {
    final request = ++_previewRequest;
    final asked = DateTime.now().millisecondsSinceEpoch;
    api.TimePreview? preview;
    if (text.trim().isNotEmpty) {
      try {
        preview = await _backend.preview(text);
      } catch (_) {}
    }
    if (!mounted || request != _previewRequest) return;
    setState(() {
      if ((preview?.alarm ?? false) != _alarm) _ring = null;
      _preview = preview;
      _previewTotal = preview == null ? 0 : preview.dueMs - asked;
      _error = null;
    });
  }

  Future<void> _start() async {
    final text = _input.text.trim();
    final spec = _preview != null ? text : '${_minutes}m $text'.trim();
    await _run(() => _backend.add(spec, ring: _ring));
    if (!mounted || _error != null) return;
    _lastMinutes = _minutes;
    _previewRequest++;
    setState(() {
      _input.clear();
      _preview = null;
      _ring = null;
    });
    _inputFocus.requestFocus();
  }

  void _setMinutes(int minutes) {
    setState(() => _minutes = minutes);
    _inputFocus.requestFocus();
  }

  void _toggleRing() {
    setState(() => _ring = !_ringing);
    _inputFocus.requestFocus();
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

  /// A pointer on a row selects it and returns keys to the panel.
  void _pick(Countdown item, [VoidCallback? then]) {
    setState(() => _selectedId = item.id);
    _focus.requestFocus();
    then?.call();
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

  /// Tab chooses the alert, Page Up and Down the duration, Down enters the
  /// list, Escape clears then closes.
  KeyEventResult _inputKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return .ignored;
    final key = event.logicalKey;
    if (key == .tab) {
      _toggleRing();
      return .handled;
    }
    if ((key == .pageUp || key == .pageDown) && _preview == null) {
      _setMinutes(nudgeMinutes(_minutes, key == .pageUp ? 1 : -1));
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
      final finished = item.status == 'finished';
      final action = switch (key) {
        .space when !item.alarm && !finished => 'toggle',
        .enter || .numpadEnter when item.needsDismiss || finished => 'dismiss',
        .keyS when item.needsDismiss => 'snooze',
        .keyR when !item.alarm => 'reset',
        .keyX ||
        .delete => item.needsDismiss || finished ? 'dismiss' : 'cancel',
        .equal || .add || .numpadAdd when !finished => 'add1',
        .minus || .numpadSubtract when !finished => 'sub1',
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
      builder: (context, now) => LayoutBuilder(
        builder: (context, constraints) {
          final colors = Theme.of(context).colorScheme;
          final tabs = SettingsSegmentedButton<bool>(
            segments: [
              SettingsSegment(
                false,
                l10n.countdown,
                icon: const Icon(Icons.hourglass_bottom_rounded),
              ),
              SettingsSegment(
                true,
                l10n.stopwatch,
                icon: const Icon(Icons.timer_outlined),
              ),
            ],
            selected: _stopwatch,
            onSelected: _show,
            expand: true,
          );
          final laps = [
            for (final lap in _backend.stopwatch?.lapsMs ?? <BigInt>[])
              lap.toInt(),
          ];
          final (content, empty) = _stopwatch
              ? (
                  <Widget>[
                    TimeStopwatch(
                      backend: _backend,
                      onAction: _stopwatchAct,
                      onPin: () => _pin(0),
                    ),
                    if (laps.isNotEmpty) _Laps(laps: laps),
                  ],
                  laps.isEmpty
                      ? BarEmptyState(
                          icon: Icons.flag_outlined,
                          label: l10n.noLaps,
                        )
                      : null,
                )
              : (
                  <Widget>[
                    _composer(context, now),
                    for (final item in _items)
                      CountdownRow(
                        key: ValueKey(item.id),
                        item: item,
                        now: now,
                        selected:
                            _focus.hasPrimaryFocus && item.id == _selected?.id,
                        pinned: item.id == _backend.pinned,
                        onTap: () => _pick(item),
                        onAction: (action) =>
                            _pick(item, () => _act(item, action)),
                        onPin: () => _pick(item, () => _pin(item.id)),
                      ),
                  ],
                  _items.isEmpty
                      ? BarEmptyState(
                          icon: Icons.hourglass_empty_rounded,
                          label: l10n.noCountdowns,
                        )
                      : null,
                );
          final footer = [
            if (_error case final error?)
              Text(error, style: TextStyle(color: colors.error)),
            if (_undo) _UndoBar(onUndo: _undoCancel),
            TimeKeyHints(hints: _hints),
          ];
          if (!constraints.hasBoundedHeight) {
            return Column(
              crossAxisAlignment: .stretch,
              mainAxisSize: .min,
              spacing: 12,
              children: [tabs, ...content, ?empty, ...footer],
            );
          }
          return Column(
            crossAxisAlignment: .stretch,
            spacing: 12,
            children: [
              tabs,
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 8,
                        children: content,
                      ),
                    ),
                    if (empty != null)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: empty),
                      ),
                  ],
                ),
              ),
              ...footer,
            ],
          );
        },
      ),
    ),
  );

  Widget _composer(BuildContext context, DateTime now) {
    final preview = _preview;
    final label = _input.text.trim();
    final String value;
    final String caption;
    if (preview == null) {
      value = formatElapsed(_minutes * 60000);
      final due = now.millisecondsSinceEpoch + _minutes * 60000;
      caption = [
        if (label.isNotEmpty) label,
        l10n.endsAt(time: dueLabel(context, due, now)),
      ].join(' · ');
    } else if (preview.alarm) {
      value = dueLabel(context, preview.dueMs, now);
      caption = [
        if (preview.label.isNotEmpty) preview.label,
        l10n.inTime(
          time: formatDistance(preview.dueMs - now.millisecondsSinceEpoch),
        ),
      ].join(' · ');
    } else {
      value = formatRemaining(_previewTotal);
      caption = [
        if (preview.label.isNotEmpty) preview.label,
        l10n.endsAt(
          time: dueLabel(
            context,
            now.millisecondsSinceEpoch + _previewTotal,
            now,
          ),
        ),
      ].join(' · ');
    }
    return _Composer(
      input: _input,
      inputFocus: _inputFocus,
      value: value,
      caption: caption,
      minutes: _minutes,
      timed: preview != null,
      alarm: _alarm,
      ring: _ringing,
      onChanged: _textChanged,
      onStart: _start,
      onNudge: (direction) => _setMinutes(nudgeMinutes(_minutes, direction)),
      onPreset: _setMinutes,
      onToggleRing: _toggleRing,
    );
  }

  List<(List<String>, String)> get _hints {
    if (_inputFocus.hasFocus) {
      return [
        (const ['↵'], _alarm ? l10n.setLabel : l10n.start),
        if (_preview == null) (const ['PgUp', 'PgDn'], l10n.duration),
        (const ['Tab'], _ringing ? l10n.notifyInstead : l10n.ringInstead),
        if (_items.isNotEmpty) (const ['↓'], l10n.choose),
        (const ['Esc'], _input.text.isEmpty ? _closeLabel : l10n.clear),
      ];
    }
    if (_stopwatch) {
      return [
        (const ['Space'], l10n.startOrPause),
        (const ['L'], l10n.lap),
        (const ['R'], l10n.reset),
        (const ['P'], l10n.pin),
        (const ['Esc'], _closeLabel),
      ];
    }
    final item = _selected;
    return [
      (const ['N'], l10n.newLabel),
      if (_undo) (const ['U'], l10n.undo),
      if (item != null)
        if (item.needsDismiss) ...[
          (const ['↵'], l10n.dismiss),
          (const ['S'], l10n.snooze),
        ] else if (item.status == 'finished') ...[
          (const ['R'], l10n.repeat),
          (const ['↵'], l10n.dismiss),
        ] else ...[
          if (!item.alarm)
            (
              const ['Space'],
              item.status == 'paused' ? l10n.resume : l10n.pause,
            ),
          (const ['+', '−'], l10n.n1Min),
          (const ['P'], l10n.pin),
          (const ['X'], l10n.cancel),
        ],
      (const ['Esc'], _closeLabel),
    ];
  }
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

/// A neutral snackbar: cancelling is not an error.
class _UndoBar extends StatelessWidget {
  const _UndoBar({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const .fromLTRB(16, 4, 4, 4),
        decoration: BoxDecoration(
          color: colors.inverseSurface,
          borderRadius: .circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.countdownCancelled,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onInverseSurface,
                ),
              ),
            ),
            TextButton(
              onPressed: onUndo,
              style: TextButton.styleFrom(
                foregroundColor: colors.inversePrimary,
              ),
              child: Text(l10n.undo),
            ),
          ],
        ),
      ),
    );
  }
}
