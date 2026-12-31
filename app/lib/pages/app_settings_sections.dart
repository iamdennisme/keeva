import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'about_update_settings.dart';
import 'app_settings_appearance.dart';
import 'app_settings_coordinator.dart';
import 'app_settings_detail_pane.dart';
import 'app_settings_navigation.dart';
import 'autofill_settings.dart';
import 'diagnostics_settings.dart';
import 'remote_settings.dart';
import 'settings_storage_section.dart';
import 'settings_vaults_section.dart';
import 'shared/core_labels.dart';
import 'workspace_library_settings.dart';

export 'app_settings_appearance.dart';
export 'app_settings_detail_pane.dart' show SettingsNote;
export 'app_settings_navigation.dart'
    show clipboardOptions, idleOptions, unlockLandingOptions;

class SecuritySettingsSection extends StatelessWidget {
  const SecuritySettingsSection({
    super.key,
    required this.projection,
    required this.access,
    required this.quickUnlockBusy,
    required this.preferencesBusy,
    required this.onToggleQuickUnlock,
    required this.onIdleTimeout,
    required this.onLockOnScreenSleep,
    required this.onClipboardTimeout,
  });

  final SettingsProjectionView projection;
  final AccessView access;
  final bool quickUnlockBusy;
  final bool preferencesBusy;
  final ValueChanged<bool> onToggleQuickUnlock;
  final ValueChanged<IdleTimeoutView> onIdleTimeout;
  final ValueChanged<bool> onLockOnScreenSleep;
  final ValueChanged<ClipboardTimeoutView> onClipboardTimeout;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final gap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    final quickUnlockSection = SettingsSection(
      title: l10n.settingsSectionQuickUnlock,
      child: SettingsRows(
        children: [
          QuickUnlockSettingRow(
            projection: projection,
            access: access,
            busy: quickUnlockBusy,
            onToggle: onToggleQuickUnlock,
          ),
        ],
      ),
    );
    final autoLockSection = SettingsSection(
      title: l10n.settingsSectionAutoLock,
      child: SettingsRows(
        children: [
          IdleTimeoutSettingRow(
            value: projection.idleTimeout,
            busy: preferencesBusy,
            onChanged: onIdleTimeout,
          ),
          LockOnScreenSleepSettingRow(
            value: projection.lockOnScreenSleep,
            busy: preferencesBusy,
            onChanged: onLockOnScreenSleep,
          ),
        ],
      ),
    );
    final clipboardSection = SettingsSection(
      title: l10n.settingsSectionClipboard,
      child: SettingsRows(
        children: [
          ClipboardTimeoutSettingRow(
            value: projection.clipboardTimeout,
            busy: preferencesBusy,
            onChanged: onClipboardTimeout,
          ),
        ],
      ),
    );
    final quickUnlockUnavailable =
        !projection.quickUnlockConfigured &&
        access.phase != AccessPhase.restoring &&
        biometricName(access.biometric, l10n: l10n) == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: quickUnlockUnavailable
          ? [autoLockSection, gap, clipboardSection, gap, quickUnlockSection]
          : [quickUnlockSection, gap, autoLockSection, gap, clipboardSection],
    );
  }
}

class UnlockLandingSettingSection extends StatelessWidget {
  const UnlockLandingSettingSection({
    super.key,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final UnlockLandingView value;
  final bool busy;
  final ValueChanged<UnlockLandingView> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return SettingsSection(
      title: l10n.settingsSectionStartup,
      child: SettingsRows(
        children: [
          KSelectRow<UnlockLandingView>(
            key: const Key('settings-unlock-landing'),
            fill: Colors.transparent,
            title: l10n.settingsUnlockLandingTitle,
            value: value,
            options: unlockLandingOptions(l10n),
            onChanged: busy ? null : onChanged,
          ),
        ],
      ),
    );
  }
}

class AdvancedSettingsSection extends StatelessWidget {
  const AdvancedSettingsSection({
    super.key,
    required this.host,
    required this.projection,
    required this.preferencesBusy,
    required this.onUnlockLanding,
    required this.onApplicationBusyChanged,
  });

  final EffectHost host;
  final SettingsProjectionView projection;
  final bool preferencesBusy;
  final ValueChanged<UnlockLandingView> onUnlockLanding;
  final ValueChanged<bool> onApplicationBusyChanged;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final gap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UnlockLandingSettingSection(
          value: projection.unlockLanding,
          busy: preferencesBusy,
          onChanged: onUnlockLanding,
        ),
        gap,
        DiagnosticsSettings(
          host: host,
          onBusyChanged: onApplicationBusyChanged,
        ),
        gap,
        DropboxAppKeySettingsSection(host: host, projection: projection),
      ],
    );
  }
}

