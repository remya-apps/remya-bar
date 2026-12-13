import 'dart:math' as math;
import 'dart:ui' show Size;

import '../hyprland/hyprland_backend.dart';
import '../popups/bar_card_surface.dart';

const workspacePreviewKind = 'workspace-preview';

const previewGap = 12.0;
const _padding = 24.0;
const _maxEdge = 248.0;
const _minWidth = 96.0;
const previewTileLabel = 36.0;

// Leave room for the GTK card margins, Flutter shadow and body padding.
double _gridWidth(HyprlandMonitor output) =>
    (output.width > 0 ? output.width : 1920) -
    16 -
    BarCardSurface.shadowInsets.horizontal -
    2 * _padding;

int previewColumns(int count, HyprlandMonitor output) {
  final preferred = switch (count) {
    <= 3 => math.max(1, count),
    4 => 2,
    5 || 6 || 9 => 3,
    7 || 8 => 4,
    _ => 5,
  };
  final fit = (_gridWidth(output) + previewGap) ~/ (_minWidth + previewGap);
  return fit.clamp(1, preferred);
}

Size previewCell(int count, HyprlandMonitor output) {
  final columns = previewColumns(count, output);
  final rows = math.max(1, (count / columns).ceil());
  final height = output.height > 0 ? output.height : 1080;
  final aspect = height / (output.width > 0 ? output.width : 1920);
  final gridHeight =
      height - 56 - BarCardSurface.shadowInsets.vertical - 2 * _padding;
  final byWidth = (_gridWidth(output) - (columns - 1) * previewGap) / columns;
  final byHeight =
      (gridHeight - (rows - 1) * previewGap) / rows - previewTileLabel;
  // A very short output can letterbox its screens and keep legible labels.
  final maxHeight = byHeight.floorToDouble().clamp(32.0, _maxEdge);
  final width = math
      .min(byWidth, (maxHeight / aspect).clamp(_minWidth, _maxEdge))
      .floorToDouble()
      .clamp(1.0, _maxEdge);
  return Size(
    width,
    math.min(width * aspect, maxHeight).ceilToDouble() + previewTileLabel,
  );
}

/// The card body for [count] workspaces on [output].
Size workspacePreviewSize(int count, HyprlandMonitor output) {
  final cell = previewCell(count, output);
  final columns = previewColumns(count, output);
  final rows = math.max(1, (count / columns).ceil());
  return Size(
    2 * _padding + columns * cell.width + (columns - 1) * previewGap,
    2 * _padding + rows * cell.height + (rows - 1) * previewGap,
  );
}

/// Serialisable card content for the current group of [backend]'s output.
Map<String, Object?> workspacePreviewData(HyprlandBackend backend) {
  final output = backend.output;
  if (output == null) return const {};
  final monitors = {
    for (final monitor in backend.monitors) monitor.name: monitor,
  };
  final workspaces = {
    for (final workspace in backend.allWorkspaces) workspace.address: workspace,
  };
  final count = output.workspaceSlots.length;
  final cell = previewCell(count, output);
  return {
    'cell': [cell.width, cell.height],
    'columns': previewColumns(count, output),
    'workspaces': [
      for (final slot in output.workspaceSlots)
        _tile(
          backend,
          slot,
          monitors[slot.owner] ?? output,
          output,
          workspaces[slot.id.toString()],
        ),
    ],
  };
}

Map<String, Object?> _tile(
  HyprlandBackend backend,
  HyprlandWorkspaceSlot slot,
  HyprlandMonitor owner,
  HyprlandMonitor output,
  HyprlandWorkspace? workspace,
) {
  final other = owner.name != output.name;
  // Tiled windows first so floating ones stay on top.
  final windows = [...?workspace?.windows]
    ..sort((a, b) => (a.floating ? 1 : 0).compareTo(b.floating ? 1 : 0));
  return {
    'id': slot.id,
    'name': slot.name,
    'active': slot.active,
    'urgent': slot.urgent,
    'owner': other ? owner.outputNumber : null,
    'ownerName': owner.name,
    'visible': other && owner.activeWorkspaceAddress == slot.id.toString(),
    'width': owner.width,
    'height': owner.height,
    'scale': owner.scale,
    'windows': [
      for (final window in windows)
        if (window.width > 0 && window.height > 0)
          {
            'address': window.address,
            'stableId': window.stableId,
            'title': window.title,
            'app': window.appId,
            'icon': backend.iconPath(window.appId),
            'x': window.x,
            'y': window.y,
            'width': window.width,
            'height': window.height,
            'floating': window.floating,
          },
    ],
  };
}

/// One window of a [PreviewWorkspace], in logical output pixels.
class PreviewWindow {
  const PreviewWindow({
    required this.address,
    required this.stableId,
    required this.title,
    required this.app,
    required this.icon,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final String address;
  final String stableId;
  final String title;
  final String app;
  final String? icon;
  final int x;
  final int y;
  final int width;
  final int height;

  /// Changes whenever the window's content is likely to have changed.
  String get captureKey => '$stableId $width×$height $title';

  static PreviewWindow? fromData(Object? value) => switch (value) {
    {
      'address': final String address,
      'stableId': final String stableId,
      'title': final String title,
      'app': final String app,
      'x': final int x,
      'y': final int y,
      'width': final int width,
      'height': final int height,
    } =>
      PreviewWindow(
        address: address,
        stableId: stableId,
        title: title,
        app: app,
        icon: value['icon'] as String?,
        x: x,
        y: y,
        width: width,
        height: height,
      ),
    _ => null,
  };
}

class PreviewWorkspace {
  const PreviewWorkspace({
    required this.id,
    required this.name,
    required this.active,
    required this.urgent,
    required this.owner,
    required this.ownerName,
    required this.visible,
    required this.width,
    required this.height,
    required this.scale,
    required this.windows,
  });

  final int id;
  final String name;

  String get label => name == '$id' || id == 0 ? name : '$id $name';

  final bool active;
  final bool urgent;

  /// The owning output's number when it is not the card's output.
  final int? owner;
  final String ownerName;

  /// Shown right now on the owning, other output.
  final bool visible;
  final int width;
  final int height;
  final double scale;
  final List<PreviewWindow> windows;

  static PreviewWorkspace? fromData(Object? value) => switch (value) {
    {
      'id': final int id,
      'name': final String name,
      'active': final bool active,
      'urgent': final bool urgent,
      'ownerName': final String ownerName,
      'visible': final bool visible,
      'width': final int width,
      'height': final int height,
      'scale': final num scale,
      'windows': final List windows,
    } =>
      PreviewWorkspace(
        id: id,
        name: name,
        active: active,
        urgent: urgent,
        owner: value['owner'] as int?,
        ownerName: ownerName,
        visible: visible,
        width: width,
        height: height,
        scale: scale.toDouble(),
        windows: [
          for (final window in windows) ?PreviewWindow.fromData(window),
        ],
      ),
    _ => null,
  };
}
