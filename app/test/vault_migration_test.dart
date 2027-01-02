import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/l10n/l10n.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/pages/vault_migration_dialog.dart';
import 'package:keeva/pages/workspace_library_settings.dart';
import 'package:keeva/pages/workspace_library_transfer.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/migration.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/l10n_test_helper.dart';

Widget _app(Widget child, {Locale locale = kTestLocaleEn}) =>
    localizedMaterialApp(
      locale: locale,
      theme: keevaTheme(
        brightness: Brightness.light,
        highContrast: false,
      ).copyWith(platform: TargetPlatform.macOS),
      home: Scaffold(body: KFocusVisibility(child: child)),
    );

MigrationReportView _sampleReport({
  KdbxVersionView from = const KdbxVersionView(major: 3, minor: 1),
  KdbxVersionView to = const KdbxVersionView(major: 4, minor: 1),
  KdfKindView kdfBefore = KdfKindView.aesKdf,
  KdfKindView kdfAfter = KdfKindView.argon2Id,
}) => MigrationReportView(
  from: from,
  to: to,
  kdfBefore: kdfBefore,
  kdfAfter: kdfAfter,
  innerCipherBefore: InnerCipherKindView.salsa20,
  innerCipherAfter: InnerCipherKindView.chaCha20,
  entries: BigInt.from(4),
  groups: BigInt.from(2),
  historyVersions: BigInt.from(1),
  attachments: BigInt.from(1),
  customIcons: BigInt.from(0),
  headerHashVerified: true,
);

