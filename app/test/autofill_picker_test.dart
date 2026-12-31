import 'dart:async' show Completer, StreamController, unawaited;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show
        ByteData,
        EventChannel,
        MethodCall,
        MethodChannel,
        MissingPluginException,
        PlatformException,
        StandardMethodCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/main.dart' show bindAutofillApp;
import 'package:keeva/pages/autofill_picker.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/l10n_test_helper.dart';

class _AutofillApi extends AccessFixture {
  Completer<FileDropOutcomeView>? pendingFileDrop;
  bool fileDropStarted = false;

  void resetAutofill() {
    recent = const [
      VaultSummary(
        sourceKind: VaultSourceKindView.local,
        id: 'vault-a',
        displayName: 'Synthetic Vault',
        fileName: 'Synthetic.kdbx',
        directory: '/synthetic',
        readOnly: false,
        canRevealInFileManager: true,
      ),
    ];
    target = recent.first;
    phase = AccessPhase.locked;
    biometric = null;
    issue = null;
    intents.clear();
    systemAutofillQueries.clear();
    onSystemAutofillQuery = null;
    pendingFileDrop = null;
    fileDropStarted = false;
  }

  @override
  Future<FileDropOutcomeView> crateApiAccessFileDropped({
    required String handle,
    DropContextView? context,
  }) async {
    final completer = pendingFileDrop;
    if (completer != null) {
      fileDropStarted = true;
      return completer.future;
    }
    return super.crateApiAccessFileDropped(handle: handle, context: context);
  }
}

class _Platform extends PlatformChannel {
  @override
  Future<WindowInsets?> probeWindowInsets() async => null;
  @override
  Stream<WindowInsets> windowInsetsChanges() => const Stream.empty();
  @override
  Future<void> reattachEventStream() async {}
}

class _DropPlatform extends _Platform {
  final drops = StreamController<DroppedFile>.broadcast();

  @override
  Stream<DroppedFile> fileDrops() => drops.stream;

  Future<void> close() => drops.close();
}

class _ModalProbe extends StatefulWidget {
  const _ModalProbe({required this.onDispose});

  final VoidCallback onDispose;

  @override
  State<_ModalProbe> createState() => _ModalProbeState();
}

class _ModalProbeState extends State<_ModalProbe> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const SizedBox.shrink(key: Key('modal-probe'));
}

