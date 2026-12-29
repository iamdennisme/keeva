import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/credential_save.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/l10n_test_helper.dart';
import 'support/ui_push_fixture.dart';

class _NoopPlatform extends PlatformChannel {
  const _NoopPlatform();
}

const _defaultEntries = [
  CredentialSaveEntryView(
    entryId: 'entry-alpha',
    groupId: 'group-work',
    title: 'Atlas 工作空间',
    username: 'lin@atlas.example',
    matchLevel: CredentialMatchLevelView.host,
    sameUsername: false,
    matchedCurrentPassword: false,
    requiresCrossSiteConfirm: false,
  ),
  CredentialSaveEntryView(
    entryId: 'entry-beacon',
    groupId: 'group-work',
    title: 'Beacon 账号',
    username: 'demo@beacon.example',
    matchLevel: CredentialMatchLevelView.host,
    sameUsername: true,
    matchedCurrentPassword: true,
    requiresCrossSiteConfirm: false,
  ),
];

CredentialSaveView _saveView({
  String saveId = 'save-1',
  String requestId = 'request-1',
  String session = 'synthetic-session',
  String topOrigin = 'https://accounts.beacon.example',
  String? originLabel,
  bool crossSiteIframe = false,
  bool isAndroid = false,
  CredentialSaveModeView mode = CredentialSaveModeView.updatePassword,
  CredentialCaptureKindView capturedKind =
      CredentialCaptureKindView.changePassword,
  String prefillTitle = 'Beacon',
  String prefillUsername = 'demo@beacon.example',
  String prefillUrl = 'https://accounts.beacon.example/login',
  int passwordLength = 16,
  String? suggestedEntryId = 'entry-beacon',
  List<CredentialSaveEntryView>? entries,
  CredentialSavePhaseView phase =
      const CredentialSavePhaseView.pendingConfirm(),
  bool? canSave,
}) => CredentialSaveView(
  saveId: saveId,
  requestId: requestId,
  session: session,
  originLabel:
      originLabel ??
      (crossSiteIframe
          ? 'https://auth.partner.example'
          : 'https://accounts.beacon.example'),
  topOrigin: topOrigin,
  crossSiteIframe: crossSiteIframe,
  isAndroid: isAndroid,
  mode: mode,
  capturedKind: capturedKind,
  prefillTitle: prefillTitle,
  prefillUsername: prefillUsername,
  prefillUrl: prefillUrl,
  passwordLength: passwordLength,
  suggestedEntryId: suggestedEntryId,
  entries: entries ?? _defaultEntries,
  phase: phase,
  canSave: canSave ?? phase is CredentialSavePhaseView_PendingConfirm,
);

