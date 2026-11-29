import 'dart:async';

import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/remya_ui.dart';

class _FixedCore extends SettingsClient {
  _FixedCore(this.config);

  final FormatsConfig config;

  @override
  Stream<SettingsChange> get changes => const Stream.empty();

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    List<String> arguments = const [],
  ]) async => config.toMap();

  @override
  Future<void> close() async {}
}

/// Formats that do not depend on the test machine's locale.
Future<RemyaFormatsController> fixedFormats([
  FormatsConfig config = const FormatsConfig(timeFormat: '24h'),
]) async {
  final controller = RemyaFormatsController(
    client: _FixedCore(config),
    locale: 'en_US',
  );
  await controller.start();
  return controller;
}
