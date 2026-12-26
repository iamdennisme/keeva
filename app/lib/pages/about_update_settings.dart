import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'shared/access_visuals.dart';

String formatUpdateBytes(BigInt bytes) {
  final value = bytes.toInt();
  if (value <= 0) return '0 KB';
  const kb = 1024;
  const mb = 1024 * 1024;
  if (value >= mb) {
    return '${(value / mb).toStringAsFixed(1)} MiB';
  }
  final kilobytes = value / kb;
  return kilobytes < 10
      ? '${kilobytes.toStringAsFixed(1)} KB'
      : '${kilobytes.round()} KB';
}

double? updateDownloadProgress(UpdateStateView state) {
  final total = state.totalBytes.toInt();
  if (total <= 0) return null;
  final downloaded = state.downloadedBytes.toInt();
  return (downloaded / total).clamp(0.0, 1.0);
}

String updateInstallLabel(TargetPlatform platform, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return platform == TargetPlatform.android
      ? l.updateInstall
      : l.updateInstallAndRestart;
}

String updateErrorText(UpdateErrorView? error, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    UpdateErrorView.network => l.updateErrorNetwork,
    UpdateErrorView.timeout => l.updateErrorTimeout,
    UpdateErrorView.signatureInvalid => l.updateErrorSignatureInvalid,
    UpdateErrorView.keyNotConfigured => l.updateErrorKeyNotConfigured,
    UpdateErrorView.manifestInvalid => l.updateErrorManifestInvalid,
    UpdateErrorView.artifactMissing => l.updateErrorArtifactMissing,
    UpdateErrorView.downloadTooLarge => l.updateErrorDownloadTooLarge,
    UpdateErrorView.checksumMismatch => l.updateErrorChecksumMismatch,
    UpdateErrorView.cancelled => l.updateErrorCancelled,
    UpdateErrorView.hostNotAllowed => l.updateErrorHostNotAllowed,
    UpdateErrorView.installFailed => l.updateErrorInstallFailed,
    UpdateErrorView.unsupported => l.updateErrorUnsupported,
    UpdateErrorView.io => l.updateErrorIo,
    null => l.updateErrorCheckFailed,
  };
}

UpdateStateView? readUpdateStateSafely() {
  try {
    return updateState();
  } on Object {
    return null;
  }
}

class AboutUpdateSettings extends StatefulWidget {
  const AboutUpdateSettings({
    super.key,
    required this.host,
    required this.autoCheckUpdates,
    this.initialState,
    this.onAutoCheckChanged,
  });

  final EffectHost host;
  final bool autoCheckUpdates;
  final UpdateStateView? initialState;
  final ValueChanged<bool>? onAutoCheckChanged;

  @override
  State<AboutUpdateSettings> createState() => _AboutUpdateSettingsState();
}

