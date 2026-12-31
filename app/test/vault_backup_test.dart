import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/remote_sources_views.dart';
import 'package:keeva/pages/settings_vaults_section.dart';
import 'package:keeva/pages/vault_backup_dialog.dart';
import 'package:keeva/pages/vault_info_content.dart';
import 'package:keeva/pages/workspace_library_settings.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/backup.dart';
import 'package:keeva/src/rust/api/migration.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/vault.dart' show UnavailableReasonView;
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/glyphs.dart' show Glyph;
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';
import 'support/l10n_test_helper.dart';

VaultSummary _vault({
  required String id,
  String name = 'Personal',
  VaultSourceKindView sourceKind = VaultSourceKindView.local,
  String? connectionId,
  UnavailableReasonView? unavailableReason,
}) => VaultSummary(
  id: id,
  displayName: name,
  fileName: '$name.kdbx',
  directory: '/vaults',
  kdbxMinor: 1,
  readOnly: false,
  canRevealInFileManager: sourceKind == VaultSourceKindView.local,
  sourceKind: sourceKind,
  connectionId: connectionId,
  unavailableReason: unavailableReason,
);

VaultBackupSummaryView _backup({
  required String vaultId,
  BackupTargetKindView kind = BackupTargetKindView.local,
  BackupStatusKindView status = BackupStatusKindView.synced,
  BackupFailureReasonView? failureReason,
  String? connectionId,
  String? connectionLabel,
  bool canReveal = true,
}) => VaultBackupSummaryView(
  vaultId: vaultId,
  targetKind: kind,
  connectionId: connectionId,
  connectionLabel: connectionLabel,
  displayDirectory: '/backups',
  fileName: 'Personal.backup.kdbx',
  status: status,
  failureReason: failureReason,
  lastBackedUpMs: BigInt.from(1700000000000),
  canRevealInFileManager: canReveal,
);

