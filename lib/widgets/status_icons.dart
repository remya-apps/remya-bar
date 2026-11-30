import 'package:material_ui/material_ui.dart';

/// The icon of a sound output by Core's device `kind`, so headphones and
/// displays are told apart from speakers. Only speakers show a level.
IconData soundOutputIcon(Object? kind, {bool muted = false, num? percent}) =>
    switch (kind) {
      'headphones' ||
      'headset' => muted ? Icons.headset_off_rounded : Icons.headphones_rounded,
      'display' => muted ? Icons.tv_off_rounded : Icons.tv_rounded,
      _ when muted => Icons.volume_off_rounded,
      _ when percent != null && percent < 50 => Icons.volume_down_rounded,
      _ => Icons.volume_up_rounded,
    };

/// The icon of a sound output as a device in a list.
IconData soundDeviceIcon(Object? kind) => switch (kind) {
  'headphones' || 'headset' || 'display' => soundOutputIcon(kind),
  _ => Icons.speaker_rounded,
};

/// Whether Core's network state routes through a wired connection.
bool networkWired(Map network) {
  final devices = switch (network['devices']) {
    final List rows => rows.whereType<Map>().where(
      (row) => row['physical'] == true && row['state'] == 'connected',
    ),
    _ => const <Map>[],
  };
  final primary = devices
      .where((row) => row['uuid'] == network['primary_uuid'])
      .firstOrNull;
  // A VPN or bridge can be primary; its physical carrier decides then.
  return primary == null
      ? devices.any((row) => row['kind'] == 'ethernet')
      : primary['kind'] == 'ethernet';
}
