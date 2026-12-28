import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';
import 'package:remya_bar/widgets/bar_pill_reorder_model.dart';

BarReorderGeometry _geometry({
  required BarLayout layout,
  required String draggedId,
  required List<BarGroupMetrics> visibleGroups,
  double contentWidth = 1200,
}) => BarReorderGeometry(
  initialLayout: layout,
  draggedId: draggedId,
  visibleGroups: visibleGroups,
  contentWidth: contentWidth,
);

void main() {
  group('BarReorderGeometry', () {
    const baseLayout = BarLayout(
      groups: [
        ['notifications', 'resources'],
        ['workspaces', 'clock'],
        ['weather', 'battery', 'sidebar'],
      ],
      center: 1,
    );

    final baseGroups = [
      BarGroupMetrics(
        groupIndex: 0,
        pills: const [
          BarPillMetrics(
            id: 'notifications',
            groupIndex: 0,
            pillIndex: 0,
            left: 24,
            width: 40,
          ),
          BarPillMetrics(
            id: 'resources',
            groupIndex: 0,
            pillIndex: 1,
            left: 72,
            width: 120,
          ),
        ],
      ),
      BarGroupMetrics(
        groupIndex: 1,
        pills: const [
          BarPillMetrics(
            id: 'workspaces',
            groupIndex: 1,
            pillIndex: 0,
            left: 480,
            width: 160,
          ),
          BarPillMetrics(
            id: 'clock',
            groupIndex: 1,
            pillIndex: 1,
            left: 648,
            width: 80,
          ),
        ],
      ),
      BarGroupMetrics(
        groupIndex: 2,
        pills: const [
          BarPillMetrics(
            id: 'weather',
            groupIndex: 2,
            pillIndex: 0,
            left: 960,
            width: 60,
          ),
          BarPillMetrics(
            id: 'battery',
            groupIndex: 2,
            pillIndex: 1,
            left: 1028,
            width: 72,
          ),
          BarPillMetrics(
            id: 'sidebar',
            groupIndex: 2,
            pillIndex: 2,
            left: 1108,
            width: 68,
          ),
        ],
      ),
    ];

    test('reorders within the same group and keeps original slot as no-op', () {
      final geo = _geometry(
        layout: baseLayout,
        draggedId: 'resources',
        visibleGroups: baseGroups,
      );

      expect(geo.resolveTarget(132), const BarDropOriginal());
      expect(geo.applyTarget(const BarDropOriginal()), baseLayout);

      final before = geo.resolveTarget(36);
      expect(
        before,
        const BarDropInGroup(groupIndex: 0, visibleSlot: 0, rawPillIndex: 0),
      );
      final moved = geo.applyTarget(before);
      expect(moved.groups[0], ['resources', 'notifications']);
      expect(moved.center, 1);
    });

    test('moves a pill into another existing group and preserves center', () {
      final geo = _geometry(
        layout: baseLayout,
        draggedId: 'weather',
        visibleGroups: baseGroups,
      );

      final target = geo.resolveTarget(620);
      expect(target, isA<BarDropInGroup>());
      final next = geo.applyTarget(target);
      expect(next.groups[1], ['workspaces', 'weather', 'clock']);
      expect(next.groups[2], ['battery', 'sidebar']);
      expect(next.center, 1);
    });

    test('splits into a new group in interior, leading, and trailing gaps', () {
      final geo = _geometry(
        layout: baseLayout,
        draggedId: 'resources',
        visibleGroups: baseGroups,
      );

      final between = geo.resolveTarget(340);
      expect(between, const BarDropNewGroup(insertGroupIndex: 1, gapIndex: 1));
      final splitMid = geo.applyTarget(between);
      expect(splitMid.groups, [
        ['notifications'],
        ['resources'],
        ['workspaces', 'clock'],
        ['weather', 'battery', 'sidebar'],
      ]);
      expect(splitMid.center, 2);

      final leading = geo.resolveTarget(8);
      expect(leading, const BarDropNewGroup(insertGroupIndex: 0, gapIndex: 0));
      final splitLead = geo.applyTarget(leading);
      expect(splitLead.groups.first, ['resources']);
      expect(splitLead.center, 2);

      final trailing = geo.resolveTarget(1194);
      expect(trailing, const BarDropNewGroup(insertGroupIndex: 3, gapIndex: 3));
      final splitTrail = geo.applyTarget(trailing);
      expect(splitTrail.groups.last, ['resources']);
      expect(splitTrail.center, 1);
    });

    test('left, middle and right remain reachable from either direction', () {
      for (final gap in [0.0, 6.0, 16.0, 288.0]) {
        final geo = _geometry(
          layout: baseLayout,
          draggedId: 'weather',
          visibleGroups: [
            BarGroupMetrics(
              groupIndex: 0,
              pills: [
                for (final pill in baseGroups.first.pills)
                  BarPillMetrics(
                    id: pill.id,
                    groupIndex: 0,
                    pillIndex: pill.pillIndex,
                    left: pill.left + 288 - gap,
                    width: pill.width,
                  ),
              ],
            ),
            ...baseGroups.skip(1),
          ],
        );
        final middle = 480 - gap / 2;
        final step = gap > 0 ? gap / 3 : 1.0;
        final left = geo.resolveTarget(middle - step);
        final right = geo.resolveTarget(middle + step);
        expect(geo.applyTarget(left).groups[0], [
          'notifications',
          'resources',
          'weather',
        ]);
        expect(geo.applyTarget(right).groups[1], [
          'weather',
          'workspaces',
          'clock',
        ]);
        for (final previous in [left, right]) {
          final split = geo.resolveTarget(middle, previous: previous);
          expect(
            split,
            const BarDropNewGroup(insertGroupIndex: 1, gapIndex: 1),
          );
          expect(geo.resolveTarget(middle - step, previous: split), left);
          expect(geo.resolveTarget(middle + step, previous: split), right);
          final preview = geo.previewPositions(split, middle);
          final badge = preview.newGroup!;
          expect((badge.left + badge.right) / 2, middle);
          expect(badge.width, geo.draggedWidth);
          expect(
            preview.groupTrays[0].right + geo.groupGap,
            lessThanOrEqualTo(badge.left),
          );
          expect(
            preview.groupTrays[1].left - geo.groupGap,
            greaterThanOrEqualTo(badge.right),
          );
        }
      }
    });

    test('handles singleton centered group safely', () {
      const singletonLayout = BarLayout(
        groups: [
          ['notifications'],
          ['clock'],
          ['sidebar'],
        ],
        center: 1,
      );
      final groups = [
        BarGroupMetrics(
          groupIndex: 0,
          pills: const [
            BarPillMetrics(
              id: 'notifications',
              groupIndex: 0,
              pillIndex: 0,
              left: 24,
              width: 40,
            ),
          ],
        ),
        BarGroupMetrics(
          groupIndex: 1,
          pills: const [
            BarPillMetrics(
              id: 'clock',
              groupIndex: 1,
              pillIndex: 0,
              left: 560,
              width: 80,
            ),
          ],
        ),
        BarGroupMetrics(
          groupIndex: 2,
          pills: const [
            BarPillMetrics(
              id: 'sidebar',
              groupIndex: 2,
              pillIndex: 0,
              left: 1108,
              width: 68,
            ),
          ],
        ),
      ];
      final geo = _geometry(
        layout: singletonLayout,
        draggedId: 'clock',
        visibleGroups: groups,
      );

      expect(geo.resolveTarget(600), const BarDropOriginal());
      expect(geo.applyTarget(const BarDropOriginal()), singletonLayout);

      final intoRight = geo.resolveTarget(1120);
      expect(intoRight, isA<BarDropInGroup>());
      final merged = geo.applyTarget(intoRight);
      expect(merged.groups, [
        ['notifications'],
        ['clock', 'sidebar'],
      ]);
      expect(merged.center, isNull);

      final afterRight = geo.resolveTarget(1194);
      expect(afterRight, isA<BarDropNewGroup>());
      final movedEnd = geo.applyTarget(afterRight);
      expect(movedEnd.groups, [
        ['notifications'],
        ['sidebar'],
        ['clock'],
      ]);
    });

    test('preserves hidden pills inside groups and hidden groups', () {
      const layoutWithHidden = BarLayout(
        groups: [
          ['media'],
          ['time', 'shelf', 'tray'],
          ['sidebar'],
        ],
      );
      final groups = [
        BarGroupMetrics(
          groupIndex: 1,
          pills: const [
            BarPillMetrics(
              id: 'shelf',
              groupIndex: 1,
              pillIndex: 1,
              left: 100,
              width: 50,
            ),
            BarPillMetrics(
              id: 'tray',
              groupIndex: 1,
              pillIndex: 2,
              left: 158,
              width: 90,
            ),
          ],
        ),
        BarGroupMetrics(
          groupIndex: 2,
          pills: const [
            BarPillMetrics(
              id: 'sidebar',
              groupIndex: 2,
              pillIndex: 0,
              left: 1100,
              width: 76,
            ),
          ],
        ),
      ];
      final geo = _geometry(
        layout: layoutWithHidden,
        draggedId: 'sidebar',
        visibleGroups: groups,
      );

      final target = geo.resolveTarget(105);
      final next = geo.applyTarget(target);
      expect(next.groups, [
        ['media'],
        ['time', 'sidebar', 'shelf', 'tray'],
      ]);
    });

    test('enforces the 10-group schema cap when splitting', () {
      const fullLayout = BarLayout(
        groups: [
          ['notifications', 'window'],
          ['resources'],
          ['media'],
          ['workspaces'],
          ['clock'],
          ['time'],
          ['shelf'],
          ['tray'],
          ['weather'],
          ['sidebar'],
        ],
      );
      final groups = [
        BarGroupMetrics(
          groupIndex: 0,
          pills: const [
            BarPillMetrics(
              id: 'notifications',
              groupIndex: 0,
              pillIndex: 0,
              left: 24,
              width: 40,
            ),
            BarPillMetrics(
              id: 'window',
              groupIndex: 0,
              pillIndex: 1,
              left: 72,
              width: 60,
            ),
          ],
        ),
        BarGroupMetrics(
          groupIndex: 9,
          pills: const [
            BarPillMetrics(
              id: 'sidebar',
              groupIndex: 9,
              pillIndex: 0,
              left: 1100,
              width: 76,
            ),
          ],
        ),
      ];

      final multiGeo = _geometry(
        layout: fullLayout,
        draggedId: 'window',
        visibleGroups: groups,
      );
      expect(multiGeo.canCreateNewGroup, isFalse);
      expect(multiGeo.resolveTarget(500), isNot(isA<BarDropNewGroup>()));
      expect(multiGeo.resolveTarget(8), isNot(isA<BarDropNewGroup>()));

      final singleGeo = _geometry(
        layout: fullLayout,
        draggedId: 'sidebar',
        visibleGroups: groups,
      );
      expect(singleGeo.canCreateNewGroup, isTrue);
      expect(singleGeo.resolveTarget(8), isA<BarDropNewGroup>());
      expect(
        singleGeo.applyTarget(singleGeo.resolveTarget(8)).groups.length,
        10,
      );
    });

    test(
      'previewPositions keeps trays and new-group badge non-overlapping',
      () {
        final geo = _geometry(
          layout: baseLayout,
          draggedId: 'resources',
          visibleGroups: [
            BarGroupMetrics(
              groupIndex: 0,
              pills: const [
                BarPillMetrics(
                  id: 'notifications',
                  groupIndex: 0,
                  pillIndex: 0,
                  left: 24,
                  width: 40,
                ),
                BarPillMetrics(
                  id: 'resources',
                  groupIndex: 0,
                  pillIndex: 1,
                  left: 72,
                  width: 120,
                ),
              ],
            ),
            BarGroupMetrics(
              groupIndex: 1,
              pills: const [
                BarPillMetrics(
                  id: 'workspaces',
                  groupIndex: 1,
                  pillIndex: 0,
                  left: 208,
                  width: 120,
                ),
                BarPillMetrics(
                  id: 'clock',
                  groupIndex: 1,
                  pillIndex: 1,
                  left: 336,
                  width: 80,
                ),
              ],
            ),
            BarGroupMetrics(
              groupIndex: 2,
              pills: const [
                BarPillMetrics(
                  id: 'weather',
                  groupIndex: 2,
                  pillIndex: 0,
                  left: 432,
                  width: 60,
                ),
                BarPillMetrics(
                  id: 'battery',
                  groupIndex: 2,
                  pillIndex: 1,
                  left: 500,
                  width: 72,
                ),
                BarPillMetrics(
                  id: 'sidebar',
                  groupIndex: 2,
                  pillIndex: 2,
                  left: 580,
                  width: 68,
                ),
              ],
            ),
          ],
          contentWidth: 700,
        );

        const target = BarDropNewGroup(insertGroupIndex: 1, gapIndex: 1);
        final preview = geo.previewPositions(target, 200);
        expect(preview.newGroup, isNotNull);
        final ng = preview.newGroup!;
        final leftTray = preview.groupTrays[0];
        final rightTray = preview.groupTrays[1];
        expect(
          ng.left,
          greaterThanOrEqualTo(leftTray.right + geo.groupGap - 0.1),
        );
        expect(
          rightTray.left,
          greaterThanOrEqualTo(ng.right + geo.groupGap - 0.1),
        );
      },
    );
  });
}