Widget _host(
  Widget child, {
  TargetPlatform platform = TargetPlatform.macOS,
  Locale locale = kTestLocaleZh,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: kTestSupportedLocales,
  theme: keevaTheme(
    brightness: Brightness.light,
    highContrast: false,
  ).copyWith(platform: platform),
  home: Scaffold(
    body: KFocusVisibility(child: SingleChildScrollView(child: child)),
  ),
);

void main() {
  late AccessFixture api;
  late EffectHost host;

  setUp(() async {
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

  testWidgets(
    'SettingsVaultsSection shows backup menu for available vaults and failed chip only when failed',
    (tester) async {
      final locked = _vault(id: 'v-locked', name: 'Locked');
      final broken = _vault(
        id: 'v-broken',
        name: 'Broken',
        unavailableReason: UnavailableReasonView.notFound,
      );
      final access = AccessView(
        phase: AccessPhase.locked,
        target: locked,
        recent: [locked, broken],
        actions: const [],
        autoQuickUnlockReady: false,
      );
      await tester.pumpWidget(
        _host(
          SettingsVaultsSection(
            host: host,
            access: access,
            connections: const [],
            backups: {
              'v-locked': _backup(
                vaultId: 'v-locked',
                status: BackupStatusKindView.failed,
                failureReason: BackupFailureReasonView.authExpired,
              ),
            },
            busy: false,
            onRefresh: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settings-vault-backup-failed-v-locked')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('settings-vault-backup-failed-v-broken')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('settings-vault-more-v-locked')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-vault-backup-v-locked')),
        findsOneWidget,
      );

      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-vault-more-v-broken')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-vault-backup-v-broken')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'LibrarySettingsDetail renders unconfigured row and configured failed card with retry',
    (tester) async {
      final vault = _vault(id: 'v1');
      final settings = LibrarySettingsView(
        name: 'Personal',
        historyEnabled: true,
        recycleEnabled: true,
        historyMaxItems: PlatformInt64Util.from(10),
        historyMaxSize: PlatformInt64Util.from(6 * 1024 * 1024),
        kdbxVersion: const KdbxVersionView(major: 4, minor: 1),
        kdfKind: KdfKindView.argon2Id,
      );
      var runCalls = 0;
      api.onRunBackupNow = (id) async {
        runCalls += 1;
        return const BackupRunOutcomeView.completed();
      };

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 700,
            child: LibrarySettingsDetail(
              compact: false,
              contentPadding: const EdgeInsetsDirectional.all(KSpace.lg),
              session: 's1',
              settings: settings,
              section: LibrarySettingsSection.general,
              writable: true,
              host: host,
              keyFileName: null,
              vault: vault,
              onRefresh: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('library-settings-backup-configure')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 700,
            child: LibrarySettingsDetail(
              compact: false,
              contentPadding: const EdgeInsetsDirectional.all(KSpace.lg),
              session: 's1',
              settings: settings,
              section: LibrarySettingsSection.general,
              writable: true,
              host: host,
              keyFileName: null,
              vault: vault,
              backup: _backup(
                vaultId: 'v1',
                status: BackupStatusKindView.failed,
                failureReason: BackupFailureReasonView.networkUnavailable,
              ),
              onRefresh: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('library-settings-backup-target')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('library-settings-backup-status')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('library-settings-backup-run')));
      await tester.pumpAndSettle();
      expect(runCalls, 1);
    },
  );

  testWidgets(
    'VaultInfoBody hides backup block when unconfigured and shows retry when failed',
    (tester) async {
      final vault = _vault(id: 'v1');
      await tester.pumpWidget(
        _host(VaultInfoBody(vault: vault, showReveal: false)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vault-info-backup')), findsNothing);

      var retried = false;
      await tester.pumpWidget(
        _host(
          VaultInfoBody(
            vault: vault,
            showReveal: false,
            backup: _backup(
              vaultId: 'v1',
              status: BackupStatusKindView.failed,
              failureReason: BackupFailureReasonView.notFound,
            ),
            onRetryBackup: () => retried = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vault-info-backup')), findsOneWidget);
      await tester.tap(find.byKey(const Key('vault-info-backup-retry')));
      await tester.pumpAndSettle();
      expect(retried, isTrue);
    },
  );

  testWidgets(
    'VaultBackupDialog configures local target, reveals on desktop, and confirms stop',
    (tester) async {
      final vault = _vault(id: 'v1');
      var removed = false;
      var revealed = false;
      var closed = false;
      api.onConfigureBackupLocal = (id) async {
        api.vaultBackups = [_backup(vaultId: id)];
        return const BackupConfigureOutcomeView.configured();
      };
      api.onRevealBackup = (id) async => revealed = true;
      api.onRemoveBackup = (id) async => removed = true;

      await tester.pumpWidget(
        _host(
          VaultBackupDialog(
            host: host,
            vault: vault,
            initialConnections: const [],
            onClose: (v) => closed = v,
          ),
          platform: TargetPlatform.macOS,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('backup-dest-local')), findsOneWidget);
      await tester.tap(find.byKey(const Key('backup-dest-local')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));

      expect(find.byKey(const Key('vault-backup-run-now')), findsOneWidget);
      expect(find.byKey(const Key('vault-backup-reveal')), findsOneWidget);
      await tester.tap(find.byKey(const Key('vault-backup-reveal')));
      await tester.pumpAndSettle();
      expect(revealed, isTrue);

      await tester.tap(find.byKey(const Key('vault-backup-stop')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('vault-backup-stop-confirm')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<KConfirmation>(
              find.byKey(const Key('vault-backup-stop-confirm')),
            )
            .glyph,
        Glyph.removeCircle,
      );
      await tester.tap(find.text('停止备份').last);
      await tester.pumpAndSettle();
      expect(removed, isTrue);
      expect(closed, isTrue);
    },
  );

  testWidgets(
    'RemoteDeleteConfirmationDialog lists vaults whose backups will stop',
    (tester) async {
      const conn = ConnectionSummaryView(
        id: 'c1',
        kind: ConnectionKindView.dropbox,
        displayName: 'Dropbox',
        authExpired: false,
      );
      final localVault = _vault(id: 'v-local', name: 'MainLocal');
      await tester.pumpWidget(
        _host(
          RemoteDeleteConfirmationDialog(
            connection: conn,
            affectedVaults: const [],
            affectedBackupVaults: [localVault],
            onDelete: (_) async => (deleted: true, error: null),
            onClose: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('delete-affected-backup-vault-v-local')),
        findsOneWidget,
      );
      expect(find.text('MainLocal'), findsOneWidget);
    },
  );

  for (final (label, size, locale, platform) in const [
    ('zh desktop', Size(800, 600), kTestLocaleZh, TargetPlatform.macOS),
    ('en desktop', Size(800, 600), kTestLocaleEn, TargetPlatform.macOS),
    ('zh phone', Size(390, 844), kTestLocaleZh, TargetPlatform.android),
    ('en phone', Size(390, 844), kTestLocaleEn, TargetPlatform.android),
  ]) {
    testWidgets(
      'VaultBackupDialog configured synced state renders badge, plain note, and footer without overflow ($label)',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);

        final vault = _vault(
          id: 'v-sync',
          name: 'test-fixture',
          sourceKind: VaultSourceKindView.local,
        );
        final backup = _backup(
          vaultId: 'v-sync',
          kind: BackupTargetKindView.webDav,
          connectionId: 'c-webdav',
          connectionLabel: 'https://dav.example.test:5005',
          canReveal: false,
        );

        await tester.pumpWidget(
          _host(
            VaultBackupDialog(
              host: host,
              vault: vault,
              initialConnections: const [],
              initialBackup: backup,
              onClose: (_) {},
            ),
            platform: platform,
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('vault-backup-auto-badge')),
          findsOneWidget,
        );
        expect(find.byType(KNotice), findsNothing);
        expect(
          find.text(
            locale == kTestLocaleZh
                ? '仅备份加密后的 .kdbx 文件，不复制 .keyx 密钥文件，请另行妥善保管。'
                : 'Only the encrypted .kdbx file is backed up. Keep your .keyx key file backed up separately.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('vault-backup-stop')), findsOneWidget);
        expect(
          find.byKey(const Key('vault-backup-change-location')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('vault-backup-run-now')), findsOneWidget);
        expect(find.byKey(const Key('vault-backup-reveal')), findsNothing);
      },
    );
  }

  testWidgets(
    'VaultBackupDialog configured failed state shows failed badge, retry button, and no duplicate error KNotice',
    (tester) async {
      final vault = _vault(id: 'v-fail');
      final failedBackup = _backup(
        vaultId: 'v-fail',
        kind: BackupTargetKindView.webDav,
        connectionId: 'c-webdav',
        connectionLabel: 'https://dav.example.test:5005',
        status: BackupStatusKindView.failed,
        failureReason: BackupFailureReasonView.networkUnavailable,
        canReveal: false,
      );
      api.vaultBackups = [failedBackup];
      api.onRunBackupNow = (_) async => const BackupRunOutcomeView.failed(
        reason: BackupFailureReasonView.networkUnavailable,
      );

      await tester.pumpWidget(
        _host(
          VaultBackupDialog(
            host: host,
            vault: vault,
            initialConnections: const [],
            initialBackup: failedBackup,
            onClose: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-backup-auto-badge')), findsNothing);
      expect(find.text('备份失败'), findsOneWidget);
      expect(find.text('网络不可用，请联网后重试。'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.byType(KNotice), findsNothing);

      await tester.tap(find.byKey(const Key('vault-backup-run-now')));
      await tester.pumpAndSettle();

      expect(find.text('网络不可用，请联网后重试。'), findsOneWidget);
      expect(find.byType(KNotice), findsNothing);
    },
  );

  testWidgets(
    'VaultBackupDialog updates automatically when running background backup finishes',
    (tester) async {
      final localHost = EffectHost(
        const PlatformChannel(),
        windowId: 'backup-live',
        observeSystemEvents: false,
        observeFileDrops: false,
        attachUiFn: api.uiHub.attach,
        detachUiFn: api.uiHub.detach,
      );
      addTearDown(localHost.dispose);

      final vault = _vault(id: 'v-live');
      final running = _backup(
        vaultId: 'v-live',
        status: BackupStatusKindView.running,
      );
      api.vaultBackups = [running];

      await tester.pumpWidget(
        _host(
          VaultBackupDialog(
            host: localHost,
            vault: vault,
            initialConnections: const [],
            initialBackup: running,
            onClose: (_) {},
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(KSpinner), findsNWidgets(2));
      expect(
        tester
            .widget<KButton>(find.byKey(const Key('vault-backup-run-now')))
            .onPressed,
        isNull,
      );

      api.vaultBackups = [_backup(vaultId: 'v-live')];
      api.uiHub.bump(access: true);
      await tester.pumpAndSettle();

      expect(find.byType(KSpinner), findsNothing);
      expect(find.byKey(const Key('vault-backup-auto-badge')), findsOneWidget);
      expect(
        tester
            .widget<KButton>(find.byKey(const Key('vault-backup-run-now')))
            .onPressed,
        isNotNull,
      );
    },
  );
}
