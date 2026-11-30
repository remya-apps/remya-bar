import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tray/tray_icon.dart';

/// The application icon, or the notification's own artwork badged with it.
class NotificationLeading extends StatelessWidget {
  const NotificationLeading({
    super.key,
    required this.data,
    this.background,
    this.size = 40,
    this.appOnly = false,
  });

  final Map data;
  final Color? background;
  final double size;

  /// Ignores artwork and shows the application itself.
  final bool appOnly;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final critical = data['urgency'] == 2;
    final avatar = !appOnly && data['avatar'] == true;
    final artwork =
        !appOnly &&
        data['picture'] != true &&
        NotificationPicture.hasImage(data);
    final bytes = data['icon'];
    final path = data['iconPath'];
    final symbolic = data['iconSymbolic'] == true;
    final hasIcon = bytes is Uint8List || path is String;

    Widget appIcon(double diameter) {
      final glyphMode = symbolic || !hasIcon;
      final glyphSize = diameter * .6;
      final iconSize = glyphMode ? glyphSize : diameter;
      final foreground = critical
          ? colors.onErrorContainer
          : colors.onPrimaryContainer;
      final fallback = Icon(
        critical
            ? Icons.error_outline_rounded
            : Icons.chat_bubble_outline_rounded,
        size: glyphSize,
        color: foreground,
      );
      final icon = bytes is Uint8List
          ? Image.memory(
              bytes,
              width: iconSize,
              height: iconSize,
              fit: glyphMode ? .contain : .cover,
              color: glyphMode ? foreground : null,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
            )
          : path is String
          ? Image.file(
              File(path),
              width: iconSize,
              height: iconSize,
              fit: glyphMode ? .contain : .cover,
              color: glyphMode ? foreground : null,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback;
      return ClipOval(
        child: Container(
          width: diameter,
          height: diameter,
          alignment: .center,
          color: glyphMode
              ? critical
                    ? colors.errorContainer
                    : colors.primaryContainer
              : null,
          child: icon,
        ),
      );
    }

    if (!avatar && !artwork) return appIcon(size);
    final initials = ((data['summary'] as String?) ?? '')
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    final portrait = artwork
        ? NotificationPicture(
            data: data,
            width: size,
            height: size,
            // Only faces are cropped to a circle; artwork keeps its corners.
            radius: size * (avatar ? .5 : .25),
          )
        : Container(
            width: size,
            height: size,
            alignment: .center,
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              shape: .circle,
            ),
            child: Text(
              initials,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colors.onTertiaryContainer,
                fontSize: size * .375,
              ),
            ),
          );
    if (!artwork || !hasIcon || size != 40) return portrait;
    return Stack(
      clipBehavior: .none,
      children: [
        portrait,
        Positioned(
          left: 22,
          top: 22,
          child: Container(
            width: 20,
            height: 20,
            padding: const .all(2),
            decoration: BoxDecoration(
              color: background ?? colors.surfaceContainerHighest,
              shape: .circle,
            ),
            child: appIcon(16),
          ),
        ),
      ],
    );
  }
}

/// A content image at its natural size, scaled down to fit and never cropped.
class NotificationPreview extends StatelessWidget {
  const NotificationPreview({super.key, required this.data});

  static const maxHeight = 152.0;

  final Map data;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final natural =
          Size(
            (data['imageWidth'] as int).toDouble(),
            (data['imageHeight'] as int).toDouble(),
          ) /
          MediaQuery.devicePixelRatioOf(context);
      final size = applyBoxFit(
        .scaleDown,
        natural,
        Size(constraints.maxWidth, maxHeight),
      ).destination;
      return Align(
        alignment: .centerLeft,
        child: NotificationPicture(
          data: data,
          width: size.width,
          height: size.height,
          radius: 16,
        ),
      );
    },
  );
}

/// Artwork cropped to a fixed box.
class NotificationPicture extends StatelessWidget {
  const NotificationPicture({
    super.key,
    required this.data,
    required this.width,
    required this.height,
    required this.radius,
  });

  static bool hasImage(Map data) =>
      data['imageArgb'] is Uint8List || data['image'] is Uint8List;

  final Map data;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = data['image'];
    return ClipRRect(
      borderRadius: .circular(radius),
      child: image is Uint8List
          ? Image.memory(
              image,
              width: width,
              height: height,
              fit: .cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            )
          : TrayIcon(
              data: {
                'argb': data['imageArgb'],
                'width': data['imageWidth'],
                'height': data['imageHeight'],
              },
              size: height,
              width: width,
              fit: .cover,
            ),
    );
  }
}
