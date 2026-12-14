part of 'right_sidebar.dart';

/// A tile in the saved layout: large tiles span two of the four columns.
typedef _Tile = ({String id, bool large});

/// What one tile shows and does, whatever its size.
typedef _TileView = ({
  String title,
  IconData icon,
  bool? active,
  String? subtitle,
  VoidCallback? onTap,
  VoidCallback? onDetail,
});

/// Large tiles sit above small ones: two large or five small per row.
const _largeColumns = 2;
const _smallColumns = 5;
const _tileHeight = 64.0;
const _smallTileHeight = 52.0;
const _tileGap = 8.0;

double _cellWidth(double width, int columns) =>
    ((width - (columns - 1) * _tileGap) / columns).floorToDouble();

/// Large tiles first, then small ones, each in their saved order.
List<_Tile> _sections(Iterable<_Tile> tiles) => [
  ...tiles.where((tile) => tile.large),
  ...tiles.where((tile) => !tile.large),
];

/// Drawn filled, which only changes the Material Symbols.
const _tileInfo = <String, (String, IconData)>{
  'internet': ('Internet', Icons.wifi_rounded),
  'bluetooth': ('Bluetooth', Icons.bluetooth_rounded),
  'audio': ('Audio', Icons.headphones_rounded),
  'night-light': ('Night Light', Icons.dark_mode_rounded),
  timeKind: ('Time', Icons.hourglass_bottom_rounded),
  'caffeine': ('Keep awake', Icons.coffee_rounded),
  'record': ('Screen record', Icons.radio_button_checked_rounded),
  'screenshot': ('Screenshot', Icons.crop_free_rounded),
  'picker': ('Color picker', Icons.colorize_rounded),
  'ruler': ('Screen ruler', Icons.straighten_rounded),
  'qr': ('Scan QR code', Icons.qr_code_scanner_rounded),
  'text': ('Copy text', Icons.document_scanner_rounded),
  'dark': ('Dark mode', Icons.contrast_rounded),
  'dnd-quick': ('Do Not Disturb', Icons.do_not_disturb_on_rounded),
  'airplane': ('Airplane mode', Icons.flight_rounded),
  'power-saver': ('Power Saver', Icons.energy_savings_leaf_rounded),
  'clipboard': ('Clipboard', Icons.content_paste_rounded),
  'mic-mute': ('Mic mute', Icons.mic_off_rounded),
  'keyboard': ('On-screen keyboard', Symbols.keyboard_onscreen_rounded),
  'keyboard-lock': ('Keyboard lock', Symbols.keyboard_lock_rounded),
};

const _tileGroups = [
  ('Connectivity', Icons.wifi_rounded, ['internet', 'bluetooth', 'airplane']),
  (
    'Sound and display',
    Icons.tune_rounded,
    ['audio', 'night-light', 'dark', 'mic-mute'],
  ),
  (
    'Capture',
    Icons.screenshot_monitor_rounded,
    ['screenshot', 'record', 'picker', 'ruler', 'qr', 'text'],
  ),
  (
    'Utilities',
    Icons.widgets_rounded,
    [
      timeKind,
      'caffeine',
      'dnd-quick',
      'power-saver',
      'clipboard',
      'keyboard',
      'keyboard-lock',
    ],
  ),
];

/// Tiles that start another application, and the application they need.
const _actionApps = {
  'record': 'Screen Capture',
  'screenshot': 'Screen Capture',
  'picker': 'Screen Capture',
  'ruler': 'Screen Capture',
  'qr': 'Screen Capture',
  'text': 'Screen Capture',
  'clipboard': 'Launcher',
};

List<_Tile> _parseLayout(Object? value) => _sections([
  if (value is List)
    for (final tile in value)
      if (tile case {'id': final String id, 'size': final String size}
          when _tileInfo.containsKey(id))
        (id: id, large: size == 'large'),
]);

List<Map<String, String>> _layoutJson(List<_Tile> tiles) => [
  for (final tile in tiles)
    {'id': tile.id, 'size': tile.large ? 'large' : 'small'},
];

