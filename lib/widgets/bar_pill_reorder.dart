import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/bar_preference_models.dart';
import 'bar_groups_layout.dart';
import 'bar_pill_reorder_model.dart';
import 'bar_pill_reorder_overlay.dart';
import 'bar_pill_slot.dart';

export 'bar_pill_reorder_overlay.dart' show BarReorderScope;

/// How long a primary press must stay still on a pill before reorder drag
/// mode activates. Shorter than [BarHoverCard]'s 300 ms hover delay.
const barPillReorderHoldDuration = Duration(milliseconds: 250);

enum _DragPhase { idle, dragging, settling }

/// Hosts the horizontal scrollable bar pill groups and supports long-press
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
    this.onReorderStart,
  });

  final BarLayout layout;
  final double availableWidth;
  final bool bottom;
  final Widget? Function(String id) buildPill;
  final double barPadding;
  final bool enabled;
  final ValueChanged<BarLayout>? onLayoutChanged;
  final VoidCallback? onReorderStart;

  @override
  State<BarPillReorderArea> createState() => _BarPillReorderAreaState();
}

class _BarPillReorderAreaState extends State<BarPillReorderArea>
    with SingleTickerProviderStateMixin {
  static const _trayPad = 4.0;
  static const _edgeScrollMargin = 48.0;
  static const _edgeScrollSpeed = 360.0;

  final _scroll = ScrollController();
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
      barPadding: widget.barPadding,
    );
  }

  void _startDrag(String id, LongPressStartDetails details) {
    if (!widget.enabled || _phase != _DragPhase.idle) return;
    final geometry = _captureGeometry(id);
    final stack = _stackBox;
    if (geometry == null || stack == null) return;

    widget.onReorderStart?.call();

    final local = stack.globalToLocal(details.globalPosition);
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
    _chrome.snap(0);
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
    _chrome.setTarget(1, Springs.expressiveFastSpatial, instant: instant);

    setState(() {
      _holdingId = null;
      _phase = _DragPhase.dragging;
      _settledLayout = null;
    });
    if (!instant) _ensureTicking();
  }

  void _updateDrag(LongPressMoveUpdateDetails details) =>
      _updateDragAt(details.globalPosition);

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

    if (instant) {
      setState(() {});
    } else {
      _ensureTicking();
      setState(() {});
    }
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
    if (changed) widget.onLayoutChanged?.call(nextLayout);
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
    _newGroupScale.setTarget(0, Springs.expressiveFastSpatial);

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
    final clampedDt = dt.clamp(0.0, 0.05);

    var active = false;
    if (_phase == _DragPhase.dragging) {
      active |= _stepEdgeAutoScroll(clampedDt);
    }

    active |= _lift.step(clampedDt);
    active |= _chrome.step(clampedDt);
    active |= _dragX.step(clampedDt);
    active |= _dragY.step(clampedDt);
    active |= _placeholderLeft.step(clampedDt);
    active |= _placeholderWidth.step(clampedDt);
    active |= _newGroupScale.step(clampedDt);
    active |= _newGroupLeft.step(clampedDt);
    active |= _newGroupWidth.step(clampedDt);

    for (final s in _pillX.values) {
      active |= s.step(clampedDt);
    }
    for (final s in _trayLeft.values) {
      active |= s.step(clampedDt);
    }
    for (final s in _trayRight.values) {
      active |= s.step(clampedDt);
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
    if (_geometry case final geometry?) {
      _applyDragPointer(geometry);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final layout = _displayLayout;
    final reordering = _phase != _DragPhase.idle;
    final draggedId = _geometry?.draggedId;
    final built = <String, Widget?>{
      for (final group in layout.groups)
        for (final id in group) id: widget.buildPill(id),
    };

    // If the dragged pill disappears mid-drag (e.g. timer finished), cancel.
    if (reordering && draggedId != null && built[draggedId] == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _phase != _DragPhase.idle) _finishToIdle();
      });
    }

    Widget slotWidget(String id, Widget? child, bool leading) {
      final isDragged = reordering && id == draggedId;
      final Widget? slotChild;
      if (child == null) {
        slotChild = null;
      } else if (isDragged) {
        slotChild = SizedBox(
          key: _slotKey(id),
          width: _geometry!.draggedWidth,
          height: 40,
        );
      } else {
        final keyed = KeyedSubtree(key: _pillKey(id), child: child);
        final interactive = reordering ? IgnorePointer(child: keyed) : keyed;
        final dx = reordering && _pillX.containsKey(id)
            ? _pillX[id]!.value - (_layoutBaseX[id] ?? _pillX[id]!.value)
            : 0.0;
        slotChild = KeyedSubtree(
          key: _slotKey(id),
          child: dx == 0
              ? interactive
              : Transform.translate(offset: Offset(dx, 0), child: interactive),
        );
      }

      Widget? content = slotChild;
      if (widget.enabled && content != null) {
        content = BarPillReorderTarget(
          holdDuration: barPillReorderHoldDuration,
          holding: !reordering && _holdingId == id,
          reduceMotion: _reduceMotion,
          onHoldDown: () {
            if (_phase == _DragPhase.idle && _holdingId != id) {
              setState(() => _holdingId = id);
            }
          },
          onStart: (details) => _startDrag(id, details),
          onMoveUpdate: _updateDrag,
          onEnd: _endDrag,
          onCancel: _cancelDrag,
          child: content,
        );
      }

      return BarPillSlot(
        key: ValueKey(id),
        leading: leading,
        animateSpacing: !reordering && !_suppressNextPresenceAnim,
        child: content,
      );
    }

    Widget groupWidget(List<String> ids) {
      final pills = [for (final id in ids) built[id]];
      return TweenAnimationBuilder<double>(
        tween: Tween(end: pills.any((p) => p != null) ? 1 : 0),
        duration: _reduceMotion || reordering || _suppressNextPresenceAnim
            ? Duration.zero
            : BarPillSlot.duration,
        curve: BarPillSlot.curve,
        builder: (context, presence, child) =>
            BarGroupPresence(presence: presence, child: child!),
        child: Row(
          mainAxisSize: .min,
          children: [
            for (final (i, child) in pills.indexed)
              slotWidget(ids[i], child, pills.take(i).any((p) => p != null)),
          ],
        ),
      );
    }

    final draggedPill = reordering && draggedId != null
        ? built[draggedId]
        : null;
    final chromeOpacity = _chrome.value.clamp(0.0, 1.0);
    final lift = _lift.value;

    return BarReorderScope(
      active: reordering,
      draggedId: draggedId,
      child: MouseRegion(
        cursor: _phase == _DragPhase.dragging
            ? SystemMouseCursors.grabbing
            : MouseCursor.defer,
        child: Listener(
          onPointerDown: (event) {
            if (_phase == _DragPhase.dragging &&
                (event.buttons & kSecondaryMouseButton) != 0) {
              _cancelDrag();
            } else if (_phase == _DragPhase.idle &&
                event.buttons == kPrimaryMouseButton) {
              _activePointer = event.pointer;
            }
          },
          onPointerMove: (event) {
            if (_phase == _DragPhase.dragging &&
                event.pointer == _activePointer) {
              _updateDragAt(event.position);
            }
          },
          onPointerUp: (event) {
            if (event.pointer == _activePointer) _endDrag();
          },
          onPointerCancel: (event) {
            if (event.pointer == _activePointer) _cancelDrag();
          },
          onPointerSignal: (event) {
            if (reordering) return;
            final delta = event is PointerScrollEvent
                ? event.scrollDelta.dy
                : 0.0;
            if (delta == 0 ||
                !_scroll.hasClients ||
                _scroll.position.maxScrollExtent == 0) {
              return;
            }
            GestureBinding.instance.pointerSignalResolver.register(event, (_) {
              final position = _scroll.position;
              _scroll.jumpTo(
                (position.pixels + delta).clamp(0.0, position.maxScrollExtent),
              );
            });
          },
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: false),
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: .horizontal,
              physics: reordering ? const NeverScrollableScrollPhysics() : null,
              child: Stack(
                key: _stackKey,
                clipBehavior: .none,
                children: [
                  if (reordering && chromeOpacity > 0.005)
                    Positioned.fill(
                      key: const ValueKey('reorder-backdrop'),
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: chromeOpacity,
                          child: BarReorderBackdrop(
                            preview: _preview,
                            trayLeft: _trayLeft,
                            trayRight: _trayRight,
                            trayPad: _trayPad,
                            bottom: widget.bottom,
                            showPlaceholder:
                                _phase == _DragPhase.dragging &&
                                _hadPlaceholder,
                            placeholderLeft: _placeholderLeft.value,
                            placeholderWidth: _placeholderWidth.value,
                            newGroupScale: _newGroupScale.value,
                            newGroupLeft: _newGroupLeft.value,
                            newGroupWidth: _newGroupWidth.value,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    key: const ValueKey('reorder-groups'),
                    padding: .symmetric(horizontal: widget.barPadding),
                    child: ConstrainedBox(
                      constraints: .new(
                        minWidth: widget.availableWidth,
                        maxHeight: 40,
                      ),
                      child: BarGroupsLayout(
                        center: layout.center,
                        children: [
                          for (final ids in layout.groups) groupWidget(ids),
                        ],
                      ),
                    ),
                  ),
                  if (draggedPill != null && draggedId != null)
                    Positioned(
                      key: const ValueKey('reorder-floating'),
                      left: _dragX.value,
                      top: _dragY.value,
                      height: 40,
                      child: IgnorePointer(
                        child: Center(
                          child: BarLiftedPill(
                            lift: lift,
                            child: KeyedSubtree(
                              key: _pillKey(draggedId),
                              child: draggedPill,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
