part of 'bar_pill_reorder.dart';

extension _BarGroupEdit on _BarPillReorderAreaState {
  Widget _groupButtons(int slot, String id, bool movable) {
    const style = ButtonStyle(
      sizeVariant: .small,
      iconButtonWidth: .standard,
      tapTargetSize: .shrinkWrap,
    );
    final index = widget.layout.groups.indexWhere(
      (group) => group.contains(id),
    );
    final centered = widget.layout.center == index;
    final moving = _moving?.srcGroupIndex == index;
    final bottom = widget.bottom;
    return Positioned(
      key: ValueKey('controls-$id'),
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _groupLinks[slot]!,
        showWhenUnlinked: false,
        targetAnchor: bottom ? .topCenter : .bottomCenter,
        followerAnchor: bottom ? .bottomCenter : .topCenter,
        offset: Offset(0, bottom ? -8 : 8),
        child: ExcludeFocus(
          child: Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              IconButton.filled(
                key: ValueKey('center-$id'),
                style: style,
                isSelected: centered,
                onPressed: () => _centerGroup(index),
                icon: Icon(
                  Icons.align_horizontal_center_rounded,
                  size: 20,
                  semanticLabel: l10n.centerThisGroupOnTheBar,
                ),
              ),
              GestureDetector(
                key: ValueKey('move-$id'),
                behavior: .opaque,
                dragStartBehavior: .down,
                onHorizontalDragStart: movable
                    ? (d) => _startGroup(index, d.globalPosition)
                    : null,
                onHorizontalDragUpdate: (d) => _moveGroup(d.globalPosition),
                onHorizontalDragEnd: (_) => _dropGroup(true),
                onHorizontalDragCancel: () => _dropGroup(false),
                child: IconButton.filledTonal(
                  style: style,
                  isSelected: moving,
                  mouseCursor: moving
                      ? SystemMouseCursors.grabbing
                      : movable
                      ? SystemMouseCursors.grab
                      : SystemMouseCursors.basic,
                  onPressed: movable ? () => _dropGroup(false) : null,
                  icon: Icon(
                    Icons.drag_indicator_rounded,
                    size: 20,
                    semanticLabel: l10n.dragToReorderGroups,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  BarReorderGeometry? _groupGeometry(int index) {
    if (!_editing || _moving != null || _phase != _DragPhase.idle) return null;
    final id = widget.layout.groups[index]
        .where((id) => _pillKeys[id]?.currentContext != null)
        .firstOrNull;
    return id == null ? null : _captureGeometry(id);
  }

  void _centerGroup(int index) {
    if (!_editing || _moving != null) return;
    final next = widget.layout.withCenter(
      widget.layout.center == index ? null : index,
    );
    final geometry = _groupGeometry(index);
    if (geometry != null) _settleGroups(geometry, next);
    _commit(next);
  }

  void _startGroup(int index, Offset position) {
    final geometry = _groupGeometry(index);
    if (geometry == null) return;
    _beforeRemoval = null;
    _moving = geometry;
    _destination = index;
    _grabOffsetX =
        _stackBox!.globalToLocal(position).dx - geometry.srcGroup.left;
    _moveGroup(position);
  }

  void _moveGroup(Offset position) {
    if (_moving == null) return;
    _pointerContentX = _stackBox!.globalToLocal(position).dx;
    _pointerViewportX = _pointerContentX - _scroll.offset;
    _previewGroup();
    _ensureTicking();
  }

  void _previewGroup() {
    final geometry = _moving!;
    final source = geometry.srcGroup;
    final left = (_pointerContentX - _grabOffsetX).clamp(
      widget.barPadding,
      math.max(
        widget.barPadding,
        geometry.contentWidth - widget.barPadding - source.width,
      ),
    );
    // A wide group can reach the edge before its center crosses a narrow one.
    final x = _pointerContentX;
    final groups = geometry.visibleGroups;
    final target = groups.where((g) => g != source && g.centerX < x).length;
    _destination = groups[target].groupIndex;
    final next = widget.layout.moveGroup(source.groupIndex, _destination!);
    final positions = geometry.finalPillLefts(
      next,
      availableWidth: widget.availableWidth,
    );
    for (final group in groups) {
      final key = widget.layout.groups[group.groupIndex].first;
      final offset = _groupOffsets.putIfAbsent(
        key,
        () => ReorderSpringValue(0),
      );
      if (group == source) {
        offset.snap(left - group.left);
      } else {
        offset.setTarget(
          positions[group.pills.first.id]! - group.left,
          Springs.expressiveFastSpatial,
          instant: _reduceMotion,
        );
      }
    }
  }

  void _dropGroup(bool accept) {
    final geometry = _moving;
    if (geometry == null) return;
    final next = accept
        ? widget.layout.moveGroup(geometry.srcGroupIndex, _destination!)
        : widget.layout;
    _moving = null;
    _settleGroups(geometry, next);
    _commit(next);
  }

  void _settleGroups(BarReorderGeometry geometry, BarLayout next) {
    final positions = geometry.finalPillLefts(
      next,
      availableWidth: widget.availableWidth,
    );
    for (final group in geometry.visibleGroups) {
      final key = widget.layout.groups[group.groupIndex].first;
      final offset = _groupOffsets.putIfAbsent(
        key,
        () => ReorderSpringValue(0),
      );
      offset.snap(offset.value + group.left - positions[group.pills.first.id]!);
      offset.setTarget(
        0,
        Springs.expressiveDefaultSpatial,
        instant: _reduceMotion,
      );
    }
    _ensureTicking();
  }
}
