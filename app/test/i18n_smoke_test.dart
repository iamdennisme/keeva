import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show EventChannel, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/l10n/l10n.dart';
import 'package:keeva/main.dart';
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/pages/app_settings_navigation.dart';
import 'package:keeva/pages/credential_save.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/pages/update_banner.dart';
import 'package:keeva/pages/workspace_library_transfer.dart';
import 'package:keeva/pages/workspace_view.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/update.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_transfer.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/draft_fixture.dart';
import 'support/l10n_test_helper.dart';

final _hanRe = RegExp(r'[\u4e00-\u9fff]');

const _syntheticVault = VaultSummary(
  sourceKind: VaultSourceKindView.local,
  id: 'i18n-fixture',
  displayName: 'Personal Vault',
  fileName: 'synthetic.kdbx',
  directory: '/synthetic',
  kdbxMinor: 1,
  readOnly: false,
  canRevealInFileManager: false,
);

void _assertNoStrayCjk(WidgetTester tester, String screen) {
  final violations = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final widget = element.widget as Text;
    final text = widget.data ?? widget.textSpan?.toPlainText() ?? '';
    if (text == '简体中文') continue;
    if (_hanRe.hasMatch(text)) {
      violations.add(text);
    }
  }
  expect(
    violations,
    isEmpty,
    reason: 'Stray CJK text found in English mode on $screen: $violations',
  );
}

const _englishGroups = GroupNodeView(
  id: 'root',
  name: 'Personal Vault',
  entryCount: 0,
  removeMenu: RemoveMenuKindView.moveToRecycle,
  children: [
    GroupNodeView(
      id: 'work',
      name: 'Work',
      entryCount: 2,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    ),
    GroupNodeView(
      id: 'home',
      name: 'Personal',
      entryCount: 1,
      removeMenu: RemoveMenuKindView.moveToRecycle,
      children: [],
    ),
  ],
);

