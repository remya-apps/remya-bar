import 'dart:math' as math;

import '../features/settings/bar_preference_models.dart';
import 'bar_groups_layout.dart';
import 'bar_pill_slot.dart';

/// Maximum number of pill groups allowed by `remya-bar.json`.
const barMaxGroups = 10;

/// Measured resting position of one visible pill in bar content coordinates.
class BarPillMetrics {
  const BarPillMetrics({
    required this.id,
    required this.groupIndex,
    required this.pillIndex,
    required this.left,
    required this.width,
  });

  final String id;
  final int groupIndex;
  final int pillIndex;
  final double left;
  final double width;

  double get right => left + width;
  double get centerX => left + width / 2;
}

/// Measured resting span of one visible group on the bar.
class BarGroupMetrics {
  BarGroupMetrics({required this.groupIndex, required this.pills})
    : assert(pills.isNotEmpty),
      left = pills.first.left,
      right = pills.last.right;

  final int groupIndex;
  final List<BarPillMetrics> pills;
  final double left;
  final double right;

  double get width => right - left;
  double get centerX => (left + right) / 2;
}

/// A visible group remaining after lifting the dragged pill out of its group.
class BarRemainingGroup {
  const BarRemainingGroup({
    required this.groupIndex,
    required this.others,
    required this.restLeft,
    required this.restRight,
    required this.isSource,
    required this.wasFlushLeft,
    required this.wasFlushRight,
  });

  final int groupIndex;
  final List<BarPillMetrics> others;
  final double restLeft;
  final double restRight;
  final bool isSource;
  final bool wasFlushLeft;
  final bool wasFlushRight;

  double get centerX => (restLeft + restRight) / 2;
}

/// Where a dragged pill would land on release.
sealed class BarDropTarget {
  const BarDropTarget();
}

/// Dropping back where the pill started leaves [BarLayout] untouched.
final class BarDropOriginal extends BarDropTarget {
  const BarDropOriginal();

  @override
  bool operator ==(Object other) => other is BarDropOriginal;

  @override
  int get hashCode => 0x51a7;
}

/// Inserts the dragged pill into an existing visible group.
final class BarDropInGroup extends BarDropTarget {
  const BarDropInGroup({
    required this.groupIndex,
    required this.visibleSlot,
    required this.rawPillIndex,
  });

  final int groupIndex;
  final int visibleSlot;
  final int rawPillIndex;

  @override
  bool operator ==(Object other) =>
      other is BarDropInGroup &&
      other.groupIndex == groupIndex &&
      other.visibleSlot == visibleSlot &&
      other.rawPillIndex == rawPillIndex;

  @override
  int get hashCode => Object.hash(groupIndex, visibleSlot, rawPillIndex);
}

/// Splits the dragged pill into a brand-new standalone group in a gap.
final class BarDropNewGroup extends BarDropTarget {
  const BarDropNewGroup({
    required this.insertGroupIndex,
    required this.gapIndex,
  });

  /// Group index passed to [BarLayout.insertGroup] (counted before removal).
  final int insertGroupIndex;

  /// Index among the gaps around [BarReorderGeometry.remainingGroups].
  final int gapIndex;

  @override
  bool operator ==(Object other) =>
      other is BarDropNewGroup &&
      other.insertGroupIndex == insertGroupIndex &&
      other.gapIndex == gapIndex;

  @override
  int get hashCode => Object.hash(insertGroupIndex, gapIndex);
}

/// Visual bounds of one group tray during drag preview.
class BarGroupTrayPreview {
  const BarGroupTrayPreview({
    required this.groupIndex,
    required this.left,
    required this.right,
    required this.active,
    required this.centered,
  });

  final int groupIndex;
  final double left;
  final double right;
  final bool active;
  final bool centered;

  double get width => right - left;
}

/// Visual bounds of the "New group" drop capsule in a gap.
class BarNewGroupPreview {
  const BarNewGroupPreview({
    required this.gapIndex,
    required this.left,
    required this.right,
  });

  final int gapIndex;
  final double left;
  final double right;

  double get width => right - left;
}

/// Complete visual target layout for one drag frame.
class BarReorderPreview {
  const BarReorderPreview({
    required this.pillLefts,
    required this.groupTrays,
    this.placeholderLeft,
    this.placeholderWidth,
    this.newGroup,
  });

  /// Target X (in content coordinates) for every non-dragged visible pill.
  final Map<String, double> pillLefts;

