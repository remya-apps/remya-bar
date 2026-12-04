import 'dart:async';
import 'dart:math';

import 'package:dbus/dbus.dart';

const _googleAppHosts = {
  'calendar.google.com',
  'chat.google.com',
  'docs.google.com',
  'drive.google.com',
  'mail.google.com',
  'meet.google.com',
  'tasks.google.com',
};

Uri? googleBrowserLink(String? value) =>
    value == null ? null : _safeBrowserLink(Uri.tryParse(value));

Uri? _safeBrowserLink(Uri? uri) =>
    uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty
    ? uri
    : null;

Uri? googleAuthUser(Uri? uri, String? email) {
  final link = _safeBrowserLink(uri);
  if (link == null) return null;
  if (email == null ||
      email.isEmpty ||
      link.port != 443 ||
      !_googleAppHosts.contains(link.host)) {
    return link;
  }
  return link.replace(
    queryParameters: {...link.queryParametersAll, 'authuser': email},
  );
}

Future<void> openGoogleBrowser(Uri? uri, {DBusAddress? busAddress}) async {
  final link = _safeBrowserLink(uri);
  if (link == null) throw StateError('Link unavailable.');
  const portal = 'org.freedesktop.portal.Desktop';
  const desktop = '/org/freedesktop/portal/desktop';
  final bus = busAddress == null
      ? DBusClient.session()
      : DBusClient(busAddress);
  StreamSubscription<DBusSignal>? subscription;
  try {
    // Bind both the call and its response to this portal instance.
    var owner = await bus.getNameOwner(portal);
    if (owner == null) {
      await bus.startServiceByName(portal);
      owner = await bus.getNameOwner(portal);
    }
    if (owner == null) throw StateError('Desktop portal unavailable.');
    final token = 'remya_${Random.secure().nextInt(1 << 32)}';
    final sender = bus.uniqueName.substring(1).replaceAll('.', '_');
    final handle = DBusObjectPath('$desktop/request/$sender/$token');
    final response = Completer<int>();
    subscription =
        DBusSignalStream(
          bus,
          sender: owner,
          path: handle,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
          signature: DBusSignature('ua{sv}'),
        ).listen(
          (signal) {
            if (!response.isCompleted) {
              response.complete(signal.values.first.asUint32());
            }
          },
          onError: (Object error) {
            if (!response.isCompleted) response.completeError(error);
          },
        );
    final request = bus
        .callMethod(
          destination: owner,
          path: DBusObjectPath(desktop),
          interface: 'org.freedesktop.portal.OpenURI',
          name: 'OpenURI',
          values: [
            const DBusString(''),
            DBusString(link.toString()),
            DBusDict.stringVariant({'handle_token': DBusString(token)}),
          ],
          replySignature: DBusSignature('o'),
        )
        .then((reply) {
          if (reply.returnValues.single.asObjectPath() != handle) {
            throw StateError('Unexpected desktop portal request.');
          }
        });
    await Future.wait<void>([
      request,
      response.future.then((code) {
        if (code != 0 && code != 1) {
          throw StateError('Could not open this link.');
        }
      }),
    ], eagerError: true).timeout(const Duration(minutes: 5));
  } finally {
    try {
      await subscription?.cancel();
    } finally {
      await bus.close();
    }
  }
}
