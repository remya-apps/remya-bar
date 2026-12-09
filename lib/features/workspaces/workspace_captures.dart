import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../hyprland/hyprland_backend.dart';

typedef PreviewCapturer = Future<Uint8List> Function(String id, double scale);

/// Window thumbnails for the workspace preview card.
///
/// Captures run only while a card asks for them, at most [_parallel] at a
/// time, and are reused until the window changes or [_maxAge] passes, so a
/// quick hover-out costs at most the captures already running.
class WorkspaceCaptures {
  WorkspaceCaptures({PreviewCapturer? capture})
    : _capture =
          capture ??
          ((id, scale) => hyprlandWindowPreview(stableId: id, scale: scale));

  static final instance = WorkspaceCaptures();
  static const _parallel = 2;
  static const _maxAge = Duration(seconds: 15);

  final PreviewCapturer _capture;
  final _entries = <String, _Entry>{};
  final _queue = Queue<_Entry>();
  int _running = 0;

  /// The latest thumbnail of [address], refreshed when [key] changes or the
  /// capture is stale. [scale] applies to the window's buffer pixels.
  ValueListenable<Uint8List?> image(
    String address, {
    required String stableId,
    required String key,
    required double scale,
  }) {
    final entry = _entries.putIfAbsent(address, () => _Entry(stableId));
    final stale =
        entry.key != key ||
        entry.at == null ||
        DateTime.now().difference(entry.at!) > _maxAge;
    if (stableId.isNotEmpty && stale && !entry.queued) {
      entry
        ..stableId = stableId
        ..key = key
        ..scale = scale.clamp(.01, 1.0)
        ..queued = true;
      _queue.add(entry);
      _pump();
    }
    return entry.image;
  }

  /// Drops pending captures, and the thumbnails of windows not in [alive].
  void release(Set<String> alive) {
    for (final entry in _queue) {
      entry.queued = false;
    }
    _queue.clear();
    _entries.removeWhere((address, entry) {
      if (alive.contains(address)) return false;
      _evict(entry.image.value);
      return true;
    });
  }

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      final entry = _queue.removeFirst();
      _running++;
      unawaited(_run(entry));
    }
  }

  Future<void> _run(_Entry entry) async {
    try {
      final bytes = await _capture(entry.stableId, entry.scale);
      entry.at = DateTime.now();
      _evict(entry.image.value);
      entry.image.value = bytes;
    } catch (error) {
      // Keep the icon placeholder; retry once the window changes or ages.
      entry.at = DateTime.now();
      debugPrint('Workspace preview: $error');
    } finally {
      entry.queued = false;
      _running--;
      _pump();
    }
  }

  // Decoded thumbnails live in the image cache, keyed by their bytes.
  static void _evict(Uint8List? bytes) {
    if (bytes != null) unawaited(MemoryImage(bytes).evict());
  }
}

class _Entry {
  _Entry(this.stableId);

  String stableId;
  String? key;
  double scale = .1;
  DateTime? at;
  bool queued = false;
  final image = ValueNotifier<Uint8List?>(null);
}