  /// Group trays to draw behind pills.
  final List<BarGroupTrayPreview> groupTrays;

  /// Placeholder slot X and width when targeting an existing group (or
  /// original singleton group).
  final double? placeholderLeft;
  final double? placeholderWidth;

  /// New-group drop capsule when splitting into a new group.
  final BarNewGroupPreview? newGroup;
}

/// Pure hit-testing, layout-mutation, and drag-preview geometry for bar pill
/// reordering.
///
/// Hit-test zones are computed from the resting layout snapshot captured at
/// drag start so visual animations never push targets out from under the
/// pointer.
class BarReorderGeometry {
  BarReorderGeometry({
    required this.initialLayout,
    required this.draggedId,
    required this.visibleGroups,
    required this.contentWidth,
    this.barPadding = 24,
    this.pillGap = BarPillSlot.gap,
    this.groupGap = 16,
  }) {
    BarPillMetrics? found;
    var foundVisibleIndex = 0;
    BarGroupMetrics? foundGroup;
    for (final group in visibleGroups) {
      for (var i = 0; i < group.pills.length; i++) {
        if (group.pills[i].id == draggedId) {
          found = group.pills[i];
          foundVisibleIndex = i;
          foundGroup = group;
          break;
        }
      }
      if (found != null) break;
    }
    if (found == null || foundGroup == null) {
      throw ArgumentError.value(draggedId, 'draggedId', 'Not in visibleGroups');
    }
    draggedPill = found;
    srcGroup = foundGroup;
    srcPillIndex = found.pillIndex;
    originalVisibleSlot = foundVisibleIndex;
    srcWasSingletonVisible = foundGroup.pills.length == 1;
    srcWasSingleton = initialLayout.groups[srcGroupIndex].length == 1;
    canCreateNewGroup =
        initialLayout.groups.length < barMaxGroups || srcWasSingleton;

    final remaining = <BarRemainingGroup>[];
    for (final group in visibleGroups) {
      final others = [
        for (final pill in group.pills)
          if (pill.id != draggedId) pill,
      ];
      if (others.isEmpty) continue;
      remaining.add(
        BarRemainingGroup(
          groupIndex: group.groupIndex,
          others: others,
          restLeft: group.left,
          restRight: group.right,
          isSource: group.groupIndex == srcGroupIndex,
          wasFlushLeft:
              group.groupIndex == visibleGroups.first.groupIndex &&
              group.left <= barPadding + 1,
          wasFlushRight:
              group.groupIndex == visibleGroups.last.groupIndex &&
              group.right >= contentWidth - barPadding - 1,
        ),
      );
    }
    remainingGroups = List.unmodifiable(remaining);
    if (srcWasSingletonVisible) {
      final next = remainingGroups.indexWhere(
        (g) => g.groupIndex > srcGroupIndex,
      );
      originalGapIndex = next < 0 ? remainingGroups.length : next;
    } else {
      originalGapIndex = null;
    }
  }

  static const _hysteresis = 4.0;
  static const _maxJoinPad = 18.0;
  static const _minNewGroupWidth = 44.0;

  final BarLayout initialLayout;
  final String draggedId;
  final List<BarGroupMetrics> visibleGroups;
  final double contentWidth;
  final double barPadding;
  final double pillGap;
  final double groupGap;

  late final BarPillMetrics draggedPill;
  late final BarGroupMetrics srcGroup;
  int get srcGroupIndex => srcGroup.groupIndex;
  late final int srcPillIndex;
  late final int originalVisibleSlot;
  late final bool srcWasSingletonVisible;
  late final bool srcWasSingleton;
  late final bool canCreateNewGroup;
  late final List<BarRemainingGroup> remainingGroups;
  late final int? originalGapIndex;

  double get draggedWidth => draggedPill.width;

