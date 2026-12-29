import 'dart:async';

import 'package:flutter/foundation.dart'
    show ChangeNotifier, ValueChanged, VoidCallback;
import 'package:material_ui/material_ui.dart' show Locale;

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/diagnostics.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/update.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_save.dart';
import 'access_feedback.dart';

class AppSettingsSnapshot {
  const AppSettingsSnapshot({
    required this.projection,
    required this.diagnostics,
    this.updateState,
    required this.access,
    required this.connections,
    this.backups = const {},
    required this.session,
    required this.library,
    required this.writable,
    required this.saveBlock,
  });

  final SettingsProjectionView projection;
  final DiagnosticStatusView diagnostics;
  final UpdateStateView? updateState;
  final AccessView access;
  final List<ConnectionSummaryView> connections;
  final Map<String, VaultBackupSummaryView> backups;
  final String? session;
  final LibrarySettingsView? library;
  final bool writable;
  final SaveBlockKindView? saveBlock;
}

class AppSettingsCoordinator extends ChangeNotifier {
  AppSettingsCoordinator({
    required this.host,
    this.onSessionChanged,
    this.onQuickUnlockNotice,
    this.l10nProvider,
  }) {
    _snapshot = _readSnapshot(notifySessionChange: false);
    _settingsChanges = host.settingsChanges.listen((_) => refresh());
    _accessChanges = host.accessChanges.listen((_) => refresh());
    _workspaceChanges = host.workspaceChanges.listen((_) => refresh());
    _diagnosticsChanges = host.diagnosticsChanges.listen(
      (_) => unawaited(_refreshDiagnostics()),
    );
    _updateChanges = host.updateChanges.listen((_) => _refreshUpdateState());
    unawaited(_refreshDiagnostics());
  }

  final EffectHost host;
  final VoidCallback? onSessionChanged;
  final ValueChanged<String>? onQuickUnlockNotice;
  final AppLocalizations Function()? l10nProvider;

  late final StreamSubscription<void> _settingsChanges;
  late final StreamSubscription<void> _accessChanges;
  late final StreamSubscription<void> _workspaceChanges;
  late final StreamSubscription<void> _diagnosticsChanges;
  late final StreamSubscription<void> _updateChanges;
  late AppSettingsSnapshot _snapshot;
  DiagnosticStatusView _diagnostics = const DiagnosticStatusView(
    enabled: false,
    clearing: false,
    exportInProgress: false,
    canExport: false,
    canClear: false,
  );
  bool _savingPreference = false;
  bool _updatingQuickUnlock = false;
  bool _disposed = false;
  int _diagGeneration = 0;

  AppSettingsSnapshot get snapshot => _snapshot;
  bool get isSavingPreference => _savingPreference;
  bool get isUpdatingQuickUnlock => _updatingQuickUnlock;
  bool get isBusy => _savingPreference || _updatingQuickUnlock;

  Future<void> _refreshDiagnostics() async {
    final generation = ++_diagGeneration;
    try {
      final next = await diagnosticStatus();
      if (_disposed || generation != _diagGeneration) return;
      _diagnostics = next;
      _snapshot = AppSettingsSnapshot(
        projection: _snapshot.projection,
        diagnostics: next,
        updateState: _snapshot.updateState,
        access: _snapshot.access,
        connections: _snapshot.connections,
        backups: _snapshot.backups,
        session: _snapshot.session,
        library: _snapshot.library,
        writable: _snapshot.writable,
        saveBlock: _snapshot.saveBlock,
      );
      notifyListeners();
    } on Object {
      // Ignore transient lookup failures during shutdown or mocked tests.
    }
  }

  AppSettingsSnapshot _readSnapshot({
    String? previousSession,
    required bool notifySessionChange,
  }) {
    final projection = settingsProjection();
    final access = accessView();
    final connections = listConnections();
    Map<String, VaultBackupSummaryView> backups = const {};
    try {
      backups = {for (final b in listVaultBackups()) b.vaultId: b};
    } on Object {
      // Ignore transient lookup failures in mocked tests or shutdown.
    }
    String? session;
    LibrarySettingsView? library;
    var writable = false;
    SaveBlockKindView? saveBlock;
    if (access.phase == AccessPhase.unlocked && access.target != null) {
      try {
        final start = workspaceStart(navigationDepth: 0);
        library = workspaceLibrarySettings(session: start.session);
        session = start.session;
        writable = start.writeRestriction == null;
        saveBlock = saveBlockKind();
      } on OpenErrorView {
        // The workspace was closed before its projection could be read.
      } on DraftSaveIssueView {
        // The session changed before the settings projection could be read.
      }
    }
    if (notifySessionChange &&
        previousSession != null &&
        session != previousSession) {
      onSessionChanged?.call();
    }
    UpdateStateView? currentUpdate;
    try {
      currentUpdate = updateState();
    } on Object {
      // Ignore transient lookup failures during shutdown or mocked tests.
    }
    return AppSettingsSnapshot(
      projection: projection,
      diagnostics: _diagnostics,
      updateState: currentUpdate,
      access: access,
      connections: connections,
      backups: backups,
      session: session,
      library: library,
      writable: writable,
      saveBlock: saveBlock,
    );
  }

