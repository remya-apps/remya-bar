import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/settings/bar_disk_volumes.dart';
import 'package:remya_bar/features/system/system_backend.dart';

void main() {
  testWidgets('volumes are added from the mount list, reordered and removed', (
    tester,
  ) async {
    var disks = ['/'];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => BarDiskVolumes(
              disks: disks,
              onChanged: (next) => setState(() => disks = next),
              volumes: () async => const [
                MountedVolume(path: '/', device: '/dev/sda2', fsType: 'ext4'),
                MountedVolume(
                  path: '/mnt/data',
                  device: '/dev/sdb1',
                  fsType: 'btrfs',
                  totalBytes: 2e12,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add volume'));
    await tester.pumpAndSettle();
    // Already watched volumes are not offered again.
    expect(find.text('/dev/sda2  ext4'), findsNothing);
    expect(find.text('/dev/sdb1  btrfs  2 TB'), findsOneWidget);
    await tester.tap(find.text('/mnt/data'));
    await tester.pumpAndSettle();
    expect(disks, ['/', '/mnt/data']);

    // The first row only moves down and the last only moves up.
    expect(find.byTooltip('Move up'), findsOneWidget);
    await tester.tap(find.byTooltip('Move down'));
    await tester.pumpAndSettle();
    expect(disks, ['/mnt/data', '/']);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(disks, ['/']);
  });
}