  /// Resolves the drop target for a pointer at [pointerX] (in content
  /// coordinates), applying light hysteresis against [previous].
  BarDropTarget resolveTarget(double pointerX, {BarDropTarget? previous}) {
    final count = remainingGroups.length;
    if (count == 0) return const BarDropOriginal();

    final previousGroup = switch (previous) {
      BarDropInGroup(:final groupIndex) => groupIndex,
      BarDropOriginal() when !srcWasSingletonVisible => srcGroupIndex,
      _ => null,
    };
    final previousGap = switch (previous) {
      BarDropNewGroup(:final gapIndex) => gapIndex,
      BarDropOriginal() when srcWasSingletonVisible => originalGapIndex,
      _ => null,
    };

    bool gapAllowed(int index) =>
        canCreateNewGroup || index == originalGapIndex;

    double joinPadding(
      BarRemainingGroup group,
      int gap,
      double pad,
      double sticky,
    ) {
      if (previousGap == gap) return pad - sticky;
      if (previousGroup == group.groupIndex) return pad + sticky;
      return pad;
    }

    final first = remainingGroups.first;
    if (gapAllowed(0)) {
      final pad = first.restLeft - barPadding > 24 ? _maxJoinPad : 4.0;
      if (pointerX < first.restLeft - joinPadding(first, 0, pad, _hysteresis)) {
        return _gapTarget(0);
      }
    }

    for (var i = 1; i < count; i++) {
      final left = remainingGroups[i - 1];
      final right = remainingGroups[i];
      final gap = right.restLeft - left.restRight;
      if (!gapAllowed(i)) {
        if (pointerX <= left.restRight + gap / 2) {
          return _slotTarget(left, pointerX, previous: previous);
        }
        continue;
      }

      // Reserve the middle third for splitting. A fixed 4 px of stickiness
      // can swallow the midpoint of a narrow gap when approaching either way.
      final halfZone = math.max(0.5, gap / 6);
      final sticky = math.min(_hysteresis, halfZone / 2);
      // Keep wide empty stretches available for a new group.
      final pad = math.min(96.0, gap / 2 - halfZone);
      var end = left.restRight + joinPadding(left, i, pad, sticky);
      var start = right.restLeft - joinPadding(right, i, pad, sticky);
      // A lifted singleton may be off-center in the combined gap.
      if (i == originalGapIndex) {
        end = math.min(end, draggedPill.left);
        start = math.max(start, draggedPill.right);
      }
      if (pointerX <= end) {
        return _slotTarget(left, pointerX, previous: previous);
      }
      if (pointerX < start) return _gapTarget(i);
    }

    final last = remainingGroups.last;
    if (gapAllowed(count)) {
      final pad = contentWidth - barPadding - last.restRight > 24
          ? _maxJoinPad
          : 4.0;
      if (pointerX >
          last.restRight + joinPadding(last, count, pad, _hysteresis)) {
        return _gapTarget(count);
      }
    }
    return _slotTarget(last, pointerX, previous: previous);
  }

  BarDropTarget _gapTarget(int gapIndex) {
    if (srcWasSingletonVisible && gapIndex == originalGapIndex) {
      return const BarDropOriginal();
    }
    final insertGroupIndex = gapIndex == 0
        ? 0
        : remainingGroups[gapIndex - 1].groupIndex + 1;
    return BarDropNewGroup(
      insertGroupIndex: insertGroupIndex,
      gapIndex: gapIndex,
    );
  }

  BarDropTarget _slotTarget(
    BarRemainingGroup group,
    double pointerX, {
    BarDropTarget? previous,
  }) {
    final others = group.others;
    final previousSlot = switch (previous) {
      BarDropInGroup(:final groupIndex, :final visibleSlot)
          when groupIndex == group.groupIndex =>
        visibleSlot,
      BarDropOriginal() when group.isSource && !srcWasSingletonVisible =>
        originalVisibleSlot,
      _ => null,
    };

    var bestSlot = 0;
    if (group.isSource) {
      // Source group's resting span already includes draggedWidth, so nearest
      // placeholder center is exact and oscillation-free for any pill widths.
      final centers = <double>[];
      var x = group.restLeft;
      for (var s = 0; s <= others.length; s++) {
        centers.add(x + draggedWidth / 2);
        if (s < others.length) x += others[s].width + pillGap;
      }
      var bestCost = double.infinity;
      for (var s = 0; s < centers.length; s++) {
        var cost = (pointerX - centers[s]).abs();
        if (s == previousSlot) cost -= _hysteresis;
        if (cost < bestCost) {
          bestCost = cost;
          bestSlot = s;
        }
      }
    } else {
      // Non-source groups split cleanly at each resting pill's center.
      bestSlot = others.length;
      for (var i = 0; i < others.length; i++) {
        var split = others[i].centerX;
        if (previousSlot == i) {
          split += _hysteresis;
        } else if (previousSlot == i + 1) {
          split -= _hysteresis;
        }
        if (pointerX < split) {
          bestSlot = i;
          break;
        }
      }
    }

    if (group.isSource && bestSlot == originalVisibleSlot) {
      return const BarDropOriginal();
    }
    final rawIndex = bestSlot < others.length
        ? others[bestSlot].pillIndex
        : others.last.pillIndex + 1;
    return BarDropInGroup(
      groupIndex: group.groupIndex,
      visibleSlot: bestSlot,
      rawPillIndex: rawIndex,
    );
  }

