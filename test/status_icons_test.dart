import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/sidebar/right_sidebar.dart';
import 'package:remya_bar/widgets/status_icons.dart';

void main() {
  test('the carrier of the primary connection decides wired', () {
    Map network(String? primary, List<(String, String, String)> devices) => {
      'primary_uuid': primary,
      'devices': [
        for (final (kind, state, uuid) in devices)
          {'kind': kind, 'state': state, 'uuid': uuid, 'physical': true},
        {
          'kind': 'bridge',
          'state': 'connected',
          'uuid': 'bridge',
          'physical': false,
        },
      ],
    };
    const wifi = ('wifi', 'connected', 'w');
    const cable = ('ethernet', 'connected', 'e');
    expect(networkWired(network('e', [wifi, cable])), isTrue);
    expect(networkWired(network('w', [wifi, cable])), isFalse);
    // A VPN is primary over the cable.
    expect(networkWired(network('vpn', [cable])), isTrue);
    expect(
      networkWired(network('w', [wifi, ('ethernet', 'unavailable', 'e')])),
      isFalse,
    );
    expect(networkWired(const {}), isFalse);
  });

  testWidgets('pill shows the connection and the output in use', (
    tester,
  ) async {
    Future<List<IconData?>> icons({
      bool? wifi = true,
      bool wired = false,
      String? kind,
      bool muted = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: BarSidebarButton(
              onToggle: (_, _) async {},
              wifi: wifi,
              wired: wired,
              volume: 60,
              muted: muted,
              outputKind: kind,
            ),
          ),
        ),
      );
      return tester
          .widgetList<Icon>(find.byType(Icon))
          .map((i) => i.icon)
          .toList();
    }

    expect(await icons(), [Icons.wifi_rounded, Icons.volume_up_rounded]);
    expect(await icons(wifi: false, wired: true, kind: 'headset'), [
      Icons.lan_rounded,
      Icons.headphones_rounded,
    ]);
    expect(await icons(wifi: false, kind: 'headphones', muted: true), [
      Icons.wifi_off_rounded,
      Icons.headset_off_rounded,
    ]);
    expect((await icons(kind: 'display')).last, Icons.tv_rounded);
    expect((await icons(muted: true)).last, Icons.volume_off_rounded);
  });
}