class QuickUnlockSettingRow extends StatelessWidget {
  const QuickUnlockSettingRow({
    super.key,
    required this.projection,
    required this.access,
    required this.busy,
    required this.onToggle,
  });

  final SettingsProjectionView projection;
  final AccessView access;
  final bool busy;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final target = access.target;
    final unlocked = access.phase == AccessPhase.unlocked;
    final method = biometricName(access.biometric, l10n: l10n);
    final loading = access.phase == AccessPhase.restoring;
    final configured = projection.quickUnlockConfigured;
    if (target == null) {
      final note = loading
          ? l10n.settingsQuickUnlockChecking
          : method == null
          ? l10n.accessQuickUnlockUnavailableGeneric
          : l10n.settingsOpenVaultFirst;
      return SettingsNote(note, key: const Key('quick-unlock-none'));
    }
    if (!configured && (loading || method == null)) {
      return SettingsNote(
        loading
            ? l10n.settingsQuickUnlockChecking
            : l10n.accessQuickUnlockUnavailableGeneric,
        key: const Key('quick-unlock-unavailable'),
      );
    }
    final canToggle = !busy && projection.canToggleQuickUnlock;
    final name = fallbackVaultName(
      target.displayName,
      target.fileName,
      l10n: l10n,
    );
    final subtitle = busy
        ? l10n.commonUpdating
        : configured && method == null
        ? l10n.settingsQuickUnlockBiometricPaused(name)
        : !configured && !unlocked
        ? l10n.settingsQuickUnlockUnlockWithPassword(name)
        : !projection.canToggleQuickUnlock
        ? l10n.settingsQuickUnlockCannotModify(name)
        : name;
    return KSwitchRow(
      key: const Key('quick-unlock-switch'),
      fill: Colors.transparent,
      title: quickUnlockSwitchTitle(access.biometric, l10n: l10n),
      subtitle: subtitle,
      value: configured,
      onChanged: canToggle ? onToggle : null,
    );
  }
}

