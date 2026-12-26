import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/pages/unlock_page.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart' show KAmbientCanvas, KFocusVisibility;
import 'package:material_ui/material_ui.dart';

import '../test/support/credentials_fixture.dart';
import '../test/support/workspace_harness.dart';

import 'shot_fonts.dart';
import '../test/support/l10n_test_helper.dart';

const _shotsDir = String.fromEnvironment('SHOTS_DIR');
const _size = Size(1036, 690);

Future<void> _loadFonts() => loadShotFonts(
  includeMenlo: true,
  includeBundledLatin: true,
  includeBundledHan: true,
);

ThemeData _appearance(KColorStyle style, Brightness brightness) => keevaTheme(
  brightness: brightness,
  highContrast: false,
  style: style,
  surfaceMaterial: KSurfaceMaterial.liquid,
  fontFamily: 'ShotLatin',
  fontFamilyFallback: const ['ShotHan'],
).copyWith(platform: TargetPlatform.macOS);

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_shotsDir/$name.png').writeAsBytes(
        png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

const _vaultId = 'liquid-synthetic';
const _vault = VaultSummary(
  sourceKind: VaultSourceKindView.local,
  id: _vaultId,
  displayName: '个人密码库',
  fileName: 'Synthetic.kdbx',
  directory: '/synthetic',
  kdbxMinor: 1,
  readOnly: false,
  canRevealInFileManager: true,
);

const _access = AccessView(
  phase: AccessPhase.locked,
  biometric: BiometricMethod.touchId,
  target: _vault,
  recent: [_vault],
  actions: [
    AccessAction(kind: AccessIntentKind.openFile, enabled: true),
    AccessAction(
      kind: AccessIntentKind.selectRecent,
      id: _vaultId,
      enabled: true,
    ),
    AccessAction(
      kind: AccessIntentKind.chooseKeyFile,
      id: _vaultId,
      enabled: true,
    ),
    AccessAction(
      kind: AccessIntentKind.unlockWithPassword,
      id: _vaultId,
      enabled: true,
    ),
    AccessAction(
      kind: AccessIntentKind.quickUnlock,
      id: _vaultId,
      enabled: true,
    ),
  ],
  autoQuickUnlockReady: false,
);

Future<GlobalKey> _mountUnlock(WidgetTester tester, ThemeData theme) async {
  tester.view
    ..devicePixelRatio = 2
    ..physicalSize = _size * 2;
  addTearDown(tester.view.reset);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => KFocusVisibility(child: child!),
        home: Scaffold(
          body: KAmbientCanvas(
            child: SafeArea(
              child: UnlockPage(
                view: _access,
                onIntent: (_) {},
                onCreate: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('password')), 'synthetic-only');
  await tester.pumpAndSettle();
  return boundary;
}

void main() {
  final api = CredentialsFixture();
  RustLib.initMock(api: api);
  setUpAll(() {
    if (_shotsDir.isEmpty) {
      throw StateError('SHOTS_DIR 未设置；请用 make shots 运行。');
    }
    Directory(_shotsDir).createSync(recursive: true);
  });
  setUp(() {
    api.resetCredentials();
    api.resetReaderMedia();
    api.showMedia = false;
    api.workspaceWriteRestriction = null;
  });

  for (final style in KColorStyle.values) {
    for (final brightness in Brightness.values) {
      final variant = '${style.name}-${brightness.name}';
      testWidgets('液态主题正式解锁页与工作区 / $variant', (tester) async {
        await tester.runAsync(_loadFonts);
        final theme = _appearance(style, brightness);
        final unlock = await _mountUnlock(tester, theme);
        expect(find.byKey(const Key('vault-trigger')), findsOneWidget);
        expect(
          find.byKey(const Key('choose-key-file')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byKey(const Key('unlock')).hitTestable(), findsOneWidget);
        await _capture(tester, unlock, 'liquid-unlock-$variant');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();

        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockStreamHandler(
            const EventChannel('keeva/ui/events'),
            null,
          );
        });
        final workspace = await mountWorkspace(
          tester,
          api,
          size: _size,
          theme: theme,
        );
        tester.view
          ..devicePixelRatio = 2
          ..physicalSize = _size * 2;
        await tester.pumpAndSettle();
        await tapWorkspace(tester, 'entry-synthetic');
        await _capture(tester, workspace, 'liquid-workspace-$variant');
        expect(api.fieldRequests, isEmpty);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }
}
