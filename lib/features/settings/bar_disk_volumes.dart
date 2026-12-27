import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/settings_ui.dart';

import '../../l10n/l10n.dart';
import '../resources/resource_style.dart';
import '../system/system_backend.dart';
import 'bar_preference_models.dart';
import 'bar_settings_controller.dart';
import 'bar_settings_tiles.dart';

/// Watched mount points with a picker of the mounted volumes.
class BarDiskVolumes extends StatelessWidget {
  const BarDiskVolumes({
    super.key,
    required this.disks,
    required this.onChanged,
    this.volumes,
  });

  final List<String> disks;
  final ValueChanged<List<String>>? onChanged;

  /// Mounted volumes; tests inject them, the bar reads them from the system.
  final Future<List<MountedVolume>> Function()? volumes;

  @override
  Widget build(BuildContext context) => settingsRows([
    settingTile(
      l10n.watchedVolumes,
      detail: l10n.shownOnTheSystemPillAndCard,
      control: SettingsButton(
        onPressed: onChanged == null || disks.length >= barDiskLimit
            ? null
            : () async {
                final path = await showDialog<String>(
                  context: context,
                  builder: (context) => _VolumePicker(
                    exclude: disks.toSet(),
                    volumes: volumes ?? _mountedVolumes,
                  ),
                );
                if (path != null) onChanged?.call([...disks, path]);
              },
        icon: const Icon(Icons.add_rounded),
        label: l10n.addVolume,
      ),
    ),
    if (disks.isEmpty) settingTile(l10n.noWatchedVolumes),
    for (final (i, path) in disks.indexed)
      settingTile(
        path,
        control: Row(
          mainAxisSize: .min,
          children: [
            if (i > 0)
              IconButton(
                tooltip: l10n.moveUp,
                onPressed: onChanged == null ? null : () => _swap(i - 1),
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            if (i < disks.length - 1)
              IconButton(
                tooltip: l10n.moveDown,
                onPressed: onChanged == null ? null : () => _swap(i),
                icon: const Icon(Icons.arrow_downward_rounded),
              ),
            IconButton(
              tooltip: l10n.remove,
              onPressed: onChanged == null
                  ? null
                  : () => onChanged!([...disks]..removeAt(i)),
              icon: const Icon(Icons.remove_circle_outline_rounded),
            ),
          ],
        ),
      ),
  ]);

  /// Swaps the volume at [i] with the next one; the pill and card follow.
  void _swap(int i) => onChanged!(
    [...disks]
      ..insert(i, disks[i + 1])
      ..removeAt(i + 2),
  );
}

Future<List<MountedVolume>> _mountedVolumes() async {
  await SystemBackend.initialize();
  return mountedVolumes();
}

class _VolumePicker extends StatefulWidget {
  const _VolumePicker({required this.exclude, required this.volumes});

  final Set<String> exclude;
  final Future<List<MountedVolume>> Function() volumes;

  @override
  State<_VolumePicker> createState() => _VolumePickerState();
}

class _VolumePickerState extends State<_VolumePicker> {
  late final _volumes = widget.volumes();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(l10n.addVolume),
    content: SizedBox(
      width: 420,
      height: 360,
      child: FutureBuilder(
        future: _volumes,
        builder: (context, snapshot) {
          if (snapshot.error case final error?) {
            return Row(
              spacing: 8,
              children: [
                const Icon(Icons.error_outline_rounded),
                Expanded(child: Text(barSettingsError(error))),
              ],
            );
          }
          final shown = [
            for (final volume in snapshot.data ?? const <MountedVolume>[])
              if (!widget.exclude.contains(volume.path)) volume,
          ];
          if (snapshot.data == null) {
            return const Align(alignment: .topCenter, child: RemyaLoadingBar());
          }
          if (shown.isEmpty) {
            return Center(child: Text(l10n.noOtherMountedVolumes));
          }
          return ListView.builder(
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final volume = shown[index];
              final size = volume.totalBytes;
              return ListTile(
                leading: const Icon(Icons.storage_rounded),
                title: Text(volume.path),
                subtitle: Text(
                  [
                    volume.device,
                    volume.fsType,
                    if (size != null) resourceBytes(size),
                  ].join('  '),
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
                onTap: () => Navigator.pop(context, volume.path),
              );
            },
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(l10n.cancel),
      ),
    ],
  );
}