  void _refreshUpdateState() {
    if (_disposed) return;
    UpdateStateView? nextUpdate;
    try {
      nextUpdate = updateState();
    } on Object {
      return;
    }
    _snapshot = AppSettingsSnapshot(
      projection: _snapshot.projection,
      diagnostics: _snapshot.diagnostics,
      updateState: nextUpdate,
      access: _snapshot.access,
      connections: _snapshot.connections,
      backups: _snapshot.backups,
      session: _snapshot.session,
      library: _snapshot.library,
      writable: _snapshot.writable,
      saveBlock: _snapshot.saveBlock,
    );
    notifyListeners();
  }

  void refresh() {
    if (_disposed) return;
    _snapshot = _readSnapshot(
      previousSession: _snapshot.session,
      notifySessionChange: true,
    );
    notifyListeners();
  }

  Future<void> _savePreference(
    Future<bool> Function() write, {
    required VoidCallback onFailure,
  }) async {
    if (_disposed || _savingPreference) return;
    _savingPreference = true;
    var persisted = false;
    var failed = false;
    try {
      persisted = await write();
      if (_disposed) return;
      _snapshot = _readSnapshot(
        previousSession: _snapshot.session,
        notifySessionChange: true,
      );
      if (!persisted) failed = true;
    } on Object {
      if (_disposed) return;
      _snapshot = _readSnapshot(
        previousSession: _snapshot.session,
        notifySessionChange: true,
      );
      failed = true;
    } finally {
      if (!_disposed) {
        _savingPreference = false;
        notifyListeners();
      }
    }
    if (_disposed) return;
    if (failed) {
      onFailure();
    }
  }

  Future<void> changeColorStyle(
    ColorStyleView style, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.colorStyle == style) return;
    await _savePreference(
      () => setColorStyle(style: style),
      onFailure: onFailure,
    );
  }

  Future<void> changeAppearanceMode(
    AppearanceModeView mode, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.appearanceMode == mode) return;
    await _savePreference(
      () => setAppearanceMode(mode: mode),
      onFailure: onFailure,
    );
  }

  Future<void> changeAppLanguage(
    AppLanguageView language, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.appLanguage == language) return;
    await _savePreference(
      () => setAppLanguage(language: language),
      onFailure: onFailure,
    );
  }

  Future<void> changeSurfaceMaterial(
    SurfaceMaterialView material, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.surfaceMaterial == material) return;
    await _savePreference(
      () => setSurfaceMaterial(material: material),
      onFailure: onFailure,
    );
  }

  Future<void> changeIconPack(
    IconPackView pack, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.iconPack == pack) return;
    await _savePreference(() => setIconPack(pack: pack), onFailure: onFailure);
  }

  Future<void> changeUnlockLanding(
    UnlockLandingView landing, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.unlockLanding == landing) return;
    await _savePreference(
      () => setUnlockLanding(landing: landing),
      onFailure: onFailure,
    );
  }

  Future<void> changeIdleTimeout(
    IdleTimeoutView timeout, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.idleTimeout == timeout) return;
    await _savePreference(
      () => setIdleTimeout(timeout: timeout),
      onFailure: onFailure,
    );
  }

  Future<void> changeLockOnScreenSleep(
    bool enabled, {
    required VoidCallback onFailure,
  }) => _savePreference(
    () => setLockOnScreenSleep(enabled: enabled),
    onFailure: onFailure,
  );

  Future<void> changeClipboardTimeout(
    ClipboardTimeoutView timeout, {
    required VoidCallback onFailure,
  }) async {
    if (_snapshot.projection.clipboardTimeout == timeout) return;
    await _savePreference(
      () => setClipboardTimeout(timeout: timeout),
      onFailure: onFailure,
    );
  }

  Future<void> toggleQuickUnlock(bool enabled) async {
    final target = _snapshot.access.target;
    if (_disposed ||
        target == null ||
        _updatingQuickUnlock ||
        !_snapshot.projection.canToggleQuickUnlock) {
      return;
    }
    _updatingQuickUnlock = true;
    notifyListeners();
    try {
      final outcome = await setQuickUnlock(id: target.id, enabled: enabled);
      if (!_disposed) {
        if (outcome case QuickUnlockOutcomeView_Failed(:final error)) {
          final l10n =
              l10nProvider?.call() ??
              lookupAppLocalizations(const Locale('en'));
          final notice = quickUnlockEnableNotice(
            error,
            _snapshot.access.biometric,
            l10n: l10n,
          );
          if (notice != null) onQuickUnlockNotice?.call(notice);
        }
      }
    } on Object {
      if (!_disposed) {
        final l10n =
            l10nProvider?.call() ?? lookupAppLocalizations(const Locale('en'));
        onQuickUnlockNotice?.call(
          enabled
              ? l10n.accessQuickUnlockEnableFailed
              : l10n.accessQuickUnlockDisableFailed,
        );
      }
    } finally {
      if (!_disposed) {
        _updatingQuickUnlock = false;
        refresh();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_settingsChanges.cancel());
    unawaited(_accessChanges.cancel());
    unawaited(_workspaceChanges.cancel());
    unawaited(_diagnosticsChanges.cancel());
    unawaited(_updateChanges.cancel());
    super.dispose();
  }
}
