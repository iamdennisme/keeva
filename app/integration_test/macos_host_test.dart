import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart' as access;
import 'package:keeva/src/rust/api/diagnostics.dart' as diagnostics;
import 'package:keeva/src/rust/api/ui.dart' as ui;
import 'package:keeva/src/rust/api/vault.dart' as vault;

import 'support/actions.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });

  testWidgets('macOS 真实宿主边界：FRB 挂载、keeva/ui 内边距与窗口控制', (t) async {
    await initTestRustLib();
    final frame = await ui.attachUi(windowId: 'integration-macos').first;
    try {
      expect(frame, isA<ui.UiPushFrameView_Bootstrap>());
      final bootstrap = frame as ui.UiPushFrameView_Bootstrap;
      expect(bootstrap.revisions.access, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.workspace, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.settings, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.autofill, greaterThanOrEqualTo(BigInt.zero));
      expect(
        bootstrap.revisions.diagnostics,
        greaterThanOrEqualTo(BigInt.zero),
      );
      expect(access.accessView().phase, isA<access.AccessPhase>());
    } finally {
      ui.detachUi(windowId: 'integration-macos');
    }

    const channel = PlatformChannel();
    final insets = await channel.probeWindowInsets();
    expect(insets, isNotNull);
    expect(insets!.topInset, greaterThanOrEqualTo(0));

    await channel.setSecureInputActive(false);
    await channel.setMenuItems(const {});

    await expectLater(
      channel.performWindowControl('invalid'),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'invalidArgument',
        ),
      ),
    );
  }, skip: !Platform.isMacOS);

  testWidgets('macOS 异步 FRB 与设置领域投影隔离', (t) async {
    await initTestRustLib();
    final initial = vault.settingsProjection();
    addTearDown(() async {
      await vault.setColorStyle(style: initial.colorStyle);
      await vault.setIdleTimeout(timeout: initial.idleTimeout);
    });

    final host = EffectHost(
      const PlatformChannel(),
      windowId: 'integration-macos-settings',
      observeFileDrops: false,
    );
    var accessCount = 0;
    var workspaceCount = 0;
    var settingsCount = 0;
    var autofillCount = 0;
    var diagnosticsCount = 0;
    final subs = [
      host.accessChanges.listen((_) => accessCount++),
      host.workspaceChanges.listen((_) => workspaceCount++),
      host.settingsChanges.listen((_) => settingsCount++),
      host.autofillChanges.listen((_) => autofillCount++),
      host.diagnosticsChanges.listen((_) => diagnosticsCount++),
    ];
    addTearDown(() async {
      for (final sub in subs) {
        await sub.cancel();
      }
      host.dispose();
    });

    final status = await diagnostics.diagnosticStatus();
    expect(status.enabled, isA<bool>());

    // Wait for Frame 0 Bootstrap and flush queued broadcast stream microtasks before measuring domain isolation.
    await host.bootstrapped;
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    accessCount = 0;
    workspaceCount = 0;
    settingsCount = 0;
    autofillCount = 0;
    diagnosticsCount = 0;

    final nextStyle = initial.colorStyle == vault.ColorStyleView.violet
        ? vault.ColorStyleView.ocean
        : vault.ColorStyleView.violet;
    final nextTimeout = initial.idleTimeout == vault.IdleTimeoutView.oneMinute
        ? vault.IdleTimeoutView.fiveMinutes
        : vault.IdleTimeoutView.oneMinute;
    expect(await vault.setColorStyle(style: nextStyle), isTrue);
    expect(await vault.setIdleTimeout(timeout: nextTimeout), isTrue);
    await settle(t);

    expect(settingsCount, greaterThanOrEqualTo(2));
    expect(accessCount, 0);
    expect(workspaceCount, 0);
    expect(autofillCount, 0);
    expect(diagnosticsCount, 0);
  }, skip: !Platform.isMacOS);
}
