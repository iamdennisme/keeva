import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, FocusNode, Size, SizedBox;

import 'support/credentials_fixture.dart';
import 'support/library_settings_harness.dart';

Future<EffectHost> _openCredentials(
  WidgetTester t,
  CredentialsFixture api, {
  bool phone = false,
  bool readOnly = false,
}) => mountLibrarySettings(
  t,
  api,
  size: phone ? const Size(390, 844) : const Size(900, 700),
  textScale: phone ? 1.3 : 1,
  readOnly: readOnly,
  section: 'credentials',
);

KInputSurface _password(WidgetTester t, String name) =>
    t.widget<KInputSurface>(settingsKey('library-$name-password'));

Future<void> _openPasswordDialog(WidgetTester t) async {
  await tapSettings(t, 'library-credentials-change-password');
  expect(settingsKey('library-password-dialog'), findsOneWidget);
}

Future<void> _openKeyFileDialog(WidgetTester t) async {
  await tapSettings(t, 'library-credentials-change-key-file');
  expect(settingsKey('library-key-file-dialog'), findsOneWidget);
}

Future<void> _chooseKeyPolicy(WidgetTester t, String policyName) async {
  final row = settingsKey('library-credentials-policy-$policyName');
  await t.ensureVisible(row);
  await t.pumpAndSettle();
  await t.tap(row);
  await t.pumpAndSettle();
}

Future<void> _typePassword(WidgetTester t, String name, String value) async {
  final field = find.descendant(
    of: settingsKey('library-$name-password'),
    matching: find.byType(EditableText),
  );
  await t.ensureVisible(field);
  await t.enterText(field, value);
  await t.pumpAndSettle();
}

Future<void> _fillPasswordDialog(WidgetTester t) async {
  for (final (name, value) in const [
    ('current', 'synthetic-current'),
    ('new', 'synthetic-replacement'),
    ('confirm', 'synthetic-replacement'),
  ]) {
    await _typePassword(t, name, value);
  }
}

Finder _confirmationAction(String label) =>
    find.descendant(of: find.byType(KConfirmation), matching: find.text(label));

Future<void> _updateCredentials(WidgetTester t) async {
  await tapSettings(t, 'library-credentials-save');
  await t.ensureVisible(_confirmationAction('确认更新'));
  await t.tap(_confirmationAction('确认更新'));
  await t.pumpAndSettle();
}

class _CredentialsRetryFixture extends CredentialsFixture {
  bool retryBusy = false;
  String currentSession = 'fixture-session';
  final releasedSessions = <String>[];
  CredentialValidationErrorView? Function(CredentialChangeView)? validateDetail;

  @override
  WorkspaceStartView crateApiWorkspaceWorkspaceStart({int? navigationDepth}) {
    final view = super.crateApiWorkspaceWorkspaceStart(
      navigationDepth: navigationDepth,
    );
    return WorkspaceStartView(
      totpEntries: 0,
      session: currentSession,
      groups: view.groups,
      recycleGroups: view.recycleGroups,
      tags: view.tags,
      scope: view.scope,
      writeRestriction: view.writeRestriction,
      weakRemoteVersion: view.weakRemoteVersion,
      totalEntries: view.totalEntries,
      favoriteEntries: view.favoriteEntries,
      passkeyEntries: 0,
    );
  }

  @override
  void crateApiWorkspaceSaveWorkspaceClearCredentialKeyFile({
    required String session,
    required BigInt reference,
  }) {
    releasedSessions.add(session);
    super.crateApiWorkspaceSaveWorkspaceClearCredentialKeyFile(
      session: session,
      reference: reference,
    );
  }

  @override
  void resetCredentials() {
    super.resetCredentials();
    retryBusy = false;
    currentSession = 'fixture-session';
    releasedSessions.clear();
    validateDetail = null;
  }

  @override
  void crateApiWorkspaceSaveWorkspaceValidateCredentialsDetail({
    required String session,
    required CredentialChangeView change,
  }) {
    if (validateDetail?.call(change) case final error?) {
      throw error;
    }
    super.crateApiWorkspaceSaveWorkspaceValidateCredentialsDetail(
      session: session,
      change: change,
    );
  }