class _SaveHarness {
  _SaveHarness(this.tester, {this.initialView})
    : hub = FakeUiPushHub(),
      currentView = initialView {
    host = EffectHost(
      const _NoopPlatform(),
      observeSystemEvents: false,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    presenter = CredentialSavePresenter(
      host: host,
      contextGetter: () => context,
      canPresent: () => canPresent,
      readSave: () => currentView,
      canSave: (input) =>
          onCanSave?.call(input) ?? (currentView?.canSave ?? false),
      confirmSave: (input) async {
        confirmations.add(input);
        final res =
            await onConfirm?.call(input) ??
            const CredentialSaveOutcomeView.unchanged();
        hub.bump(autofill: true);
        return res;
      },
      cancelSave: (saveId) {
        cancels.add(saveId);
        onCancel?.call(saveId);
        hub.bump(autofill: true);
      },
      dismissSave: (saveId) {
        dismisses.add(saveId);
        onDismiss?.call(saveId);
        hub.bump(autofill: true);
      },
      retryReadback: (session, saveId) async {
        readbackRetries.add((session: session, saveId: saveId));
        final res =
            await onRetryReadback?.call(session, saveId) ??
            const CredentialSaveOutcomeView.unchanged();
        hub.bump(autofill: true);
        return res;
      },
    );
  }

  final WidgetTester tester;
  final CredentialSaveView? initialView;
  final FakeUiPushHub hub;
  late final EffectHost host;
  late final CredentialSavePresenter presenter;

  CredentialSaveView? currentView;
  BuildContext? context;
  bool canPresent = true;

  final confirmations = <CredentialSaveConfirmInput>[];
  final cancels = <String>[];
  final dismisses = <String>[];
  final readbackRetries = <({String session, String saveId})>[];

  bool Function(CredentialSaveConfirmInput input)? onCanSave;
  FutureOr<CredentialSaveOutcomeView> Function(
    CredentialSaveConfirmInput input,
  )?
  onConfirm;
  void Function(String saveId)? onCancel;
  void Function(String saveId)? onDismiss;
  FutureOr<CredentialSaveOutcomeView> Function(String session, String saveId)?
  onRetryReadback;

  Future<void> mount({
    Size size = const Size(1280, 900),
    double textScale = 1.0,
    bool settle = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      try {
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        presenter.dispose();
        host.dispose();
        hub.reset();
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        theme: keevaTheme(brightness: Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (captured) {
              context = captured;
              return const Text('Synthetic workspace');
            },
          ),
        ),
      ),
    );
    presenter.refresh(currentView);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pushView(CredentialSaveView? next, {bool settle = true}) async {
    currentView = next;
    hub.bump(autofill: true);
    presenter.refresh(next);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }
  }
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tap(WidgetTester tester, String key) async {
  final target = _key(key);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'updatePassword defaults to suggested entry, shows old-password match badge, and submits update with toast',
    (tester) async {
      final harness = _SaveHarness(tester, initialView: _saveView());
      harness.onConfirm = (_) {
        harness.currentView = _saveView(
          phase: const CredentialSavePhaseView.completed(
            entryId: 'entry-beacon',
            groupId: 'group-work',
            updated: true,
          ),
        );
        return const CredentialSaveOutcomeView.saved(updated: true);
      };
      await harness.mount();

      expect(find.byType(CredentialSaveDialog), findsOneWidget);
      expect(find.text('更新密码'), findsOneWidget);
      expect(find.text('https://accounts.beacon.example'), findsOneWidget);
      expect(find.text('demo@beacon.example'), findsOneWidget);
      expect(find.text('••••••（16 位）'), findsOneWidget);
      expect(find.text('原密码将自动保留在条目历史记录中'), findsOneWidget);
      expect(find.textContaining('旧密码匹配'), findsOneWidget);
      expect(
        tester
            .widget<KChoice>(_key('credential-save-target-entry-beacon'))
            .selected,
        isTrue,
      );
      expect(find.text('确认更新'), findsOneWidget);

      await _tap(tester, 'credential-save-confirm');

      expect(harness.confirmations, const [
        CredentialSaveConfirmInput(
          saveId: 'save-1',
          target: CredentialSaveTargetInput.existing(entryId: 'entry-beacon'),
          crossSiteConfirmed: false,
        ),
      ]);
      expect(find.text('已更新密码（旧密码已保留在历史记录中）'), findsOneWidget);
      expect(find.text('密码已更新'), findsNothing);
      expect(harness.dismisses, ['save-1']);
    },
  );

  testWidgets(
    'ambiguous multi-account update leaves no entry preselected until user taps one',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(suggestedEntryId: null),
      );
      await harness.mount();