void main() {
  final api = _AutofillApi();
  RustLib.initMock(api: api);

  setUp(api.resetAutofill);

  const defaultRequest = PendingSystemFillRequest(
    mode: 'autofill',
    appId: 'com.android.chrome',
    webDomain: 'example.invalid',
    webScheme: 'https',
    webOriginVerifiedByOs: false,
    fieldSet: SystemAutofillFieldSetView.usernamePassword,
    requireUsernameAndPassword: false,
    targetLabel: 'example.invalid',
  );

  Future<
    ({
      EffectHost host,
      List<MethodCall> bridgeCalls,
      void Function(AccessPhase) setPhase,
    })
  >
  mount(
    WidgetTester tester, {
    PendingSystemFillRequest request = defaultRequest,
    Object? Function(MethodCall call)? onBridge,
  }) async {
    final bridgeCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('keeva/system_fill'),
      (call) async {
        bridgeCalls.add(call);
        return onBridge?.call(call);
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/system_fill'),
        null,
      );
    });

    final host = EffectHost(
      _Platform(),
      observeSystemEvents: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light)
            .copyWith(platform: TargetPlatform.android),
        home: AutofillFlowPage(
          host: host,
          bridge: const AndroidFillBridge(),
          request: request,
          clock: () => BigInt.from(12_345),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      host: host,
      bridgeCalls: bridgeCalls,
      setPhase: (AccessPhase phase) {
        api.phase = phase;
        api.uiHub.bump(access: true);
      },
    );
  }

  testWidgets('锁定时展示解锁页，点取消通知宿主，解锁后自动查询候选', (tester) async {
    api.onSystemAutofillQuery = (_) =>
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'example.invalid',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-1',
              title: 'Synthetic Login',
              username: 'alice',
              primaryDisplay: 'Synthetic Login',
              secondaryDisplay: 'alice',
              hasTotp: false,
              matchLevel: SystemAutofillMatchLevelView.host,
              requiresConfirmation: false,
            ),
          ],
        );

    final mounted = await mount(tester);
    expect(find.byType(UnlockPage), findsOneWidget);

    await tester.tap(find.byKey(const Key('autofill-cancel')));
    await tester.pumpAndSettle();
    expect(mounted.bridgeCalls.map((c) => c.method), ['cancelFill']);

    mounted.setPhase(AccessPhase.unlocked);
    await tester.pumpAndSettle();

    expect(find.byType(UnlockPage), findsNothing);
    expect(find.text('Synthetic Login'), findsOneWidget);
    expect(find.text('alice · 精确匹配'), findsOneWidget);
    expect(api.systemAutofillQueries, hasLength(1));
  });

  testWidgets('点击受信任候选直接单次释放并回填', (tester) async {
    api.phase = AccessPhase.unlocked;
    api.onSystemAutofillQuery = (_) =>
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'example.invalid',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-host',
              title: 'Synthetic Host',
              username: 'alice',
              primaryDisplay: 'Synthetic Host',
              secondaryDisplay: 'alice',
              hasTotp: true,
              matchLevel: SystemAutofillMatchLevelView.host,
              requiresConfirmation: false,
            ),
          ],
        );
    final mounted = await mount(tester);
    await tester.tap(find.byKey(const ValueKey('autofill-candidate-tok-host')));
    await tester.pumpAndSettle();

    // Dart never releases credentials: the host does it through JNI.
    expect(mounted.bridgeCalls, hasLength(1));
    expect(mounted.bridgeCalls.single.method, 'completeFill');
    final args = mounted.bridgeCalls.single.arguments as Map<Object?, Object?>;
    expect(args['entryToken'], 'tok-host');
    expect(args['confirmed'], isFalse);
    expect(args.containsKey('password'), isFalse);
    expect(args.containsKey('totp'), isFalse);
  });

  testWidgets('跨来源或手动搜索候选弹出明确来源确认，确认后才释放', (tester) async {
    api.phase = AccessPhase.unlocked;
    api.onSystemAutofillQuery = (query) =>
        SystemAutofillQueryResultView.candidates(
          targetLabel: 'other.invalid',
          showAppSearch: true,
          items: [
            if (query.search == 'synth')
              const SystemAutofillCandidateView(
                entryToken: 'tok-manual',
                title: 'Manual Entry',
                username: 'bob',
                primaryDisplay: 'Manual Entry',
                secondaryDisplay: 'bob',
                hasTotp: false,
                matchLevel: SystemAutofillMatchLevelView.manual,
                requiresConfirmation: true,
              ),
          ],
        );
    final mounted = await mount(
      tester,
      onBridge: (call) {
        if (call.method != 'completeFill') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['confirmed'] == true) return {'status': 'done'};
        return {
          'status': 'needsConfirmation',
          'targetLabel': 'other.invalid',
          'entryTitle': 'Manual Entry',
        };
      },
    );
    expect(find.byKey(const Key('autofill-empty')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('autofill-search')), 'synth');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('Manual Entry'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('autofill-candidate-tok-manual')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KConfirmation), findsOneWidget);
    expect(find.text('将此条目填入 other.invalid'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text('取消'),
      ),
    );
    await tester.pumpAndSettle();
    expect(mounted.bridgeCalls.map((c) => (c.arguments as Map)['confirmed']), [
      false,
    ]);

    await tester.tap(
      find.byKey(const ValueKey('autofill-candidate-tok-manual')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text('确认填充'),
      ),
    );
    await tester.pumpAndSettle();

    final calls = mounted.bridgeCalls.map((c) => c.arguments as Map).toList();
    expect(calls.map((c) => c['entryToken']), everyElement('tok-manual'));
    expect(calls.map((c) => c['confirmed']), [false, false, true]);
  });

  testWidgets('凭据管理器认证模式选择跨来源条目时先确认并交回 token', (tester) async {
    api.phase = AccessPhase.unlocked;
    api.onSystemAutofillQuery = (_) =>
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'com.example.app',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-cred',
              title: 'Cred Entry',
              username: 'carol',
              primaryDisplay: 'Cred Entry',
              secondaryDisplay: 'carol',
              hasTotp: false,
              matchLevel: SystemAutofillMatchLevelView.manual,
              requiresConfirmation: true,
            ),
          ],
        );

    final mounted = await mount(
      tester,
      request: const PendingSystemFillRequest(
        mode: 'credential_auth',
        appId: 'com.example.app',
        fieldSet: SystemAutofillFieldSetView.usernamePassword,
        requireUsernameAndPassword: true,
        targetLabel: 'com.example.app',
      ),
      onBridge: (call) =>
          call.method == 'completeFill' ? {'status': 'done'} : null,
    );

    await tester.tap(find.byKey(const ValueKey('autofill-candidate-tok-cred')));
    await tester.pumpAndSettle();
    expect(find.byType(KConfirmation), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text('确认填充'),
      ),
    );
    await tester.pumpAndSettle();

    expect(mounted.bridgeCalls.single.method, 'completeFill');
    final args = mounted.bridgeCalls.single.arguments as Map<Object?, Object?>;
    expect(args['entryToken'], 'tok-cred');
    expect(args['title'], 'Cred Entry');
    expect(args['username'], 'carol');
    expect(args['confirmed'], isTrue);
  });

  testWidgets('原生应用手动确认弹窗支持勾选关联应用并透传 rememberApp', (tester) async {
    api.phase = AccessPhase.unlocked;
    api.onSystemAutofillQuery = (query) =>
        SystemAutofillQueryResultView.candidates(
          targetLabel: 'cn.gov.chinatax.gt4.app',
          showAppSearch: true,
          items: [
            if (query.search == 'tax')
              const SystemAutofillCandidateView(
                entryToken: 'tok-tax',
                title: 'Tax Entry',
                username: 'alice',
                primaryDisplay: 'Tax Entry',
                secondaryDisplay: 'alice',
                hasTotp: false,
                matchLevel: SystemAutofillMatchLevelView.manual,
                requiresConfirmation: true,
                rememberAppId: 'cn.gov.chinatax.gt4.app',
              ),
          ],
        );
    final mounted = await mount(
      tester,
      onBridge: (call) {
        if (call.method != 'completeFill') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['confirmed'] == true) return {'status': 'done'};
        return {
          'status': 'needsConfirmation',
          'targetLabel': 'cn.gov.chinatax.gt4.app',
          'entryTitle': 'Tax Entry',
          'rememberAppId': 'cn.gov.chinatax.gt4.app',
        };
      },
    );

    await tester.enterText(find.byKey(const Key('autofill-search')), 'tax');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('autofill-candidate-tok-tax')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('autofill-remember-app')), findsOneWidget);
    expect(find.text('同时关联此应用'), findsOneWidget);
    expect(find.text('下次自动匹配 cn.gov.chinatax.gt4.app'), findsOneWidget);

    await tester.tap(find.byKey(const Key('autofill-remember-app')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(KConfirmation),
        matching: find.text('确认填充'),
      ),
    );
    await tester.pumpAndSettle();

    final confirmedCall = mounted.bridgeCalls.last;
    final args = confirmedCall.arguments as Map<Object?, Object?>;
    expect(args['confirmed'], isTrue);
    expect(args['rememberApp'], isTrue);
  });

  testWidgets('令牌过期时提示并自动重新匹配', (tester) async {
    api.phase = AccessPhase.unlocked;
    var generation = 0;
    api.onSystemAutofillQuery = (_) {
      generation++;
      return SystemAutofillQueryResultView.candidates(
        targetLabel: 'example.invalid',
        showAppSearch: true,
        items: [
          SystemAutofillCandidateView(
            entryToken: 'tok-$generation',
            title: 'Fresh $generation',
            username: 'alice',
            primaryDisplay: 'Fresh $generation',
            secondaryDisplay: 'alice',
            hasTotp: false,
            matchLevel: SystemAutofillMatchLevelView.host,
            requiresConfirmation: false,
          ),
        ],
      );
    };
    await mount(
      tester,
      onBridge: (call) =>
          call.method == 'completeFill' ? {'status': 'expired'} : null,
    );
    await tester.tap(find.byKey(const ValueKey('autofill-candidate-tok-1')));
    await tester.pumpAndSettle();

    expect(find.text('匹配结果已过期，已重新匹配'), findsOneWidget);
    expect(find.text('Fresh 2'), findsOneWidget);
  });

  testWidgets('凭据管理器认证模式空回执按 failed 诚实提示', (tester) async {
    api.phase = AccessPhase.unlocked;
    api.onSystemAutofillQuery = (_) =>
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'com.example.app',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-cred-null',
              title: 'Cred Entry',
              username: 'carol',
              primaryDisplay: 'Cred Entry',
              secondaryDisplay: 'carol',
              hasTotp: false,
              matchLevel: SystemAutofillMatchLevelView.app,
              requiresConfirmation: false,
            ),
          ],
        );

    final mounted = await mount(
      tester,
      request: const PendingSystemFillRequest(
        mode: 'credential_auth',
        appId: 'com.example.app',
        fieldSet: SystemAutofillFieldSetView.usernamePassword,
        requireUsernameAndPassword: true,
        targetLabel: 'com.example.app',
      ),
      onBridge: (_) => null,
    );

    await tester.tap(
      find.byKey(const ValueKey('autofill-candidate-tok-cred-null')),
    );
    await tester.pumpAndSettle();

    expect(mounted.bridgeCalls.single.method, 'completeFill');
    expect((mounted.bridgeCalls.single.arguments as Map)['confirmed'], isFalse);
    expect(find.text('无法完成填充，请重试'), findsOneWidget);
  });

  group('Autofill engine park acknowledgment', () {
    const codec = StandardMethodCodec();
    const fillChannelName = 'keeva/system_fill';

    Future<Object?> sendPendingChanged(
      WidgetTester tester, {
      void Function(ByteData? raw)? onRawReply,
    }) async {
      ByteData? captured;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        fillChannelName,
        codec.encodeMethodCall(const MethodCall('pendingFillRequestChanged')),
        (reply) {
          captured = reply;
          onRawReply?.call(reply);
        },
      );
      if (captured == null) {
        fail('Expected non-null platform reply envelope');
      }
      return codec.decodeEnvelope(captured!);
    }

    Future<({AutofillBridgeController controller, EffectHost host})>
    mountHostedAutofill(
      WidgetTester tester, {
      required Future<Object?> Function(MethodCall call) onBridge,
      Future<void> Function()? onRefreshPlatform,
      Future<bool> Function()? onParkCleanup,
      PendingSystemFillRequest? initialRequest,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(fillChannelName),
        onBridge,
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          null,
        );
      });

      final host = EffectHost(_Platform(), observeSystemEvents: false);
      addTearDown(host.dispose);
      const bridge = AndroidFillBridge();
      final controller = AutofillBridgeController(
        bridge: bridge,
        onRefreshPlatform: onRefreshPlatform,
        onParkCleanup: onParkCleanup,
        initialRequest: initialRequest,
      )..listen();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleZh,
          theme: keevaTheme(brightness: Brightness.light)
              .copyWith(platform: TargetPlatform.android),
          home: KeyedSubtree(
            key: const Key('autofill-home'),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final request = controller.request;
                if (request == null) return const SizedBox.shrink();
                return AutofillFlowPage(
                  key: controller.requestKey,
                  host: host,
                  bridge: bridge,
                  request: request,
                  clock: () => BigInt.from(12_345),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (controller: controller, host: host);
    }

    testWidgets(
      'setPendingFillRequestChangedHandler awaits Future<bool> handler and encodes bool wire ack',
      (tester) async {
        const bridge = AndroidFillBridge();
        var pending = Completer<bool>();
        bridge.setPendingFillRequestChangedHandler(() => pending.future);
        addTearDown(() => bridge.setPendingFillRequestChangedHandler(null));

        ByteData? firstReply;
        final pushDone = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();
        expect(firstReply, isNull);

        pending.complete(true);
        await pushDone;
        expect(firstReply, isNotNull);
        expect(codec.decodeEnvelope(firstReply!), isTrue);

        pending = Completer<bool>();
        final secondFuture = sendPendingChanged(tester);
        pending.complete(false);
        expect(await secondFuture, isFalse);
      },
    );

    testWidgets(
      'listen acks true only after onRefreshPlatform, explicit parked state, and AutofillFlowPage unmount frame',
      (tester) async {
        final refreshGate = Completer<void>();
        final pendingGate = Completer<Map<String, Object?>?>();
        final trace = <String>[];

        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onRefreshPlatform: () async {
            trace.add('refresh:start');
            await refreshGate.future;
            trace.add('refresh:end');
          },
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              trace.add('getPending:start');
              final result = await pendingGate.future;
              trace.add('getPending:end');
              return result;
            }
            return null;
          },
        );
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(trace, ['refresh:start']);
        expect(wireReply, isNull);
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        refreshGate.complete();
        await tester.idle();
        expect(trace, ['refresh:start', 'refresh:end', 'getPending:start']);
        expect(wireReply, isNull);
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        pendingGate.complete({'state': 'parked'});
        await tester.idle();
        expect(trace, [
          'refresh:start',
          'refresh:end',
          'getPending:start',
          'getPending:end',
        ]);
        // Before an actual frame renders, AutofillFlowPage is still mounted and ack must wait.
        expect(find.byType(AutofillFlowPage), findsOneWidget);
        expect(wireReply, isNull);

        await tester.pump();
        await pushFuture;
        expect(find.byType(AutofillFlowPage), findsNothing);
        final parked = tester.widget<SizedBox>(
          find.descendant(
            of: find.byKey(const Key('autofill-home')),
            matching: find.byType(SizedBox),
          ),
        );
        expect(parked.width, 0.0);
        expect(parked.height, 0.0);
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isTrue);
      },
    );

    testWidgets(
      'active request keeps AutofillFlowPage mounted and acks false',
      (tester) async {
        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              return {
                'state': 'active',
                'mode': 'autofill',
                'appId': 'org.example.next',
                'webDomain': 'next.invalid',
                'webScheme': 'https',
              };
            }
            return null;
          },
        );

        final ack = await sendPendingChanged(tester);
        await tester.pumpAndSettle();
        expect(ack, isFalse);
        expect(find.byType(AutofillFlowPage), findsOneWidget);
      },
    );

    testWidgets(
      'no listeners safely skips render frame and acks true when pending state is parked',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final controller = AutofillBridgeController(
          bridge: const AndroidFillBridge(),
        )..listen();
        addTearDown(controller.dispose);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(wireReply, isNotNull);
        await pushFuture;
        expect(codec.decodeEnvelope(wireReply!), isTrue);
        expect(controller.request, isNull);
      },
    );

    testWidgets(
      'dispose while waiting for unmount frame completes immediately with false',
      (tester) async {
        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(wireReply, isNull);

        hosted.controller.dispose();
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isFalse);
      },
    );

    testWidgets(
      'dispose during in-flight getPendingFillRequest returns false even when native returns null',
      (tester) async {
        final pendingGate = Completer<Map<String, Object?>?>();
        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              return pendingGate.future;
            }
            return null;
          },
        );

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(wireReply, isNull);

        hosted.controller.dispose();
        pendingGate.complete({'state': 'parked'});
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isFalse);
      },
    );

    testWidgets(
      'newRequest arriving during unmount frame wait rejects stale park and mounts new AutofillFlowPage',
      (tester) async {
        api.phase = AccessPhase.unlocked;
        api.onSystemAutofillQuery = (q) =>
            SystemAutofillQueryResultView.candidates(
              targetLabel: q.target.webDomain ?? '',
              showAppSearch: true,
              items: const [],
            );
        var callIndex = 0;
        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              callIndex++;
              if (callIndex == 1) return {'state': 'parked'};
              return {
                'state': 'active',
                'mode': 'autofill',
                'appId': 'org.example.resumed',
                'webDomain': 'resumed.invalid',
                'webScheme': 'https',
              };
            }
            return null;
          },
        );

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();
        expect(firstReply, isNull);

        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );

        await firstPush;
        await secondPush;
        await tester.pumpAndSettle();

        expect(firstReply, isNotNull);
        expect(codec.decodeEnvelope(firstReply!), isFalse);
        expect(secondReply, isNotNull);
        expect(codec.decodeEnvelope(secondReply!), isFalse);
        expect(hosted.controller.request?.appId, 'org.example.resumed');
        expect(find.byType(AutofillFlowPage), findsOneWidget);
        expect(find.text('resumed.invalid'), findsOneWidget);
      },
    );

    testWidgets(
      'late null from superseded reload does not ack true when newer request arrives',
      (tester) async {
        final firstPending = Completer<Map<String, Object?>?>();
        final secondPending = Completer<Map<String, Object?>?>();
        var callIndex = 0;

        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              callIndex++;
              if (callIndex == 1) return firstPending.future;
              return secondPending.future;
            }
            return null;
          },
        );

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();
        expect(callIndex, 1);

        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );
        await tester.idle();

        // Late parked for the first (superseded) reload must never ack true.
        firstPending.complete({'state': 'parked'});
        await firstPush;
        expect(codec.decodeEnvelope(firstReply!), isFalse);

        secondPending.complete({
          'state': 'active',
          'mode': 'autofill',
          'appId': 'org.example.fresh',
          'webDomain': 'fresh.invalid',
          'webScheme': 'https',
        });
        await secondPush;
        await tester.pumpAndSettle();

        expect(codec.decodeEnvelope(secondReply!), isFalse);
        expect(hosted.controller.request?.appId, 'org.example.fresh');
        expect(find.byType(AutofillFlowPage), findsOneWidget);
      },
    );

    testWidgets(
      'app pause while waiting for unmount frame returns false without hanging',
      (tester) async {
        addTearDown(() {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        });
        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(wireReply, isNull);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isFalse);
      },
    );

    testWidgets(
      'out-of-order late null after newer request already mounted never clears new request or acks true',
      (tester) async {
        final firstPending = Completer<Map<String, Object?>?>();
        final secondPending = Completer<Map<String, Object?>?>();
        var callIndex = 0;

        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              callIndex++;
              if (callIndex == 1) return firstPending.future;
              return secondPending.future;
            }
            return null;
          },
        );

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();

        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );
        await tester.idle();

        // Second reload finishes first and mounts the new request.
        secondPending.complete({
          'state': 'active',
          'mode': 'autofill',
          'appId': 'org.example.newer',
          'webDomain': 'newer.invalid',
          'webScheme': 'https',
        });
        await secondPush;
        await tester.pumpAndSettle();
        expect(codec.decodeEnvelope(secondReply!), isFalse);
        expect(hosted.controller.request?.appId, 'org.example.newer');

        // Stale parked arrives after newer request is already active.
        firstPending.complete({'state': 'parked'});
        await firstPush;
        await tester.pump();
        expect(codec.decodeEnvelope(firstReply!), isFalse);
        expect(hosted.controller.request?.appId, 'org.example.newer');
        expect(find.byType(AutofillFlowPage), findsOneWidget);
      },
    );

    testWidgets(
      'MissingPluginException, PlatformException, malformed payload, and refresh error return false instead of parking',
      (tester) async {
        Future<bool> pushAndExpectImmediateReply() async {
          ByteData? wireReply;
          final pushFuture = tester.binding.defaultBinaryMessenger
              .handlePlatformMessage(
                fillChannelName,
                codec.encodeMethodCall(
                  const MethodCall('pendingFillRequestChanged'),
                ),
                (reply) => wireReply = reply,
              );
          await tester.idle();
          expect(wireReply, isNotNull);
          await pushFuture;
          return codec.decodeEnvelope(wireReply!) as bool;
        }

        // 1. Empty native channel reply -> MissingPluginException must return false.
        tester.binding.defaultBinaryMessenger.setMockMessageHandler(
          fillChannelName,
          (_) async => null,
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMessageHandler(
            fillChannelName,
            null,
          );
        });
        final headless = AutofillBridgeController(
          bridge: const AndroidFillBridge(),
        )..listen();
        addTearDown(headless.dispose);
        expect(await pushAndExpectImmediateReply(), isFalse);
        headless.dispose();

        // 2. PlatformException from getPendingFillRequest must return false immediately.
        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              throw PlatformException(code: 'unavailable');
            }
            return null;
          },
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // 3. Explicit MissingPluginException from mock handler must return false.
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async {
            if (call.method == 'getPendingFillRequest') {
              throw MissingPluginException(call.method);
            }
            return null;
          },
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // 4. Malformed payload without valid mode must return false.
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async {
            if (call.method == 'getPendingFillRequest') {
              return <String, Object?>{'state': 'active', 'mode': ''};
            }
            return null;
          },
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // 5. Malformed field type in payload must return false.
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async {
            if (call.method == 'getPendingFillRequest') {
              return <String, Object?>{
                'state': 'active',
                'mode': 'autofill',
                'appId': 123,
              };
            }
            return null;
          },
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // 6. onRefreshPlatform failure must return false.
        final refreshFailController = AutofillBridgeController(
          bridge: const AndroidFillBridge(),
          onRefreshPlatform: () async => throw PlatformException(code: 'dead'),
        )..listen();
        addTearDown(refreshFailController.dispose);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        expect(await pushAndExpectImmediateReply(), isFalse);
      },
    );

    testWidgets(
      'bare null and missing/unknown wire state are Unavailable (false), while public getPendingFillRequest remains nullable-compatible',
      (tester) async {
        Future<bool> pushAndExpectImmediateReply() async {
          ByteData? wireReply;
          final pushFuture = tester.binding.defaultBinaryMessenger
              .handlePlatformMessage(
                fillChannelName,
                codec.encodeMethodCall(
                  const MethodCall('pendingFillRequestChanged'),
                ),
                (reply) => wireReply = reply,
              );
          await tester.idle();
          expect(wireReply, isNotNull);
          await pushFuture;
          return codec.decodeEnvelope(wireReply!) as bool;
        }

        // Bare null (no session / finishing / destroyed / missing mode) must NOT park.
        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onBridge: (call) async => null,
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // Missing 'state' field must NOT be treated as active or parked.
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => <String, Object?>{'mode': 'autofill'},
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // Unknown 'state' field must NOT be treated as active or parked.
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => <String, Object?>{'state': 'unexpected'},
        );
        expect(await pushAndExpectImmediateReply(), isFalse);

        // Public nullable getPendingFillRequest returns null on parked/bare-null and request on active.
        const bridge = AndroidFillBridge();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => const {'state': 'parked'},
        );
        expect(await bridge.getPendingFillRequest(), isNull);

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => null,
        );
        expect(await bridge.getPendingFillRequest(), isNull);

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => const {
            'state': 'active',
            'mode': 'autofill',
            'appId': 'org.example.ok',
          },
        );
        expect((await bridge.getPendingFillRequest())?.appId, 'org.example.ok');
      },
    );

    testWidgets(
      'onParkCleanup runs strictly after Frame 1 unmount and acks true only after final frame',
      (tester) async {
        final cleanupGate = Completer<bool>();
        var cleanupCalls = 0;

        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onParkCleanup: () {
            cleanupCalls++;
            return cleanupGate.future;
          },
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(cleanupCalls, 0);
        expect(find.byType(AutofillFlowPage), findsOneWidget);
        expect(wireReply, isNull);

        // Frame 1: unmounts AutofillFlowPage before onParkCleanup runs.
        await tester.pump();
        expect(find.byType(AutofillFlowPage), findsNothing);
        expect(cleanupCalls, 1);
        expect(wireReply, isNull);

        // Cleanup completes; ack must still wait for final frame.
        cleanupGate.complete(true);
        await tester.idle();
        expect(wireReply, isNull);

        // Final frame completes overlay/route disposal and sends true.
        await tester.pump();
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isTrue);
      },
    );

    testWidgets(
      'onParkCleanup returning false or throwing rejects park with false',
      (tester) async {
        var shouldThrow = false;
        await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onParkCleanup: () async {
            if (shouldThrow) throw StateError('cleanup error');
            return false;
          },
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await firstPush;
        expect(codec.decodeEnvelope(firstReply!), isFalse);

        shouldThrow = true;
        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await secondPush;
        expect(codec.decodeEnvelope(secondReply!), isFalse);
      },
    );

    testWidgets(
      'newRequest or dispose during onParkCleanup prevents final ack and returns false',
      (tester) async {
        final cleanupGate = Completer<bool>();
        var callIndex = 0;
        final hosted = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onParkCleanup: () => cleanupGate.future,
          onBridge: (call) async {
            if (call.method == 'getPendingFillRequest') {
              callIndex++;
              if (callIndex == 1) return const {'state': 'parked'};
              return const {
                'state': 'active',
                'mode': 'autofill',
                'appId': 'org.example.midcleanup',
              };
            }
            return null;
          },
        );

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.pump();
        expect(firstReply, isNull);

        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );
        await secondPush;
        expect(codec.decodeEnvelope(secondReply!), isFalse);

        cleanupGate.complete(true);
        await firstPush;
        expect(codec.decodeEnvelope(firstReply!), isFalse);
        await tester.pumpAndSettle();
        expect(hosted.controller.request?.appId, 'org.example.midcleanup');
        expect(find.byType(AutofillFlowPage), findsOneWidget);
      },
    );

    testWidgets(
      'dispose during onParkCleanup or final frame wait resolves false without hanging',
      (tester) async {
        // Case 1: dispose during onParkCleanup.
        final cleanupGate = Completer<bool>();
        final hosted1 = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onParkCleanup: () => cleanupGate.future,
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        ByteData? reply1;
        final push1 = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => reply1 = reply,
            );
        await tester.pump();
        hosted1.controller.dispose();
        cleanupGate.complete(true);
        await push1;
        expect(codec.decodeEnvelope(reply1!), isFalse);

        // Case 2: dispose while waiting for final frame after onParkCleanup returns true.
        final hosted2 = await mountHostedAutofill(
          tester,
          initialRequest: defaultRequest,
          onParkCleanup: () async => true,
          onBridge: (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        ByteData? reply2;
        final push2 = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => reply2 = reply,
            );
        await tester.pump();
        await tester.idle();
        expect(reply2, isNull);
        hosted2.controller.dispose();
        await push2;
        expect(codec.decodeEnvelope(reply2!), isFalse);
      },
    );

    testWidgets(
      'bindAutofillApp cleanup dismisses KStatusToast, pops modal route, drains EffectHost within 150ms, and acks true after final frame',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        api.phase = AccessPhase.unlocked;
        api.onSystemAutofillQuery = (_) =>
            const SystemAutofillQueryResultView.candidates(
              targetLabel: 'example.invalid',
              showAppSearch: true,
              items: [
                SystemAutofillCandidateView(
                  entryToken: 'tok-exp',
                  title: 'Expired Item',
                  username: 'alice',
                  primaryDisplay: 'Expired Item',
                  secondaryDisplay: 'alice',
                  hasTotp: false,
                  matchLevel: SystemAutofillMatchLevelView.host,
                  requiresConfirmation: false,
                ),
              ],
            );

        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        var parked = false;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async {
            if (call.method == 'completeFill') return {'status': 'expired'};
            if (call.method == 'getPendingFillRequest') {
              return parked
                  ? const {'state': 'parked'}
                  : const {
                      'state': 'active',
                      'mode': 'autofill',
                      'appId': 'com.android.chrome',
                      'webDomain': 'example.invalid',
                      'webScheme': 'https',
                    };
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final dropPlatform = _DropPlatform();
        addTearDown(dropPlatform.close);
        final host = EffectHost(
          dropPlatform,
          attachUiFn: api.uiHub.attach,
          detachUiFn: api.uiHub.detach,
        );
        addTearDown(host.dispose);
        final bound = bindAutofillApp(
          host: host,
          platform: dropPlatform,
          bridge: const AndroidFillBridge(),
          initialRequest: defaultRequest,
        );
        addTearDown(bound.controller.dispose);

        await tester.pumpWidget(bound.app);
        await tester.pumpAndSettle();
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        // Trigger a real KStatusToast on the root overlay from AutofillFlowPage.
        await tester.tap(
          find.byKey(const ValueKey('autofill-candidate-tok-exp')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(KStatusToast), findsOneWidget);

        // Start an in-flight file drop tracked by EffectHost.drain() that finishes within 150ms.
        final pendingHostReply = Completer<FileDropOutcomeView>();
        api.pendingFileDrop = pendingHostReply;
        dropPlatform.drops.add(const DroppedFile('pending-drop'));
        await tester.idle();
        expect(api.fileDropStarted, isTrue);

        parked = true;
        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        expect(wireReply, isNull);
        expect(find.byType(AutofillFlowPage), findsOneWidget);

        // Frame 1 unmounts AutofillFlowPage; cleanup dismisses toast entry and waits on host.drain().
        await tester.pump();
        expect(find.byType(AutofillFlowPage), findsNothing);
        expect(wireReply, isNull);

        // Complete EffectHost drop task < 150ms -> still waits for final frame before acking true.
        pendingHostReply.complete(const FileDropOutcomeView.handled());
        await host.drain();
        await tester.idle();
        expect(wireReply, isNull);

        // Final frame removes toast from overlay and acks true.
        await tester.pump();
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isTrue);
        expect(find.byType(KStatusToast), findsNothing);
      },
    );

    testWidgets(
      'bindAutofillApp host.drain timeout at 150ms rejects park with false without hanging',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final dropPlatform = _DropPlatform();
        addTearDown(dropPlatform.close);
        final host = EffectHost(
          dropPlatform,
          attachUiFn: api.uiHub.attach,
          detachUiFn: api.uiHub.detach,
        );
        addTearDown(host.dispose);
        final bound = bindAutofillApp(
          host: host,
          platform: dropPlatform,
          bridge: const AndroidFillBridge(),
          initialRequest: defaultRequest,
        );
        addTearDown(bound.controller.dispose);

        await tester.pumpWidget(bound.app);
        await tester.pumpAndSettle();

        final stuckReply = Completer<FileDropOutcomeView>();
        api.pendingFileDrop = stuckReply;
        dropPlatform.drops.add(const DroppedFile('stuck-drop'));
        await tester.idle();
        expect(api.fileDropStarted, isTrue);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        await tester.pump();
        expect(wireReply, isNull);

        await tester.pump(const Duration(milliseconds: 160));
        await tester.idle();
        await pushFuture;
        expect(wireReply, isNotNull);
        expect(codec.decodeEnvelope(wireReply!), isFalse);

        // Complete the synthetic in-flight drop while still inside FakeAsync.
        stuckReply.complete(const FileDropOutcomeView.handled());
        await host.drain();
      },
    );

    testWidgets(
      'bindAutofillApp removes confirmation and Navigator DialogRoute cleanly so modal is disposed before true ack',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        api.phase = AccessPhase.unlocked;
        api.onSystemAutofillQuery = (_) =>
            const SystemAutofillQueryResultView.candidates(
              targetLabel: 'example.invalid',
              showAppSearch: true,
              items: [
                SystemAutofillCandidateView(
                  entryToken: 'tok-confirm',
                  title: 'Confirm Entry',
                  username: 'alice',
                  primaryDisplay: 'Confirm Entry',
                  secondaryDisplay: 'alice',
                  hasTotp: false,
                  matchLevel: SystemAutofillMatchLevelView.manual,
                  requiresConfirmation: true,
                ),
              ],
            );

        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async {
            if (call.method == 'completeFill') {
              return {
                'status': 'needsConfirmation',
                'targetLabel': 'example.invalid',
                'entryTitle': 'Confirm Entry',
              };
            }
            if (call.method == 'getPendingFillRequest') {
              return const {'state': 'parked'};
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final host = EffectHost(_Platform(), observeSystemEvents: false);
        addTearDown(host.dispose);
        final bound = bindAutofillApp(
          host: host,
          platform: _Platform(),
          bridge: const AndroidFillBridge(),
          initialRequest: defaultRequest,
        );
        addTearDown(bound.controller.dispose);

        await tester.pumpWidget(bound.app);
        await tester.pumpAndSettle();

        // Confirmation dialog uses removeRoute on dispose, so final frame removes it cleanly.
        await tester.tap(
          find.byKey(const ValueKey('autofill-candidate-tok-confirm')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(KConfirmation), findsOneWidget);

        // Also push a standard DialogRoute (200ms reverse transition) to verify popUntil behavior.
        final navigator = Navigator.of(
          tester.element(find.byType(AutofillFlowPage)),
        );
        var modalDisposed = false;
        unawaited(
          navigator.push(
            DialogRoute<void>(
              context: tester.element(find.byType(AutofillFlowPage)),
              builder: (_) =>
                  _ModalProbe(onDispose: () => modalDisposed = true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('modal-probe')), findsOneWidget);
        expect(navigator.canPop(), isTrue);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await tester.idle();
        await tester.pump();
        await pushFuture;
        expect(codec.decodeEnvelope(wireReply!), isTrue);
        expect(find.byType(KConfirmation), findsNothing);
        expect(find.byType(AutofillFlowPage), findsNothing);
        expect(navigator.canPop(), isFalse);
        expect(find.byKey(const Key('modal-probe')), findsNothing);
        expect(modalDisposed, isTrue);
      },
    );

    testWidgets(
      'bindAutofillApp handles didReplace on overlay route and disposes replacement immediately before ack',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final host = EffectHost(_Platform(), observeSystemEvents: false);
        addTearDown(host.dispose);
        final bound = bindAutofillApp(
          host: host,
          platform: _Platform(),
          bridge: const AndroidFillBridge(),
          initialRequest: defaultRequest,
        );
        addTearDown(bound.controller.dispose);

        await tester.pumpWidget(bound.app);
        await tester.pumpAndSettle();

        final navigator = Navigator.of(
          tester.element(find.byType(AutofillFlowPage)),
        );
        var firstDisposed = false;
        var replacedDisposed = false;
        final firstRoute = DialogRoute<void>(
          context: tester.element(find.byType(AutofillFlowPage)),
          builder: (_) => _ModalProbe(onDispose: () => firstDisposed = true),
        );
        unawaited(navigator.push(firstRoute));
        await tester.pumpAndSettle();
        navigator.replace(
          oldRoute: firstRoute,
          newRoute: DialogRoute<void>(
            context: tester.element(find.byType(AutofillFlowPage)),
            builder: (_) =>
                _ModalProbe(onDispose: () => replacedDisposed = true),
          ),
        );
        await tester.pumpAndSettle();
        expect(firstDisposed, isTrue);
        expect(replacedDisposed, isFalse);

        ByteData? wireReply;
        final pushFuture = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => wireReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await tester.idle();
        await tester.pump();
        await pushFuture;
        expect(codec.decodeEnvelope(wireReply!), isTrue);
        expect(replacedDisposed, isTrue);
        expect(find.byType(AutofillFlowPage), findsNothing);
      },
    );

    testWidgets(
      'bindAutofillApp already-popping DialogRoute keeps modalDisposed false after removeRoute so tracker rejects ack with false',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        tester.binding.defaultBinaryMessenger.setMockStreamHandler(
          const EventChannel('keeva/ui/events'),
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(fillChannelName),
          (call) async => call.method == 'getPendingFillRequest'
              ? const {'state': 'parked'}
              : null,
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel(fillChannelName),
            null,
          );
        });

        final host = EffectHost(_Platform(), observeSystemEvents: false);
        addTearDown(host.dispose);
        final bound = bindAutofillApp(
          host: host,
          platform: _Platform(),
          bridge: const AndroidFillBridge(),
          initialRequest: defaultRequest,
        );
        addTearDown(bound.controller.dispose);

        await tester.pumpWidget(bound.app);
        await tester.pumpAndSettle();

        final navigator = Navigator.of(
          tester.element(find.byType(AutofillFlowPage)),
        );
        var modalDisposed = false;
        unawaited(
          navigator.push(
            DialogRoute<void>(
              context: tester.element(find.byType(AutofillFlowPage)),
              builder: (_) =>
                  _ModalProbe(onDispose: () => modalDisposed = true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Start popping so the DialogRoute enters _RouteLifecycle.popping (mid-200ms reverse transition).
        navigator.pop();
        await tester.pump();
        expect(navigator.canPop(), isFalse);
        expect(modalDisposed, isFalse);

        ByteData? firstReply;
        final firstPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => firstReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await tester.idle();
        await firstPush;
        // removeRoute is a no-op on already-popping TransitionRoutes, leaving modalDisposed false;
        // tracker.overlays remains non-empty so cleanup must refuse ack (false).
        expect(modalDisposed, isFalse);
        expect(codec.decodeEnvelope(firstReply!), isFalse);

        // Once the 200ms transition actually completes, TransitionRoute.completed untracks it and subsequent park acks true.
        await tester.pumpAndSettle();
        expect(modalDisposed, isTrue);

        ByteData? secondReply;
        final secondPush = tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              fillChannelName,
              codec.encodeMethodCall(
                const MethodCall('pendingFillRequestChanged'),
              ),
              (reply) => secondReply = reply,
            );
        await tester.idle();
        await tester.pump();
        await tester.idle();
        await tester.pump();
        await secondPush;
        expect(codec.decodeEnvelope(secondReply!), isTrue);
      },
    );

    testWidgets('切换请求忽略过期 completeFill 响应，确认中锁定关闭弹窗且不补发填充', (tester) async {
      api.phase = AccessPhase.unlocked;
      final completer = Completer<Map<String, Object?>?>();
      const requestA = PendingSystemFillRequest(
        mode: 'autofill',
        appId: 'com.android.chrome',
        webDomain: 'a.example.invalid',
        webScheme: 'https',
        targetLabel: 'a.example.invalid',
      );
      const requestB = PendingSystemFillRequest(
        mode: 'credential_auth',
        appId: 'com.android.chrome',
        webDomain: 'b.example.invalid',
        webScheme: 'https',
        targetLabel: 'b.example.invalid',
      );
      var completeFillCalls = 0;
      api.onSystemAutofillQuery = (q) =>
          SystemAutofillQueryResultView.candidates(
            targetLabel: q.target.webDomain ?? '',
            showAppSearch: false,
            items: [
              SystemAutofillCandidateView(
                entryToken: 'tok-${q.target.webDomain}',
                title: 'Entry',
                username: 'alice',
                primaryDisplay: 'Entry',
                secondaryDisplay: 'alice',
                hasTotp: false,
                matchLevel: SystemAutofillMatchLevelView.host,
                requiresConfirmation: q.target.webDomain == 'b.example.invalid',
              ),
            ],
          );

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const fillChannel = MethodChannel('keeva/system_fill');
      messenger.setMockMethodCallHandler(fillChannel, (call) async {
        if (call.method == 'completeFill') {
          completeFillCalls++;
          return completer.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(fillChannel, null));

      final host = EffectHost(
        _Platform(),
        observeSystemEvents: false,
        attachUiFn: api.uiHub.attach,
        detachUiFn: api.uiHub.detach,
      );
      addTearDown(host.dispose);
      final req = ValueNotifier<PendingSystemFillRequest>(requestA);
      addTearDown(req.dispose);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleZh,
          theme: keevaTheme(brightness: Brightness.light)
              .copyWith(platform: TargetPlatform.android),
          home: ValueListenableBuilder<PendingSystemFillRequest>(
            valueListenable: req,
            builder: (_, current, _) => AutofillFlowPage(
              host: host,
              bridge: const AndroidFillBridge(),
              request: current,
              clock: () => BigInt.from(12_345),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('autofill-candidate-tok-a.example.invalid')),
      );
      await tester.pump();
      expect(completeFillCalls, 1);

      req.value = requestB;
      await tester.pumpAndSettle();
      final queriesForB = api.systemAutofillQueries.length;

      completer.complete({'status': 'expired'});
      await tester.pumpAndSettle();
      expect(find.byType(KStatusToast), findsNothing);
      expect(api.systemAutofillQueries.length, queriesForB);

      await tester.tap(
        find.byKey(const ValueKey('autofill-candidate-tok-b.example.invalid')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KConfirmation), findsOneWidget);

      api.phase = AccessPhase.locked;
      api.uiHub.bumpAll();
      await tester.pumpAndSettle();
      expect(find.byType(KConfirmation), findsNothing);
      expect(find.byType(UnlockPage), findsOneWidget);
      expect(completeFillCalls, 1);
    });

    testWidgets('AutofillFlowPage 忽略晚到的过期搜索响应', (t) async {
      api.phase = AccessPhase.unlocked;
      final slow = Completer<SystemAutofillQueryResultView>();
      final fast = Completer<SystemAutofillQueryResultView>();
      api.onSystemAutofillQuery = (query) {
        if (query.search == 'old') return slow.future;
        if (query.search == 'new') return fast.future;
        return Future.value(
          const SystemAutofillQueryResultView.candidates(
            targetLabel: 'Synthetic',
            showAppSearch: true,
            items: [],
          ),
        );
      };

      await mount(
        t,
        request: const PendingSystemFillRequest(
          mode: 'credential_auth',
          appId: 'com.example.app',
        ),
      );
      final searchField = find.byType(EditableText);
      await t.enterText(searchField, 'old');
      await t.pump(const Duration(milliseconds: 250));
      await t.enterText(searchField, 'new');
      await t.pump(const Duration(milliseconds: 250));

      fast.complete(
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'Synthetic',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-new',
              title: 'Fresh Entry',
              username: 'fresh@example.invalid',
              primaryDisplay: 'Fresh Entry',
              hasTotp: false,
              matchLevel: SystemAutofillMatchLevelView.host,
              requiresConfirmation: false,
            ),
          ],
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Fresh Entry'), findsOneWidget);

      slow.complete(
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'Synthetic',
          showAppSearch: true,
          items: [
            SystemAutofillCandidateView(
              entryToken: 'tok-old',
              title: 'Stale Entry',
              username: 'stale@example.invalid',
              primaryDisplay: 'Stale Entry',
              hasTotp: false,
              matchLevel: SystemAutofillMatchLevelView.host,
              requiresConfirmation: false,
            ),
          ],
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Fresh Entry'), findsOneWidget);
      expect(find.text('Stale Entry'), findsNothing);
    });
  });

  group('Android credential_save flows', () {
    CredentialSaveView makeSaveView({
      String saveId = 'android-save-1',
      String? suggestedEntryId = 'entry-1',
      List<CredentialSaveEntryView>? entries,
    }) => CredentialSaveView(
      saveId: saveId,
      requestId: saveId,
      session: 'session-1',
      originLabel: 'com.example.bank',
      topOrigin: 'com.example.bank',
      crossSiteIframe: false,
      isAndroid: true,
      mode: CredentialSaveModeView.updatePassword,
      capturedKind: CredentialCaptureKindView.changePassword,
      prefillTitle: 'Bank',
      prefillUsername: 'alice@bank.example',
      prefillUrl: 'androidapp://com.example.bank',
      passwordLength: 14,
      suggestedEntryId: suggestedEntryId,
      entries:
          entries ??
          const [
            CredentialSaveEntryView(
              entryId: 'entry-1',
              groupId: 'root',
              title: 'Bank Main',
              username: 'alice@bank.example',
              matchLevel: CredentialMatchLevelView.app,
              sameUsername: true,
              matchedCurrentPassword: true,
              requiresCrossSiteConfirm: false,
            ),
            CredentialSaveEntryView(
              entryId: 'entry-2',
              groupId: 'root',
              title: 'Bank Work',
              username: 'work@bank.example',
              matchLevel: CredentialMatchLevelView.app,
              sameUsername: false,
              matchedCurrentPassword: false,
              requiresCrossSiteConfirm: false,
            ),
          ],
      phase: const CredentialSavePhaseView.pendingConfirm(),
      canSave: true,
    );

    Future<List<MethodCall>> mountSave(
      WidgetTester tester, {
      required PendingSystemFillRequest request,
      required CredentialSaveView? Function(String? saveId) readSave,
      Future<CredentialSaveOutcomeView> Function(
        CredentialSaveConfirmInput input,
      )?
      confirmSave,
      void Function(String saveId)? cancelSave,
      Object? Function(MethodCall call)? onBridge,
    }) async {
      final bridgeCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('keeva/system_fill'),
        (call) async {
          bridgeCalls.add(call);
          return onBridge?.call(call);
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('keeva/system_fill'),
          null,
        );
      });
      final host = EffectHost(
        _Platform(),
        observeSystemEvents: false,
        attachUiFn: api.uiHub.attach,
        detachUiFn: api.uiHub.detach,
      );
      addTearDown(host.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleZh,
          theme: keevaTheme(brightness: Brightness.light)
              .copyWith(platform: TargetPlatform.android),
          home: AutofillFlowPage(
            host: host,
            bridge: const AndroidFillBridge(),
            request: request,
            clock: () => BigInt.from(12_345),
            credentialSaveViewFn: readSave,
            canSaveCredentialFn: (input) => true,
            confirmCredentialSaveFn: confirmSave,
            cancelCredentialSaveFn: cancelSave,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return bridgeCalls;
    }

    testWidgets(
      'credential_save unlocks, renders CredentialSaveContent, confirms and calls completeCredentialSave',
      (tester) async {
        api.phase = AccessPhase.locked;
        final confirmed = <CredentialSaveConfirmInput>[];
        final calls = await mountSave(
          tester,
          request: const PendingSystemFillRequest(
            mode: 'credential_save',
            saveId: 'android-save-1',
          ),
          readSave: (id) => id == 'android-save-1' ? makeSaveView() : null,
          confirmSave: (input) async {
            confirmed.add(input);
            return const CredentialSaveOutcomeView.saved(updated: true);
          },
          onBridge: (call) => call.method == 'completeCredentialSave'
              ? const {'status': 'done'}
              : null,
        );

        expect(find.byType(UnlockPage), findsOneWidget);

        api.phase = AccessPhase.unlocked;
        api.uiHub.bump(access: true);
        await tester.pumpAndSettle();

        expect(find.text('更新密码'), findsOneWidget);
        expect(find.textContaining('旧密码匹配'), findsOneWidget);
        await tester.tap(find.byKey(const Key('credential-save-confirm')));
        await tester.pump();

        expect(confirmed, const [
          CredentialSaveConfirmInput(
            saveId: 'android-save-1',
            target: CredentialSaveTargetInput.existing(entryId: 'entry-1'),
            crossSiteConfirmed: false,
          ),
        ]);
        expect(
          calls.where((c) => c.method == 'completeCredentialSave').length,
          1,
        );
        expect(
          calls
              .singleWhere((c) => c.method == 'completeCredentialSave')
              .arguments,
          const {'saveId': 'android-save-1'},
        );
      },
    );

    testWidgets(
      'credential_save_credman ambiguous multi-account requires tap and cancel clears Rust session',
      (tester) async {
        api.phase = AccessPhase.unlocked;
        final cancelled = <String>[];
        final calls = await mountSave(
          tester,
          request: const PendingSystemFillRequest(
            mode: 'credential_save_credman',
            saveId: 'credman-save-1',
          ),
          readSave: (id) => makeSaveView(
            saveId: id ?? 'credman-save-1',
            suggestedEntryId: null,
          ),
          cancelSave: cancelled.add,
        );

        expect(
          tester
              .widget<KButton>(find.byKey(const Key('credential-save-confirm')))
              .onPressed,
          isNull,
        );

        await tester.tap(
          find.byKey(const Key('credential-save-target-entry-2')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<KButton>(find.byKey(const Key('credential-save-confirm')))
              .onPressed,
          isNotNull,
        );

        await tester.tap(find.byKey(const Key('credential-save-cancel')));
        await tester.pumpAndSettle();

        expect(cancelled, ['credman-save-1']);
        expect(calls.any((c) => c.method == 'cancelFill'), isTrue);
      },
    );

    testWidgets(
      'credential_save with missing view on unlock cancels immediately',
      (tester) async {
        api.phase = AccessPhase.unlocked;
        final calls = await mountSave(
          tester,
          request: const PendingSystemFillRequest(
            mode: 'credential_save',
            saveId: 'expired-save',
          ),
          readSave: (_) => null,
        );

        expect(calls.any((c) => c.method == 'cancelFill'), isTrue);
      },
    );

    testWidgets(
      'credential_save cancelled while locked wipes Rust session before cancelFill',
      (tester) async {
        api.phase = AccessPhase.locked;
        final cancelled = <String>[];
        final calls = await mountSave(
          tester,
          request: const PendingSystemFillRequest(
            mode: 'credential_save',
            saveId: 'locked-save',
          ),
          readSave: (_) => makeSaveView(saveId: 'locked-save'),
          cancelSave: cancelled.add,
        );

        await tester.tap(find.byKey(const Key('autofill-cancel')));
        await tester.pumpAndSettle();

        expect(cancelled, ['locked-save']);
        expect(calls.any((c) => c.method == 'cancelFill'), isTrue);
      },
    );
  });
}
