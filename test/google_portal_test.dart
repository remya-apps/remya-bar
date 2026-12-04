import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/google/google_links.dart';

class _Portal extends DBusObject {
  _Portal() : super(DBusObjectPath('/org/freedesktop/portal/desktop'));

  String? opened;
  int response = 0;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != 'org.freedesktop.portal.OpenURI' ||
        call.name != 'OpenURI' ||
        call.signature != DBusSignature('ssa{sv}')) {
      return DBusMethodErrorResponse.unknownMethod();
    }
    opened = call.values[1].asString();
    final token = call.values[2]
        .asStringVariantDict()['handle_token']!
        .asString();
    final sender = call.sender!.substring(1).replaceAll('.', '_');
    final handle = DBusObjectPath('${path.value}/request/$sender/$token');
    // A fast portal may finish before its method reply reaches the caller.
    await client!.emitSignal(
      destination: call.sender,
      path: handle,
      interface: 'org.freedesktop.portal.Request',
      name: 'Response',
      values: [DBusUint32(response), DBusDict.stringVariant({})],
    );
    return DBusMethodSuccessResponse([handle]);
  }
}

void main() {
  test('passes a signed link to the portal and handles its response', () async {
    final server = DBusServer();
    final dir = await Directory.systemTemp.createTemp('bar-portal-');
    addTearDown(() => dir.delete(recursive: true));
    addTearDown(server.close);
    final address = await server.listenAddress(DBusAddress.unix(dir: dir));
    final host = DBusClient(address);
    addTearDown(host.close);
    final portal = _Portal();
    await host.registerObject(portal);
    await host.requestName('org.freedesktop.portal.Desktop');
    final uri = Uri.parse('https://meet.example.test/join?signature=a%2Fb');
    await openGoogleBrowser(uri, busAddress: address);
    expect(portal.opened, uri.toString());
    portal.response = 1;
    await openGoogleBrowser(uri, busAddress: address);
    portal.response = 2;
    await expectLater(
      openGoogleBrowser(uri, busAddress: address),
      throwsStateError,
    );
  });
}
