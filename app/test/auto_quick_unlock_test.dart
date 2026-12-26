import 'dart:async';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_shell.dart';
import 'package:keeva/pages/autofill_picker.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart' show VaultSourceKindView;
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/ui_push_fixture.dart';
import 'support/l10n_test_helper.dart';

const _vault = VaultSummary(
  id: 'synthetic-vault',
  sourceKind: VaultSourceKindView.local,
  fileName: 'synthetic.kdbx',
  directory: '/synthetic',
  readOnly: false,
  canRevealInFileManager: false,
);

AccessView _lockedView({
  required bool autoQuickUnlockReady,
  bool quickEnabled = true,
}) => AccessView(
  biometric: BiometricMethod.windowsHello,
  phase: AccessPhase.locked,
  target: _vault,
  recent: const [_vault],
  actions: [
    const AccessAction(kind: AccessIntentKind.openFile, enabled: true),
    const AccessAction(
      kind: AccessIntentKind.unlockWithPassword,
      id: 'synthetic-vault',
      enabled: true,
    ),
    AccessAction(
      kind: AccessIntentKind.quickUnlock,
      id: 'synthetic-vault',
      enabled: quickEnabled,
    ),
  ],
  autoQuickUnlockReady: autoQuickUnlockReady,
);

class _FakePlatform extends PlatformChannel {
  const _FakePlatform();

  @override
  Stream<DroppedFile> fileDrops() => const Stream.empty();

  @override
  Future<void> setMenuItems(
    Map<String, bool> items, {
    Map<String, String> references = const {},
    Map<String, bool> visibility = const {},
  }) async {}

  @override
  Future<void> activateWindow() async {}

  @override
  Future<void> setSecureInputActive(bool active) async {}

  @override
  Future<void> closeWindow() async {
    throw MissingPluginException('unused in test');
  }
}

class _FakeAndroidFillBridge extends AndroidFillBridge {
  int cancelCalls = 0;

  @override
  Future<void> cancelFill() async {
    cancelCalls++;
  }
}

PendingSystemFillRequest _fillRequest(String label) => PendingSystemFillRequest(
  mode: 'credential_auth',
  targetLabel: label,
  webDomain: 'synthetic.example',
);

Widget _app(Widget child, {TargetPlatform platform = TargetPlatform.windows}) =>
    MaterialApp(
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: kTestSupportedLocales,
      locale: kTestLocaleZh,
      theme: keevaTheme(brightness: Brightness.light)
          .copyWith(platform: platform),
      home: Scaffold(body: child),
    );

Future<void> _pumpFrames(WidgetTester tester, [int count = 3]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump();
  }
}

