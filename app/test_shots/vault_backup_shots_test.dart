import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/vault_backup_dialog.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/backup.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/access_fixture.dart';
import '../test/support/l10n_test_helper.dart';
import 'shot_fonts.dart';

const _destination = String.fromEnvironment('SHOTS_DIR');

Future<void> _loadFonts() =>
    loadShotFonts(includeMenlo: true, includeBundledHan: true);

ThemeData _theme(Brightness brightness, TargetPlatform platform) => keevaTheme(
  brightness: brightness,
  highContrast: false,
  style: KColorStyle.ocean,
  surfaceMaterial: KSurfaceMaterial.liquid,
  iconPack: KIconPack.mingcute,
  fontFamily: 'ShotLatin',
  fontFamilyFallback: const ['ShotHan', kBundledFontFamily],
).copyWith(platform: platform);

VaultSummary _vault() => const VaultSummary(
  id: 'v-shot',
  displayName: 'test-fixture',
  fileName: 'test-fixture.kdbx',
  directory: '/vaults',
  kdbxMinor: 1,
  readOnly: false,
  canRevealInFileManager: true,
  sourceKind: VaultSourceKindView.local,
);

VaultBackupSummaryView _webDavBackup({
  BackupStatusKindView status = BackupStatusKindView.synced,
  BackupFailureReasonView? failureReason,
}) => VaultBackupSummaryView(
  vaultId: 'v-shot',
  targetKind: BackupTargetKindView.webDav,
  connectionId: 'c-webdav',
  connectionLabel: 'https://dav.example.test:5005',
  displayDirectory: '/backups',
  fileName: 'test-fixture.backup.kdbx',
  status: status,
  failureReason: failureReason,
  lastBackedUpMs: BigInt.from(
    DateTime(2026, 12, 29, 22, 8).millisecondsSinceEpoch,
  ),
  canRevealInFileManager: false,
);

VaultBackupSummaryView _localBackup() => VaultBackupSummaryView(
  vaultId: 'v-shot',
  targetKind: BackupTargetKindView.local,
  displayDirectory: '/Users/demo/Backups/Keeva/Archive',
  fileName: 'test-fixture.backup.kdbx',
  status: BackupStatusKindView.synced,
  lastBackedUpMs: BigInt.from(
    DateTime(2026, 12, 29, 22, 8).millisecondsSinceEpoch,
  ),
  canRevealInFileManager: true,
);

const _connections = [
  ConnectionSummaryView(
    id: 'c-webdav',
    kind: ConnectionKindView.webDav,
    displayName: 'https://dav.example.test:5005',
    subtitle: 'WebDAV',
    authExpired: false,
  ),
  ConnectionSummaryView(
    id: 'c-dropbox',
    kind: ConnectionKindView.dropbox,
    displayName: 'Dropbox',
    subtitle: 'demo@example.invalid',
    authExpired: false,
  ),
];

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required Size size,
  required Brightness brightness,
  required Locale locale,
  required TargetPlatform platform,
  required VaultBackupSummaryView? backup,
}) async {
  await tester.runAsync(_loadFonts);
  final api = AccessFixture();
  RustLib.initMock(api: api);
  final host = EffectHost(
    const PlatformChannel(),
    observeSystemEvents: false,
    observeFileDrops: false,
    attachUiFn: api.uiHub.attach,
    detachUiFn: api.uiHub.detach,
  );
  addTearDown(() {
    host.dispose();
    RustLib.dispose();
  });

  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);

  final boundary = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: kTestSupportedLocales,
      theme: _theme(brightness, platform),
      home: RepaintBoundary(
        key: boundary,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: KAmbientCanvas(
            child: KFocusVisibility(
              child: VaultBackupDialog(
                host: host,
                vault: _vault(),
                initialConnections: _connections,
                initialBackup: backup,
                onClose: (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_destination/$name.png')
          .writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(() {
    if (_destination.isEmpty) {
      throw StateError('SHOTS_DIR must be set');
    }
    Directory(_destination).createSync(recursive: true);
  });

  testWidgets('backup-webdav-synced-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-webdav-synced-light',
      size: const Size(640, 480),
      brightness: Brightness.light,
      locale: kTestLocaleZh,
      platform: TargetPlatform.macOS,
      backup: _webDavBackup(),
    );
  });

  testWidgets('backup-webdav-synced-dark', (tester) async {
    await _capture(
      tester,
      name: 'backup-webdav-synced-dark',
      size: const Size(640, 480),
      brightness: Brightness.dark,
      locale: kTestLocaleZh,
      platform: TargetPlatform.macOS,
      backup: _webDavBackup(),
    );
  });

  testWidgets('backup-local-synced-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-local-synced-light',
      size: const Size(640, 480),
      brightness: Brightness.light,
      locale: kTestLocaleZh,
      platform: TargetPlatform.macOS,
      backup: _localBackup(),
    );
  });

  testWidgets('backup-failed-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-failed-light',
      size: const Size(640, 480),
      brightness: Brightness.light,
      locale: kTestLocaleZh,
      platform: TargetPlatform.macOS,
      backup: _webDavBackup(
        status: BackupStatusKindView.failed,
        failureReason: BackupFailureReasonView.networkUnavailable,
      ),
    );
  });

  testWidgets('backup-picker-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-picker-light',
      size: const Size(640, 560),
      brightness: Brightness.light,
      locale: kTestLocaleZh,
      platform: TargetPlatform.macOS,
      backup: null,
    );
  });

  testWidgets('backup-webdav-synced-en-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-webdav-synced-en-light',
      size: const Size(640, 480),
      brightness: Brightness.light,
      locale: kTestLocaleEn,
      platform: TargetPlatform.macOS,
      backup: _webDavBackup(),
    );
  });

  testWidgets('backup-phone-light', (tester) async {
    await _capture(
      tester,
      name: 'backup-phone-light',
      size: const Size(390, 844),
      brightness: Brightness.light,
      locale: kTestLocaleZh,
      platform: TargetPlatform.android,
      backup: _webDavBackup(),
    );
  });
}
