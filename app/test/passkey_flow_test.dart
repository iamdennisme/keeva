import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/autofill_picker.dart';
import 'package:keeva/pages/passkey_flow_views.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/passkey.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/update.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/l10n_test_helper.dart';

class _PasskeyTestApi implements RustLibApi {
  AccessPhase phase = AccessPhase.unlocked;

  final _updateState = UpdateStateView(
    currentVersion: '1.1.1',
    currentBuild: BigInt.from(4),
    phase: UpdatePhaseView.idle,
    downloadedBytes: BigInt.zero,
    totalBytes: BigInt.zero,
    showBanner: false,
  );

  @override
  UpdateStateView crateApiUpdateUpdateState() => _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCheck({
    required bool manual,
  }) async => _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateDownload() async => _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCancelDownload() async =>
      _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateInstall() async => _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateRemindLater() async =>
      _updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateSkipVersion() async =>
      _updateState;

  @override
  Future<bool> crateApiUpdateSetAutoCheckUpdates({
    required bool enabled,
  }) async => true;

  @override
  Future<bool> crateApiUpdateOpenAboutLink({
    required AboutLinkView link,
  }) async => true;

  @override
  bool crateApiRemoteIsLanHttpWebdavUrl({required String url}) => false;

  @override
  AccessView crateApiAccessAccessView() => AccessView(
    phase: phase,
    target: const VaultSummary(
      id: 'v-a',
      sourceKind: VaultSourceKindView.local,
      displayName: 'Vault A',
      fileName: 'a.kdbx',
      directory: '/synthetic',
      readOnly: false,
      canRevealInFileManager: true,
    ),
    recent: const [],
    actions: const [],
    autoQuickUnlockReady: false,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoopPlatform extends PlatformChannel {
  const _NoopPlatform();
  @override
  Future<WindowInsets?> probeWindowInsets() async => null;
  @override
  Stream<WindowInsets> windowInsetsChanges() => const Stream.empty();
  @override
  Future<void> reattachEventStream() async {}
}

class _RecordingBridge extends AndroidFillBridge {
  final completeCreateCalls = <String>[];
  final completeAssertCalls = <({String token, bool confirmed})>[];
  int cancelCalls = 0;

  @override
  Future<SystemFillCompletion> completePasskeyAssert({
    required String entryToken,
    String? title,
    String? username,
    bool confirmed = false,
  }) async {
    completeAssertCalls.add((token: entryToken, confirmed: confirmed));
    return const SystemFillCompletion(SystemFillStatus.done);
  }

  @override
  Future<SystemFillCompletion> completePasskeyCreate({
    required String sessionId,
  }) async {
    completeCreateCalls.add(sessionId);
    return const SystemFillCompletion(SystemFillStatus.done);
  }

  @override
  Future<void> cancelFill() async {
    cancelCalls++;
  }
}

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: kTestSupportedLocales,
  locale: kTestLocaleZh,
  theme: keevaTheme(brightness: Brightness.light),
  home: Scaffold(body: child),
);

PasskeyCreatePreviewView _preview({
  bool canSave = true,
  PasskeyBlockReasonView? blockReason,
  bool originVerifiedByBrowser = false,
  List<PasskeyCreateCandidateView> candidates = const [],
}) => PasskeyCreatePreviewView(
  sessionId: 'sess-1',
  rpId: 'example.invalid',
  rpName: 'Example',
  originLabel: originVerifiedByBrowser
      ? 'https://example.invalid'
      : 'android:apk-key-hash:synthetic',
  appId: 'com.synthetic.app',
  originVerifiedByBrowser: originVerifiedByBrowser,
  username: 'alice@example.invalid',
  userDisplayName: 'Alice',
  prefillTitle: 'Example',
  prefillUsername: 'alice@example.invalid',
  prefillUrl: 'https://example.invalid',
  candidates: candidates,
  canSave: canSave,
  blockReason: blockReason,
);

void main() {
  final api = _PasskeyTestApi();
  RustLib.initMock(api: api);

  testWidgets(
    'PasskeyOriginSummaryCard shows package name, rpId, and native warning when unverified',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          const PasskeyOriginSummaryCard(
            rpId: 'example.invalid',
            originLabel: 'android:apk-key-hash:synthetic',
            originVerifiedByBrowser: false,
            appId: 'com.synthetic.app',
          ),
        ),
      );
      expect(find.text('example.invalid'), findsOneWidget);
      expect(find.text('未验证来源 · com.synthetic.app'), findsOneWidget);
      expect(
        find.byKey(const Key('passkey-origin-unverified-warning')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _wrap(
          const PasskeyOriginSummaryCard(
            rpId: 'example.invalid',
            originLabel: 'https://example.invalid',
            originVerifiedByBrowser: true,
            appId: 'com.android.chrome',
          ),
        ),
      );
      expect(
        find.byKey(const Key('passkey-origin-unverified-warning')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'PasskeyCreateFlowView blocks creation when read-only and requires overwrite confirmation for existing passkey',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            PasskeyCreateFlowView(
              preview: _preview(
                canSave: false,
                blockReason: PasskeyBlockReasonView.readOnly,
              ),
              busy: false,
              saving: false,
              onCancel: () {},
              onConfirmExisting: (_, _) {},
              onConfirmNewLogin: (_, _, _) {},
            ),
          ),
        );
        expect(find.byKey(const Key('passkey-create-blocked')), findsOneWidget);
        expect(find.textContaining('只读'), findsOneWidget);

        PasskeyCreateCandidateView? confirmedCandidate;
        bool? confirmedOverwrite;
        const candidate = PasskeyCreateCandidateView(
          entryId: 's/e-existing',
          title: 'Example Account',
          username: 'alice@example.invalid',
          hasExistingPasskey: true,
          existingPasskeyRpId: 'example.invalid',
        );
        await tester.pumpWidget(
          _wrap(
            PasskeyCreateFlowView(
              preview: _preview(candidates: const [candidate]),
              busy: false,
              saving: false,
              onCancel: () {},
              onConfirmExisting: (c, overwrite) {
                confirmedCandidate = c;
                confirmedOverwrite = overwrite;
              },
              onConfirmNewLogin: (_, _, _) {},
            ),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey('passkey-bind-s/e-existing')),
        );
        await tester.pump();
        expect(confirmedCandidate, isNull);
        expect(
          find.byKey(const Key('passkey-overwrite-confirm')),
          findsOneWidget,
        );
        expect(find.text('替换通行密钥？'), findsOneWidget);
        expect(find.text('旧密钥会保留在历史记录中。'), findsOneWidget);

        await tester.tap(find.text('替换'));
        await tester.pump();
        expect(confirmedCandidate, candidate);
        expect(confirmedOverwrite, isTrue);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'AutofillFlowPage passkey_create never completes registration when save fails or is uncertain',
    (tester) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      final bridge = _RecordingBridge();

      await tester.pumpWidget(
        _wrap(
          AutofillFlowPage(
            host: host,
            bridge: bridge,
            request: const PendingSystemFillRequest(
              mode: 'passkey_create',
              appId: 'com.android.chrome',
              rawCallingOrigin: 'https://example.invalid',
              requestJson: '{}',
            ),
            clock: () => BigInt.from(1000),
            passkeyPrepareCreateFn: (_, _) =>
                _preview(originVerifiedByBrowser: true, candidates: const []),
            passkeyConfirmCreateFn: (_, _) async =>
                const PasskeyCreateOutcomeView.failed(
                  issue: DraftSaveIssueView.outcomeUncertain,
                ),
            passkeyCancelCreateFn: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('passkey-create-new-submit')));
      await tester.pumpAndSettle();

      expect(bridge.completeCreateCalls, isEmpty);
      expect(find.byKey(const Key('passkey-create-error')), findsOneWidget);
    },
  );