  /// Applies [target] to [initialLayout], producing the exact layout Settings
  /// would save for the equivalent drag.
  BarLayout applyTarget(BarDropTarget target) => switch (target) {
    BarDropOriginal() => initialLayout,
    BarDropInGroup(:final groupIndex, :final rawPillIndex) =>
      initialLayout.movePill(
        draggedId,
        groupIndex,
        groupIndex == srcGroupIndex && srcPillIndex < rawPillIndex
            ? rawPillIndex - 1
            : rawPillIndex,
      ),
    BarDropNewGroup(:final insertGroupIndex) => initialLayout.insertGroup(
      draggedId,
      insertGroupIndex,
    ),
  };

  /// Computes target visual coordinates for all remaining pills, group trays,
  /// placeholder slot, and optional new-group badge for [target].
  BarReorderPreview previewPositions(BarDropTarget target, double pointerX) {
    final blocks = <_Block>[];
    final activeGroupIndex = switch (target) {
      BarDropInGroup(:final groupIndex) => groupIndex,
      BarDropOriginal() when !srcWasSingletonVisible => srcGroupIndex,
      _ => null,
    };
    final activeSlot = switch (target) {
      BarDropInGroup(:final visibleSlot) => visibleSlot,
      BarDropOriginal() when !srcWasSingletonVisible => originalVisibleSlot,
      _ => null,
    };
    final newGapIndex = switch (target) {
      BarDropNewGroup(:final gapIndex) => gapIndex,
      _ => null,
    };
    final singletonOriginal =
        srcWasSingletonVisible && target is BarDropOriginal;

    // Centered group stays centered unless its sole pill moved out.
    final int? centeredGroup =
        initialLayout.center == srcGroupIndex &&
            srcWasSingleton &&
            target is! BarDropOriginal
        ? null
        : initialLayout.center;

    // Build blocks for remaining groups.
    for (final group in remainingGroups) {
      final hasDragged = group.groupIndex == activeGroupIndex;
      final width = _groupWidth(group.others, includeDragged: hasDragged);
      final desiredLeft = group.wasFlushLeft
          ? group.restLeft
          : group.wasFlushRight
          ? group.restRight - width
          : group.centerX - width / 2;
      blocks.add(
        _Block(
          kind: _BlockKind.group,
          group: group,
          width: width,
          left: desiredLeft,
        ),
      );
    }

    // Insert either the singleton original tray or the new-group badge block.
    if (singletonOriginal) {
      blocks.insert(
        originalGapIndex!,
        _Block(
          kind: _BlockKind.singletonOriginal,
          width: draggedWidth,
          left: draggedPill.left,
        ),
      );
    } else if (newGapIndex != null) {
      final width = math.max(_minNewGroupWidth, draggedWidth);
      final desiredLeft = pointerX - width / 2;
      // Make room on both sides of the pointer before enforcing bar bounds.
      var edge = desiredLeft - groupGap;
      for (var i = newGapIndex - 1; i >= 0; i--) {
        final block = blocks[i];
        if (block.right <= edge) break;
        block.left = edge - block.width;
        edge = block.left - groupGap;
      }
      blocks.insert(
        newGapIndex,
        _Block(
          kind: _BlockKind.newGroup,
          gapIndex: newGapIndex,
          width: width,
          left: desiredLeft,
        ),
      );
    }

    _resolveCollisions(blocks);

    final pillLefts = <String, double>{};
    final groupTrays = <BarGroupTrayPreview>[];
    double? placeholderLeft;
    double? placeholderWidth;
    BarNewGroupPreview? newGroup;

    for (final block in blocks) {
      switch (block.kind) {
        case _BlockKind.group:
          final group = block.group!;
          final active = group.groupIndex == activeGroupIndex;
          groupTrays.add(
            BarGroupTrayPreview(
              groupIndex: group.groupIndex,
              left: block.left,
              right: block.right,
              active: active,
              centered: group.groupIndex == centeredGroup,
            ),
          );
          var x = block.left;
          for (var i = 0; i <= group.others.length; i++) {
            if (active && i == activeSlot) {
              placeholderLeft = x;
              placeholderWidth = draggedWidth;
              x += draggedWidth + pillGap;
            }
            if (i < group.others.length) {
              final pill = group.others[i];
              pillLefts[pill.id] = x;
              x += pill.width + pillGap;
            }
          }
        case _BlockKind.singletonOriginal:
          groupTrays.add(
            BarGroupTrayPreview(
              groupIndex: srcGroupIndex,
              left: block.left,
              right: block.right,
              active: true,
              centered: srcGroupIndex == centeredGroup,
            ),
          );
          placeholderLeft = block.left;
          placeholderWidth = block.width;
        case _BlockKind.newGroup:
          newGroup = BarNewGroupPreview(
            gapIndex: block.gapIndex!,
            left: block.left,
            right: block.right,
          );
      }
    }

    return BarReorderPreview(
      pillLefts: pillLefts,
      groupTrays: groupTrays,
      placeholderLeft: placeholderLeft,
      placeholderWidth: placeholderWidth,
      newGroup: newGroup,
    );
  }

