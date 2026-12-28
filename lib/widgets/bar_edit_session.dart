import 'package:flutter/foundation.dart';

typedef _Edit = ({Object owner, VoidCallback undo, VoidCallback redo});

/// One chronological history for an output's bar and its sidebar Flutter view.
class BarEditSession extends ChangeNotifier {
  final _undo = <_Edit>[];
  final _redo = <_Edit>[];
  bool _active = false;
  bool get active => _active;

  void begin() {
    if (_active) return;
    _active = true;
    notifyListeners();
  }

  void finish() {
    if (!_active) return;
    _active = false;
    _undo.clear();
    _redo.clear();
    notifyListeners();
  }

  void record({
    required Object owner,
    required VoidCallback undo,
    required VoidCallback redo,
  }) {
    if (!_active) return;
    _undo.add((owner: owner, undo: undo, redo: redo));
    _redo.clear();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final edit = _undo.removeLast();
    _redo.add(edit);
    edit.undo();
  }

  void redo() {
    if (_redo.isEmpty) return;
    final edit = _redo.removeLast();
    _undo.add(edit);
    edit.redo();
  }

  void forget(Object owner) {
    _undo.removeWhere((edit) => identical(edit.owner, owner));
    _redo.removeWhere((edit) => identical(edit.owner, owner));
  }
}
