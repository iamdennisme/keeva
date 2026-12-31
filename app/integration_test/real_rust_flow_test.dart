import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/l10n/l10n.dart';
import 'package:keeva/main.dart' show KeevaApp;
import 'package:keeva/pages/app_settings.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart' as access;
import 'package:keeva/src/rust/api/autofill.dart' as autofill;
import 'package:keeva/src/rust/api/diagnostics.dart' as diagnostics;
import 'package:keeva/src/rust/api/generator.dart' as generator;
import 'package:keeva/src/rust/api/menu.dart' as menu;
import 'package:keeva/src/rust/api/session.dart' as session;
import 'package:keeva/src/rust/api/vault.dart' as vault;
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/actions.dart';

const _syntheticVaultB64 = String.fromEnvironment('SYNTHETIC_VAULT_B64');

const _kdbxMagic = [0x03, 0xd9, 0xa2, 0x9a, 0x67, 0xfb, 0x4b, 0xb5];

void main() {
  ensureIntegrationBinding();

  setUpAll(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });

  testWidgets('真实 Rust 门面端到端流程：冷启动、设置读写还原、生成器与 KDBX 合成夹具校验', (t) async {
    await initTestRustLib();

    // 1. Validate synthetic KDBX fixture in an isolated temp dir (never touches real vaults).
    expect(
      _syntheticVaultB64,
      isNotEmpty,
      reason: 'Run via `make test-ui` with SYNTHETIC_VAULT_B64.',
    );
    final tempDir = Directory.systemTemp.createTempSync('keeva_real_rust_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final syntheticFile = File('${tempDir.path}/synthetic.kdbx');
    final bytes = base64Decode(_syntheticVaultB64);
    syntheticFile.writeAsBytesSync(bytes, flush: true);
    expect(bytes.length, greaterThan(64));
    expect(bytes.sublist(0, _kdbxMagic.length), _kdbxMagic);

    // 2. Capture initial settings so we restore real AppData preferences cleanly.
    final initialSettings = vault.settingsProjection();
    addTearDown(() async {
      await vault.setColorStyle(style: initialSettings.colorStyle);
      await vault.setAppearanceMode(mode: initialSettings.appearanceMode);
      await vault.setIdleTimeout(timeout: initialSettings.idleTimeout);
    });

    // 3. Cold start full KeevaApp against real libkeeva_facade + macOS PlatformChannel.
    const platform = PlatformChannel();
    final host = EffectHost(
      platform,
      windowId: 'main',
      observeFileDrops: false,
    );
    addTearDown(host.dispose);

    await t.pumpWidget(KeevaApp(host: host, platform: platform));
    await settle(t);

    expect(find.byType(KeevaApp), findsOneWidget);
    final currentAccess = access.accessView();
    expect(currentAccess.phase, isA<access.AccessPhase>());
    expect(autofill.autofillView().enabled, isA<bool>());
    expect((await diagnostics.diagnosticStatus()).enabled, isA<bool>());

    // 4. Exercise real Rust CSPRNG generator and strength evaluator.
    final limits = generator.generatorLimits();
    final classes = generator.generatorCharacterClassesAll();
    final bits = generator.generatorCharacterClassesBits(classes: classes);
    final generated = generator.generatorGenerateRandom(
      length: limits.defaultLength,
      classes: bits,
      excludeSimilar: true,
      excluded: '',
    );
    expect(generated.id, greaterThan(BigInt.zero));
    expect(generated.value.length, limits.defaultLength);
    expect(generated.entropyBits, greaterThan(0));
    final strength = vault.passwordStrength(password: generated.value);
    expect(strength, isA<vault.StrengthView>());
    generator.generatorDiscard(id: generated.id);

    final phrase = generator.generatorGeneratePhrase(
      words: limits.defaultWords,
      separator: generator.GeneratorSeparatorView.hyphen,
    );
    expect(phrase.id, greaterThan(BigInt.zero));
    expect(phrase.value.split('-'), hasLength(limits.defaultWords));
    generator.generatorDiscard(id: phrase.id);

    // 5. Verify menu snapshot exposes real Rust-bound command references.
    final snapshot = menu.menuSnapshot(
      context: const menu.MenuContextView(
        window: 'main',
        modal: false,
        busy: false,
        unsubmitted: false,
        inRecycle: false,
        textActions: [],
      ),
    );
    expect(snapshot.items, isNotEmpty);
    final settingsItem = snapshot.items.where(
      (item) => item.action == menu.MenuItemActionView.appSettings,
    );
    expect(settingsItem, isNotEmpty);

    // 6. Open real main-window Settings route and update + verify reversible preferences.
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: kAppLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: resolveAppLocale(initialSettings.appLanguage),
        theme: keevaTheme(brightness: Brightness.light),
        home: AppSettingsPage(host: host, platform: platform),
      ),
    );
    await settle(t);
    expect(find.byType(AppSettingsPage), findsOneWidget);

    final nextStyle = initialSettings.colorStyle == vault.ColorStyleView.emerald
        ? vault.ColorStyleView.violet
        : vault.ColorStyleView.emerald;
    final nextMode =
        initialSettings.appearanceMode == vault.AppearanceModeView.dark
        ? vault.AppearanceModeView.light
        : vault.AppearanceModeView.dark;
    final nextTimeout =
        initialSettings.idleTimeout == vault.IdleTimeoutView.fifteenMinutes
        ? vault.IdleTimeoutView.fiveMinutes
        : vault.IdleTimeoutView.fifteenMinutes;
    expect(await vault.setColorStyle(style: nextStyle), isTrue);
    expect(await vault.setAppearanceMode(mode: nextMode), isTrue);
    await settle(t);
    final updated = vault.settingsProjection();
    expect(updated.colorStyle, nextStyle);
    expect(updated.appearanceMode, nextMode);

    final view = access.accessView();
    final sensitiveLocked =
        view.phase != access.AccessPhase.unlocked &&
        (view.phase == access.AccessPhase.locked ||
            view.phase == access.AccessPhase.unlocking ||
            view.phase == access.AccessPhase.checking ||
            view.phase == access.AccessPhase.restoring ||
            view.target != null ||
            view.recent.isNotEmpty);
    final idleUpdated = await vault.setIdleTimeout(timeout: nextTimeout);
    expect(idleUpdated, !sensitiveLocked);
    if (!sensitiveLocked) {
      expect(vault.settingsProjection().idleTimeout, nextTimeout);
      expect(
        await vault.setIdleTimeout(timeout: initialSettings.idleTimeout),
        isTrue,
      );
    } else {
      expect(
        vault.settingsProjection().idleTimeout,
        initialSettings.idleTimeout,
      );
    }

    // 7. Restore initial preferences and confirm idempotent lock call when not unlocked.
    expect(
      await vault.setColorStyle(style: initialSettings.colorStyle),
      isTrue,
    );
    expect(
      await vault.setAppearanceMode(mode: initialSettings.appearanceMode),
      isTrue,
    );
    if (access.accessView().phase == access.AccessPhase.unlocked) {
      await session.lock();
      await settle(t);
      expect(access.accessView().phase, isNot(access.AccessPhase.unlocked));
    }
  }, skip: !Platform.isMacOS);
}