bool _defaultLarge(String id) => sidebarDefaultLayout.any(
  (tile) => tile['id'] == id && tile['size'] == 'large',
);

String _remaining(int until) {
  final left = Duration(
    milliseconds: math.max(0, until - DateTime.now().millisecondsSinceEpoch),
  );
  final seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
  return '${left.inMinutes}:$seconds';
}

extension _Tiles on _RightSidebarState {
  _TileView _tileView(String id) {
    final (title, defaultIcon) = _tileInfo[id]!;
    String onOff(bool? value) => value == null
        ? 'Unavailable'
        : value
        ? 'On'
        : 'Off';
    if (_actionApps[id] case final app?) {
      final available = _map(widget.data['actions'])[id] != false;
      return (
        title: title,
        icon: defaultIcon,
        active: null,
        subtitle: available ? null : 'Needs $app',
        onTap: !available || _busy
            ? null
            : id == 'clipboard'
            ? () => _send('sidebar.clipboard')
            : () => _send('sidebar.capture', target: id),
        onDetail: null,
      );
    }
    switch (id) {
      case 'internet':
        final wifi = _network['wifi_enabled'] == true;
        final primary = _rowsOf<Map>(_network['active'])
            .where((item) => item['uuid'] == _network['primary_uuid'])
            .firstOrNull;
        return (
          title: title,
          icon: networkWired(_network) ? Icons.lan_rounded : defaultIcon,
          active: wifi,
          subtitle:
              primary?['name'] as String? ??
              (_network.isEmpty ? 'Unavailable' : onOff(wifi)),
          onTap:
              _network['writable'] == true &&
                  _network['wifi_hardware_enabled'] == true
              ? () => _send('sidebar.wifi', value: !wifi)
              : null,
          onDetail: () => _view(id),
        );
      case 'bluetooth':
        final on = _adapter?['powered'] == true;
        final connected = _rowsOf<Map>(_bluetooth['devices'])
            .where((item) => item['connected'] == true)
            .length;
        return (
          title: title,
          icon: defaultIcon,
          active: on,
          subtitle: _adapter == null
              ? 'Unavailable'
              : on
              ? '$connected connected'
              : 'Off',
          onTap: _adapter != null && _adapter?['hardware_blocked'] != true
              ? () => _send(
                  'sidebar.bluetooth',
                  value: {'adapter': _adapter!['id'], 'enabled': !on},
                )
              : null,
          onDetail: () => _view(id),
        );
      case 'audio':
        final on =
            _output != null && _map(_output?['preferences'])['muted'] != true;
        return (
          title: title,
          icon: _output == null
              ? defaultIcon
              : soundDeviceIcon(_output?['kind']),
          active: on,
          subtitle: _output?['description'] as String? ?? 'Unavailable',
          onTap: _output == null
              ? null
              : () => _send(
                  'sidebar.output-muted',
                  target: _output!['name'],
                  value: on,
                ),
          onDetail: () => _view(id),
        );
      case 'night-light':
        final on = _night['enabled'] == true;
        return (
          title: title,
          icon: defaultIcon,
          active: on,
          subtitle: _night.isEmpty
              ? 'Unavailable'
              : on
              ? _night['end'] is String
                    ? "Until ${_night['end']}"
                    : "${_night['live_temperature'] ?? _night['temperature']} K"
              : 'Off',
          onTap:
              _night['temperature'] is num &&
                  _night['write_blocked'] == null &&
                  _night['conflict'] != true
              ? () => _send('sidebar.night-light', value: !on)
              : null,
          onDetail: null,
        );
      case timeKind:
        return (
          title: title,
          icon: defaultIcon,
          active: TimeBackend.instance.active,
          subtitle: sidebarTimeLabel(),
          onTap: () => _view(timeKind),
          onDetail: () => _view(timeKind),
        );
      case 'keyboard-lock':
        final until = widget.data['keyboardLock'];
        final locked = until is int;
        return (
          title: title,
          icon: defaultIcon,
          active: locked,
          subtitle: locked ? 'Locked, ${_remaining(until)}' : 'Off',
          onTap: _busy
              ? null
              : () => _send('sidebar.keyboard-lock', value: !locked),
          onDetail: null,
        );
    }
    final input = _input;
    final mode = _map(_map(widget.data['theme'])['theme'])['theme_mode'];
    final awake = _map(widget.data['keep-awake'])['value'];
    final airplane = _map(widget.data['airplane']);
    final profile = _powerSystem['profile'] as String?;
    final saver = profile == 'power-saver';
    final nextProfile = saver ? 'balanced' : 'power-saver';
    final bool? selected = switch (id) {
      'caffeine' when awake is bool => awake,
      'dark' when mode == 'light' || mode == 'dark' => mode == 'dark',
      'dnd-quick' => _dnd,
      'airplane' when airplane['available'] == true =>
        airplane['enabled'] as bool?,
      'power-saver' when profile != null => saver,
      'keyboard' => widget.data['keyboardOpen'] as bool?,
      'mic-mute' => _map(input?['preferences'])['muted'] as bool?,
      _ => null,
    };
    return (
      title: title,
      icon: defaultIcon,
      active: selected,
      subtitle: onOff(selected),
      onTap: switch (id) {
        'caffeine' when selected != null => () => _send(
          'sidebar.keep-awake',
          value: !selected,
        ),
        'dark' when selected != null => () => _send(
          'sidebar.dark',
          value: !selected,
        ),
        'dnd-quick' when selected != null => () => _send(
          'sidebar.dnd',
          value: !selected,
        ),
        'airplane' when selected != null && !_busy => () => _send(
          'sidebar.airplane',
          value: !selected,
        ),
        'power-saver'
            when selected != null &&
                _powerState['conflict'] != true &&
                _rowsOf<String>(_powerSystem['profiles'])
                    .contains(nextProfile) =>
          () => _send('sidebar.profile', value: nextProfile),
        'keyboard' when selected != null && !_busy => () => _send(
          'sidebar.keyboard',
          value: !selected,
        ),
        'mic-mute' when selected != null => () => _send(
          'sidebar.input-muted',
          target: input!['name'],
          value: !selected,
        ),
        _ => null,
      },
      onDetail: null,
    );
  }

