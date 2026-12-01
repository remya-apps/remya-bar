import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'remote_media_artwork.dart';

class MediaArtwork extends StatefulWidget {
  const MediaArtwork({
    super.key,
    required this.url,
    required this.owner,
    required this.styleVariant,
    required this.builder,
  });

  final String url;
  final String owner;
  final DynamicSchemeVariant styleVariant;
  final Widget Function(BuildContext, ImageProvider?, ColorScheme?) builder;

  @override
  State<MediaArtwork> createState() => _MediaArtworkState();
}

class _MediaArtworkState extends State<MediaArtwork> {
  String? _url;
  ImageProvider? _local;
  Brightness? _brightness;
  DynamicSchemeVariant? _variant;
  ImageProvider? _artwork;
  ColorScheme? _scheme;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    remoteMediaArtwork.addListener(_artworkChanged);
  }

  @override
  void dispose() {
    remoteMediaArtwork.removeListener(_artworkChanged);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveArtwork();
  }

  @override
  void didUpdateWidget(MediaArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolveArtwork();
  }

  void _artworkChanged() {
    if (remoteArtworkSource(widget.owner, widget.url) != null) {
      setState(_resolveArtwork);
    }
  }

  void _resolveArtwork() {
    final url = widget.url;
    if (_url != url) {
      _url = url;
      _local = _localArtwork(url);
    }
    final brightness = Theme.of(context).brightness;
    final image =
        _local ??
        remoteMediaArtwork.image(remoteArtworkSource(widget.owner, url));
    if (_artwork == image &&
        _brightness == brightness &&
        _variant == widget.styleVariant) {
      return;
    }
    _variant = widget.styleVariant;
    _brightness = brightness;
    _scheme = null;
    _artwork = image;
    final generation = ++_generation;
    if (image == null) return;
    unawaited(
      ColorScheme.fromImageProvider(
            provider: image,
            brightness: brightness,
            dynamicSchemeVariant: widget.styleVariant,
          )
          .then((scheme) {
            if (mounted && generation == _generation) {
              setState(() => _scheme = scheme);
            }
          })
          .catchError((Object error) {
            // Missing or unsupported cover art retains the owning Settings palette.
            if (mounted && generation == _generation) {
              setState(() => _scheme = null);
            }
          }),
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _artwork, _scheme);
}

ImageProvider? _localArtwork(String source) {
  if (source.isEmpty) return null;
  final uri = Uri.tryParse(source);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  ImageProvider image;
  if (uri.scheme == 'file' &&
      (uri.host.isEmpty || uri.host == 'localhost') &&
      uri.path.startsWith('/') &&
      !uri.hasQuery &&
      !uri.hasFragment) {
    try {
      image = FileImage(File(uri.replace(host: '').toFilePath(windows: false)));
    } on ArgumentError {
      return null;
    }
  } else {
    return null;
  }
  return ResizeImage(image, width: 256, height: 256, policy: .fit);
}
