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
    srcGroupIndex = found.groupIndex;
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
  late final int srcGroupIndex;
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

    final zoneLeft = List<double>.filled(count, 0);
    final zoneRight = List<double>.filled(count, 0);

    bool gapAllowed(int gapIndex) =>
        canCreateNewGroup ||
        (srcWasSingletonVisible && originalGapIndex == gapIndex);

    // Leading edge before remainingGroups[0].
    final firstLeft = remainingGroups.first.restLeft;
    if (gapAllowed(0)) {
      final leadSpace = firstLeft - barPadding;
      zoneLeft[0] = leadSpace > 24
          ? firstLeft - _maxJoinPad
          : math.max(12.0, firstLeft - 4);
    } else {
      zoneLeft[0] = double.negativeInfinity;
    }

    // Interior gaps between remainingGroups[i - 1] and remainingGroups[i].
    for (var i = 1; i < count; i++) {
      final prevR = remainingGroups[i - 1].restRight;
      final nextL = remainingGroups[i].restLeft;
      final gapW = math.max(0.0, nextL - prevR);
      if (gapAllowed(i)) {
        final pad = math.min(_maxJoinPad, gapW * 0.25);
        zoneRight[i - 1] = prevR + pad;
        zoneLeft[i] = nextL - pad;
      } else {
        final mid = (prevR + nextL) / 2;
        zoneRight[i - 1] = mid;
        zoneLeft[i] = mid;
      }
    }

    // Trailing edge after remainingGroups.last.
    final lastRight = remainingGroups.last.restRight;
    if (gapAllowed(count)) {
      final trailSpace = contentWidth - barPadding - lastRight;
      zoneRight[count - 1] = trailSpace > 24
          ? lastRight + _maxJoinPad
          : math.min(contentWidth - 12.0, lastRight + 4);
    } else {
      zoneRight[count - 1] = double.infinity;
    }

    // Apply light stickiness to the active zone to avoid 1-pixel boundary flicker.
    final prevGroupIndex = switch (previous) {
      BarDropInGroup(:final groupIndex) => remainingGroups.indexWhere(
        (g) => g.groupIndex == groupIndex,
      ),
      BarDropOriginal() when !srcWasSingletonVisible =>
        remainingGroups.indexWhere((g) => g.groupIndex == srcGroupIndex),
      _ => -1,
    };
    final prevGapIndex = switch (previous) {
      BarDropNewGroup(:final gapIndex) => gapIndex,
      BarDropOriginal() when srcWasSingletonVisible => originalGapIndex!,
      _ => -1,
    };

    if (prevGroupIndex >= 0) {
      final leftLimit = prevGroupIndex == 0
          ? 0.0
          : (zoneRight[prevGroupIndex - 1] + zoneLeft[prevGroupIndex]) / 2;
      final rightLimit = prevGroupIndex == count - 1
          ? contentWidth
          : (zoneRight[prevGroupIndex] + zoneLeft[prevGroupIndex + 1]) / 2;
      if (zoneLeft[prevGroupIndex].isFinite) {
        zoneLeft[prevGroupIndex] = math.max(
          leftLimit,
          zoneLeft[prevGroupIndex] - _hysteresis,
        );
      }
      if (zoneRight[prevGroupIndex].isFinite) {
        zoneRight[prevGroupIndex] = math.min(
          rightLimit,
          zoneRight[prevGroupIndex] + _hysteresis,
        );
      }
    } else if (prevGapIndex >= 0) {
      if (prevGapIndex > 0) {
        final prevG = remainingGroups[prevGapIndex - 1];
        zoneRight[prevGapIndex - 1] = math.max(
          prevG.restLeft,
          zoneRight[prevGapIndex - 1] - _hysteresis,
        );
      }
      if (prevGapIndex < count) {
        final nextG = remainingGroups[prevGapIndex];
        zoneLeft[prevGapIndex] = math.min(
          nextG.restRight,
          zoneLeft[prevGapIndex] + _hysteresis,
        );
      }
    }

    for (var i = 0; i < count; i++) {
      if (pointerX < zoneLeft[i]) {
        return _gapTarget(i);
      }
      if (pointerX <= zoneRight[i]) {
        return _slotTarget(remainingGroups[i], pointerX, previous: previous);
      }
    }
    return _gapTarget(count);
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
      final leftBound = newGapIndex == 0
          ? barPadding
          : blocks[newGapIndex - 1].right + groupGap;
      final rightBound = newGapIndex == blocks.length
          ? contentWidth - barPadding
          : blocks[newGapIndex].left - groupGap;
      final availSpace = math.max(0.0, rightBound - leftBound);
      final width = availSpace >= draggedWidth
          ? draggedWidth
          : math.max(_minNewGroupWidth, math.min(draggedWidth, availSpace));
      final maxLeft = rightBound - width;
      final desiredLeft = leftBound <= maxLeft
          ? (pointerX - width / 2).clamp(leftBound, maxLeft)
          : (leftBound + maxLeft) / 2;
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
