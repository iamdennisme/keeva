import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/platform/platform_channel.dart';

import 'support/multi_view_fixture.dart';

void main() {
  const methods = MethodChannel('keeva/ui');

  testWidgets('window-scoped forwarding preserves main target and view ID', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(methods, (
      call,
    ) async {
      calls.add(call);
      return call.method == 'openWindow' ? 100 : null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        methods,
        null,
      );
    });
    const main = PlatformChannel();
    final scoped = main.forWindow('autofill');
    await main.closeWindow();
    expect(calls.last.arguments, isNull);
    await scoped.closeWindow();
    await scoped.probeWindowInsets();
    await scoped.startWindowDrag();
    await scoped.performTitlebarDoubleClick();
    await scoped.performWindowControl('maximize');
    await scoped.setWindowPresentation(title: 'Synthetic view');
    for (final call in calls.skip(1)) {
      expect((call.arguments as Map)['windowId'], 'autofill');
    }
    expect((calls[calls.length - 2].arguments as Map)['action'], 'maximize');
  });

  testWidgets('scoped streams filter one shared event subscription', (
    tester,
  ) async {
    late MockStreamHandlerEventSink sink;
    var listens = 0;
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(
        onListen: (_, events) {
          listens++;
          sink = events;
        },
      ),
    );
    const main = PlatformChannel();
    final autofill = main.forWindow('autofill');
    final mainInsets = <WindowInsets>[];
    final autofillInsets = <WindowInsets>[];
    final subscriptions = <StreamSubscription<Object?>>[
      main.windowInsetsChanges().listen(mainInsets.add),
      autofill.windowInsetsChanges().listen(autofillInsets.add),
    ];
    addTearDown(() async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        null,
      );
    });
    await tester.pump();
    expect(listens, 1);
    for (final target in ['main', 'autofill', 'other']) {
      sink.success({
        'event': 'windowInsetsChanged',
        'windowId': target,
        'insets': {'topInset': 30, 'extendsIntoTitlebar': true},
      });
    }
    await tester.pump();
    expect(mainInsets, hasLength(1));
    expect(autofillInsets, hasLength(1));
  });

  testWidgets('close handler routes requestClose and windowWillClose', (
    tester,
  ) async {
    const channel = PlatformChannel(windowId: 'main');
    final routed = <String>[];
    channel.setCloseHandler(
      onRequestClose: (id, scope) async {
        routed.add('request:$id:$scope');
        return true;
      },
      onWindowWillClose: (windowId) async {
        routed.add('willClose:$windowId');
        return true;
      },
    );
    expect(
      await dispatchWindowCall(tester, 'requestClose', {
        'id': 'M',
        'scope': 'window',
      }),
      isTrue,
    );
    expect(
      await dispatchWindowCall(tester, 'windowWillClose', {'windowId': 'main'}),
      isTrue,
    );
    expect(routed, ['request:M:window', 'willClose:main']);
  });
}