const _englishEntries = [
  BrowseEntryView(
    id: 'atlas',
    iconId: 19,
    title: 'Atlas Workspace',
    username: 'alex@atlas.example',
    groupId: 'work',
    groupName: 'Work',
    modifiedAt: 1794355200,
    favorite: true,
    recycled: false,
    safeNote: false,
    titleSection: 'A',
    glyph: EntryGlyphKindView.key,
    toneSlot: 0,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'aurora',
    iconId: 30,
    title: 'Aurora Console',
    username: 'ops@aurora.example',
    groupId: 'work',
    groupName: 'Work',
    modifiedAt: 1794268800,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: 'A',
    glyph: EntryGlyphKindView.terminal,
    toneSlot: 1,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
  BrowseEntryView(
    id: 'wifi',
    iconId: 8,
    title: 'Home Wi-Fi',
    username: 'Studio-5G',
    groupId: 'home',
    groupName: 'Personal',
    modifiedAt: 1794182400,
    favorite: false,
    recycled: false,
    safeNote: false,
    titleSection: 'H',
    glyph: EntryGlyphKindView.wifi,
    toneSlot: 2,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    hasPasskey: false,
  ),
];

class _EnglishSmokeFixture extends WorkspaceDraftFixture {
  @override
  WorkspaceStartView crateApiWorkspaceWorkspaceStart({int? navigationDepth}) =>
      const WorkspaceStartView(
        totpEntries: 1,
        session: 'i18n-session',
        groups: _englishGroups,
        recycleGroups: [],
        tags: ['Team', 'Work'],
        scope: BrowseScopeView(kind: ScopeKindView.all),
        writeRestriction: null,
        weakRemoteVersion: false,
        totalEntries: 3,
        favoriteEntries: 1,
        passkeyEntries: 0,
      );

  @override
  BrowsePageView crateApiWorkspaceWorkspaceBrowse({
    required String session,
    required BrowseScopeView scope,
    required String query,
    required BrowseOrderView order,
    required bool descending,
    String? selectedId,
  }) => BrowsePageView(
    totpEntries: 1,
    inRecycle: false,
    groups: const [],
    entries: scope.kind == ScopeKindView.totp
        ? [_englishEntries[0]]
        : _englishEntries,
    total: scope.kind == ScopeKindView.totp ? 1 : _englishEntries.length,
    selectedMatches: selectedId != null,
    totalEntries: _englishEntries.length,
    favoriteEntries: 1,
    showSections: scope.kind != ScopeKindView.totp,
    removeMenu: RemoveMenuKindView.moveToRecycle,
    passkeyEntries: 0,
  );

  @override
  TransferStatusView crateApiWorkspaceTransferWorkspaceTransferStatus({
    required String session,
  }) => TransferStatusView(
    importPhase: const ImportPhaseView.idle(),
    exportPhase: ExportPhaseView.idle,
    canImport: true,
    canExport: true,
    exportBusy: false,
    csvExportAudit: ExportAuditView(
      exportableEntries: BigInt.from(3),
      omittedPasskeys: BigInt.zero,
      omittedAttachments: BigInt.zero,
      omittedExtendedEntries: BigInt.zero,
      warningText: 'All passwords will be saved in plaintext.',
    ),
  );
}

void _assertNoFlutterError(WidgetTester tester, String screen) {
  final error = tester.takeException();
  expect(error, isNull, reason: 'Unexpected error/overflow on $screen: $error');
}

void main() {
  late _EnglishSmokeFixture api;
  const platform = PlatformChannel();

  setUpAll(() {
    api = _EnglishSmokeFixture();
    RustLib.initMock(api: api);
  });

  setUp(() {
    api
      ..recent = const [_syntheticVault]
      ..startup = _syntheticVault.id
      ..phase = AccessPhase.locked
      ..settingsLanguage = AppLanguageView.en;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('keeva/ui'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(const EventChannel('keeva/ui/events'), null);
  });

  Future<EffectHost> createHost(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('keeva/ui'),
      (_) async => null,
    );
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    final host = EffectHost(
      platform,
      observeSystemEvents: false,
      observeFileDrops: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
    addTearDown(host.dispose);
    return host;
  }

  testWidgets(
    'AppLanguage defaults to system locale (en, zh, non-zh fallback to en)',
    (tester) async {
      api.settingsLanguage = AppLanguageView.system;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final host = await createHost(tester);
      for (final (osLocale, expectedUnlock) in const [
        (Locale('en', 'US'), 'Unlock'),
        (Locale('zh', 'CN'), '解锁'),
        (Locale('fr', 'FR'), 'Unlock'),
      ]) {
        tester.platformDispatcher.localesTestValue = [osLocale];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await tester.pumpWidget(
          KeevaApp(
            key: ValueKey(osLocale.toLanguageTag()),
            host: host,
            platform: platform,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(expectedUnlock), findsOneWidget);
        if (expectedUnlock == 'Unlock') {
          _assertNoStrayCjk(
            tester,
            'KeevaApp system locale ${osLocale.toLanguageTag()}',
          );
        }
      }
    },
  );

  testWidgets(
    'Settings Display language selector updates AppLanguage and UI live',
    (tester) async {
      api.settingsLanguage = AppLanguageView.en;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final host = await createHost(tester);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleEn,
          debugShowCheckedModeBanner: false,
          theme: keevaTheme(brightness: Brightness.light),
          home: AppSettingsPage(host: host, platform: platform),
        ),
      );
      await tester.pumpAndSettle();

      final trigger = find.descendant(
        of: find.byKey(const Key('settings-language')),
        matching: find.byType(KSelectionTrigger),
      );
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('简体中文').last);
      await tester.pumpAndSettle();
      expect(api.settingsLanguage, AppLanguageView.zhHans);

      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.text('System').last);
      await tester.pumpAndSettle();
      expect(api.settingsLanguage, AppLanguageView.system);
    },
  );

  testWidgets(
    'Compact settings language selector opens bottom sheet and updates AppLanguage',
    (tester) async {
      api.settingsLanguage = AppLanguageView.en;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final host = await createHost(tester);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleEn,
          debugShowCheckedModeBanner: false,
          theme: keevaTheme(brightness: Brightness.light),
          home: AppSettingsPage(host: host, platform: platform),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-category-appearance')));
      await tester.pumpAndSettle();

      final trigger = find.descendant(
        of: find.byKey(const Key('settings-language')),
        matching: find.byType(KSelectionTrigger),
      );
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();

      expect(find.text('简体中文'), findsOneWidget);
      await tester.tap(find.text('简体中文').last);
      await tester.pumpAndSettle();
      expect(api.settingsLanguage, AppLanguageView.zhHans);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AppLanguage switches live between en and zhHans without restart',
    (tester) async {
      api.settingsLanguage = AppLanguageView.en;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final host = await createHost(tester);
      await tester.pumpWidget(KeevaApp(host: host, platform: platform));
      await tester.pumpAndSettle();

      expect(find.text('Unlock'), findsOneWidget);
      _assertNoStrayCjk(tester, 'KeevaApp unlock (en)');

      await api.crateApiVaultSetAppLanguage(language: AppLanguageView.zhHans);
      await tester.pumpAndSettle();
      expect(find.text('解锁'), findsOneWidget);

      await api.crateApiVaultSetAppLanguage(language: AppLanguageView.en);
      await tester.pumpAndSettle();
      expect(find.text('Unlock'), findsOneWidget);
      _assertNoStrayCjk(tester, 'KeevaApp unlock (switched back to en)');
    },
  );

  for (final (label, size, targetPlatform) in const [
    ('desktop 1280x800', Size(1280, 800), TargetPlatform.macOS),
    ('mobile 360x780', Size(360, 780), TargetPlatform.android),
  ]) {
    testWidgets('English rendering has no overflow or stray CJK on $label', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = targetPlatform;
      try {
        api.settingsLanguage = AppLanguageView.en;
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);

        final host = await createHost(tester);
        final theme = keevaTheme(
          brightness: Brightness.light,
          platform: targetPlatform,
        );

        Widget wrap(Widget home) => MaterialApp(
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          locale: kTestLocaleEn,
          debugShowCheckedModeBanner: false,
          theme: theme,
          builder: (context, child) => KFocusVisibility(child: child!),
          home: home,
        );

        // 1. Unlock page
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: KAmbientCanvas(
                child: SafeArea(
                  child: UnlockPage(
                    view: api.crateApiAccessAccessView(),
                    onIntent: (_) {},
                    onCreate: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'Unlock ($label)');
        _assertNoStrayCjk(tester, 'Unlock ($label)');

        // 2. Settings — all application categories
        await tester.pumpWidget(
          wrap(AppSettingsPage(host: host, platform: platform)),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'Settings appearance ($label)');
        _assertNoStrayCjk(tester, 'Settings appearance ($label)');

        for (final category in const [
          SettingsCategory.security,
          SettingsCategory.autofill,
          SettingsCategory.vaults,
          SettingsCategory.storage,
          SettingsCategory.advanced,
          SettingsCategory.about,
        ]) {
          final back = find.byKey(const Key('settings-back'));
          if (back.evaluate().isNotEmpty) {
            await tester.tap(back);
            await tester.pumpAndSettle();
          }
          final navItem = find.byKey(Key('settings-category-${category.name}'));
          if (navItem.evaluate().isNotEmpty) {
            await tester.tap(navItem);
            await tester.pumpAndSettle();
            _assertNoFlutterError(tester, 'Settings ${category.name} ($label)');
            _assertNoStrayCjk(tester, 'Settings ${category.name} ($label)');
          }
        }

        // 3. Workspace list / reader / draft / TOTP
        api.phase = AccessPhase.unlocked;
        await tester.pumpWidget(
          wrap(Workspace(host: host, target: _syntheticVault, onLock: () {})),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'Workspace list ($label)');
        _assertNoStrayCjk(tester, 'Workspace list ($label)');

        final totpScope = find.byKey(
          Key('workspace-scope-${ScopeKindView.totp.name}'),
        );
        if (totpScope.evaluate().isNotEmpty) {
          await tester.tap(totpScope);
          await tester.pumpAndSettle();
          _assertNoFlutterError(tester, 'Workspace TOTP ($label)');
          _assertNoStrayCjk(tester, 'Workspace TOTP ($label)');
        }

        // 4. Confirmation dialog
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Center(
                child: KConfirmation(
                  title: 'Discard unsaved changes?',
                  detail: 'Any changes you made will be lost.',
                  action: 'Discard and close',
                  onAction: () {},
                  onCancel: () {},
                  danger: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'KConfirmation ($label)');
        _assertNoStrayCjk(tester, 'KConfirmation ($label)');
        // 5. UpdateBanner error state (covers updateErrorTitle + updateErrorText)
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(KSpace.md),
                child: UpdateDetailSheet(
                  host: host,
                  initialState: UpdateStateView(
                    currentVersion: '1.1.2',
                    currentBuild: BigInt.from(5),
                    phase: UpdatePhaseView.error,
                    error: UpdateErrorView.signatureInvalid,
                    downloadedBytes: BigInt.zero,
                    totalBytes: BigInt.zero,
                    showBanner: false,
                  ),
                  onClose: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'UpdateDetailSheet error ($label)');
        _assertNoStrayCjk(tester, 'UpdateDetailSheet error ($label)');

        // 6. WorkspaceLibraryTransfer (English)
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: WorkspaceLibraryTransfer(
                session: 'i18n-session',
                compact: size.width < 600,
                writable: true,
                host: host,
                onRefresh: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'WorkspaceLibraryTransfer ($label)');
        _assertNoStrayCjk(tester, 'WorkspaceLibraryTransfer ($label)');

        // 7. CredentialSaveDialog (English)
        await tester.pumpWidget(
          wrap(
            Scaffold(
              body: CredentialSaveDialog(
                initial: const CredentialSaveView(
                  saveId: 'save-en',
                  requestId: 'req-en',
                  session: 'i18n-session',
                  originLabel: 'https://accounts.example',
                  topOrigin: 'https://accounts.example',
                  crossSiteIframe: false,
                  isAndroid: false,
                  mode: CredentialSaveModeView.updatePassword,
                  capturedKind: CredentialCaptureKindView.changePassword,
                  prefillTitle: 'Example',
                  prefillUsername: 'alex@example.com',
                  prefillUrl: 'https://accounts.example',
                  passwordLength: 16,
                  entries: [
                    CredentialSaveEntryView(
                      entryId: 'e1',
                      groupId: 'work',
                      title: 'Example',
                      username: 'alex@example.com',
                      matchLevel: CredentialMatchLevelView.host,
                      sameUsername: true,
                      matchedCurrentPassword: true,
                      requiresCrossSiteConfirm: false,
                    ),
                  ],
                  suggestedEntryId: 'e1',
                  canSave: true,
                  phase: CredentialSavePhaseView.pendingConfirm(),
                ),
                host: host,
                onClose: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(tester, 'CredentialSaveDialog ($label)');
        _assertNoStrayCjk(tester, 'CredentialSaveDialog ($label)');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets(
    'Every supported locale provides material_ui MaterialLocalizations for TextField',
    (tester) async {
      for (final locale in AppLocalizations.supportedLocales) {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        MaterialLocalizations? resolvedMaterial;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: kAppLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            theme: keevaTheme(brightness: Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  resolvedMaterial = Localizations.of<MaterialLocalizations>(
                    context,
                    MaterialLocalizations,
                  );
                  return KField(
                    label: 'Test',
                    controller: controller,
                    hint: 'Test',
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        _assertNoFlutterError(
          tester,
          'KField locale=${locale.toLanguageTag()}',
        );
        expect(
          resolvedMaterial,
          isNotNull,
          reason:
              'material_ui MaterialLocalizations missing for ${locale.toLanguageTag()}',
        );
        await tester.enterText(find.byType(TextField), 'synthetic');
        await tester.pump();
        expect(controller.text, 'synthetic');
      }
    },
  );
}