  Widget _tile(_Tile tile) {
    final view = _tileView(tile.id);
    final editing = _draft != null;
    final Widget child = tile.large
        ? _LargeTile(
            icon: view.icon,
            title: view.title,
            subtitle: view.subtitle,
            active: view.active == true,
            editing: editing,
            onToggle: editing ? null : view.onTap,
            onDetail: editing ? null : view.onDetail,
          )
        : _SmallTile(
            icon: view.icon,
            // On and Off show in the tile colour; other status is worth a hint.
            title: switch (view.subtitle) {
              null || 'On' || 'Off' => view.title,
              final status => '${view.title} ($status)',
            },
            selected: view.active,
            editing: editing,
            onTap: editing ? null : view.onTap ?? view.onDetail,
            onSecondaryTap: editing ? null : view.onDetail,
          );
    return editing ? _editable(tile, view, child) : child;
  }

  Widget _tileGrid(List<_Tile> tiles) => LayoutBuilder(
    builder: (context, bounds) {
      final large = _cellWidth(bounds.maxWidth, _largeColumns);
      final small = _cellWidth(bounds.maxWidth, _smallColumns);
      Widget section(Iterable<_Tile> tiles, {Widget? end}) => Wrap(
        spacing: _tileGap,
        runSpacing: _tileGap,
        children: [
          for (final tile in tiles)
            SizedBox(
              key: ValueKey(tile.id),
              width: tile.large ? large : small,
              height: tile.large ? _tileHeight : _smallTileHeight,
              child: _tile(tile),
            ),
          ?end,
        ],
      );
      return Column(
        crossAxisAlignment: .start,
        spacing: _tileGap,
        children: [
          if (tiles.any((tile) => tile.large))
            section(tiles.where((tile) => tile.large)),
          section(
            tiles.where((tile) => !tile.large),
            end: _draft == null
                ? null
                : _dropAtEnd(tiles.isEmpty ? bounds.maxWidth : small),
          ),
        ],
      );
    },
  );
}