  testWidgets(
    'AutofillFlowPage passkey_create completes registration only after PasskeyCreated event',
    (tester) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      final bridge = _RecordingBridge();

      await tester.pumpWidget(
        _wrap(
          AutofillFlowPage(
            host: host,
            bridge: bridge,
            request: const PendingSystemFillRequest(
              mode: 'passkey_create',
              appId: 'com.android.chrome',
              rawCallingOrigin: 'https://example.invalid',
              requestJson: '{}',
            ),
            clock: () => BigInt.from(1000),
            passkeyPrepareCreateFn: (_, _) =>
                _preview(originVerifiedByBrowser: true, candidates: const []),
            passkeyConfirmCreateFn: (_, _) async =>
                const PasskeyCreateOutcomeView.created(sessionId: 'sess-1'),
            passkeyCancelCreateFn: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('passkey-create-new-submit')));
      await tester.pumpAndSettle();

      expect(bridge.completeCreateCalls, ['sess-1']);
      expect(find.byKey(const Key('passkey-create-error')), findsNothing);
    },
  );

  testWidgets(
    'AutofillFlowPage passkey_assert requires confirmation when candidate requests it and completes after accept',
    (tester) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      final bridge = _RecordingBridge();

      await tester.pumpWidget(
        _wrap(
          AutofillFlowPage(
            host: host,
            bridge: bridge,
            request: const PendingSystemFillRequest(
              mode: 'passkey_assert',
              appId: 'com.synthetic.app',
              rawCallingOrigin: 'android:apk-key-hash:synthetic',
              requestJson: '{}',
            ),
            clock: () => BigInt.from(1000),
            passkeyQueryAssertFn: (_, _) =>
                const PasskeyAssertQueryResultView.candidates(
                  rpId: 'example.invalid',
                  originLabel: 'android:apk-key-hash:synthetic',
                  appId: 'com.synthetic.app',
                  originVerifiedByBrowser: false,
                  items: [
                    PasskeyAssertCandidateView(
                      token: 'tok-confirm',
                      entryTitle: 'Example Login',
                      rpId: 'example.invalid',
                      username: 'alice@example.invalid',
                      credentialId: 'cred-1',
                      requiresConfirmation: true,
                    ),
                    PasskeyAssertCandidateView(
                      token: 'tok-direct',
                      entryTitle: 'Direct Login',
                      rpId: 'example.invalid',
                      username: 'bob@example.invalid',
                      credentialId: 'cred-2',
                      requiresConfirmation: false,
                    ),
                  ],
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('passkey-assert-tok-confirm')),
      );
      await tester.pumpAndSettle();
      expect(bridge.completeAssertCalls, isEmpty);
      expect(find.text('通行密钥'), findsWidgets);

      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(bridge.completeAssertCalls, [
        (token: 'tok-confirm', confirmed: true),
      ]);

      await tester.tap(find.byKey(const ValueKey('passkey-assert-tok-direct')));
      await tester.pumpAndSettle();
      expect(bridge.completeAssertCalls, [
        (token: 'tok-confirm', confirmed: true),
        (token: 'tok-direct', confirmed: false),
      ]);
    },
  );
}
