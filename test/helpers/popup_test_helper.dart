import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/popups/bar_popup.dart';

/// Creates a [BarPopup] with a registered mock method handler and automatic teardown.
BarPopup createTestPopup({
  int view = 1,
  List<MethodCall>? calls,
  Future<Object?> Function(MethodCall call)? onCall,
}) {
  final popup = BarPopup.forView(view);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(popup.channel, (call) async {
    calls?.add(call);
    if (onCall != null) return onCall(call);
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(popup.channel, null);
    popup.dispose();
  });
  return popup;
}

/// Sends an incoming [StandardMethodCodec] message to [channel] and checks the reply envelope.
Future<void> dispatchPopupMessage(
  WidgetTester tester,
  MethodChannel channel,
  String method, [
  Object? arguments,
]) async {
  const codec = StandardMethodCodec();
  final reply = await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );
  codec.decodeEnvelope(reply!);
}
