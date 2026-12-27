import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';

/// How long an Undo stays offered. See docs/ui/undo.md.
const barUndoDuration = Duration(seconds: 8);

/// The undo shortcut on surfaces that take single-key commands.
const barUndoKey = SingleActivator(LogicalKeyboardKey.keyU);

/// One pending undo for a surface. Lives with the state owner (store or
/// backend), not the widget, so reopening a card keeps the offer.
///
/// `offer` replaces any earlier offer, which then becomes final; `take`
/// claims the offer for undoing; the timer or `clear` makes it final.
class BarUndoWindow<T> extends ChangeNotifier {
  BarUndoWindow({this.duration = barUndoDuration});

  final Duration duration;
  ({T value, String message})? _pending;
  Timer? _timer;

  /// What can still be undone, and the message that offers it.
  ({T value, String message})? get pending => _pending;

  void offer(T value, String message) {
    _timer?.cancel();
    _pending = (value: value, message: message);
    _timer = Timer(duration, clear);
    notifyListeners();
  }

  /// Claims the pending value so only one caller can undo it.
  T? take() {
    final value = _pending?.value;
    if (value != null) clear();
    return value;
  }

  /// Makes the pending change final without undoing it.
  void clear() {
    _timer?.cancel();
    _timer = null;
    if (_pending == null) return;
    _pending = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// The Undo strip shown at the bottom of a card or panel: an MD3 snackbar
/// laid out inline, so it never covers the content it restores.
class BarUndoBar extends StatelessWidget {
  const BarUndoBar({super.key, required this.message, required this.onUndo});

  final String message;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: colors.inverseSurface,
        borderRadius: const .all(.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const .fromLTRB(16, 4, 6, 4),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    message,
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
        ),
      ),
    );
  }
}

/// Keeps the strip in the tree only while [window] offers an undo.
class BarUndoOffer<T> extends StatelessWidget {
  const BarUndoOffer({super.key, required this.window, required this.onUndo});

  final BarUndoWindow<T> window;
  final ValueChanged<T> onUndo;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: window,
    builder: (context, _) => switch (window.pending) {
      null => const SizedBox.shrink(),
      final pending => BarUndoBar(
        message: pending.message,
        onUndo: () {
          if (window.take() case final value?) onUndo(value);
        },
      ),
    },
  );
}
