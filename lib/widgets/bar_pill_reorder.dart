import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/bar_preference_models.dart';
import '../l10n/l10n.dart';
import 'bar_edit_motion.dart';
import 'bar_edit_session.dart';
import 'bar_groups_layout.dart';
import 'bar_pill_reorder_model.dart';
import 'bar_pill_reorder_overlay.dart';
import 'bar_pill_slot.dart';

export 'bar_pill_reorder_overlay.dart' show BarReorderScope;

part 'bar_pill_reorder_view.dart';
part 'bar_group_edit.dart';

/// How long a primary press must stay still on a pill before entering
/// edit mode. Shorter than [BarHoverCard]'s 300 ms hover delay.
const barPillReorderHoldDuration = Duration(milliseconds: 250);

/// Two standard icon buttons sit 8 px away from the bar and the window edge.
const barGroupControlsHeight = 56.0;

enum _DragPhase { idle, dragging, settling }

/// Hosts the horizontal scrollable bar pill groups and supports edit-mode
/// drag reordering across pills and groups with spring animations.
class BarPillReorderArea extends StatefulWidget {
  const BarPillReorderArea({
    super.key,
    required this.layout,
    required this.availableWidth,
    required this.bottom,
    required this.buildPill,
    this.barPadding = 24,
    this.enabled = true,
    this.onLayoutChanged,
    this.onEditStart,
    this.editor,
  });

  final BarLayout layout;
  final double availableWidth;
  final bool bottom;
  final Widget? Function(String id) buildPill;
  final double barPadding;
  final bool enabled;
  final ValueChanged<BarLayout>? onLayoutChanged;
  final VoidCallback? onEditStart;
  final BarEditSession? editor;

  @override
  State<BarPillReorderArea> createState() => _BarPillReorderAreaState();
}

