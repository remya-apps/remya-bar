part of 'bar_pill_reorder.dart';

extension _PillReorderView on _BarPillReorderAreaState {
  Widget _buildBar(BuildContext context, bool expanded) {
    final layout = _beforeRemoval ?? _displayLayout;
    final removed = _beforeRemoval == null
        ? const <String>[]
        : widget.layout.hidden;
    final reordering = _phase != _DragPhase.idle;
    final draggedId = _geometry?.draggedId;
    final built = <String, Widget?>{
      for (final group in layout.groups)
        for (final id in group)
          id: removed.contains(id) ? null : widget.buildPill(id),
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
        if (_editing && !reordering) {
          content = BarEditablePill(
            id: id,
            onStart: (position) => _startDrag(id, position),
            onMove: _updateDragAt,
            onRemove: id == 'sidebar'
                ? null
                : () => _commit(widget.layout.hidePill(id)),
            child: content,
          );
        } else {
          content = BarPillReorderTarget(
            holdDuration: barPillReorderHoldDuration,
            holding: !reordering && _holdingId == id,
            reduceMotion: _reduceMotion,
            onHoldDown: () => _hold(id),
            onLongPress: _enterEditing,
            onCancel: _clearHolding,
            child: content,
          );
        }
      }

      return IgnorePointer(
        key: ValueKey(id),
        ignoring: child == null,
        child: BarPillSlot(
          leading: leading,
          animateSpacing: !reordering && !_suppressNextPresenceAnim,
          child: content,
        ),
      );
    }

    final controls = expanded && _editing && widget.enabled && !reordering;
    final visible = [
      if (controls)
        for (final (i, ids) in layout.groups.indexed)
          if (ids.any((id) => built[id] != null)) i,
    ];
    Widget groupWidget(int index, List<String> ids) {
      final pills = [for (final id in ids) built[id]];
      final moving = _moving?.srcGroupIndex == index;
      final dx = ids.isEmpty ? 0.0 : _groupOffsets[ids.first]?.value ?? 0.0;
      return TweenAnimationBuilder<double>(
        tween: Tween(end: pills.any((p) => p != null) ? 1 : 0),
        duration: _reduceMotion || reordering || _suppressNextPresenceAnim
            ? Duration.zero
            : BarPillSlot.duration,
        curve: BarPillSlot.curve,
        builder: (context, presence, child) =>
            BarGroupPresence(presence: presence, lifted: moving, child: child!),
        child: Transform.translate(
          offset: Offset(dx, 0),
          child: CompositedTransformTarget(
            link: _groupLinks.putIfAbsent(index, LayerLink.new),
            child: AnimatedScale(
              scale: moving ? 1.02 : 1,
              duration: _reduceMotion ? Duration.zero : editLiftDuration,
              curve: editLiftCurve,
              child: BarEditGroup(
                visible:
                    _editing &&
                    _phase != _DragPhase.dragging &&
                    pills.any((p) => p != null),
                centered: index == layout.center,
                bottom: widget.bottom,
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    for (final (i, child) in pills.indexed)
                      slotWidget(
                        ids[i],
                        child,
                        pills.take(i).any((p) => p != null),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final draggedPill = reordering && draggedId != null
        ? built[draggedId]
        : null;
    final chromeOpacity = _chrome.value.clamp(0.0, 1.0);
    final lift = _lift.value;

    return BarReorderScope(
      active: _editing || reordering,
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
            if (reordering || _moving != null) return;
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
                children: [
                  Padding(
                    padding: expanded
                        ? EdgeInsets.only(
                            top: widget.bottom ? barGroupControlsHeight : 0,
                            bottom: widget.bottom ? 0 : barGroupControlsHeight,
                          )
                        : EdgeInsets.zero,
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
                                  trayPad: _BarPillReorderAreaState._trayPad,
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
                              gap: _groupGap,
                              center: layout.center,
                              children: [
                                for (final (index, ids)
                                    in layout.groups.indexed)
                                  groupWidget(index, ids),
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
                                child: BarEditLift(
                                  lift: lift,
                                  newGroup:
                                      _phase == _DragPhase.dragging &&
                                      _preview?.newGroup != null,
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
                  if (controls)
                    for (final index in visible)
                      _groupButtons(
                        index,
                        layout.groups[index].firstWhere(
                          (id) => built[id] != null,
                        ),
                        visible.length > 1,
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
