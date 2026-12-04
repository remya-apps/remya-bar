import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../src/rust/system_bridge/api.dart' as api;

typedef RemoteArtworkSource = ({String owner, String url});

RemoteArtworkSource? remoteArtworkSource(String owner, String url) {
  if (owner.isEmpty || url.length > 8192) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !(uri.isScheme('http') || uri.isScheme('https')) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return (owner: owner, url: uri.removeFragment().toString());
}

final remoteMediaArtwork = RemoteMediaArtwork();

class RemoteMediaArtwork extends ChangeNotifier {
  RemoteMediaArtwork({this.fetch = api.mediaArtwork});

  final Future<Uint8List?> Function({required String url}) fetch;
  final _approved = <String, Object>{};
  final _recent = <RemoteArtworkSource, ImageProvider?>{};
  RemoteArtworkSource? _current;
  bool _loading = false;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _loadCurrent();
  }

  void synchronize(RemoteArtworkSource? current, Set<String> liveOwners) {
    _approved.removeWhere((owner, _) => !liveOwners.contains(owner));
    for (final source in _recent.keys.toList()) {
      if (!liveOwners.contains(source.owner)) _evict(source);
    }
    if (_current == current) return;
    _current = current;
    notifyListeners();
    _loadCurrent();
  }

  bool needsApproval(RemoteArtworkSource? source) =>
      source != null &&
      source == _current &&
      !_approved.containsKey(source.owner);

  void approve(RemoteArtworkSource? source) {
    if (!needsApproval(source)) return;
    _approved[source!.owner] = Object();
    notifyListeners();
    _loadCurrent();
  }

  ImageProvider? image(RemoteArtworkSource? source) => _recent[source];

  void _loadCurrent() {
    final source = _current;
    if (source == null || _loading || !hasListeners) return;
    final approval = _approved[source.owner];
    if (approval == null) return;
    if (_recent.containsKey(source)) {
      _recent[source] = _recent.remove(source);
      return;
    }
    _loading = true;
    unawaited(_load(source, approval));
  }

  Future<void> _load(RemoteArtworkSource source, Object approval) async {
    ImageProvider? image;
    try {
      final bytes = await fetch(url: source.url);
      if (bytes != null && identical(_approved[source.owner], approval)) {
        image = await _checkedImage(bytes);
      }
    } catch (_) {
      // An unavailable image keeps the default artwork and palette.
    }
    _loading = false;
    if (identical(_approved[source.owner], approval)) {
      _recent[source] = image;
      if (_recent.length > 4) _evict(_recent.keys.first);
      if (source == _current) notifyListeners();
    }
    _loadCurrent();
  }

  void _evict(RemoteArtworkSource source) {
    if (_recent.remove(source) case final artwork?) unawaited(artwork.evict());
  }
}

Future<ImageProvider?> _checkedImage(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width * descriptor.height > 4096 * 4096) return null;
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  return ResizeImage(MemoryImage(bytes), width: 256, height: 256, policy: .fit);
}