  /// Predicts exact final pill X positions (in content coordinates) after
  /// committing [nextLayout], using the shared [layoutBarGroups] algorithm.
  Map<String, double> finalPillLefts(
    BarLayout nextLayout, {
    required double availableWidth,
  }) {
    final widthById = <String, double>{
      for (final group in visibleGroups)
        for (final pill in group.pills) pill.id: pill.width,
    };
    final groupWidths = <double>[];
    final groupPresence = <double>[];
    final visibleIdsPerGroup = <List<String>>[];
    for (final group in nextLayout.groups) {
      final visible = [
        for (final id in group)
          if (widthById.containsKey(id)) id,
      ];
      visibleIdsPerGroup.add(visible);
      if (visible.isEmpty) {
        groupWidths.add(0);
        groupPresence.add(0);
      } else {
        final w =
            visible.fold(0.0, (sum, id) => sum + widthById[id]!) +
            pillGap * (visible.length - 1);
        groupWidths.add(w);
        groupPresence.add(1);
      }
    }
    final laid = layoutBarGroups(
      widths: groupWidths,
      presence: groupPresence,
      available: availableWidth,
      center: nextLayout.center,
      gap: groupGap,
    );
    final result = <String, double>{};
    for (var g = 0; g < visibleIdsPerGroup.length; g++) {
      var x = barPadding + laid.offsets[g];
      for (final id in visibleIdsPerGroup[g]) {
        result[id] = x;
        x += widthById[id]! + pillGap;
      }
    }
    return result;
  }

  double _groupWidth(
    List<BarPillMetrics> others, {
    required bool includeDragged,
  }) {
    final count = others.length + (includeDragged ? 1 : 0);
    if (count == 0) return 0;
    return others.fold(0.0, (sum, pill) => sum + pill.width) +
        (includeDragged ? draggedWidth : 0) +
        pillGap * (count - 1);
  }

  void _resolveCollisions(List<_Block> blocks) {
    if (blocks.isEmpty) return;
    final minX = barPadding;
    final maxX = contentWidth - barPadding;

    // Pass 1: push right to enforce left edge and minimum inter-group gap.
    if (blocks.first.left < minX) blocks.first.left = minX;
    for (var i = 1; i < blocks.length; i++) {
      final minLeft = blocks[i - 1].right + groupGap;
      if (blocks[i].left < minLeft) blocks[i].left = minLeft;
    }

    // Pass 2: pull left to stay within the right edge if it fits.
    if (blocks.last.right > maxX) {
      blocks.last.left = maxX - blocks.last.width;
    }
    for (var i = blocks.length - 2; i >= 0; i--) {
      final maxRight = blocks[i + 1].left - groupGap;
      if (blocks[i].right > maxRight) {
        blocks[i].left = maxRight - blocks[i].width;
      }
    }

    // Pass 3: if total width overflows viewport, anchor at minX so it scrolls.
    if (blocks.first.left < minX) {
      blocks.first.left = minX;
      for (var i = 1; i < blocks.length; i++) {
        final minLeft = blocks[i - 1].right + groupGap;
        if (blocks[i].left < minLeft) blocks[i].left = minLeft;
      }
    }
  }
}

enum _BlockKind { group, singletonOriginal, newGroup }

class _Block {
  _Block({
    required this.kind,
    required this.width,
    required this.left,
    this.group,
    this.gapIndex,
  });

  final _BlockKind kind;
  final BarRemainingGroup? group;
  final int? gapIndex;
  final double width;
  double left;

  double get right => left + width;
}
