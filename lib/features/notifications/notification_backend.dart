import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_bar/features/settings/bar_preferences.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/system_bridge/api.dart' as api;
import '../../widgets/bar_icon_cache.dart';

/// Mirrors the process-wide Rust notification server for the application.
class NotificationBackend extends ChangeNotifier {
  NotificationBackend({SettingsClient? settings})
    : _settings = settings ?? SettingsClient(),
      _ownsSettings = settings == null;

  final SettingsClient _settings;
  final bool _ownsSettings;
  late final _preferences = BarPreferences(client: _settings);
  StreamSubscription<api.NotificationCenter>? _subscription;
  Timer? _retry;
  bool _disposed = false;
  api.NotificationCenter? center;

  /// The manual Do Not Disturb switch; null until Rust applies Core's values.
  bool? get doNotDisturb => center?.doNotDisturb;

  /// Why Do Not Disturb is in effect: null, manual, schedule or fullscreen.
  String? get quietReason => switch (center?.quietReason) {
    null || '' => null,
    final reason => reason,
  };
  bool get clearCritical => center?.clearCritical ?? false;

  bool _toastOnRight = false;
  bool get toastOnRight => _toastOnRight;

  void setToastOnRight(bool value) {
    if (_toastOnRight == value) return;
    _toastOnRight = value;
    notifyListeners();
  }

  int? get quietUntilMinutes => center?.quietUntilMinutes;

  final _fullscreenOutputs = <Object, String>{};
  Future<void> _fullscreenWrites = Future.value();
  Object? _popupHost;
  Object? get popupHost => _popupHost;
  late final _iconBytes = _byteCache('lookupTray');
  late final _imageBytes = _byteCache('lookupPicture');
  late final _iconPaths = BarIconCache<String>(
    lookup: lookupBarIconPaths,
    onChanged: notifyListeners,
    retryOnIdle: true,
  );

  BarIconCache<Uint8List> _byteCache(String method) => .new(
    lookup: (names) => _lookupBytes(method, names),
    onChanged: notifyListeners,
    size: (bytes) => bytes.lengthInBytes,
    refreshAfter: (key) =>
        key.startsWith('/') ? const Duration(seconds: 30) : null,
    retryOnIdle: true,
  );

  late final _appNames = BarIconCache<String>(
    lookup: (keys) async =>
        await barIconChannel.invokeMapMethod<String, String>(
          'lookupNames',
          keys,
        ) ??
        {},
    onChanged: notifyListeners,
  );

  List<api.NotificationSnapshot> get history => [
    ...?center?.notifications.where((item) => !item.transient),
  ];
  List<api.NotificationSnapshot> get popups =>
      [...?center?.notifications.where((item) => item.popup)]
        ..sort((a, b) => b.popupSequence.compareTo(a.popupSequence));
  String? get error =>
      center == null ? l10n.notificationServiceStarting : center!.error;

  void start() {
    if (_disposed || _subscription != null) return;
    _subscribe();
  }

  void _subscribe() {
    if (_disposed) return;
    _subscription = api.subscribeNotifications().listen(
      (next) {
        if (_disposed) return;
        center = next;
        if (!next.notifications.any((item) => item.popup)) _popupHost = null;
        notifyListeners();
        _resolveIcons(next.notifications);
      },
      onError: (Object error) => debugPrint('Notifications: $error'),
      onDone: () {
        if (_disposed) return;
        _retry = Timer(const Duration(seconds: 1), _subscribe);
      },
    );
  }

  Future<void> setDoNotDisturb(bool enabled) async {
    await _preferences.setDoNotDisturb(enabled);
  }

  /// Keeps fullscreen contributions tied to a view's lifetime.
  void setFullscreen(Object owner, String output, bool fullscreen) {
    final previous = _fullscreenOutputs[owner];
    final next = fullscreen ? output : null;
    if (previous == next) return;
    if (previous != null) {
      _fullscreenOutputs.remove(owner);
      if (!_fullscreenOutputs.containsValue(previous)) {
        _writeFullscreen(previous, false);
      }
    }
    if (next != null) {
      if (!_fullscreenOutputs.containsValue(next)) _writeFullscreen(next, true);
      _fullscreenOutputs[owner] = next;
    }
  }

  void _writeFullscreen(String output, bool fullscreen) {
    _fullscreenWrites = _fullscreenWrites
        .then(
          (_) => api.notificationsFullscreen(
            output: output,
            fullscreen: fullscreen,
          ),
        )
        .catchError(
          (Object error) => debugPrint('Notification fullscreen: $error'),
        );
  }

  void releaseOutput(Object owner) {
    if (_fullscreenOutputs[owner] case final output?) {
      setFullscreen(owner, output, false);
    }
    if (_popupHost == owner) {
      _popupHost = null;
      unawaited(
        hover(false).catchError(
          (Object error) => debugPrint('Notification hover reset: $error'),
        ),
      );
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    }
  }

  void claimPopups(Object owner) {
    if (_popupHost == null &&
        center?.notifications.any((item) => item.popup) == true) {
      _popupHost = owner;
    }
  }

  Future<void> dismiss(int id) => api.notificationDismiss(id: id);
  Future<void> clear({int? urgency, String? group}) =>
      api.notificationsClear(urgency: urgency, group: group);
  Future<void> retry() => api.notificationsRetry();
  Future<void> invoke(int id, String action) =>
      api.notificationInvoke(id: id, action: action);
  Future<void> hover(bool hovered) => api.notificationsHover(hovered: hovered);