class _BarPillReorderAreaState extends State<BarPillReorderArea>
    with SingleTickerProviderStateMixin {
  static const _trayPad = 4.0;
  static const _edgeScrollMargin = 48.0;
  static const _edgeScrollSpeed = 360.0;

  late final _editor = widget.editor ?? BarEditSession();
  final _focus = FocusNode(debugLabel: 'Bar pill editor');
  BarLayout? _expected;
  BarLayout? _beforeRemoval;
  bool get _editing => _editor.active;

  // Keep 8 px between adjacent pairs even under single 32 px pills.
  double get _groupGap => _editing ? 64 : 16;

  @override
  void initState() {
    super.initState();
    _editor.addListener(_syncEditor);
  }

  void _syncEditor() {
    if (!_editing) {
      _clearHolding();
      _finishToIdle();
      _expected = null;
      _beforeRemoval = null;
      _focus.unfocus();
    } else {
      if (widget.editor == null) _focus.requestFocus();
      setState(() {});
    }
  }

  void _applyEdit(BarLayout next) {
    if (_phase != _DragPhase.idle) _finishToIdle();
    _expected = next;
    widget.onLayoutChanged?.call(next);
  }

  void _commit(BarLayout next) {
    final previous = _expected ?? widget.layout;
    if (!_editing || next == previous) return;
    _editor.record(
      owner: this,
      undo: () => _applyEdit(previous),
      redo: () => _applyEdit(next),
    );
    _expected = next;
    widget.onLayoutChanged?.call(next);
  }

  final _scroll = ScrollController();
  final _groupLinks = <int, LayerLink>{};
  final _groupOffsets = <String, ReorderSpringValue>{};
  BarReorderGeometry? _moving;
  int? _destination;
  final _stackKey = GlobalKey();
  final _pillKeys = <String, GlobalKey>{};
  final _slotKeys = <String, GlobalKey>{};

  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastTick = Duration.zero;

  _DragPhase _phase = _DragPhase.idle;
  BarReorderGeometry? _geometry;
  BarDropTarget _target = const BarDropOriginal();
  BarReorderPreview? _preview;
  BarLayout? _settledLayout;

  /// Current resting/committed base X of each non-dragged pill in the
  /// underlying [BarGroupsLayout], used to compute `Transform.translate`.
  final _layoutBaseX = <String, double>{};
  final _pillX = <String, ReorderSpringValue>{};
  final _trayLeft = <int, ReorderSpringValue>{};
  final _trayRight = <int, ReorderSpringValue>{};

  final _lift = ReorderSpringValue(0);
  final _chrome = ReorderSpringValue(0);
  final _dragX = ReorderSpringValue(0);
  final _dragY = ReorderSpringValue(0);
  final _placeholderLeft = ReorderSpringValue(0);
  final _placeholderWidth = ReorderSpringValue(0);
  final _newGroupScale = ReorderSpringValue(0);
  final _newGroupLeft = ReorderSpringValue(0);
  final _newGroupWidth = ReorderSpringValue(0);

  double _grabOffsetX = 0;
  double _grabRatio = 0.5;
  double _pointerContentX = 0;
  double _pointerViewportX = 0;
  double _pointerY = 20;
  int? _activePointer;
  String? _holdingId;
  int? _lastNewGroupGap;
  bool _hadPlaceholder = false;
  bool _suppressNextPresenceAnim = false;

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  GlobalKey _pillKey(String id) =>
      _pillKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'pill-$id'));

  GlobalKey _slotKey(String id) =>
      _slotKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'slot-$id'));

  BarLayout get _displayLayout =>
      _phase == _DragPhase.settling && _settledLayout != null
      ? _settledLayout!
      : widget.layout;

  @override
  void didUpdateWidget(BarPillReorderArea oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Keep the old slot mounted so its existing presence animation can collapse.
    if (widget.layout != oldWidget.layout) {
      _beforeRemoval =
          _editing &&
              widget.layout == _expected &&
              widget.layout.hidden.length > oldWidget.layout.hidden.length
          ? oldWidget.layout
          : null;
    }
    if (widget.layout != oldWidget.layout && widget.layout != _expected) {
      // A Core rollback or another view's edit invalidates our undo chain.
      _editor.forget(this);
      _expected = null;
    }
    if (_moving != null &&
        (!widget.enabled || widget.layout != oldWidget.layout)) {
      _moving = null;
      _groupOffsets.clear();
    }
    if (_phase == _DragPhase.dragging) {
      if (!widget.enabled || widget.layout != oldWidget.layout) {
        _cancelDrag();
      }
    } else if (_phase == _DragPhase.settling &&
        _settledLayout != null &&
        widget.layout != oldWidget.layout &&
        widget.layout != _settledLayout) {
      // External layout update arrived while settling; finish immediately.
      _finishToIdle();
    }
  }

  @override
  void dispose() {
    _editor.removeListener(_syncEditor);
    _editor.forget(this);
    if (widget.editor == null) _editor.dispose();
    _focus.dispose();
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _ensureTicking() {
    if (_ticker.isActive) return;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  RenderBox? get _stackBox =>
      _stackKey.currentContext?.findRenderObject() as RenderBox?;

  double? _measureLeftInStack(GlobalKey key) {
    final stack = _stackBox;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (stack == null || box == null || !box.hasSize || !stack.hasSize) {
      return null;
    }
    return box.localToGlobal(.zero, ancestor: stack).dx;
  }

  BarReorderGeometry? _captureGeometry(String draggedId) {
    final stack = _stackBox;
    if (stack == null || !stack.hasSize) return null;
    final groups = <BarGroupMetrics>[];
    var totalVisible = 0;
    var foundDragged = false;
    for (var g = 0; g < widget.layout.groups.length; g++) {
      final ids = widget.layout.groups[g];
      final pills = <BarPillMetrics>[];
      for (var i = 0; i < ids.length; i++) {
        final id = ids[i];
        final box =
            _pillKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize || box.size.width <= 0.5) continue;
        final left = box.localToGlobal(.zero, ancestor: stack).dx;
        pills.add(
          BarPillMetrics(
            id: id,
            groupIndex: g,
            pillIndex: i,
            left: left,
            width: box.size.width,
          ),
        );
        totalVisible++;
        if (id == draggedId) foundDragged = true;
      }
      if (pills.isNotEmpty) {
        groups.add(BarGroupMetrics(groupIndex: g, pills: pills));
      }
    }
    if (!foundDragged || totalVisible <= 1) return null;
    return BarReorderGeometry(
      initialLayout: widget.layout,
      draggedId: draggedId,
      visibleGroups: groups,
      contentWidth: stack.size.width,
      groupGap: _groupGap,
      barPadding: widget.barPadding,
    );
  }

  void _enterEditing() {
    if (!widget.enabled || _editing || _phase != _DragPhase.idle) return;
    _clearHolding();
    widget.onEditStart?.call();
    _editor.begin();
  }

  void _startDrag(String id, Offset position) {
    if (!_editing || !widget.enabled || _phase != _DragPhase.idle) return;
    if (_moving != null) return;
    final geometry = _captureGeometry(id);
    final stack = _stackBox;
    if (geometry == null || stack == null) return;

    _beforeRemoval = null;

    final local = stack.globalToLocal(position);
    final scrollOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    _pointerContentX = local.dx;
    _pointerViewportX = local.dx - scrollOffset;
    _pointerY = local.dy;
    _grabOffsetX = (local.dx - geometry.draggedPill.left).clamp(
      0.0,
      geometry.draggedWidth,
    );
    _grabRatio = geometry.draggedWidth > 0
        ? (_grabOffsetX / geometry.draggedWidth).clamp(0.0, 1.0)
        : 0.5;

    _geometry = geometry;
    _target = const BarDropOriginal();
    final preview = geometry.previewPositions(_target, _pointerContentX);
    _preview = preview;

    _layoutBaseX.clear();
    _pillX.clear();
    for (final group in geometry.visibleGroups) {
      for (final pill in group.pills) {
        if (pill.id == id) continue;
        _layoutBaseX[pill.id] = pill.left;
        _pillX[pill.id] = ReorderSpringValue(pill.left);
      }
    }
    _trayLeft.clear();
    _trayRight.clear();
    for (final tray in preview.groupTrays) {
      _trayLeft[tray.groupIndex] = ReorderSpringValue(tray.left);
      _trayRight[tray.groupIndex] = ReorderSpringValue(tray.right);
    }

    _dragX.snap(geometry.draggedPill.left);
    _dragY.snap(0);
    _lift.snap(0);
    _chrome.snap(1);
    _newGroupScale.snap(0);
    _lastNewGroupGap = null;
    if (preview.placeholderLeft case final left?) {
      _placeholderLeft.snap(left);
      _placeholderWidth.snap(preview.placeholderWidth!);
      _hadPlaceholder = true;
    } else {
      _hadPlaceholder = false;
    }

    final instant = _reduceMotion;
    _lift.setTarget(1, Springs.expressiveFastSpatial, instant: instant);

    setState(() {
      _holdingId = null;
      _phase = _DragPhase.dragging;
      _settledLayout = null;
    });
    if (!instant) _ensureTicking();
  }

  void _updateDragAt(Offset globalPosition) {
    if (_phase != _DragPhase.dragging) return;
    final stack = _stackBox;
    final geometry = _geometry;
    if (stack == null || geometry == null) return;

    final local = stack.globalToLocal(globalPosition);
    final scrollOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    _pointerContentX = local.dx;
    _pointerViewportX = local.dx - scrollOffset;
    _pointerY = local.dy;

    _applyDragPointer(geometry);
  }

  void _applyDragPointer(BarReorderGeometry geometry) {
    final pillBox =
        _pillKeys[geometry.draggedId]?.currentContext?.findRenderObject()
            as RenderBox?;
    final liveWidth =
        pillBox != null && pillBox.hasSize && pillBox.size.width > 0
        ? pillBox.size.width
        : geometry.draggedWidth;
    _grabOffsetX = liveWidth * _grabRatio;
    final maxDragLeft = math.max(4.0, geometry.contentWidth - liveWidth - 4.0);
    _dragX.snap((_pointerContentX - _grabOffsetX).clamp(4.0, maxDragLeft));
    // Gentle vertical rubber-band so the pill feels physical inside 40 px.
    _dragY.snap(reorderVerticalOffset(_pointerY));

    final nextTarget = geometry.resolveTarget(
      _pointerContentX,
      previous: _target,
    );
    final nextPreview = geometry.previewPositions(nextTarget, _pointerContentX);
    final instant = _reduceMotion;

    _target = nextTarget;
    _preview = nextPreview;

    for (final entry in nextPreview.pillLefts.entries) {
      final spring = _pillX[entry.key];
      if (spring != null) {
        spring.setTarget(
          entry.value,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
      }
    }

    for (final tray in nextPreview.groupTrays) {
      final left = _trayLeft[tray.groupIndex];
      final right = _trayRight[tray.groupIndex];
      if (left == null || right == null) {
        _trayLeft[tray.groupIndex] = ReorderSpringValue(tray.left);
        _trayRight[tray.groupIndex] = ReorderSpringValue(tray.right);
      } else {
        left.setTarget(
          tray.left,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
        right.setTarget(
          tray.right,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
      }
    }

    if (nextPreview.placeholderLeft case final pLeft?) {
      final pWidth = nextPreview.placeholderWidth!;
      if (!_hadPlaceholder) {
        _placeholderLeft.snap(pLeft);
        _placeholderWidth.snap(pWidth);
        _hadPlaceholder = true;
      } else {
        _placeholderLeft.setTarget(
          pLeft,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
        _placeholderWidth.setTarget(
          pWidth,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
      }
    } else {
      _hadPlaceholder = false;
    }

    if (nextPreview.newGroup case final ng?) {
      if (_lastNewGroupGap != ng.gapIndex) {
        _newGroupLeft.snap(ng.left);
        _newGroupWidth.snap(ng.width);
        _newGroupScale.snap(instant ? 1 : 0.85);
        _lastNewGroupGap = ng.gapIndex;
      } else {
        _newGroupLeft.setTarget(
          ng.left,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
        _newGroupWidth.setTarget(
          ng.width,
          Springs.expressiveFastSpatial,
          instant: instant,
        );
      }
      _newGroupScale.setTarget(
        1,
        Springs.expressiveFastSpatial,
        instant: instant,
      );
    } else {
      _lastNewGroupGap = null;
      _newGroupScale.setTarget(
        0,
        Springs.expressiveFastSpatial,
        instant: instant,
      );
    }

    if (!instant) _ensureTicking();
    setState(() {});
  }

  void _clearHolding() {
    _activePointer = null;
    if (_holdingId != null && _phase == _DragPhase.idle) {
      setState(() => _holdingId = null);
    }
  }

  void _endDrag() {
    _clearHolding();
    if (_phase != _DragPhase.dragging) return;
    final geometry = _geometry;
    if (geometry == null) {
      _finishToIdle();
      return;
    }
    final nextLayout = geometry.applyTarget(_target);
    final changed = nextLayout != geometry.initialLayout;
    if (changed) _commit(nextLayout);
    _beginSettle(geometry, changed ? nextLayout : geometry.initialLayout);
  }

  void _cancelDrag() {
    _clearHolding();
    if (_phase != _DragPhase.dragging) return;
    final geometry = _geometry;
    if (geometry == null) {
      _finishToIdle();
      return;
    }
    _beginSettle(geometry, geometry.initialLayout);
  }

  void _beginSettle(BarReorderGeometry geometry, BarLayout targetLayout) {
    final instant = _reduceMotion;
    if (instant) {
      _settledLayout = targetLayout;
      _finishToIdle();
      return;
    }

    final finalLefts = geometry.finalPillLefts(
      targetLayout,
      availableWidth: widget.availableWidth,
    );

    _layoutBaseX
      ..clear()
      ..addAll(finalLefts);

    for (final entry in _pillX.entries) {
      final finalX = finalLefts[entry.key];
      if (finalX != null) {
        entry.value.setTarget(finalX, Springs.expressiveDefaultSpatial);
      }
    }
    final dragTargetX =
        finalLefts[geometry.draggedId] ?? geometry.draggedPill.left;
    _dragX.setTarget(dragTargetX, Springs.expressiveDefaultSpatial);
    _dragY.setTarget(0, Springs.expressiveDefaultSpatial);
    _lift.setTarget(0, Springs.expressiveDefaultSpatial);
    _chrome.setTarget(0, Springs.expressiveFastSpatial);
    _newGroupScale.snap(0);

    setState(() {
      _phase = _DragPhase.settling;
      _settledLayout = targetLayout;
      _suppressNextPresenceAnim = true;
    });
    _ensureTicking();

    // Reconcile against actual laid-out slot positions in case a pill's width
    // changed while un-expanding from hover.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _phase != _DragPhase.settling) return;
      final draggedId = _geometry?.draggedId;
      for (final id in _pillX.keys) {
        final measured = _measureLeftInStack(_slotKey(id));
        if (measured != null &&
            ((_layoutBaseX[id] ?? measured) - measured).abs() > 0.5) {
          _layoutBaseX[id] = measured;
          _pillX[id]!.setTarget(measured, Springs.expressiveDefaultSpatial);
        }
      }
      if (draggedId != null) {
        final measured = _measureLeftInStack(_slotKey(draggedId));
        if (measured != null && (_dragX.target - measured).abs() > 0.5) {
          _dragX.setTarget(measured, Springs.expressiveDefaultSpatial);
        }
      }
    });
  }

  void _finishToIdle() {
    _ticker.stop();
    _moving = null;
    _groupOffsets.clear();
    setState(() {
      _phase = _DragPhase.idle;
      _geometry = null;
      _preview = null;
      _settledLayout = null;
      _target = const BarDropOriginal();
      _layoutBaseX.clear();
      _pillX.clear();
      _trayLeft.clear();
      _trayRight.clear();
      _suppressNextPresenceAnim = false;
    });
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final settling = _phase == _DragPhase.settling;
    final clampedDt = dt.clamp(0.0, 0.05);

    var active = false;
    for (final offset in _groupOffsets.values) {
      active |= offset.step(clampedDt);
    }
    if (_phase == _DragPhase.dragging || _moving != null) {
      active |= _stepEdgeAutoScroll(clampedDt);
    }

    active |= _lift.step(clampedDt);
    active |= _dragX.step(clampedDt);
    active |= _dragY.step(clampedDt);
    active |= _chrome.step(clampedDt);
    for (final s in _pillX.values) {
      active |= s.step(clampedDt);
    }
    if (!settling) {
      active |= _placeholderLeft.step(clampedDt);
      active |= _placeholderWidth.step(clampedDt);
      active |= _newGroupScale.step(clampedDt);
      active |= _newGroupLeft.step(clampedDt);
      active |= _newGroupWidth.step(clampedDt);
      for (final s in _trayLeft.values) {
        active |= s.step(clampedDt);
      }
      for (final s in _trayRight.values) {
        active |= s.step(clampedDt);
      }
    }

    if (!active) {
      if (_phase == _DragPhase.settling) {
        _finishToIdle();
        return;
      }
      _ticker.stop();
    }
    setState(() {});
  }

  bool _stepEdgeAutoScroll(double dt) {
    if (!_scroll.hasClients) return false;
    final pos = _scroll.position;
    if (pos.maxScrollExtent <= 0) return false;
    final viewportWidth = pos.viewportDimension;
    var velocity = 0.0;
    if (_pointerViewportX < _edgeScrollMargin && pos.pixels > 0) {
      final t = (1 - _pointerViewportX / _edgeScrollMargin).clamp(0.0, 1.0);
      velocity = -_edgeScrollSpeed * t;
    } else if (_pointerViewportX > viewportWidth - _edgeScrollMargin &&
        pos.pixels < pos.maxScrollExtent) {
      final t = (1 - (viewportWidth - _pointerViewportX) / _edgeScrollMargin)
          .clamp(0.0, 1.0);
      velocity = _edgeScrollSpeed * t;
    }
    if (velocity == 0) return false;
    final next = (pos.pixels + velocity * dt).clamp(0.0, pos.maxScrollExtent);
    final delta = next - pos.pixels;
    if (delta.abs() < 0.01) return false;
    _scroll.jumpTo(next);
    _pointerContentX += delta;
    if (_moving != null) _previewGroup();
    if (_geometry case final geometry?) {
      _applyDragPointer(geometry);
    }
    return true;
  }

  void _hold(String id) {
    if (_phase == _DragPhase.idle && _holdingId != id) {
      setState(() => _holdingId = id);
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      if (_editing && widget.editor == null) ...{
        const SingleActivator(LogicalKeyboardKey.escape): _editor.finish,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
            _editor.undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true):
            _editor.redo,
      },
    },
    child: Focus(
      focusNode: _focus,
      skipTraversal: true,
      child: LayoutBuilder(
        builder: (context, bounds) =>
            _buildBar(context, bounds.maxHeight >= 40 + barGroupControlsHeight),
      ),
    ),
  );
}