  @override
  Future<void> crateApiWorkspaceSaveWorkspaceRetryCredentialsReadback({
    required String session,
    required BigInt reference,
  }) async {
    if (retryBusy) {
      retryBusy = false;
      verifications.add(reference);
      throw DraftSaveIssueView.busy;
    }
    await super.crateApiWorkspaceSaveWorkspaceRetryCredentialsReadback(
      session: session,
      reference: reference,
    );
  }
}

void main() {
  final api = _CredentialsRetryFixture();
  RustLib.initMock(api: api);
  setUp(api.resetCredentials);

  testWidgets('凭据页展示主密码与密钥文件入口及当前密钥文件名', (t) async {
    await _openCredentials(t, api, phone: true, readOnly: true);
    final vault = api.target!;
    api.target = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: vault.id,
      fileName: vault.fileName,
      directory: vault.directory,
      readOnly: true,
      keyFileName: 'synthetic.keyx',
      canRevealInFileManager: false,
    );
    api.uiHub.bumpAll();
    await t.pumpAndSettle();
    expect(find.text('凭据'), findsOneWidget);
    expect(find.text('主密码'), findsOneWidget);
    expect(find.text('密钥文件'), findsOneWidget);
    expect(find.text('synthetic.keyx'), findsOneWidget);
    expect(
      t
          .widget<SettingsDisclosureRow>(
            settingsKey('library-credentials-change-password'),
          )
          .onPressed,
      isNull,
    );
    expect(
      t
          .widget<SettingsDisclosureRow>(
            settingsKey('library-credentials-change-key-file'),
          )
          .onPressed,
      isNull,
    );
    expect(find.text('已设置'), findsNothing);
  });

  testWidgets('已有密钥文件时弹窗标题为更改密钥文件且保持不变行内联显示文件名', (t) async {
    await _openCredentials(t, api, phone: true);
    final vault = api.target!;
    api.target = VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: vault.id,
      fileName: vault.fileName,
      directory: vault.directory,
      readOnly: false,
      keyFileName: 'synthetic.keyx',
      canRevealInFileManager: false,
    );
    api.uiHub.bumpAll();
    await t.pumpAndSettle();
    await _openKeyFileDialog(t);
    expect(find.text('更改密钥文件'), findsOneWidget);
    expect(find.text('设置密钥文件'), findsNothing);
    final keepFile = find.descendant(
      of: settingsKey('library-credentials-policy-keep'),
      matching: find.byType(KFileNameText),
    );
    expect(keepFile, findsOneWidget);
    expect(t.widget<KFileNameText>(keepFile).name, 'synthetic.keyx');
    expect(
      find.descendant(
        of: settingsKey('library-key-file-dialog'),
        matching: find.byType(KFileNameText),
      ),
      findsOneWidget,
    );
  });

  testWidgets('取消更新保留输入并阻止凭据提交', (t) async {
    await _openCredentials(t, api);
    await _openPasswordDialog(t);
    await _fillPasswordDialog(t);
    await tapSettings(t, 'library-credentials-save');
    expect(api.submissions, isEmpty);
    await t.ensureVisible(_confirmationAction('取消'));
    await t.tap(_confirmationAction('取消'));
    await t.pumpAndSettle();
    expect(api.submissions, isEmpty);
    expect(
      t.widget<KButton>(settingsKey('library-credentials-save')).onPressed,
      isNotNull,
    );
    await _updateCredentials(t);
    expect(api.submissions, [(CredentialKeyFileChangeView.keep, null, true)]);
    expect(settingsKey('library-password-dialog'), findsNothing);
  });

  testWidgets('换选密钥文件后归还上一个引用，保存只提交最后一次选择', (t) async {
    final first = BigInt.from(51);
    final second = BigInt.from(52);
    api.picks.addAll([
      CredentialKeyFileSelectionView(
        reference: first,
        displayName: '合成密钥一.keyx',
      ),
      CredentialKeyFileSelectionView(
        reference: second,
        displayName: '合成密钥二.keyx',
      ),
    ]);
    await _openCredentials(t, api);
    await _openKeyFileDialog(t);
    await _typePassword(t, 'current', 'synthetic-current');
    await _chooseKeyPolicy(t, 'replace');
    expect(
      t.widget<KFileButton>(settingsKey('library-credentials-key-file')).label,
      '合成密钥一.keyx',
    );
    await tapSettings(t, 'library-credentials-key-file');
    expect(
      t.widget<KFileButton>(settingsKey('library-credentials-key-file')).label,
      '合成密钥二.keyx',
    );
    expect(api.released, [first]);
    await _updateCredentials(t);
    expect(api.submissions, [
      (CredentialKeyFileChangeView.replace, second, false),
    ]);
    expect(api.preservedPasswords, [true]);
    expect(api.released, [first]);
  });

  testWidgets('取消选文件回退保持不变，生成新文件转发引用', (t) async {
    final reference = BigInt.from(54);
    const name = '新生成的合成密钥.keyx';
    await _openCredentials(t, api);
    await _openKeyFileDialog(t);
    await _typePassword(t, 'current', 'synthetic-current');
    await _chooseKeyPolicy(t, 'replace');
    expect(settingsKey('library-credentials-key-file'), findsNothing);
    expect(
      t.widget<KButton>(settingsKey('library-credentials-save')).onPressed,
      isNull,
    );

    api.generated.add(
      CredentialKeyFileSelectionView(reference: reference, displayName: name),
    );
    await _chooseKeyPolicy(t, 'generate');
    final generateKeyFile = settingsKey(
      'library-credentials-generate-key-file',
    );
    expect(settingsKey('library-credentials-generate-note'), findsOneWidget);
    expect(t.widget<KFileButton>(generateKeyFile).label, name);
    await _updateCredentials(t);
    expect(api.submissions, [
      (CredentialKeyFileChangeView.replace, reference, false),
    ]);
    expect(api.preservedPasswords, [true]);
  });

  testWidgets('取消生成不产生密钥文件引用，切回保持不变释放引用', (t) async {
    final reference = BigInt.from(55);
    const name = '保留的合成密钥.keyx';
    await _openCredentials(t, api);
    await _openKeyFileDialog(t);
    await _typePassword(t, 'current', 'synthetic-current');
    await _chooseKeyPolicy(t, 'generate');
    expect(api.released, isEmpty);
    for (final issue in [
      DraftSaveIssueView.alreadyExists,
      DraftSaveIssueView.outcomeUncertain,
    ]) {
      api.nextGenerationIssue = issue;
      await _chooseKeyPolicy(t, 'generate');
      expect(
        t.widget<KButton>(settingsKey('library-credentials-save')).onPressed,
        isNull,
      );
    }
    api.generated.add(
      CredentialKeyFileSelectionView(reference: reference, displayName: name),
    );
    await _chooseKeyPolicy(t, 'generate');
    expect(
      t
          .widget<KFileButton>(
            settingsKey('library-credentials-generate-key-file'),
          )
          .label,
      name,
    );
    await _chooseKeyPolicy(t, 'keep');
    expect(api.released, [reference]);
  });

  testWidgets('改密使用桥接评分，提交后不恢复明文且错误内联显示', (t) async {
    await _openCredentials(t, api);
    await _openPasswordDialog(t);
    final meter = find.byType(KStrengthMeter);
    expect(t.widget<KStrengthMeter>(meter).empty, isTrue);
    final emptyMeterHeight = t.getSize(meter).height;
    expect(emptyMeterHeight, greaterThan(0));
    api.strengthScore = 0;
    addTearDown(() => api.strengthScore = 2);
    await _fillPasswordDialog(t);
    expect(t.widget<KStrengthMeter>(meter).empty, isFalse);
    expect(t.getSize(meter).height, emptyMeterHeight);
    expect(t.widget<KStrengthMeter>(meter).score, 0);
    const fields = ['current', 'new', 'confirm'];
    bool obscured(String name) =>
        t.widget<KInputSurface>(settingsKey('library-$name-password')).obscure;
    for (final (i, name) in fields.indexed) {
      await tapSettings(t, 'toggle-library-$name-password-visibility');
      for (final (j, other) in fields.indexed) {
        expect(obscured(other), j > i);
      }
    }
    final pending = Completer<void>();
    api.saveBarrier = pending.future;
    api.nextSaveIssue = DraftSaveIssueView.currentCredentialRejected;
    await tapSettings(t, 'library-credentials-save');
    await t.ensureVisible(_confirmationAction('确认更新'));
    await t.tap(_confirmationAction('确认更新'));
    await t.pump();
    for (final name in fields) {
      expect(obscured(name), isTrue);
    }
    pending.complete();
    await t.pumpAndSettle();
    for (final name in fields) {
      expect(obscured(name), isTrue);
    }
    expect(find.text('当前主密码不正确，请重新输入'), findsOneWidget);
    expect(
      t.widget<KInputSurface>(settingsKey('library-current-password')).error,
      isTrue,
    );
  });

  testWidgets('手机大字号保存未定后重开只核对已有请求', (t) async {
    api.nextSaveIssue = DraftSaveIssueView.readbackUnavailable;
    await _openCredentials(t, api, phone: true);
    await _openPasswordDialog(t);
    FocusNode focus(String key) => t
        .widget<EditableText>(
          find.descendant(
            of: settingsKey(key),
            matching: find.byType(EditableText),
          ),
        )
        .focusNode;
    await t.tap(settingsKey('library-current-password'));
    await t.pumpAndSettle();
    expect(focus('library-current-password').hasFocus, isTrue);
    for (final key in ['library-new-password', 'library-confirm-password']) {
      final next = focus(key);
      for (var step = 0; step < 3 && !next.hasFocus; step++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
      }
      expect(next.hasFocus, isTrue);
    }
    await _fillPasswordDialog(t);
    await _updateCredentials(t);
    expect(api.submissions, [(CredentialKeyFileChangeView.keep, null, true)]);
    await t.pumpWidget(const SizedBox.shrink());
    await mountLibrarySettings(
      t,
      api,
      size: const Size(390, 844),
      textScale: 1.3,
    );
    expect(find.text('上次修改的主密码与密钥文件尚未确认结果'), findsOneWidget);
    await tapSettings(t, 'library-settings-open-credentials-readback');
    expect(api.verifications, isEmpty);
    expect(settingsKey('settings-detail-credentials'), findsOneWidget);
    expect(settingsKey('library-credentials-change-password'), findsNothing);
    api.retryBusy = true;
    await tapSettings(t, 'library-credentials-save');
    await tapSettings(t, 'library-credentials-save');
    expect(api.verifications, [api.submission, api.submission]);
    expect(api.submissions, hasLength(1));
  });

  testWidgets('凭据超长校验按 Rust 返回的字段归属当前主密码框', (t) async {
    const cjkCurrent = '合成密';
    const longerAsciiNew = 'synthetic-ascii-password-much-longer';
    api.validateDetail = (change) {
      if (change.currentPassword == cjkCurrent) {
        return const CredentialValidationErrorView(
          issue: DraftSaveIssueView.credentialTooLong,
          field: CredentialErrorFieldView.current,
        );
      }
      return null;
    };
    await _openCredentials(t, api);
    await _openPasswordDialog(t);
    await _typePassword(t, 'current', cjkCurrent);
    await _typePassword(t, 'new', longerAsciiNew);
    await _typePassword(t, 'confirm', longerAsciiNew);
    expect(find.text('主密码超出长度限制，请缩短后重试'), findsOneWidget);
    expect(_password(t, 'current').error, isTrue);
    expect(_password(t, 'new').error, isFalse);
    expect(_password(t, 'confirm').error, isFalse);
    expect(
      t.widget<KButton>(settingsKey('library-credentials-save')).onPressed,
      isNull,
    );
  });

  testWidgets('关闭密钥文件弹窗时释放未提交引用', (t) async {
    final reference = BigInt.from(60);
    api.picks.add(
      CredentialKeyFileSelectionView(
        reference: reference,
        displayName: '合成选择.keyx',
      ),
    );
    await _openCredentials(t, api);
    await _openKeyFileDialog(t);
    await _chooseKeyPolicy(t, 'replace');
    await tapSettings(t, 'library-credentials-cancel');
    expect(api.released, [reference]);
  });
}