class _AboutUpdateSettingsState extends State<AboutUpdateSettings> {
  StreamSubscription<void>? _updateSub;
  UpdateStateView? _state;
  late bool _autoCheck = widget.autoCheckUpdates;
  bool _actionBusy = false;
  bool _togglingAutoCheck = false;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState ?? readUpdateStateSafely();
    _updateSub = widget.host.updateChanges.listen((_) => _syncState());
  }

  @override
  void didUpdateWidget(AboutUpdateSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoCheckUpdates != widget.autoCheckUpdates &&
        !_togglingAutoCheck) {
      _autoCheck = widget.autoCheckUpdates;
    }
    if (oldWidget.host != widget.host) {
      unawaited(_updateSub?.cancel());
      _updateSub = widget.host.updateChanges.listen((_) => _syncState());
      _state = widget.initialState ?? readUpdateStateSafely();
    } else if (_state == null && widget.initialState != null) {
      _state = widget.initialState;
    }
  }

  @override
  void dispose() {
    unawaited(_updateSub?.cancel());
    super.dispose();
  }

  void _syncState() {
    if (!mounted) return;
    final next = readUpdateStateSafely();
    if (next != null) {
      setState(() => _state = next);
    }
  }

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  void _showError(String message) {
    if (!mounted) return;
    KStatusToast.show(context, message, tone: KToastTone.error);
  }

  Future<void> _runAction(Future<UpdateStateView> Function() action) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final next = await action();
      if (!mounted) return;
      setState(() => _state = next);
    } on Object {
      if (!mounted) return;
      _syncState();
      _showError(_l10n.updateActionFailed);
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _retryFromError(UpdateStateView state) async {
    final Future<UpdateStateView> Function() action = switch (state.error) {
      UpdateErrorView.installFailed => updateInstall,
      UpdateErrorView.cancelled || UpdateErrorView.checksumMismatch
          when state.available != null =>
        updateDownload,
      _ => () => updateCheck(manual: true),
    };
    await _runAction(action);
  }

  Future<void> _toggleAutoCheck(bool enabled) async {
    if (_togglingAutoCheck) return;
    final previous = _autoCheck;
    setState(() {
      _togglingAutoCheck = true;
      _autoCheck = enabled;
    });
    var persisted = false;
    try {
      persisted = await setAutoCheckUpdates(enabled: enabled);
      if (!mounted) return;
      if (!persisted) {
        setState(() => _autoCheck = previous);
        _showError(_l10n.updateSaveSettingFailed);
      } else {
        widget.onAutoCheckChanged?.call(enabled);
      }
    } on Object {
      if (!mounted) return;
      setState(() => _autoCheck = previous);
      _showError(_l10n.updateSaveSettingFailed);
    } finally {
      if (mounted) {
        setState(() => _togglingAutoCheck = false);
      }
    }
  }

  String _versionLine(UpdateStateView state) {
    final base = state.currentVersion == '—'
        ? '—'
        : 'v${state.currentVersion} (${state.currentBuild})';
    return switch (state.phase) {
      UpdatePhaseView.upToDate => _l10n.updateVersionUpToDate(base),
      UpdatePhaseView.checking => _l10n.updateVersionChecking(base),
      _ => base,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final gap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    final state =
        _state ??
        UpdateStateView(
          currentVersion: '—',
          currentBuild: BigInt.zero,
          phase: UpdatePhaseView.idle,
          downloadedBytes: BigInt.zero,
          totalBytes: BigInt.zero,
          showBanner: false,
        );
    final showCheckButton =
        state.phase == UpdatePhaseView.idle ||
        state.phase == UpdatePhaseView.upToDate;
    final activeBlock = _buildActiveUpdateBlock(context, ui, state);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRows(
          children: [
            Padding(
              padding: ui.settingsRowPadding,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final checkButton = showCheckButton
                      ? KButton(
                          _l10n.updateCheckButton,
                          key: const Key('update-check-button'),
                          kind: KButtonKind.neutral,
                          layout: KButtonLayout.compact,
                          capsule: true,
                          onPressed: _actionBusy
                              ? null
                              : () => unawaited(
                                  _runAction(() => updateCheck(manual: true)),
                                ),
                        )
                      : null;
                  final mark = ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(KRadius.entryDetail),
                    child: Image.asset(
                      kBrandMarkAssetPath,
                      width: KBrand.markFormCompact,
                      height: KBrand.markFormCompact,
                      gaplessPlayback: true,
                    ),
                  );
                  final titleBlock = Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: KSpace.xs,
                    children: [
                      Text(
                        'Keeva',
                        style: ui
                            .style(ui.settingsRowTitle)
                            .copyWith(fontWeight: KTypeTokens.semibold),
                      ),
                      Text(
                        _versionLine(state),
                        style: ui.style(
                          ui.type.caption,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                  if (constraints.maxWidth < KLayout.dialogMax &&
                      checkButton != null) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: KSpace.sm,
                      children: [
                        Row(
                          spacing: KSpace.md,
                          children: [
                            mark,
                            Expanded(child: titleBlock),
                          ],
                        ),
                        checkButton,
                      ],
                    );
                  }
                  return Row(
                    spacing: KSpace.md,
                    children: [
                      mark,
                      Expanded(child: titleBlock),
                      ?checkButton,
                    ],
                  );
                },
              ),
            ),
            KSwitchRow(
              key: const Key('settings-auto-check-updates'),
              fill: Colors.transparent,
              title: _l10n.updateAutoCheckTitle,
              value: _autoCheck,
              onChanged: _togglingAutoCheck ? null : _toggleAutoCheck,
            ),
            if (state.phase == UpdatePhaseView.checking)
              Padding(
                padding: ui.settingsRowPadding,
                child: KProgressBar(
                  key: const Key('update-progress-bar'),
                  semanticLabel: _l10n.updateCheckingLabel,
                ),
              ),
          ],
        ),
        if (activeBlock != null) ...[gap, activeBlock],
      ],
    );
  }

  Widget? _buildActiveUpdateBlock(
    BuildContext context,
    KUi ui,
    UpdateStateView state,
  ) {
    final release = state.available;
    final installLabel = updateInstallLabel(
      Theme.of(context).platform,
      l10n: _l10n,
    );
    return switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking => null,
      UpdatePhaseView.available => SettingsRows(
        children: [
          Padding(
            padding: ui.settingsRowPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.sm,
              children: [
                Row(
                  spacing: KSpace.sm,
                  children: [
                    Expanded(
                      child: Text(
                        release != null
                            ? _l10n.updateNewVersion(release.version)
                            : _l10n.updateAvailableFallback,
                        style: ui
                            .style(ui.settingsRowTitle)
                            .copyWith(fontWeight: KTypeTokens.semibold),
                      ),
                    ),
                    if (release != null)
                      Text(
                        formatUpdateBytes(release.fileSize),
                        style: ui.style(
                          ui.type.caption,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                if (release != null && release.notes.trim().isNotEmpty)
                  Text(
                    release.notes.trim(),
                    style: ui.style(
                      ui.type.caption,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                Wrap(
                  spacing: KSpace.sm,
                  runSpacing: KSpace.sm,
                  children: [
                    KButton(
                      _l10n.updateNowButton,
                      key: const Key('update-download-button'),
                      kind: KButtonKind.primary,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _actionBusy
                          ? null
                          : () => unawaited(_runAction(updateDownload)),
                    ),
                    KButton(
                      _l10n.commonLater,
                      key: const Key('update-remind-later-button'),
                      kind: KButtonKind.neutral,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _actionBusy
                          ? null
                          : () => unawaited(_runAction(updateRemindLater)),
                    ),
                    KButton(
                      _l10n.commonSkip,
                      key: const Key('update-skip-version-button'),
                      kind: KButtonKind.quiet,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _actionBusy
                          ? null
                          : () => unawaited(_runAction(updateSkipVersion)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      UpdatePhaseView.downloading => _buildDownloadingCard(ui, state),
      UpdatePhaseView.verifying => _progressCard(
        ui,
        title: _l10n.updateVerifying,
        semanticLabel: _l10n.updateVerifyingLabel,
      ),
      UpdatePhaseView.readyToInstall => SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null
                ? _l10n.updateReadyVersion(release.version)
                : _l10n.updateReadyFallback,
            actions: [
              KButton(
                installLabel,
                key: const Key('update-install-button'),
                kind: KButtonKind.primary,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: _actionBusy
                    ? null
                    : () => unawaited(_runAction(updateInstall)),
              ),
            ],
          ),
        ],
      ),
      UpdatePhaseView.installing => _progressCard(
        ui,
        title: _l10n.updateInstalling,
        semanticLabel: _l10n.updateInstallingLabel,
      ),
      UpdatePhaseView.fallbackOpened => KNotice(
        key: const Key('update-fallback-notice'),
        tone: KNoticeTone.info,
        title: _l10n.updateFallbackOpenedTitle,
        body: state.fallbackHint ?? _l10n.updateFallbackOpenedBody,
        actions: [
          KButton(
            _l10n.updateRecheckButton,
            key: const Key('update-check-button'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(() => updateCheck(manual: true))),
          ),
        ],
      ),
      UpdatePhaseView.permissionRequired => KNotice(
        key: const Key('update-permission-notice'),
        tone: KNoticeTone.warning,
        title: _l10n.updatePermissionTitle,
        body: _l10n.updatePermissionBody,
        actions: [
          KButton(
            _l10n.commonRetry,
            key: const Key('update-install-button'),
            kind: KButtonKind.primary,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(updateInstall)),
          ),
        ],
      ),
      UpdatePhaseView.error => KNotice(
        key: const Key('update-error-notice'),
        tone: KNoticeTone.error,
        title: _l10n.updateCheckFailedTitle,
        body: updateErrorText(state.error, l10n: _l10n),
        actions: [
          KButton(
            _l10n.commonRetry,
            key: const Key('update-retry-button'),
            kind: KButtonKind.primary,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_retryFromError(state)),
          ),
        ],
      ),
    };
  }

  Widget _buildDownloadingCard(KUi ui, UpdateStateView state) {
    final release = state.available;
    final progress = updateDownloadProgress(state);
    final percentText = progress != null
        ? '${(progress * 100).round()}%'
        : null;
    final sizeText = state.totalBytes.toInt() > 0
        ? '${formatUpdateBytes(state.downloadedBytes)} / ${formatUpdateBytes(state.totalBytes)}'
        : formatUpdateBytes(state.downloadedBytes);
    return SettingsRows(
      children: [
        Padding(
          padding: ui.settingsRowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.sm,
            children: [
              Row(
                spacing: KSpace.sm,
                children: [
                  Expanded(
                    child: Text(
                      release != null
                          ? _l10n.updateDownloadingVersion(release.version)
                          : _l10n.updateDownloadingFallback,
                      style: ui.style(ui.settingsRowTitle),
                    ),
                  ),
                  if (percentText != null)
                    Text(
                      percentText,
                      style: ui
                          .style(
                            ui.type.caption,
                            color: ui.colors.onSurfaceVariant,
                          )
                          .copyWith(fontWeight: KTypeTokens.medium),
                    ),
                ],
              ),
              KProgressBar(
                key: const Key('update-progress-bar'),
                value: progress,
                semanticLabel: _l10n.updateDownloadProgressLabel,
                semanticValue: percentText,
              ),
              Row(
                spacing: KSpace.sm,
                children: [
                  Expanded(
                    child: Text(
                      sizeText,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  KButton(
                    _l10n.commonCancel,
                    key: const Key('update-cancel-button'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: _actionBusy
                        ? null
                        : () => unawaited(_runAction(updateCancelDownload)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _progressCard(
    KUi ui, {
    required String title,
    required String semanticLabel,
  }) => SettingsRows(
    children: [
      Padding(
        padding: ui.settingsRowPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.sm,
          children: [
            Text(title, style: ui.style(ui.settingsRowTitle)),
            KProgressBar(
              key: const Key('update-progress-bar'),
              semanticLabel: semanticLabel,
            ),
          ],
        ),
      ),
    ],
  );
}