void main() {
  group('UnlockPage auto quick unlock presentation boundary', () {
    testWidgets(
      'triggers only when autoQuickUnlockReady is true and intro is done',
      (tester) async {
        final attempts = <UnlockPresentationView>[];
        var inputs = 0;
        final ready = ValueNotifier<bool>(false);
        addTearDown(ready.dispose);

        await tester.pumpWidget(
          _app(
            ValueListenableBuilder<bool>(
              valueListenable: ready,
              builder: (_, isReady, _) => UnlockPage(
                view: _lockedView(autoQuickUnlockReady: isReady),
                onIntent: (_) {},
                onCreate: () {},
                onTryAutoQuickUnlock: (presentation) async {
                  attempts.add(presentation);
                },
                onAutoQuickUnlockInput: () => inputs++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(attempts, isEmpty);

        ready.value = true;
        await _pumpFrames(tester);
        expect(attempts, const [
          UnlockPresentationView(
            introDone: true,
            pageUnobstructed: true,
            hasPasswordDraft: false,
          ),
        ]);
        expect(inputs, 0);
      },
    );

    testWidgets(
      'reports password input and draft / obstruction facts cleanly',
      (tester) async {
        final attempts = <UnlockPresentationView>[];
        var inputs = 0;
        var unobstructed = false;

        await tester.pumpWidget(
          _app(
            UnlockPage(
              view: _lockedView(autoQuickUnlockReady: true),
              onIntent: (_) {},
              onCreate: () {},
              isAutoQuickUnlockUnobstructed: () => unobstructed,
              onTryAutoQuickUnlock: (presentation) async {
                attempts.add(presentation);
              },
              onAutoQuickUnlockInput: () => inputs++,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(attempts, const [
          UnlockPresentationView(
            introDone: true,
            pageUnobstructed: false,
            hasPasswordDraft: false,
          ),
        ]);

        await tester.enterText(find.byKey(const Key('password')), 'draft-pw');
        await _pumpFrames(tester);
        expect(inputs, greaterThanOrEqualTo(1));
      },
    );

    testWidgets(
      'disables quick-unlock button when biometrics become unavailable and restores it on recovery',
      (tester) async {
        final layouts = [
          (TargetPlatform.macOS, const Size(800, 640)),
          (TargetPlatform.android, const Size(360, 740)),
        ];
        for (final (platform, size) in layouts) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final intents = <AccessIntent>[];
          final view = ValueNotifier<AccessView>(
            const AccessView(
              biometric: BiometricMethod.touchId,
              phase: AccessPhase.locked,
              target: _vault,
              recent: [_vault],
              actions: [
                AccessAction(kind: AccessIntentKind.openFile, enabled: true),
                AccessAction(
                  kind: AccessIntentKind.unlockWithPassword,
                  id: 'synthetic-vault',
                  enabled: true,
                ),
                AccessAction(
                  kind: AccessIntentKind.quickUnlock,
                  id: 'synthetic-vault',
                  enabled: true,
                ),
              ],
              autoQuickUnlockReady: false,
            ),
          );
          addTearDown(view.dispose);

          await tester.pumpWidget(
            _app(
              ValueListenableBuilder<AccessView>(
                valueListenable: view,
                builder: (_, current, _) => UnlockPage(
                  view: current,
                  onIntent: intents.add,
                  onCreate: () {},
                ),
              ),
              platform: platform,
            ),
          );
          await tester.pumpAndSettle();
          final button = find.byKey(const Key('quick-unlock'));
          expect(button, findsOneWidget);
          expect(tester.widget<KButton>(button).onPressed, isNotNull);

          view.value = const AccessView(
            biometric: null,
            phase: AccessPhase.locked,
            target: _vault,
            recent: [_vault],
            actions: [
              AccessAction(kind: AccessIntentKind.openFile, enabled: true),
              AccessAction(
                kind: AccessIntentKind.unlockWithPassword,
                id: 'synthetic-vault',
                enabled: true,
              ),
              AccessAction(
                kind: AccessIntentKind.quickUnlock,
                id: 'synthetic-vault',
                enabled: false,
              ),
            ],
            autoQuickUnlockReady: false,
          );
          await tester.pumpAndSettle();
          expect(button, findsOneWidget);
          expect(tester.widget<KButton>(button).onPressed, isNull);
          await tester.tap(button, warnIfMissed: false);
          await tester.pump();
          expect(intents, isEmpty);

          view.value = const AccessView(
            biometric: BiometricMethod.touchId,
            phase: AccessPhase.locked,
            target: _vault,
            recent: [_vault],
            actions: [
              AccessAction(kind: AccessIntentKind.openFile, enabled: true),
              AccessAction(
                kind: AccessIntentKind.unlockWithPassword,
                id: 'synthetic-vault',
                enabled: true,
              ),
              AccessAction(
                kind: AccessIntentKind.quickUnlock,
                id: 'synthetic-vault',
                enabled: true,
              ),
            ],
            autoQuickUnlockReady: false,
          );
          await tester.pumpAndSettle();
          expect(button, findsOneWidget);
          expect(tester.widget<KButton>(button).onPressed, isNotNull);
          await tester.tap(button);
          await tester.pump();
          expect(intents.single.kind, AccessIntentKind.quickUnlock);
          expect(intents.single.id, 'synthetic-vault');
        }
      },
    );
  });

  group('AppShell and AutofillFlowPage boundary reporting', () {
    final api = AccessFixture();

    setUpAll(() {
      RustLib.initMock(api: api);
    });

    setUp(() {
      api
        ..phase = AccessPhase.locked
        ..target = _vault
        ..recent = const [_vault]
        ..biometric = BiometricMethod.windowsHello
        ..quick = true
        ..autoQuickUnlockReady = false
        ..visibilityReports.clear()
        ..autoQuickUnlockInputReports = 0
        ..autoQuickUnlockAutofillArms = 0
        ..autoQuickUnlockTries.clear();
    });

    testWidgets('AppShell forwards lifecycle visibility transitions to Rust', (
      tester,
    ) async {
      final platform = _FakePlatform();
      final host = EffectHost(platform, observeSystemEvents: false);
      addTearDown(host.dispose);

      await tester.pumpWidget(_app(AppShell(host: host, platform: platform)));
      await tester.pumpAndSettle();

      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _pumpFrames(tester);

      expect(api.visibilityReports.map((entry) => entry.$1).toList(), const [
        WindowVisibilityView.inactive,
        WindowVisibilityView.hidden,
        WindowVisibilityView.hidden,
        WindowVisibilityView.hidden,
        WindowVisibilityView.inactive,
        WindowVisibilityView.foreground,
        WindowVisibilityView.inactive,
        WindowVisibilityView.hidden,
        WindowVisibilityView.hidden,
        WindowVisibilityView.detached,
      ]);
      expect(api.autoQuickUnlockTries, isEmpty);
    });

    testWidgets(
      'AppShell reports foreground visibility on isReattach even when lifecycleState is null',
      (tester) async {
        final platform = _FakePlatform();
        final hub = FakeUiPushHub()..setPending(isReattach: true);
        addTearDown(hub.reset);
        final host = EffectHost(
          platform,
          attachUiFn: hub.attach,
          detachUiFn: hub.detach,
        );
        addTearDown(host.dispose);

        await tester.pumpWidget(_app(AppShell(host: host, platform: platform)));
        await tester.pumpAndSettle();

        expect(api.visibilityReports.map((entry) => entry.$1).toList(), const [
          WindowVisibilityView.foreground,
        ]);
      },
    );

    testWidgets(
      'AppShell reports initial lifecycle visibility on mount when lifecycleState is set',
      (tester) async {
        final previous = tester.binding.lifecycleState;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        addTearDown(() {
          if (previous != null) {
            tester.binding.handleAppLifecycleStateChanged(previous);
          }
        });
        final platform = _FakePlatform();
        final host = EffectHost(platform, observeSystemEvents: false);
        addTearDown(host.dispose);

        await tester.pumpWidget(_app(AppShell(host: host, platform: platform)));
        await tester.pumpAndSettle();

        expect(api.visibilityReports.map((entry) => entry.$1).toList(), const [
          WindowVisibilityView.foreground,
        ]);
      },
    );

    testWidgets(
      'AutofillFlowPage respects manual lock readiness, arms on new request, and reports cancel input',
      (tester) async {
        final platform = _FakePlatform();
        final host = EffectHost(
          platform,
          observeSystemEvents: false,
          attachUiFn: api.uiHub.attach,
          detachUiFn: api.uiHub.detach,
        );
        addTearDown(host.dispose);
        final bridge = _FakeAndroidFillBridge();
        final request = ValueNotifier<PendingSystemFillRequest>(
          _fillRequest('app-one.example'),
        );
        addTearDown(request.dispose);

        await tester.pumpWidget(
          _app(
            ValueListenableBuilder<PendingSystemFillRequest>(
              valueListenable: request,
              builder: (_, req, _) =>
                  AutofillFlowPage(host: host, bridge: bridge, request: req),
            ),
            platform: TargetPlatform.android,
          ),
        );
        await tester.pumpAndSettle();

        // After a manual lock Rust leaves autoQuickUnlockReady=false, so autofill must not auto-prompt.
        api.uiHub.bumpAll();
        api.uiHub.emitNotice(
          const GlobalNoticeView.locked(reason: LockReasonView.manual),
        );
        await _pumpFrames(tester);
        expect(api.autoQuickUnlockTries, isEmpty);

        // A new locked autofill request explicitly asks Rust to arm.
        request.value = _fillRequest('app-two.example');
        await _pumpFrames(tester);
        expect(api.autoQuickUnlockAutofillArms, 1);

        // Lifecycle transitions forward to Rust.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _pumpFrames(tester);
        expect(api.visibilityReports.map((entry) => entry.$1).toList(), const [
          WindowVisibilityView.hidden,
          WindowVisibilityView.inactive,
          WindowVisibilityView.foreground,
        ]);

        // Cancel reports user input so Rust disarms.
        await tester.tap(find.byKey(const Key('autofill-cancel')));
        await _pumpFrames(tester);
        expect(api.autoQuickUnlockInputReports, 1);
        expect(bridge.cancelCalls, 1);
      },
    );
  });

  group('EffectHost notice ordering', () {
    testWidgets(
      'delivers GlobalNoticeView synchronously from UiPushFrameView',
      (tester) async {
        final platform = _FakePlatform();
        final frames = StreamController<UiPushFrameView>.broadcast(sync: true);
        addTearDown(frames.close);
        final host = EffectHost(
          platform,
          observeSystemEvents: false,
          attachUiFn: (_) => frames.stream,
          detachUiFn: (_) {},
        );
        addTearDown(host.dispose);

        final received = <GlobalNoticeView>[];
        final sub = host.notices.listen(received.add);
        addTearDown(sub.cancel);

        frames.add(
          UiPushFrameView.delta(
            revisions: DomainRevisionsView(
              access: BigInt.zero,
              workspace: BigInt.zero,
              settings: BigInt.zero,
              autofill: BigInt.zero,
              diagnostics: BigInt.zero,
              update: BigInt.zero,
            ),
            notices: const [
              GlobalNoticeView.locked(reason: LockReasonView.manual),
            ],
          ),
        );

        expect(received, const [
          GlobalNoticeView.locked(reason: LockReasonView.manual),
        ]);
      },
    );
  });
}
