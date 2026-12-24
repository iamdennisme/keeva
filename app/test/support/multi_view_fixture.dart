import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Object?> dispatchWindowCall(
  WidgetTester tester,
  String method, [
  Map<String, Object?>? arguments,
]) async {
  const codec = StandardMethodCodec();
  Object? reply;
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'keeva/ui',
    codec.encodeMethodCall(MethodCall(method, arguments)),
    (data) => reply = codec.decodeEnvelope(data!),
  );
  return reply;
}
