import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/app_shell.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'remote_fixture.dart';
import 'l10n_test_helper.dart';

class RemoteTestPlatform extends PlatformChannel {
  const RemoteTestPlatform();
  @override
  Stream<DroppedFile> fileDrops() => const Stream.empty();

  @override
  Stream<String> menuSelections() => const Stream.empty();

  @override
  Future<void> setMenuItems(
    Map<String, bool> items, {
    Map<String, String> references = const {},
    Map<String, bool> visibility = const {},
  }) async {}
}

Future<({EffectHost host, GlobalKey boundary})> mountRemoteShell(
  WidgetTester tester,
  RemoteFixture api, {
  Size size = const Size(1036, 690),
  ThemeData? theme,
  double textScale = 1,
  bool unlocked = false,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  api.startup = api.recent.firstOrNull?.id;
  if (unlocked) api.phase = AccessPhase.unlocked;
  const platform = RemoteTestPlatform();
  final host = EffectHost(
    platform,
    observeSystemEvents: true,
    observeFileDrops: false,
    attachUiFn: api.uiHub.attach,
    detachUiFn: api.uiHub.detach,
    clock: () => BigInt.from(424242),
  );
  addTearDown(host.dispose);
  final boundary = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: kTestSupportedLocales,
        locale: kTestLocaleZh,
        debugShowCheckedModeBanner: false,
        theme: (theme ?? keevaTheme(brightness: Brightness.light)).copyWith(
          platform: size.width < KBreakpoint.medium
              ? TargetPlatform.android
              : TargetPlatform.macOS,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: KFocusVisibility(child: child!),
        ),
        home: AppShell(host: host, platform: platform),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (host: host, boundary: boundary);
}

Finder remoteKey(String key) => find.byKey(Key(key));
Future<void> tapRemote(WidgetTester tester, String key) async {
  final target = remoteKey(key);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

EditableText remoteInput(WidgetTester tester, String key) =>
    tester.widget<EditableText>(
      find.descendant(of: remoteKey(key), matching: find.byType(EditableText)),
    );

bool remoteButtonFocused(WidgetTester tester, String key) =>
    tester
        .widget<FocusableActionDetector>(
          find.descendant(
            of: remoteKey(key),
            matching: find.byType(FocusableActionDetector),
          ),
        )
        .focusNode
        ?.hasFocus ??
    false;