      expect(
        tester
            .widget<KChoice>(_key('credential-save-target-entry-alpha'))
            .selected,
        isFalse,
      );
      expect(
        tester
            .widget<KChoice>(_key('credential-save-target-entry-beacon'))
            .selected,
        isFalse,
      );
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNull,
      );

      await _tap(tester, 'credential-save-target-entry-beacon');
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNotNull,
      );
      await _tap(tester, 'credential-save-confirm');

      expect(harness.confirmations, const [
        CredentialSaveConfirmInput(
          saveId: 'save-1',
          target: CredentialSaveTargetInput.existing(entryId: 'entry-beacon'),
          crossSiteConfirmed: false,
        ),
      ]);
    },
  );

  testWidgets(
    'single candidate without suggestedEntryId auto-selects the sole entry',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          suggestedEntryId: null,
          entries: [_defaultEntries.first],
        ),
      );
      await harness.mount();

      expect(
        tester
            .widget<KChoice>(_key('credential-save-target-entry-alpha'))
            .selected,
        isTrue,
      );
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'saveNew defaults to new login form with editable title, username, and url and shows save toast',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          mode: CredentialSaveModeView.saveNew,
          capturedKind: CredentialCaptureKindView.signup,
          entries: const [],
          suggestedEntryId: null,
        ),
      );
      harness.onConfirm = (_) {
        harness.currentView = _saveView(
          mode: CredentialSaveModeView.saveNew,
          entries: const [],
          suggestedEntryId: null,
          phase: const CredentialSavePhaseView.completed(
            entryId: 'entry-created',
            groupId: 'group-work',
            updated: false,
          ),
        );
        return const CredentialSaveOutcomeView.saved(updated: false);
      };
      await harness.mount();

      expect(find.text('保存新登录信息'), findsOneWidget);
      expect(_key('credential-save-mode-toggle'), findsNothing);
      expect(_key('credential-save-history-hint'), findsNothing);
      expect(find.text('确认保存'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: _key('credential-save-title'),
          matching: find.byType(EditableText),
        ),
        'Beacon 生产账号',
      );
      await tester.enterText(
        find.descendant(
          of: _key('credential-save-username'),
          matching: find.byType(EditableText),
        ),
        'newuser@beacon.example',
      );
      await tester.enterText(
        find.descendant(
          of: _key('credential-save-url'),
          matching: find.byType(EditableText),
        ),
        'https://accounts.beacon.example/signin',
      );
      await tester.pumpAndSettle();

      await _tap(tester, 'credential-save-confirm');

      expect(harness.confirmations, const [
        CredentialSaveConfirmInput(
          saveId: 'save-1',
          target: CredentialSaveTargetInput.newLogin(
            title: 'Beacon 生产账号',
            username: 'newuser@beacon.example',
            url: 'https://accounts.beacon.example/signin',
          ),
          crossSiteConfirmed: false,
        ),
      ]);
      expect(find.text('已保存登录信息'), findsOneWidget);
      expect(find.text('登录信息已保存'), findsNothing);
      expect(harness.dismisses, ['save-1']);
    },
  );

  testWidgets(
    'segmented toggle switches between updating existing entry and creating new login',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(mode: CredentialSaveModeView.saveNew),
      );
      await harness.mount();

      expect(find.text('保存新登录信息'), findsOneWidget);
      expect(_key('credential-save-mode-toggle'), findsOneWidget);
      expect(_key('credential-save-title'), findsOneWidget);

      await _tap(tester, 'credential-save-mode-existing');
      expect(find.text('更新密码'), findsOneWidget);
      expect(find.text('原密码将自动保留在条目历史记录中'), findsOneWidget);
      expect(find.text('确认更新'), findsOneWidget);
      expect(_key('credential-save-title'), findsNothing);

      await _tap(tester, 'credential-save-mode-new');
      expect(find.text('保存新登录信息'), findsOneWidget);
      expect(find.text('确认保存'), findsOneWidget);
      expect(_key('credential-save-title'), findsOneWidget);
    },
  );

  testWidgets(
    'cross-site iframe and cross-site target gate primary button until confirmed',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          crossSiteIframe: true,
          entries: const [
            CredentialSaveEntryView(
              entryId: 'entry-cross',
              groupId: 'group-work',
              title: 'Partner 账号',
              username: 'demo@partner.example',
              matchLevel: CredentialMatchLevelView.site,
              sameUsername: true,
              matchedCurrentPassword: false,
              requiresCrossSiteConfirm: true,
            ),
          ],
          suggestedEntryId: 'entry-cross',
        ),
      )..onCanSave = (input) => input.crossSiteConfirmed;
      await harness.mount();

      expect(_key('credential-save-cross-site-notice'), findsOneWidget);
      expect(find.text('确认将此密码写入当前所选条目'), findsOneWidget);
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNull,
      );

      await _tap(tester, 'credential-save-cross-site-confirm');
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNotNull,
      );

      await _tap(tester, 'credential-save-confirm');
      expect(harness.confirmations, const [
        CredentialSaveConfirmInput(
          saveId: 'save-1',
          target: CredentialSaveTargetInput.existing(entryId: 'entry-cross'),
          crossSiteConfirmed: true,
        ),
      ]);
    },
  );

  testWidgets(
    'non-iframe entry requiring cross-site confirm gates save until checkbox checked',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          crossSiteIframe: false,
          entries: const [
            CredentialSaveEntryView(
              entryId: 'entry-site',
              groupId: 'group-work',
              title: '子域名账号',
              username: 'demo@beacon.example',
              matchLevel: CredentialMatchLevelView.site,
              sameUsername: true,
              matchedCurrentPassword: false,
              requiresCrossSiteConfirm: true,
            ),
          ],
          suggestedEntryId: 'entry-site',
        ),
      )..onCanSave = (input) => input.crossSiteConfirmed;
      await harness.mount();

      expect(_key('credential-save-target-cross-site-notice'), findsOneWidget);
      expect(
        tester.widget<KButton>(_key('credential-save-confirm')).onPressed,
        isNull,
      );

      await _tap(tester, 'credential-save-cross-site-confirm');
      await _tap(tester, 'credential-save-confirm');
      expect(harness.confirmations.single.crossSiteConfirmed, isTrue);
    },
  );

  for (final useEscape in [false, true]) {
    testWidgets(
      'pending ${useEscape ? 'Escape' : 'cancel button'} calls cancelSave and closes',
      (tester) async {
        final harness = _SaveHarness(tester, initialView: _saveView());
        harness.onCancel = (_) => harness.currentView = null;
        await harness.mount();

        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(CredentialSaveDialog), findsOneWidget);

        if (useEscape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        } else {
          await _tap(tester, 'credential-save-cancel');
        }

        expect(harness.cancels, ['save-1']);
        expect(harness.confirmations, isEmpty);
        expect(find.byType(CredentialSaveDialog), findsNothing);
      },
    );
  }

  testWidgets('saving phase disables cancel/save and ignores Escape', (
    tester,
  ) async {
    final harness = _SaveHarness(
      tester,
      initialView: _saveView(phase: const CredentialSavePhaseView.saving()),
    );
    await harness.mount(settle: false);

    expect(find.text('正在保存…'), findsOneWidget);
    expect(_key('credential-save-confirm'), findsNothing);
    expect(_key('credential-save-cancel'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(CredentialSaveDialog), findsOneWidget);
    expect(harness.cancels, isEmpty);
    expect(harness.dismisses, isEmpty);
  });

  testWidgets(
    'readbackUncertain retries readback and closes on dismiss button',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          phase: const CredentialSavePhaseView.readbackUncertain(),
        ),
      );
      await harness.mount();

      expect(find.text('保存结果待确认'), findsOneWidget);
      expect(_key('credential-save-retry-readback'), findsOneWidget);
      expect(_key('credential-save-dismiss'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CredentialSaveDialog), findsOneWidget);

      await _tap(tester, 'credential-save-retry-readback');
      expect(harness.readbackRetries, [
        (session: 'synthetic-session', saveId: 'save-1'),
      ]);
      expect(harness.confirmations, isEmpty);

      harness.onDismiss = (_) => harness.currentView = null;
      await _tap(tester, 'credential-save-dismiss');
      expect(harness.dismisses, ['save-1']);
      expect(find.byType(CredentialSaveDialog), findsNothing);
    },
  );

  testWidgets(
    'completed phase shows completion message and calls dismissSave',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          phase: const CredentialSavePhaseView.completed(
            entryId: 'entry-beacon',
            groupId: 'group-work',
            updated: true,
          ),
        ),
      );
      harness.onDismiss = (_) => harness.currentView = null;
      await harness.mount();

      expect(find.text('密码已更新'), findsOneWidget);
      expect(find.text('已更新密码（旧密码已保留在历史记录中）'), findsOneWidget);
      expect(_key('credential-save-confirm'), findsNothing);

      await _tap(tester, 'credential-save-dismiss');
      expect(harness.dismisses, ['save-1']);
      expect(find.byType(CredentialSaveDialog), findsNothing);
    },
  );

  testWidgets(
    'failed phase displays Chinese error for readOnly and offlineCache and calls dismissSave',
    (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(
          phase: const CredentialSavePhaseView.failed(
            error: CredentialSaveErrorView.offlineCache,
          ),
        ),
      );
      harness.onDismiss = (_) => harness.currentView = null;
      await harness.mount();

      expect(find.text('无法保存登录信息'), findsOneWidget);
      expect(find.text('密码库为只读，无法保存'), findsOneWidget);
      expect(_key('credential-save-confirm'), findsNothing);

      await _tap(tester, 'credential-save-dismiss');
      expect(harness.dismisses, ['save-1']);
      expect(find.byType(CredentialSaveDialog), findsNothing);
    },
  );

  testWidgets('inline save error keeps dialog open and preserves input', (
    tester,
  ) async {
    final harness =
        _SaveHarness(
            tester,
            initialView: _saveView(
              mode: CredentialSaveModeView.saveNew,
              entries: const [],
              suggestedEntryId: null,
            ),
          )
          ..onConfirm = (_) => const CredentialSaveOutcomeView.failed(
            issue: DraftSaveIssueView.conflict,
          );
    await harness.mount();

    await tester.enterText(
      find.descendant(
        of: _key('credential-save-title'),
        matching: find.byType(EditableText),
      ),
      '冲突保留标题',
    );
    await tester.pumpAndSettle();

    await _tap(tester, 'credential-save-confirm');

    expect(_key('credential-save-inline-error'), findsOneWidget);
    expect(
      tester.widget<KNotice>(_key('credential-save-inline-error')).tone,
      KNoticeTone.error,
    );
    expect(find.byType(CredentialSaveDialog), findsOneWidget);
    final field = tester.widget<EditableText>(
      find.descendant(
        of: _key('credential-save-title'),
        matching: find.byType(EditableText),
      ),
    );
    expect(field.controller.text, '冲突保留标题');
  });

  testWidgets(
    'presenter gates display on canPresent and closes dialog when projection is revoked',
    (tester) async {
      final harness = _SaveHarness(tester, initialView: _saveView())
        ..canPresent = false;
      await harness.mount();

      expect(find.byType(CredentialSaveDialog), findsNothing);

      harness.canPresent = true;
      harness.presenter.schedule();
      await tester.pumpAndSettle();
      expect(find.byType(CredentialSaveDialog), findsOneWidget);

      await harness.pushView(null);
      expect(find.byType(CredentialSaveDialog), findsNothing);
      expect(harness.cancels, isEmpty);
      expect(harness.dismisses, isEmpty);
    },
  );

  for (final (name, size, scale) in const [
    ('narrow', Size(390, 844), 1.0),
    ('1.3x text', Size(1280, 900), 1.3),
    ('narrow + 1.3x text', Size(390, 844), 1.3),
  ]) {
    testWidgets('layout fits without overflow on $name', (tester) async {
      final harness = _SaveHarness(
        tester,
        initialView: _saveView(crossSiteIframe: true),
      );
      await harness.mount(size: size, textScale: scale);

      expect(tester.takeException(), isNull);
      final rect = tester.getRect(_key('credential-save-panel'));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(size.width));
      expect(rect.bottom, lessThanOrEqualTo(size.height));
    });
  }
}