class IdleTimeoutSettingRow extends StatelessWidget {
  const IdleTimeoutSettingRow({
    super.key,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final IdleTimeoutView value;
  final bool busy;
  final ValueChanged<IdleTimeoutView> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return KSelectRow(
      key: const Key('settings-idle'),
      fill: Colors.transparent,
      title: l10n.settingsIdleLockTitle,
      value: value,
      options: idleOptions(l10n),
      onChanged: busy ? null : onChanged,
    );
  }
}

class LockOnScreenSleepSettingRow extends StatelessWidget {
  const LockOnScreenSleepSettingRow({
    super.key,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final bool value;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    return KSwitchRow(
      key: const Key('settings-lock-on-screen-sleep'),
      fill: Colors.transparent,
      title: ui.touch
          ? l10n.settingsLockOnScreen
          : l10n.settingsLockOnScreenOrSleep,
      value: value,
      onChanged: busy ? null : onChanged,
    );
  }
}

class ClipboardTimeoutSettingRow extends StatelessWidget {
  const ClipboardTimeoutSettingRow({
    super.key,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final ClipboardTimeoutView value;
  final bool busy;
  final ValueChanged<ClipboardTimeoutView> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return KSelectRow(
      key: const Key('settings-clipboard-time'),
      fill: Colors.transparent,
      title: l10n.settingsClipboardAutoClearTitle,
      value: value,
      options: clipboardOptions(l10n),
      onChanged: busy ? null : onChanged,
    );
  }
}

Widget buildPreferenceSettingsSection({
  required SettingsCategory category,
  required bool compact,
  required bool busy,
  required AppSettingsSnapshot snapshot,
  required AppSettingsCoordinator coordinator,
  required VoidCallback onFailure,
}) {
  final projection = snapshot.projection;
  return switch (category) {
    SettingsCategory.appearance => AppearanceSettingsSection(
      projection: projection,
      compact: compact,
      busy: busy,
      onColorStyle: (v) =>
          unawaited(coordinator.changeColorStyle(v, onFailure: onFailure)),
      onAppearanceMode: (v) =>
          unawaited(coordinator.changeAppearanceMode(v, onFailure: onFailure)),
      onSurfaceMaterial: (v) =>
          unawaited(coordinator.changeSurfaceMaterial(v, onFailure: onFailure)),
      onIconPack: (v) =>
          unawaited(coordinator.changeIconPack(v, onFailure: onFailure)),
      onAppLanguage: (v) =>
          unawaited(coordinator.changeAppLanguage(v, onFailure: onFailure)),
    ),
    SettingsCategory.security => SecuritySettingsSection(
      projection: projection,
      access: snapshot.access,
      quickUnlockBusy: coordinator.isUpdatingQuickUnlock,
      preferencesBusy: busy,
      onToggleQuickUnlock: (v) => unawaited(coordinator.toggleQuickUnlock(v)),
      onIdleTimeout: (v) =>
          unawaited(coordinator.changeIdleTimeout(v, onFailure: onFailure)),
      onLockOnScreenSleep: (v) => unawaited(
        coordinator.changeLockOnScreenSleep(v, onFailure: onFailure),
      ),
      onClipboardTimeout: (v) => unawaited(
        coordinator.changeClipboardTimeout(v, onFailure: onFailure),
      ),
    ),
    _ => throw StateError('Expected a preference settings category'),
  };
}

Widget buildApplicationSettingsSection({
  required SettingsCategory category,
  required bool compact,
  required AppSettingsSnapshot snapshot,
  required AppSettingsCoordinator coordinator,
  required EffectHost host,
  required AndroidFillBridge androidBridge,
  required bool busy,
  required VoidCallback onPreferenceFailure,
  required VoidCallback onRefresh,
  required ValueChanged<bool> onApplicationBusyChanged,
  ValueChanged<AndroidFillStatus?>? onAndroidFillStatusChanged,
}) => switch (category) {
  SettingsCategory.appearance ||
  SettingsCategory.security => buildPreferenceSettingsSection(
    category: category,
    compact: compact,
    busy: busy,
    snapshot: snapshot,
    coordinator: coordinator,
    onFailure: onPreferenceFailure,
  ),
  SettingsCategory.autofill => AutofillSettings(
    host: host,
    session: snapshot.session,
    writable: snapshot.writable,
    onBusyChanged: onApplicationBusyChanged,
    androidBridge: androidBridge,
    onAndroidStatusChanged: onAndroidFillStatusChanged,
  ),
  SettingsCategory.vaults => SettingsVaultsSection(
    host: host,
    access: snapshot.access,
    connections: snapshot.connections,
    backups: snapshot.backups,
    busy: busy,
    onRefresh: onRefresh,
  ),
  SettingsCategory.storage => SettingsStorageSection(
    host: host,
    access: snapshot.access,
    connections: snapshot.connections,
    backups: snapshot.backups,
    busy: busy,
    onRefresh: onRefresh,
  ),
  SettingsCategory.advanced => AdvancedSettingsSection(
    host: host,
    projection: snapshot.projection,
    preferencesBusy: busy,
    onUnlockLanding: (v) => unawaited(
      coordinator.changeUnlockLanding(v, onFailure: onPreferenceFailure),
    ),
    onApplicationBusyChanged: onApplicationBusyChanged,
  ),
  SettingsCategory.about => AboutUpdateSettings(
    host: host,
    autoCheckUpdates: snapshot.projection.autoCheckUpdates,
    initialState: snapshot.updateState,
    onAutoCheckChanged: (_) => coordinator.refresh(),
  ),
  _ => throw StateError('Expected an application category'),
};

Widget? buildLibrarySettingsPane({
  required BuildContext context,
  required GlobalKey<LibrarySettingsDetailState> libraryKey,
  required LibrarySettingsSection? section,
  required SettingsCategory selected,
  required bool compact,
  required bool showBack,
  required EdgeInsetsDirectional contentPadding,
  required AppSettingsSnapshot snapshot,
  required EffectHost host,
  required VoidCallback onRefresh,
  required VoidCallback onOpenCredentials,
  required ValueChanged<bool> onBusyChanged,
}) {
  final session = snapshot.session;
  final library = snapshot.library;
  final target = snapshot.access.target;
  if (section == null || session == null || library == null || target == null) {
    return null;
  }
  return Offstage(
    offstage: selected.section == null,
    child: ExcludeFocus(
      excluding: selected.section == null,
      child: LibrarySettingsDetail(
        compact: compact,
        contentPadding: contentPadding,
        key: libraryKey,
        session: session,
        settings: library,
        section: section,
        active: selected.section != null && (!compact || showBack),
        writable: snapshot.writable,
        saveBlock: snapshot.saveBlock,
        host: host,
        keyFileName: target.keyFileName,
        vault: target,
        connections: snapshot.connections,
        backup: snapshot.backups[target.id],
        onRefresh: onRefresh,
        onOpenCredentials: onOpenCredentials,
        onBusyChanged: onBusyChanged,
      ),
    ),
  );
}