  /// Resolves app icons and image paths to PNG bytes or files the popup
  /// views can read.
  void _resolveIcons(List<api.NotificationSnapshot> items) {
    final names = <String>{};
    final images = <String>{};
    final entries = <String>{};
    final desktopEntries = <String>{};
    for (final item in items.reversed) {
      final image = _iconName(item.imagePath);
      names.addAll({
        ?_iconName(item.appIcon),
        if (_symbolicIcon(image)) ?image,
      });
      images.addAll({?image});
      if (item.desktopEntry.isNotEmpty) {
        entries.add(item.desktopEntry);
        desktopEntries.add(item.desktopEntry);
      }
    }
    _iconBytes.resolve(names);
    _imageBytes.resolve(images);
    _iconPaths.resolve(entries);
    _appNames.resolve(desktopEntries);
  }

  /// Popup view data; images travel as PNG bytes or raw ARGB.
  Map<String, Object?> toData(api.NotificationSnapshot item) {
    final imageName = _iconName(item.imagePath);
    // A symbolic image is a tinted glyph, not artwork.
    final glyph = _symbolicIcon(imageName);
    final icon = glyph ? imageName : _iconName(item.appIcon);
    final iconBytes = _iconBytes[icon];
    final iconPath = _iconPaths[item.desktopEntry];
    final argb = item.imageArgb.isNotEmpty;
    final png = argb || glyph ? null : _imageBytes[imageName];
    final (width, height) = argb
        ? (item.imageWidth, item.imageHeight)
        : png == null
        ? (0, 0)
        : pngSize(png);
    final isMessage = item.category == 'im' || item.category.startsWith('im.');
    final desktop = '${item.desktopEntry} ${item.appName}'.toLowerCase();
    final avatar =
        isMessage ||
        (width > 0 && width == height && _chatApp.hasMatch(desktop));
    final picture = !avatar && notificationImageIsPicture(width, height);
    // Senders that repeat their application icon as the image have no artwork.
    final hasImage =
        width > 0 &&
        (argb || picture || imageName != icon || iconBytes == null);
    return {
      'id': item.id,
      'appName': _appNames[item.desktopEntry] ?? item.appName,
      'group': item.desktopEntry.isNotEmpty ? item.desktopEntry : item.appName,
      'resident': item.resident,
      'category': item.category,
      'avatar': avatar,
      'picture': picture,
      'summary': item.summary,
      'body': [
        for (final run in item.body)
          {
            'text': run.text,
            'bold': run.bold,
            'italic': run.italic,
            'underline': run.underline,
            'href': run.href,
          },
      ],
      'actions': [
        for (final action in item.actions) [action.key, action.label],
      ],
      'default': item.defaultAction,
      'urgency': item.urgency,
      'received': item.receivedUnixMs,
      'progress': item.progress,
      'icon': iconBytes,
      'iconPath': iconBytes == null ? iconPath : null,
      'iconSymbolic': iconBytes != null
          ? _symbolicIcon(icon)
          : _symbolicIcon(iconPath),
      if (hasImage) ...{
        argb ? 'imageArgb' : 'image': argb ? item.imageArgb : png,
        'imageWidth': width,
        'imageHeight': height,
      },
    };
  }

  @override
  void dispose() {
    _disposed = true;
    for (final output in _fullscreenOutputs.values.toSet()) {
      _writeFullscreen(output, false);
    }
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    _iconBytes.dispose();
    _imageBytes.dispose();
    _iconPaths.dispose();
    _appNames.dispose();
    if (_ownsSettings) unawaited(_settings.close());
    super.dispose();
  }
}

final _chatApp = RegExp(
  r'(^|[. _-])(telegram|discord|slack|signal|element|whatsapp|wechat|teams)([. _-]|$)',
);

bool _symbolicIcon(String? name) =>
    name != null && (name.endsWith('-symbolic') || name.contains('-symbolic.'));

/// Whether an image is content worth a large preview. The specification's image
/// hints mostly carry small artwork, such as site icons and covers.
bool notificationImageIsPicture(int width, int height) {
  final longest = math.max(width, height);
  // Application and web icons go up to 512.
  return longest > 512 ||
      longest >= 256 && longest >= math.min(width, height) * 1.25;
}

/// The size in a PNG header; zero when [bytes] is not a PNG.
(int, int) pngSize(Uint8List bytes) {
  if (bytes.lengthInBytes < 24) return (0, 0);
  final header = ByteData.sublistView(bytes);
  return header.getUint32(0) == 0x89504e47
      ? (header.getUint32(16), header.getUint32(20))
      : (0, 0);
}

Future<Map<String, Uint8List>> _lookupBytes(
  String method,
  List<String> names,
) async {
  final bytes = await barIconChannel.invokeMapMethod<String, Uint8List>(
    method,
    [
      for (final name in names) [name, ''],
    ],
  );
  return {
    for (final name in names)
      if (bytes?['\n$name'] case final icon? when icon.isNotEmpty) name: icon,
  };
}

/// Icon names stay names; paths and file URIs become absolute paths.
String? _iconName(String value) {
  if (value.isEmpty) return null;
  if (value.startsWith('file://')) {
    try {
      return Uri.parse(value).toFilePath();
    } on FormatException {
      return null;
    } on UnsupportedError {
      return null;
    }
  }
  return value.startsWith('/') || !value.contains('/') ? value : null;
}

/// Opens a notification body link; only web and mail links are accepted.
Future<void> openNotificationLink(String href) async {
  final uri = Uri.tryParse(href);
  if (uri == null || !const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
    throw const FormatException('Unsupported notification link');
  }
  await Process.start('xdg-open', [
    uri.toString(),
  ], mode: ProcessStartMode.detached);
}
