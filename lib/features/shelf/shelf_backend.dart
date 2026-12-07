import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:remya_client/remya_client.dart';

import '../../widgets/bar_undo.dart';
import '../settings/bar_preferences.dart';
import '../../src/rust/system_bridge/api.dart' as api;

typedef ShelfItem = api.ShelfItem;

/// Staged files and text; Rust owns the items and their expiry.
class ShelfBackend extends ChangeNotifier {
  ShelfBackend({SettingsClient? settings})
    : _settings = settings ?? SettingsClient();

  final SettingsClient _settings;
  late final _preferences = BarPreferences(client: _settings);
  StreamSubscription<SettingsChange>? _changes;
  StreamSubscription<bool>? _availability;

  static ShelfBackend instance = ShelfBackend();

  static const _recent = MethodChannel('top.remya.bar/recent');

  /// Browsers record a download as recent while they save it.
  static const _recentGrace = 3000;

  StreamSubscription<api.ShelfSnapshot>? _subscription;
  Timer? _retry;
  bool _disposed = false;
  bool _watching = false;
  int? _showRequests;
  api.ShelfSnapshot? _snapshot;

  /// Called when the command line asks for the panel.
  final showRequests = ValueNotifier(0);

  /// A download that just arrived, shown briefly by the pill.
  final arrival = ValueNotifier<ShelfItem?>(null);
  Timer? _arrivalTimer;

  List<ShelfItem> get items => _snapshot?.items ?? const [];
  String get error => _dropError ?? _snapshot?.error ?? '';
  String? _dropError;

  /// Shown in the panel until something is staged.
  void reportDropError(Object error) {
    _dropError = '$error';
    notifyListeners();
  }

  bool get canUndo => _snapshot?.canUndo ?? false;
  int get newCount => items.where((item) => item.isNew).length;

  void start() {
    if (_disposed || _subscription != null) return;
    _recent.setMethodCallHandler((call) async {
      if (call.method == 'changed') await _checkRecent();
    });
    _changes = _settings.changes.listen((change) {
      if (change.topic == barShelfDownloadsSettingId) unawaited(_configure());
    }, onError: (Object _) {});
    _availability = _settings.serviceAvailableChanges.listen((available) {
      if (available) unawaited(_configure());
    }, onError: (Object _) {});
    unawaited(_configure());
    _subscribe();
  }

  Future<void> _configure() async {
    try {
      final enabled = await _preferences.readShelfDownloads();
      if (!_disposed) await api.shelfAutoStage(enabled: enabled);
    } catch (error) {
      debugPrint('Shelf preferences: $error');
    }
  }

  void _subscribe() {
    if (_disposed) return;
    _subscription = api.subscribeShelf().listen(
      update,
      onError: (Object error) => debugPrint('Shelf: $error'),
      onDone: () {
        if (_disposed) return;
        _retry = Timer(const Duration(seconds: 1), _subscribe);
      },
    );
  }

  @protected
  void update(api.ShelfSnapshot next) {
    if (_disposed) return;
    final known = _snapshot?.items.map((item) => item.id).toSet();
    _snapshot = next;
    _dropError = null;
    if (known != null) {
      final arrived = next.items
          .where((item) => item.isNew && !known.contains(item.id))
          .firstOrNull;
      if (arrived != null) {
        _arrivalTimer?.cancel();
        arrival.value = arrived;
        _arrivalTimer = Timer(
          const Duration(seconds: 4),
          () => arrival.value = null,
        );
      }
    }
    notifyListeners();
    final seen = _showRequests;
    _showRequests = next.showRequests;
    if (seen != null && next.showRequests != seen) showRequests.value++;
    _watchRecent(next.items.any((item) => item.autoStaged && !item.used));
  }

  void _watchRecent(bool watch) {
    if (watch == _watching) return;
    _watching = watch;
    unawaited(
      _recent
          .invokeMethod<void>('watch', watch)
          .catchError((Object error) => debugPrint('Shelf recent: $error')),
    );
  }

  /// Marks downloads that another application opened.
  Future<void> _checkRecent() async {
    final pending = [
      for (final item in items)
        if (item.autoStaged && !item.used) item,
    ];
    if (pending.isEmpty) return;
    try {
      final visited = await _recent.invokeListMethod<int>('visited', [
        for (final item in pending) item.path,
      ]);
      if (visited == null || _disposed) return;
      final used = [
        for (final (index, item) in pending.indexed)
          if (visited[index] * 1000 > item.addedMs + _recentGrace) item.id,
      ];
      if (used.isNotEmpty) await markUsed(used);
    } catch (error) {
      debugPrint('Shelf recent: $error');
    }
  }

  Future<void> addFiles(List<String> paths) => api.shelfAddFiles(paths: paths);
  Future<void> addText(String text) => api.shelfAddText(text: text);
  Future<void> paste() => api.shelfPaste();
  Future<void> copy(List<int> ids) => api.shelfCopy(ids: ids);
  Future<void> open(int id) => api.shelfOpen(id: id);

  /// The last removal, offered for undo; see docs/ui/undo.md.
  final removal = BarUndoWindow<int>();

  Future<void> remove(List<int> ids) async {
    await removeItems(ids);
    removal.offer(
      ids.length,
      ids.length == 1 ? 'Item removed' : '${ids.length} items removed',
    );
  }

  @protected
  Future<void> removeItems(List<int> ids) => api.shelfRemove(ids: ids);

  /// Restores the last removal; call after claiming it from [removal].
  Future<void> undo() => api.shelfUndo();
  Future<void> keep(int id, bool keep) => api.shelfKeep(id: id, keep: keep);
  Future<void> markUsed(List<int> ids) => api.shelfUsed(ids: ids);
  Future<void> seen() => api.shelfSeen();
  Future<void> closed() => api.shelfClosed();
  Future<api.ShelfThumbnail> thumbnail(int id) => api.shelfThumbnail(id: id);
  Future<String> text(List<int> ids) => api.shelfText(ids: ids);
  Future<String> textPreview(int id) => api.shelfTextPreview(id: id);

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    unawaited(_changes?.cancel());
    unawaited(_availability?.cancel());
    unawaited(_settings.close());
    _arrivalTimer?.cancel();
    unawaited(_subscription?.cancel());
    showRequests.dispose();
    arrival.dispose();
    removal.dispose();
    super.dispose();
  }
}

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  return '${unit == 0 || value >= 100 ? value.round() : value.toStringAsFixed(1)} ${units[unit]}';
}

String formatAge(int addedMs, DateTime now) {
  final minutes = (now.millisecondsSinceEpoch - addedMs) ~/ 60000;
  if (minutes < 1) return 'now';
  if (minutes < 60) return '$minutes min';
  if (minutes < 48 * 60) return '${minutes ~/ 60} h';
  return '${minutes ~/ (24 * 60)} days';
}
