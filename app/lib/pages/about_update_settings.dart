import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'about_licenses_dialog.dart';
import 'shared/access_visuals.dart';

String formatUpdateBytes(BigInt bytes) {
  final value = bytes.toInt();
  if (value <= 0) return '0 KB';
  const kb = 1024;
  const mb = 1024 * 1024;
  if (value >= mb) {
    return '${(value / mb).toStringAsFixed(1)} MB';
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

String updateErrorTitle(UpdateStateView state, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (state.error) {
    UpdateErrorView.installFailed ||
    UpdateErrorView.unsupported => l.updateInstallFailedTitle,
    UpdateErrorView.network || UpdateErrorView.timeout
        when state.available != null =>
      l.updateDownloadFailedTitle,
    UpdateErrorView.downloadTooLarge ||
    UpdateErrorView.checksumMismatch ||
    UpdateErrorView.cancelled ||
    UpdateErrorView.io => l.updateDownloadFailedTitle,
    UpdateErrorView.signatureInvalid => l.updateVerifyFailedTitle,
    _ => l.updateCheckFailedTitle,
  };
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

/// Picks the matching language block from bilingual plain-text manifest notes.
/// Falls back to [notes] verbatim when no bilingual split is present.
String selectLocalizedUpdateNotes(String notes, String languageCode) {
  final normalized = notes.replaceAll('\r\n', '\n').trim();
  const separator = '\n\nEnglish\n';
  final splitIndex = normalized.indexOf(separator);
  if (splitIndex <= 0) return normalized;
  final firstBlock = normalized.substring(0, splitIndex).trim();
  final enPart = normalized.substring(splitIndex + separator.length).trim();
  if (enPart.isEmpty) return normalized;
  final lines = firstBlock.split('\n');
  if (lines.length < 2) return normalized;
  final header = lines.first.trim();
  final hasBodyBullet = lines
      .skip(1)
      .any((line) => line.trimLeft().startsWith('• '));
  if (header.startsWith('• ') ||
      header.startsWith('- ') ||
      header.startsWith('* ') ||
      !hasBodyBullet) {
    return normalized;
  }
  final zhPart = lines.skip(1).join('\n').trim();
  if (zhPart.isEmpty) return normalized;
  return languageCode.toLowerCase().startsWith('zh') ? zhPart : enPart;
}

/// Filters out desktop-only implementation bullets when rendering update notes
/// on mobile platforms, falling back to [notes] if every bullet is filtered.
String filterUpdateNotesForPlatform(String notes, TargetPlatform platform) {
  if (platform != TargetPlatform.android) return notes;
  final desktopOnlyPattern = RegExp(
    r'\b(windows|macos|linux|authenticode|forcewindowtoforeground|allowforeground|keeva_facade|dmg|msi|exe|win32|pid)\b',
    caseSensitive: false,
  );
  final lines = notes.split('\n');
  final filtered = <String>[];
  var keptBullets = 0;
  for (final line in lines) {
    final trimmed = line.trimLeft();
    final isBullet =
        trimmed.startsWith('• ') ||
        trimmed.startsWith('- ') ||
        trimmed.startsWith('* ');
    if (isBullet) {
      if (desktopOnlyPattern.hasMatch(trimmed)) continue;
      keptBullets++;
    }
    filtered.add(line);
  }
  if (keptBullets == 0) return notes;
  // Drop markdown headings that ended up with no bullets before the next
  // same-or-higher-level heading, while preserving prose and multi-level titles.
  int headingLevel(String trimmed) {
    var level = 0;
    while (level < trimmed.length && trimmed.codeUnitAt(level) == 0x23) {
      level++;
    }
    return (level > 0 &&
            level < trimmed.length &&
            trimmed.codeUnitAt(level) == 0x20)
        ? level
        : 0;
  }

  final cleaned = <String>[];
  for (var i = 0; i < filtered.length; i++) {
    final line = filtered[i];
    final trimmed = line.trim();
    final isBullet =
        trimmed.startsWith('• ') ||
        trimmed.startsWith('- ') ||
        trimmed.startsWith('* ');
    final level = headingLevel(trimmed);
    final isPlainSectionHeader =
        level == 0 &&
        trimmed.isNotEmpty &&
        !isBullet &&
        (i == 0 || filtered[i - 1].trim().isEmpty) &&
        i + 1 < filtered.length &&
        filtered[i + 1].trim().isEmpty;
    if (level > 0 || isPlainSectionHeader) {
      var hasBulletUnderHeading = false;
      for (var j = i + 1; j < filtered.length; j++) {
        final next = filtered[j].trim();
        if (next.isEmpty) continue;
        if (next.startsWith('• ') ||
            next.startsWith('- ') ||
            next.startsWith('* ')) {
          hasBulletUnderHeading = true;
          break;
        }
        final nextLevel = headingLevel(next);
        if (level > 0 && nextLevel > 0 && nextLevel <= level) break;
        if (level == 0 && nextLevel > 0) break;
      }
      if (!hasBulletUnderHeading) continue;
    }
    cleaned.add(line);
  }
  final result = cleaned.join('\n').trim();
  return result.isEmpty ? notes : result;
}

class UpdateNotesBox extends StatefulWidget {
  const UpdateNotesBox({
    super.key,
    required this.notes,
    required this.style,
    this.scrollViewKey,
  });

  final String notes;
  final TextStyle style;
  final Key? scrollViewKey;

  @override
  State<UpdateNotesBox> createState() => _UpdateNotesBoxState();
}

class _UpdateNotesBoxState extends State<UpdateNotesBox> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  TextSpan _buildNotesSpan(String text, TextStyle base) {
    final lines = text.split('\n');
    final hasBullets = lines.any((line) => line.trimLeft().startsWith('• '));
    if (!hasBullets) {
      return TextSpan(text: text, style: base);
    }
    final headingStyle = base.copyWith(fontWeight: KTypeTokens.semibold);
    final children = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      final isHeading = trimmed.isNotEmpty && !trimmed.startsWith('• ');
      final suffix = i + 1 < lines.length ? '\n' : '';
      children.add(
        TextSpan(text: '$line$suffix', style: isHeading ? headingStyle : base),
      );
    }
    return TextSpan(style: base, children: children);
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final languageCode =
        Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    final displayNotes = filterUpdateNotesForPlatform(
      selectLocalizedUpdateNotes(widget.notes, languageCode),
      Theme.of(context).platform,
    );
    final radius = BorderRadius.circular(KRadius.row);
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: ui.colors.container,
        borderRadius: radius,
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxHeight: KLayout.updateNotesMaxHeight,
          ),
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) => true,
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  key: widget.scrollViewKey,
                  controller: _scrollController,
                  primary: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.md,
                    vertical: KSpace.sm,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Text.rich(
                      _buildNotesSpan(displayNotes, widget.style),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
  bool _cancelling = false;
  bool _togglingAutoCheck = false;
  bool _openingPrivacy = false;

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

  Future<void> _cancelDownload() async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      final next = await updateCancelDownload();
      if (!mounted) return;
      setState(() => _state = next);
    } on Object {
      if (!mounted) return;
      _syncState();
      _showError(_l10n.updateCancelDownloadFailed);
    } finally {
      if (mounted) {
        setState(() => _cancelling = false);
      }
    }
  }

  Future<void> _installUpdate(BuildContext context) async {
    if (usesDesktopWindows(Theme.of(context).platform)) {
      widget.host.prepareForUpdateInstall();
    }
    await _runAction(updateInstall);
  }

  Future<void> _retryFromError(
    BuildContext context,
    UpdateStateView state,
  ) async {
    if (state.error == UpdateErrorView.installFailed) {
      await _installUpdate(context);
      return;
    }
    final Future<UpdateStateView> Function() action = switch (state.error) {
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

  Future<void> _openPrivacyPolicy() async {
    if (_openingPrivacy) return;
    setState(() => _openingPrivacy = true);
    var opened = false;
    try {
      opened = await openAboutLink(link: AboutLinkView.privacyPolicy);
    } on Object {
      opened = false;
    } finally {
      if (mounted) {
        setState(() => _openingPrivacy = false);
      }
    }
    if (!opened && mounted) {
      _showError(_l10n.aboutOpenLinkFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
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
    final trailingAction = switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking => KButton(
        _l10n.updateCheckButton,
        key: const Key('update-check-button'),
        kind: KButtonKind.neutral,
        layout: KButtonLayout.compact,
        capsule: true,
        busy: state.phase == UpdatePhaseView.checking,
        onPressed: _actionBusy || state.phase == UpdatePhaseView.checking
            ? null
            : () => unawaited(_runAction(() => updateCheck(manual: true))),
      ),
      _ => null,
    };
    final activeBlock = _buildActiveUpdateBlock(context, ui, state);
    final autoCheckRow = KSwitchRow(
      key: const Key('settings-auto-check-updates'),
      fill: Colors.transparent,
      title: _l10n.updateAutoCheckTitle,
      value: _autoCheck,
      onChanged: _togglingAutoCheck ? null : _toggleAutoCheck,
    );
    final legalRows = SettingsRows(
      children: [
        SettingsDisclosureRow(
          key: const Key('about-open-source-license'),
          title: _l10n.aboutOpenSourceLicenseTitle,
          value: 'Apache-2.0',
          onPressed: () => unawaited(showAboutLicensesDialog(context)),
        ),
        SettingsDisclosureRow(
          key: const Key('about-privacy-policy'),
          title: _l10n.aboutPrivacyPolicyTitle,
          busy: _openingPrivacy,
          onPressed: _openingPrivacy
              ? null
              : () => unawaited(_openPrivacyPolicy()),
        ),
      ],
    );

    if (compact) {
      final versionText = state.currentVersion == '—'
          ? '—'
          : _l10n.updateVersionBuild(
              state.currentVersion,
              state.currentBuild.toString(),
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: KSpace.sm,
              children: [
                ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(KRadius.entryDetail),
                  child: Image.asset(
                    kBrandMarkAssetPath,
                    width: KBrand.markForm,
                    height: KBrand.markForm,
                    gaplessPlayback: true,
                  ),
                ),
                Text('Keeva', style: ui.style(KTypeTokens.dialogTitle)),
                Text(
                  versionText,
                  style: ui.style(
                    ui.type.caption,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
                if (state.phase == UpdatePhaseView.upToDate)
                  KStatusChip(
                    label: _l10n.updateUpToDateShort,
                    tone: KStatusTone.success,
                    pill: true,
                  ),
              ],
            ),
          ),
          if (activeBlock != null) ...[
            activeBlock,
            gap,
            SettingsRows(children: [autoCheckRow]),
          ] else
            SettingsRows(
              children: [
                SettingsActionRow(
                  title: _l10n.updateSoftwareSectionTitle,
                  actions: [?trailingAction],
                ),
                autoCheckRow,
              ],
            ),
          gap,
          legalRows,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRows(
          children: [
            Padding(
              padding: ui.settingsRowPadding,
              child: Row(
                spacing: KSpace.md,
                children: [
                  ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(KRadius.entryDetail),
                    child: Image.asset(
                      kBrandMarkAssetPath,
                      width: KBrand.markFormCompact,
                      height: KBrand.markFormCompact,
                      gaplessPlayback: true,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: KSpace.xs,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: KSpace.sm,
                          runSpacing: KSpace.xs,
                          children: [
                            Text(
                              'Keeva',
                              style: ui.style(KTypeTokens.workspaceHeading),
                            ),
                            if (state.phase == UpdatePhaseView.upToDate)
                              KStatusChip(
                                label: _l10n.updateUpToDateShort,
                                tone: KStatusTone.success,
                                pill: true,
                              ),
                          ],
                        ),
                        if (state.currentVersion == '—')
                          Text(
                            '—',
                            style: ui.style(
                              ui.type.caption,
                              color: ui.colors.onSurfaceVariant,
                            ),
                          )
                        else
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: KSpace.xs,
                            runSpacing: KSpace.xs,
                            children: [
                              Text(
                                _l10n.updateVersionLabel(state.currentVersion),
                                style: ui.style(
                                  ui.type.caption,
                                  color: ui.colors.onSurfaceVariant,
                                ),
                              ),
                              KStatusChip(
                                label: 'Build ${state.currentBuild}',
                                tone: KStatusTone.neutral,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  ?trailingAction,
                ],
              ),
            ),
            autoCheckRow,
          ],
        ),
        if (activeBlock != null) ...[gap, activeBlock],
        gap,
        legalRows,
      ],
    );
  }

  Widget? _buildActiveUpdateBlock(
    BuildContext context,
    KUi ui,
    UpdateStateView state,
  ) {
    return switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking => null,
      UpdatePhaseView.error => _statusCard(
        ui,
        semanticKey: const Key('update-error-notice'),
        glyph: Glyph.error,
        iconColor: ui.colors.error,
        title: updateErrorTitle(state, l10n: _l10n),
        body: updateErrorText(state.error, l10n: _l10n),
        action: KButton(
          _l10n.commonRetry,
          key: const Key('update-retry-button'),
          kind: KButtonKind.neutral,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(_retryFromError(context, state)),
        ),
      ),
      UpdatePhaseView.available ||
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.readyToInstall ||
      UpdatePhaseView.installing => _buildReleaseCard(context, ui, state),
      UpdatePhaseView.fallbackOpened => _statusCard(
        ui,
        semanticKey: const Key('update-fallback-notice'),
        glyph: Glyph.info,
        iconColor: ui.colors.primary,
        title: _l10n.updateFallbackOpenedTitle,
        body: state.fallbackHint ?? _l10n.updateFallbackOpenedBody,
        liveRegion: false,
        action: KButton(
          _l10n.updateRecheckButton,
          key: const Key('update-check-button'),
          kind: KButtonKind.neutral,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(_runAction(() => updateCheck(manual: true))),
        ),
      ),
      UpdatePhaseView.permissionRequired => _statusCard(
        ui,
        semanticKey: const Key('update-permission-notice'),
        glyph: Glyph.error,
        iconColor: ui.colors.orange,
        title: _l10n.updatePermissionTitle,
        body: _l10n.updatePermissionBody,
        action: KButton(
          _l10n.commonRetry,
          key: const Key('update-install-button'),
          kind: KButtonKind.neutral,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(_installUpdate(context)),
        ),
      ),
    };
  }

  Widget _statusCard(
    KUi ui, {
    required Key semanticKey,
    required Glyph glyph,
    required Color iconColor,
    required String title,
    required String body,
    required Widget action,
    bool liveRegion = true,
  }) => SettingsRows(
    children: [
      Padding(
        padding: ui.settingsRowPadding,
        child: Semantics(
          key: semanticKey,
          liveRegion: liveRegion,
          child: Row(
            spacing: KSpace.sm,
            children: [
              GlyphIcon(glyph, size: KIconSize.sm, color: iconColor),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: KSpace.xs,
                  children: [
                    Text(
                      title,
                      style: ui
                          .style(ui.settingsRowTitle)
                          .copyWith(fontWeight: KTypeTokens.semibold),
                    ),
                    Text(
                      body,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              action,
            ],
          ),
        ),
      ),
    ],
  );

  Widget _buildReleaseCard(
    BuildContext context,
    KUi ui,
    UpdateStateView state,
  ) {
    final release = state.available;
    final notes = release?.notes.trim() ?? '';
    final hasArtifactSize = release != null && release.fileSize > BigInt.zero;
    final sizeText = hasArtifactSize
        ? formatUpdateBytes(release.fileSize)
        : null;
    final installLabel = updateInstallLabel(
      Theme.of(context).platform,
      l10n: _l10n,
    );
    final footerMinHeight = ui.touch
        ? ui.metrics.target
        : KControlShared.tonalFace;
    final availableActions = [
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
      KButton(
        hasArtifactSize
            ? _l10n.updateNowButton
            : _l10n.updateOpenReleasePageButton,
        key: const Key('update-download-button'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateDownload)),
      ),
    ];
    final installButton = KButton(
      installLabel,
      key: const Key('update-install-button'),
      kind: KButtonKind.primary,
      layout: KButtonLayout.compact,
      capsule: true,
      onPressed: _actionBusy ? null : () => unawaited(_installUpdate(context)),
    );
    if (notes.isEmpty && state.phase == UpdatePhaseView.available) {
      return SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null
                ? _l10n.updateNewVersion(release.version)
                : _l10n.updateAvailableFallback,
            actions: [
              if (sizeText != null)
                KStatusChip(label: sizeText, tone: KStatusTone.neutral),
              ...availableActions,
            ],
          ),
        ],
      );
    }
    if (notes.isEmpty && state.phase == UpdatePhaseView.readyToInstall) {
      return SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null
                ? _l10n.updateReadyVersion(release.version)
                : _l10n.updateReadyFallback,
            actions: [
              if (sizeText != null)
                KStatusChip(label: sizeText, tone: KStatusTone.neutral),
              installButton,
            ],
          ),
        ],
      );
    }
    final progress = updateDownloadProgress(state);
    final percentText = progress != null
        ? '${(progress * 100).round()}%'
        : null;
    final downloadSizeText = state.totalBytes.toInt() > 0
        ? '${formatUpdateBytes(state.downloadedBytes)} / ${formatUpdateBytes(state.totalBytes)}'
        : formatUpdateBytes(state.downloadedBytes);
    final headerTitle = switch (state.phase) {
      UpdatePhaseView.available =>
        release != null
            ? _l10n.updateNewVersion(release.version)
            : _l10n.updateAvailableFallback,
      UpdatePhaseView.downloading =>
        release != null
            ? _l10n.updateDownloadingVersion(release.version)
            : _l10n.updateDownloadingFallback,
      UpdatePhaseView.verifying => _l10n.updateVerifying,
      UpdatePhaseView.readyToInstall =>
        release != null
            ? _l10n.updateReadyVersion(release.version)
            : _l10n.updateReadyFallback,
      UpdatePhaseView.installing => _l10n.updateInstalling,
      _ =>
        release != null
            ? _l10n.updateNewVersion(release.version)
            : _l10n.updateAvailableFallback,
    };
    final headerBadge = switch (state.phase) {
      UpdatePhaseView.downloading => null,
      UpdatePhaseView.verifying || UpdatePhaseView.installing =>
        release != null ? 'v${release.version}' : null,
      _ => sizeText,
    };
    final footer = switch (state.phase) {
      UpdatePhaseView.available => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: KSpace.sm,
          runSpacing: KSpace.sm,
          children: availableActions,
        ),
      ),
      UpdatePhaseView.downloading => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: KSpace.md,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.xs,
              children: [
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
                        downloadSizeText,
                        style: ui.style(
                          ui.type.caption,
                          color: ui.colors.onSurfaceVariant,
                        ),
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
              ],
            ),
          ),

          KButton(
            _l10n.commonCancel,
            key: const Key('update-cancel-button'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _cancelling ? null : () => unawaited(_cancelDownload()),
          ),
        ],
      ),
      UpdatePhaseView.verifying => Center(
        child: KProgressBar(
          key: const Key('update-progress-bar'),
          semanticLabel: _l10n.updateVerifyingLabel,
        ),
      ),
      UpdatePhaseView.readyToInstall => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: installButton,
      ),
      UpdatePhaseView.installing => Center(
        child: KProgressBar(
          key: const Key('update-progress-bar'),
          semanticLabel: _l10n.updateInstallingLabel,
        ),
      ),
      _ => const SizedBox.shrink(),
    };
    return SettingsRows(
      children: [
        Padding(
          padding: ui.settingsRowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.sm,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: KSpace.sm,
                runSpacing: KSpace.xs,
                children: [
                  Text(
                    headerTitle,
                    style: ui
                        .style(ui.settingsRowTitle)
                        .copyWith(fontWeight: KTypeTokens.semibold),
                  ),
                  if (headerBadge != null)
                    KStatusChip(label: headerBadge, tone: KStatusTone.neutral),
                ],
              ),
              if (notes.isNotEmpty)
                UpdateNotesBox(
                  scrollViewKey: const Key('about-update-notes-scroll'),
                  notes: notes,
                  style: ui.style(ui.type.caption, color: ui.colors.onSurface),
                ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: footerMinHeight),
                child: footer,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