void main() {
  late AccessFixture api;
  late EffectHost host;

  setUp(() {
    api = AccessFixture();
    RustLib.initMock(api: api);
    host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
      observeFileDrops: false,
      attachUiFn: api.uiHub.attach,
      detachUiFn: api.uiHub.detach,
    );
  });

  tearDown(() {
    host.dispose();
    RustLib.dispose();
  });

  test(
    'migrationErrorText covers every MigrationErrorView variant in en and zh',
    () {
      for (final locale in const [kTestLocaleEn, kTestLocaleZh]) {
        final l10n = lookupAppLocalizations(locale);
        for (final err in MigrationErrorView.values) {
          expect(migrationErrorText(err, l10n: l10n).trim(), isNotEmpty);
        }
      }
    },
  );

  testWidgets(
    'UnlockPage presents legacy migration dialog, surfaces wrong password, and exports on retry',
    (tester) async {
      final offer = MigrationOfferView(
        id: BigInt.from(9),
        fileName: 'legacy-31.kdbx',
        sourceVersion: const KdbxVersionView(major: 3, minor: 1),
        targetVersion: const KdbxVersionView(major: 4, minor: 1),
        suggestedFileName: 'legacy-31-v4.1.kdbx',
      );
      final attempts =
          <({String password, KdfUpgradePolicyView policy, bool open})>[];
      var cancelCalls = 0;

      await tester.pumpWidget(
        _app(
          UnlockPage(
            view: AccessView(
              phase: AccessPhase.locked,
              recent: const [],
              actions: const [],
              autoQuickUnlockReady: false,
              pendingMigration: offer,
            ),
            onIntent: (_) {},
            onCreate: () {},
            skipSplashHold: true,
            onCancelMigration: () async {
              cancelCalls += 1;
            },
            onExportMigratedVault:
                ({
                  required offerId,
                  required password,
                  required kdfPolicy,
                  required openAfterExport,
                }) async {
                  attempts.add((
                    password: password,
                    policy: kdfPolicy,
                    open: openAfterExport,
                  ));
                  if (password == 'wrong') {
                    return const MigrationOutcomeView.failed(
                      error: MigrationErrorView.wrongPassword,
                    );
                  }
                  return MigrationOutcomeView.exported(
                    report: _sampleReport(),
                    newDirectory: '/synthetic',
                    newFileName: 'legacy-31-v4.1.kdbx',
                    opened: openAfterExport,
                  );
                },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-migration-dialog')), findsOneWidget);
      expect(find.text('KDBX 3.1 -> 4.1'), findsOneWidget);
      expect(find.text('legacy-31.kdbx'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('vault-migration-password')),
          matching: find.byType(EditableText),
        ),
        'wrong',
      );
      await tester.tap(find.byKey(const Key('vault-migration-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-migration-dialog')), findsOneWidget);
      expect(
        find.text('Master password or key file is incorrect.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('vault-migration-password')),
          matching: find.byType(EditableText),
        ),
        'correct-synthetic',
      );
      await tester.tap(find.byKey(const Key('vault-migration-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-migration-dialog')), findsNothing);
      expect(cancelCalls, 0);
      expect(attempts, hasLength(2));
      expect(attempts.last.password, 'correct-synthetic');
      expect(attempts.last.policy, KdfUpgradePolicyView.upgradeWhenLegacy);
      expect(attempts.last.open, isTrue);
    },
  );

  testWidgets(
    'UnlockPage legacy migration dialog cancel invokes onCancelMigration',
    (tester) async {
      var cancelCalls = 0;
      final offer = MigrationOfferView(
        id: BigInt.from(12),
        fileName: 'old.kdbx',
        sourceVersion: const KdbxVersionView(major: 3, minor: 0),
        targetVersion: const KdbxVersionView(major: 4, minor: 1),
        suggestedFileName: 'old-v4.1.kdbx',
      );
      await tester.pumpWidget(
        _app(
          UnlockPage(
            view: AccessView(
              phase: AccessPhase.locked,
              recent: const [],
              actions: const [],
              autoQuickUnlockReady: false,
              pendingMigration: offer,
            ),
            onIntent: (_) {},
            onCreate: () {},
            skipSplashHold: true,
            onCancelMigration: () async {
              cancelCalls += 1;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('vault-migration-cancel')));
      await tester.pumpAndSettle();

      expect(cancelCalls, 1);
      expect(find.byKey(const Key('vault-migration-dialog')), findsNothing);
    },
  );

  testWidgets(
    'LibrarySettingsDetail General section does not render duplicate version upgrade section',
    (tester) async {
      final legacy40Settings = const LibrarySettingsView(
        name: 'Legacy40',
        historyEnabled: true,
        historyMaxItems: 10,
        historyMaxSize: 6 * 1024 * 1024,
        recycleEnabled: true,
        kdbxVersion: KdbxVersionView(major: 4, minor: 0),
        upgradeTarget: KdbxVersionView(major: 4, minor: 1),
        kdfKind: KdfKindView.aesKdf,
      );

      await tester.pumpWidget(
        _app(
          LibrarySettingsDetail(
            compact: false,
            contentPadding: const EdgeInsetsDirectional.all(KSpace.lg),
            session: 's-40',
            settings: legacy40Settings,
            section: LibrarySettingsSection.general,
            writable: true,
            host: host,
            keyFileName: null,
            onRefresh: () {},
          ),
          locale: kTestLocaleZh,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('library-settings-kdbx-version')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('library-settings-upgrade-vault')),
        findsNothing,
      );
      expect(find.byKey(const Key('transfer-kdbx-version')), findsNothing);
      expect(
        find.byKey(const Key('transfer-upgrade-current-vault')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'WorkspaceLibraryTransfer shows version info, gates current-vault upgrade to 4.0, and handles file pick outcomes',
    (tester) async {
      final latestSettings = const LibrarySettingsView(
        name: 'Latest',
        historyEnabled: true,
        historyMaxItems: 10,
        historyMaxSize: 6 * 1024 * 1024,
        recycleEnabled: true,
        kdbxVersion: KdbxVersionView(major: 4, minor: 1),
        kdfKind: KdfKindView.argon2Id,
      );

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: WorkspaceLibraryTransfer(
              compact: false,
              session: 's-latest',
              writable: true,
              host: host,
              settings: latestSettings,
              onRefresh: () {},
              onPickMigrationFile: () async =>
                  const MigrationPickOutcomeView.failed(
                    error: MigrationErrorView.alreadyAtOrAboveTarget,
                  ),
            ),
          ),
          locale: kTestLocaleZh,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('transfer-kdbx-version')), findsOneWidget);
      expect(find.text('KDBX 4.1'), findsOneWidget);
      expect(
        find.byKey(const Key('transfer-upgrade-current-vault')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('transfer-upgrade-pick-file')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('transfer-upgrade-pick-file')));
      await tester.pumpAndSettle();
      expect(find.text('该密码库已是最新版本，无需升级。'), findsOneWidget);

      // Drain toast before next pump.
      await tester.pump(KDurations.errorToast);
      await tester.pumpAndSettle();

      final legacy40Settings = const LibrarySettingsView(
        name: 'Legacy40',
        historyEnabled: true,
        historyMaxItems: 10,
        historyMaxSize: 6 * 1024 * 1024,
        recycleEnabled: true,
        kdbxVersion: KdbxVersionView(major: 4, minor: 0),
        upgradeTarget: KdbxVersionView(major: 4, minor: 1),
        kdfKind: KdfKindView.aesKdf,
      );
      var refreshCalls = 0;
      KdfUpgradePolicyView? submittedPolicy;
      bool? submittedOpen;
      var failSameSourceOnce = true;

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: WorkspaceLibraryTransfer(
              compact: false,
              session: 's-40',
              writable: true,
              host: host,
              settings: legacy40Settings,
              onRefresh: () => refreshCalls += 1,
              onUpgradeVault:
                  ({
                    required session,
                    required kdfPolicy,
                    required openAfterExport,
                  }) async {
                    submittedPolicy = kdfPolicy;
                    submittedOpen = openAfterExport;
                    if (failSameSourceOnce) {
                      failSameSourceOnce = false;
                      return const MigrationOutcomeView.failed(
                        error: MigrationErrorView.sameAsSource,
                      );
                    }
                    return MigrationOutcomeView.exported(
                      report: _sampleReport(
                        from: const KdbxVersionView(major: 4, minor: 0),
                        to: const KdbxVersionView(major: 4, minor: 1),
                      ),
                      newDirectory: '/synthetic',
                      newFileName: 'legacy40-v4.1.kdbx',
                      opened: openAfterExport,
                    );
                  },
            ),
          ),
          locale: kTestLocaleZh,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('KDBX 4.0'), findsOneWidget);
      expect(find.text('升级到 4.1'), findsOneWidget);
      expect(find.text('升级其他旧版文件'), findsOneWidget);
      expect(find.text('支持 KDBX 3.0–4.0，不修改原文件'), findsOneWidget);
      final upgradeRow = find.byKey(
        const Key('transfer-upgrade-current-vault'),
      );
      expect(upgradeRow, findsOneWidget);
      await tester.ensureVisible(upgradeRow);
      await tester.tap(upgradeRow);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-upgrade-dialog')), findsOneWidget);
      expect(find.byKey(const Key('vault-upgrade-kdf-toggle')), findsOneWidget);

      await tester.tap(find.byKey(const Key('vault-upgrade-kdf-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vault-upgrade-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-upgrade-error')), findsOneWidget);
      expect(submittedPolicy, KdfUpgradePolicyView.alwaysRecommendedArgon2Id);
      expect(submittedOpen, isTrue);

      await tester.tap(find.byKey(const Key('vault-upgrade-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-upgrade-dialog')), findsNothing);
      expect(refreshCalls, 1);
    },
  );

  testWidgets(
    'WorkspaceLibraryTransfer staged 4.0 AES-KDF file shows Argon2id toggle while 3.1 hides it',
    (tester) async {
      final staged40 = MigrationOfferView(
        id: BigInt.from(21),
        fileName: 'external-40.kdbx',
        sourceVersion: const KdbxVersionView(major: 4, minor: 0),
        targetVersion: const KdbxVersionView(major: 4, minor: 1),
        sourceKdf: KdfKindView.aesKdf,
        suggestedFileName: 'external-40-v4.1.kdbx',
      );
      final staged31 = MigrationOfferView(
        id: BigInt.from(22),
        fileName: 'external-31.kdbx',
        sourceVersion: const KdbxVersionView(major: 3, minor: 1),
        targetVersion: const KdbxVersionView(major: 4, minor: 1),
        sourceKdf: KdfKindView.aesKdf,
        suggestedFileName: 'external-31-v4.1.kdbx',
      );
      var currentOffer = staged40;
      KdfUpgradePolicyView? pickedPolicy;

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: WorkspaceLibraryTransfer(
              compact: false,
              session: 's-pick',
              writable: true,
              host: host,
              onRefresh: () {},
              onPickMigrationFile: () async =>
                  MigrationPickOutcomeView.staged(offer: currentOffer),
              onCancelMigration: () async {},
              onExportMigratedVault:
                  ({
                    required offerId,
                    required password,
                    required kdfPolicy,
                    required openAfterExport,
                  }) async {
                    pickedPolicy = kdfPolicy;
                    return MigrationOutcomeView.exported(
                      report: _sampleReport(
                        from: currentOffer.sourceVersion,
                        to: currentOffer.targetVersion,
                      ),
                      newDirectory: '/synthetic',
                      newFileName: currentOffer.suggestedFileName,
                      opened: openAfterExport,
                    );
                  },
            ),
          ),
          locale: kTestLocaleZh,
        ),
      );
      await tester.pumpAndSettle();

      // 4.0 AES-KDF shows optional Argon2id toggle and honors it.
      await tester.tap(find.byKey(const Key('transfer-upgrade-pick-file')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vault-migration-dialog')), findsOneWidget);
      expect(
        find.byKey(const Key('vault-migration-kdf-toggle')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('vault-migration-kdf-toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('vault-migration-password')),
          matching: find.byType(EditableText),
        ),
        'pw-40',
      );
      await tester.tap(find.byKey(const Key('vault-migration-submit')));
      await tester.pumpAndSettle();
      expect(pickedPolicy, KdfUpgradePolicyView.alwaysRecommendedArgon2Id);

      // Drain toast before testing 3.1.
      await tester.pump(KDurations.errorToast);
      await tester.pumpAndSettle();

      // 3.1 hides the KDF toggle (always upgrades to Argon2id + ChaCha20).
      currentOffer = staged31;
      await tester.tap(find.byKey(const Key('transfer-upgrade-pick-file')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vault-migration-dialog')), findsOneWidget);
      expect(find.byKey(const Key('vault-migration-kdf-toggle')), findsNothing);
      await tester.tap(find.byKey(const Key('vault-migration-cancel')));
      await tester.pumpAndSettle();
    },
  );
}
