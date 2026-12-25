import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/window_presentation.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ThemeMode;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const uiChannel = MethodChannel('keeva/ui');
  const uiEvents = EventChannel('keeva/ui/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(uiChannel, null);
    messenger.setMockStreamHandler(uiEvents, null);
  });

  group('keeva/ui method channel', () {
    test(
      'invokes all 9 Dart-to-Native methods with expected arguments',
      () async {
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(uiChannel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'windowInsets' => {
              'topInset': 28.0,
              'extendsIntoTitlebar': true,
              'isMaximized': false,
              'controlRects': [
                {'x': 12.0, 'y': 6.0, 'width': 54.0, 'height': 16.0},
              ],
            },
            _ => null,
          };
        });

        const main = PlatformChannel();

        await main.closeWindow();
        await main.activateWindow();
        final insets = await main.probeWindowInsets();
        expect(insets?.topInset, 28.0);
        expect(insets?.extendsIntoTitlebar, isTrue);
        expect(insets?.controlRects, [const Rect.fromLTWH(12, 6, 54, 16)]);
        await main.startWindowDrag();
        await main.performTitlebarDoubleClick();
        await main.performWindowControl('maximize');
        await main.setSecureInputActive(true);
        await main.setMenuItems(
          {'save': true, 'lock': false},
          references: {'save': 'ref-save'},
          visibility: {'lock': false},
        );
        await main.setWindowPresentation(
          title: 'Keeva',
          initialWidth: 1120,
          initialHeight: 720,
          minWidth: 720,
          minHeight: 540,
          backgroundArgb: 0xFF112233,
        );

        expect(calls.map((c) => c.method).toList(), [
          'closeWindow',
          'activateWindow',
          'windowInsets',
          'startWindowDrag',
          'performTitlebarDoubleClick',
          'performWindowControl',
          'setSecureInputActive',
          'setMenuItems',
          'setWindowPresentation',
        ]);
        expect(calls[0].arguments, isNull);
        expect(calls[2].arguments, isNull);
        expect(calls[5].arguments, {'action': 'maximize'});
        expect(calls[6].arguments, {'active': true});
        expect(calls[7].arguments, {
          'items': [
            {
              'id': 'save',
              'enabled': true,
              'visible': true,
              'reference': 'ref-save',
            },
            {'id': 'lock', 'enabled': false, 'visible': false},
          ],
        });
      },
    );

    test('dispatches requestClose and windowWillClose from native', () async {
      final seen = <String>[];
      const PlatformChannel(windowId: 'main').setCloseHandler(
        onRequestClose: (id, scope) async {
          seen.add('request:$id:$scope');
          return scope == 'window';
        },
        onWindowWillClose: (windowId) async {
          seen.add('willClose:$windowId');
          return true;
        },
      );

      const codec = StandardMethodCodec();
      Future<Object?> send(String method, Object? args) async {
        Object? result;
        await messenger.handlePlatformMessage(
          'keeva/ui',
          codec.encodeMethodCall(MethodCall(method, args)),
          (data) => result = codec.decodeEnvelope(data!),
        );
        return result;
      }

      expect(
        await send('requestClose', {'id': 'req-1', 'scope': 'window'}),
        isTrue,
      );
      expect(
        await send('requestClose', {'id': 'req-2', 'scope': 'process'}),
        isFalse,
      );
      expect(await send('windowWillClose', {'windowId': 'main'}), isTrue);
      expect(seen, [
        'request:req-1:window',
        'request:req-2:process',
        'willClose:main',
      ]);
    });

    test('throws MissingPluginException for unknown native method', () async {
      const PlatformChannel().setCloseHandler();
      const codec = StandardMethodCodec();
      ByteData? response;
      await messenger.handlePlatformMessage(
        'keeva/ui',
        codec.encodeMethodCall(const MethodCall('unknownMethod')),
        (data) => response = data,
      );
      expect(response, isNull);
    });
  });

  group('keeva/ui/events stream', () {
    test(
      'demultiplexes all 3 event types and filters insets by windowId',
      () async {
        MockStreamHandlerEventSink? sink;
        messenger.setMockStreamHandler(
          uiEvents,
          MockStreamHandler.inline(
            onListen: (_, eventSink) => sink = eventSink,
            onCancel: (_) => sink = null,
          ),
        );

        const main = PlatformChannel();
        final insets = <WindowInsets>[];
        final menus = <String>[];
        final drops = <String>[];

        final subs = <StreamSubscription<Object?>>[
          main.windowInsetsChanges().listen(insets.add),
          main.menuSelections().listen(menus.add),
          main.fileDrops().listen((d) => drops.add(d.handle)),
        ];
        addTearDown(() async {
          for (final sub in subs) {
            await sub.cancel();
          }
        });

        sink!.success({
          'event': 'windowInsetsChanged',
          'windowId': 'main',
          'insets': {'topInset': 10.0, 'extendsIntoTitlebar': false},
        });
        sink!.success({
          'event': 'windowInsetsChanged',
          'windowId': 'other',
          'insets': {'topInset': 24.0, 'extendsIntoTitlebar': true},
        });
        sink!.success({'event': 'menuSelected', 'item': 'ref-open'});
        sink!.success({'event': 'fileDropped', 'handle': 'drop-1'});
        await Future<void>.delayed(Duration.zero);

        expect(insets, [
          const WindowInsets(
            topInset: 10.0,
            extendsIntoTitlebar: false,
            controlRects: [],
          ),
        ]);
        expect(menus, ['ref-open']);
        expect(drops, ['drop-1']);
      },
    );
  });

  test('probeMainViewId returns host view id and falls back to null', () async {
    messenger.setMockMethodCallHandler(uiChannel, (call) async {
      if (call.method == 'mainViewId') return 1;
      return null;
    });
    const main = PlatformChannel();
    expect(await main.probeMainViewId(), 1);

    messenger.setMockMethodCallHandler(uiChannel, null);
    expect(await main.probeMainViewId(), isNull);
  });

  test(
    'forWindow settings forwards windowId for setSecureInputActive',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(uiChannel, (call) async {
        calls.add(call);
        return null;
      });
      final settings = const PlatformChannel().forWindow('settings');
      await settings.setSecureInputActive(true);
      expect(calls.single.method, 'setSecureInputActive');
      expect(calls.single.arguments, {'windowId': 'settings', 'active': true});
    },
  );

  test('openSettingsView and closeSettingsView forward arguments and fall back gracefully', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(uiChannel, (call) async {
      calls.add(call);
      if (call.method == 'openSettingsView') return 2;
      return null;
    });
    const main = PlatformChannel();
    expect(await main.openSettingsView(argument: 'vault-general'), 2);
    await main.closeSettingsView();
    expect(calls.map((c) => c.method).toList(), [
      'openSettingsView',
      'closeSettingsView',
    ]);
    expect(calls[0].arguments, {'argument': 'vault-general'});

    messenger.setMockMethodCallHandler(uiChannel, null);
    expect(await main.openSettingsView(), isNull);
    await main.closeSettingsView();
  });

  test('wipeBytes zeroes writable buffers and ignores read-only views', () {
    final writable = Uint8List.fromList([1, 2, 3, 4]);
    wipeBytes(writable);
    expect(writable, [0, 0, 0, 0]);
    wipeBytes(writable.asUnmodifiableView());
    wipeBytes(null);
  });

  group('AndroidFillBridge and AutofillBridgeController', () {
    const fillChannel = MethodChannel('keeva/system_fill');
    tearDown(() => messenger.setMockMethodCallHandler(fillChannel, null));

    test('decodes system fill status, origin forwarding, null completeFill, and async handler', () async {
      const bridge = AndroidFillBridge();
      messenger.setMockMethodCallHandler(fillChannel, (call) async {
        return switch (call.method) {
          'getSystemFillStatus' => <String, Object?>{
            'autofillEnabled': true,
            'autofillSupported': false,
          },
          'completeFill' => null,
          'getPendingFillRequest' => <String, Object?>{
            'state': 'active',
            'mode': 'credential_entry',
            'appId': 'com.android.chrome',
            'rawCallingOrigin': 'https://Sub.Example.INVALID:8443/path',
            'webOriginVerifiedByOs': true,
          },
          _ => null,
        };
      });

      expect((await bridge.getSystemFillStatus())?.autofillEnabled, isTrue);
      final outcome = await bridge.completeFill(entryToken: 'tok-1');
      expect(outcome.status, SystemFillStatus.failed);
      expect(outcome.isDone, isFalse);

      final req = (await bridge.getPendingFillRequest())!;
      final query = req.toQuery();
      expect(
        query.target.rawVerifiedOrigin,
        'https://Sub.Example.INVALID:8443/path',
      );
      expect(query.target.webOriginVerifiedByOs, isTrue);

      var handlerCalls = 0;
      bridge.setPendingFillRequestChangedHandler(() async {
        handlerCalls++;
        return true;
      });
      addTearDown(() => bridge.setPendingFillRequestChangedHandler(null));

      const codec = StandardMethodCodec();
      ByteData? reply;
      await messenger.handlePlatformMessage(
        'keeva/system_fill',
        codec.encodeMethodCall(const MethodCall('pendingFillRequestChanged')),
        (data) => reply = data,
      );
      expect(handlerCalls, 1);
      expect(codec.decodeEnvelope(reply!), isTrue);
    });

    test('AutofillBridgeController clears old request synchronously and parks without cancelFill', () async {
      const bridge = AndroidFillBridge();
      final steps = <String>[];
      final requests = <PendingSystemFillRequest?>[
        const PendingSystemFillRequest(mode: 'autofill', appId: 'app.one'),
        null,
        const PendingSystemFillRequest(mode: 'autofill', appId: 'app.two'),
      ];
      var cancelCalls = 0;
      messenger.setMockMethodCallHandler(fillChannel, (call) async {
        if (call.method == 'getPendingFillRequest') {
          steps.add('fetch');
          final next = requests.removeAt(0);
          if (next == null) return {'state': 'parked'};
          return {'state': 'active', 'mode': next.mode, 'appId': next.appId};
        }
        if (call.method == 'cancelFill') cancelCalls++;
        return null;
      });

      final controller = AutofillBridgeController(
        bridge: bridge,
        onRefreshPlatform: () async => steps.add('refresh'),
      );
      addTearDown(controller.dispose);
      final observed = <String?>[];
      controller.addListener(() => observed.add(controller.request?.appId));

      await controller.reloadPendingRequest();
      expect(steps, ['refresh', 'fetch']);
      expect(controller.request?.appId, 'app.one');
      final firstKey = controller.requestKey;

      steps.clear();
      observed.clear();
      await controller.reloadPendingRequest();
      expect(observed, [null]);
      expect(controller.request, isNull);
      expect(cancelCalls, 0);

      await controller.reloadPendingRequest();
      expect(controller.request?.appId, 'app.two');
      expect(controller.requestKey, isNot(firstKey));
    });
  });

  test(
    'WindowPresentationSync deduplicates calls and catches platform failures',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(uiChannel, (call) async {
        calls.add(call);
        throw PlatformException(code: 'failed');
      });
      final sync = WindowPresentationSync();
      const appearance = (
        style: KColorStyle.ocean,
        mode: ThemeMode.light,
        material: KSurfaceMaterial.liquid,
        pack: KIconPack.mingcute,
      );

      sync.sync(
        platform: const PlatformChannel(),
        enabled: true,
        appearance: appearance,
        platformBrightness: Brightness.light,
        highContrast: false,
      );
      sync.sync(
        platform: const PlatformChannel(),
        enabled: true,
        appearance: appearance,
        platformBrightness: Brightness.dark,
        highContrast: false,
      );
      sync.sync(
        platform: const PlatformChannel(),
        enabled: false,
        appearance: appearance,
        platformBrightness: Brightness.dark,
        highContrast: false,
      );
      expect(calls, hasLength(1));

      sync.sync(
        platform: const PlatformChannel(),
        enabled: true,
        appearance: (
          style: KColorStyle.violet,
          mode: ThemeMode.dark,
          material: KSurfaceMaterial.liquid,
          pack: KIconPack.mingcute,
        ),
        platformBrightness: Brightness.dark,
        highContrast: false,
      );
      expect(calls, hasLength(2));
    },
  );
}
