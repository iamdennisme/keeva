import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'about_update_settings.dart';
import 'shared/access_visuals.dart';

Future<bool?> showUpdateDetailSheet(
  BuildContext context, {
  required EffectHost host,
  UpdateStateView? initialState,
}) {
  final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
  return Navigator.of(context).push<bool>(
    KModalRoute<bool>(
      context: context,
      barrierDismissible: true,
      sheetTransition: compact,
      builder: (routeContext) => UpdateDetailSheet(
        host: host,
        initialState: initialState,
        onClose: () => Navigator.of(routeContext).maybePop(),
        onRequestDesktopInstall: () => Navigator.of(routeContext).pop(true),
      ),
    ),
  );
}

class UpdateBanner extends StatefulWidget {
  const UpdateBanner({
    super.key,
    required this.host,
    this.initialState,
    this.autoCheckOnMount = true,
  });

  final EffectHost host;
  final UpdateStateView? initialState;
  final bool autoCheckOnMount;

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  StreamSubscription<void>? _updateSub;
  UpdateStateView? _state;
  bool _actionBusy = false;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState ?? readUpdateStateSafely();
    _updateSub = widget.host.updateChanges.listen((_) => _syncState());
    if (widget.autoCheckOnMount) {
      unawaited(_checkSilently());
    }
  }

  @override
  void didUpdateWidget(UpdateBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  Future<void> _checkSilently() async {
    try {
      final next = await updateCheck(manual: false);
      if (mounted) {
        setState(() => _state = next);
      }
    } on Object {
      // Ignore silent startup check failures in offline or headless sessions.
    }
  }

  Future<void> _runAction(Future<UpdateStateView> Function() action) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final next = await action();
      if (mounted) {
        setState(() => _state = next);
      }
    } on Object {
      if (mounted) {
        _syncState();
        KStatusToast.show(
          context,
          context.l10n.updateActionFailedRetry,
          tone: KToastTone.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _openDetailSheet(UpdateStateView state) async {
    final shouldInstall = await showUpdateDetailSheet(
      context,
      host: widget.host,
      initialState: state,
    );
    if (shouldInstall == true && mounted) {
      if (usesDesktopWindows(Theme.of(context).platform)) {
        widget.host.prepareForUpdateInstall();
      }
      await _runAction(updateInstall);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null || !state.showBanner) {
      return const SizedBox.shrink();
    }
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final release = state.available;
    final heading = release != null
        ? l.updateNewVersion(release.version)
        : l.updateAvailableFallback;
    final detail = switch (state.phase) {
      UpdatePhaseView.downloading => () {
        final progress = updateDownloadProgress(state);
        return progress != null
            ? l.updateDownloadingPercent((progress * 100).round())
            : l.updateDownloadingFallback;
      }(),
      UpdatePhaseView.verifying => l.updateVerifying,
      UpdatePhaseView.readyToInstall => l.updateReadyShort,
      UpdatePhaseView.installing => l.updateInstalling,
      UpdatePhaseView.fallbackOpened => l.updateFallbackOpenedTitle,
      UpdatePhaseView.permissionRequired => l.updatePermissionTitle,
      UpdatePhaseView.error => updateErrorText(state.error, l10n: l),
      _ =>
        release != null && release.fileSize > BigInt.zero
            ? formatUpdateBytes(release.fileSize)
            : l.updateClickForDetails,
    };
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final showDismissActions = !switch (state.phase) {
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.installing => true,
      _ => false,
    };
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.xs,
      children: [
        KButton(
          l.commonView,
          key: const Key('update-banner-open'),
          kind: KButtonKind.primary,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(_openDetailSheet(state)),
        ),
        if (showDismissActions)
          KIconAction(
            key: const Key('update-banner-remind'),
            glyph: Glyph.close,
            label: l.updateRemindLaterLabel,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(updateRemindLater)),
          ),
      ],
    );
    final brandMark = ClipRSuperellipse(
      borderRadius: BorderRadius.circular(KRadius.tag),
      child: Image.asset(
        kBrandMarkAssetPath,
        width: KIconSize.entrySlot,
        height: KIconSize.entrySlot,
        gaplessPlayback: true,
      ),
    );
    final textBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui
              .style(ui.type.control, color: c.onSurface)
              .copyWith(fontWeight: KTypeTokens.semibold),
        ),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
        ),
      ],
    );

    return Semantics(
      key: const Key('update-banner'),
      container: true,
      liveRegion: true,
      label: heading,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: KLayout.dialogMax),
        child: KGlassSurface(
          kind: KGlassKind.toast,
          borderRadius: BorderRadius.circular(KRadius.liquidCard),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.md,
                vertical: KSpace.sm,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final stacked =
                      constraints.maxWidth < KLayout.groupDialogMax ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.5;
                  return stacked
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: KSpace.sm,
                          children: [
                            Row(
                              spacing: KSpace.sm,
                              children: [
                                brandMark,
                                Expanded(child: textBlock),
                              ],
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: actions,
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: compact
                              ? MainAxisSize.max
                              : MainAxisSize.min,
                          spacing: KSpace.md,
                          children: [
                            if (compact)
                              Expanded(
                                child: Row(
                                  spacing: KSpace.sm,
                                  children: [
                                    brandMark,
                                    Expanded(child: textBlock),
                                  ],
                                ),
                              )
                            else
                              Flexible(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: KSpace.sm,
                                  children: [
                                    brandMark,
                                    Flexible(child: textBlock),
                                  ],
                                ),
                              ),
                            actions,
                          ],
                        );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UpdateDetailSheet extends StatefulWidget {
  const UpdateDetailSheet({
    super.key,
    required this.host,
    required this.onClose,
    this.initialState,
    this.onRequestDesktopInstall,
  });

  final EffectHost host;
  final VoidCallback onClose;
  final UpdateStateView? initialState;
  final VoidCallback? onRequestDesktopInstall;

  @override
  State<UpdateDetailSheet> createState() => _UpdateDetailSheetState();
}

class _UpdateDetailSheetState extends State<UpdateDetailSheet> {
  StreamSubscription<void>? _updateSub;
  UpdateStateView? _state;
  bool _actionBusy = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState ?? readUpdateStateSafely();
    _updateSub = widget.host.updateChanges.listen((_) => _syncState());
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

  Future<void> _runAction(
    Future<UpdateStateView> Function() action, {
    bool closeAfter = false,
  }) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final next = await action();
      if (!mounted) return;
      setState(() => _state = next);
      if (closeAfter) {
        widget.onClose();
      }
    } on Object {
      if (!mounted) return;
      _syncState();
      KStatusToast.show(
        context,
        context.l10n.updateActionFailedRetry,
        tone: KToastTone.error,
      );
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  void _triggerInstall(BuildContext context) {
    if (usesDesktopWindows(Theme.of(context).platform) &&
        widget.onRequestDesktopInstall != null) {
      widget.onRequestDesktopInstall!();
      return;
    }
    unawaited(_runAction(updateInstall));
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
      KStatusToast.show(
        context,
        context.l10n.updateCancelFailedRetry,
        tone: KToastTone.error,
      );
    } finally {
      if (mounted) {
        setState(() => _cancelling = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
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
    final release = state.available;
    final title = release != null
        ? 'v${release.version}'
        : l.updateDialogFallbackTitle;
    final readySuffix = state.phase == UpdatePhaseView.readyToInstall
        ? ' · ${l.updateReadyShort}'
        : '';
    final subtitle = release != null
        ? Text(
            'v${state.currentVersion} → v${release.version}${release.fileSize > BigInt.zero ? ' · ${formatUpdateBytes(release.fileSize)}' : ''}$readySuffix',
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          )
        : state.phase == UpdatePhaseView.readyToInstall
        ? Text(
            l.updateReadyShort,
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          )
        : null;

    return KDialogShell(
      key: const Key('update-detail-sheet'),
      title: title,
      subtitle: subtitle,
      onClose: widget.onClose,
      footer: _buildFooter(context, state),
      child: _buildBody(context, ui, state),
    );
  }

  Widget _buildBody(BuildContext context, KUi ui, UpdateStateView state) {
    final l = context.l10n;
    final release = state.available;
    final c = ui.colors;
    final progress = updateDownloadProgress(state);
    final Widget? statusBlock = switch (state.phase) {
      UpdatePhaseView.downloading => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          KProgressBar(
            key: const Key('update-sheet-progress'),
            value: progress,
            semanticLabel: l.updateDownloadProgressLabel,
          ),
          Text(
            state.totalBytes.toInt() > 0
                ? '${formatUpdateBytes(state.downloadedBytes)} / ${formatUpdateBytes(state.totalBytes)}'
                : formatUpdateBytes(state.downloadedBytes),
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          ),
        ],
      ),
      UpdatePhaseView.verifying => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          KProgressBar(
            key: const Key('update-sheet-progress'),
            semanticLabel: l.updateVerifyingLabel,
          ),
          Text(l.updateVerifying),
        ],
      ),
      UpdatePhaseView.installing => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          KProgressBar(
            key: const Key('update-sheet-progress'),
            semanticLabel: l.updateInstallingLabel,
          ),
          Text(l.updateInstalling),
        ],
      ),
      UpdatePhaseView.permissionRequired => KNotice(
        tone: KNoticeTone.warning,
        title: l.updatePermissionTitle,
        body: l.updatePermissionBody,
      ),
      UpdatePhaseView.fallbackOpened => KNotice(
        tone: KNoticeTone.info,
        title: l.updateFallbackOpenedTitle,
        body: state.fallbackHint ?? l.updateFallbackOpenedBody,
      ),
      UpdatePhaseView.error => KNotice(
        tone: KNoticeTone.error,
        title: updateErrorTitle(state, l10n: l),
        body: updateErrorText(state.error, l10n: l),
      ),
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        if (release != null && release.notes.trim().isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.xs,
            children: [
              Text(
                l.updateReleaseNotesTitle,
                style: ui
                    .style(ui.type.caption, color: c.onSurfaceVariant)
                    .copyWith(fontWeight: KTypeTokens.medium),
              ),
              UpdateNotesBox(
                scrollViewKey: const Key('update-sheet-notes-scroll'),
                notes: release.notes.trim(),
                style: ui.style(ui.type.body, color: c.onSurface),
              ),
            ],
          ),
        ?statusBlock,
      ],
    );
  }

  Widget _buildFooter(BuildContext context, UpdateStateView state) {
    final l = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final installLabel = updateInstallLabel(
      Theme.of(context).platform,
      l10n: l,
    );
    final showRemindAction = !switch (state.phase) {
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.installing => true,
      _ => false,
    };
    final showSkipAction = state.phase == UpdatePhaseView.available;
    final skipAction = showSkipAction
        ? KButton(
            l.updateSkipThisVersion,
            key: const Key('update-sheet-skip'),
            kind: KButtonKind.quiet,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(
                    _runAction(updateSkipVersion, closeAfter: true),
                  ),
          )
        : null;
    final remindAction = showRemindAction
        ? KButton(
            l.commonLater,
            key: const Key('update-sheet-remind'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(
                    _runAction(updateRemindLater, closeAfter: true),
                  ),
          )
        : null;
    final primaryAction = switch (state.phase) {
      UpdatePhaseView.available => KButton(
        state.available != null && state.available!.fileSize > BigInt.zero
            ? l.updateNowButton
            : l.updateOpenReleasePageButton,
        key: const Key('update-sheet-download'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateDownload)),
      ),
      UpdatePhaseView.downloading => KButton(
        l.commonCancel,
        key: const Key('update-sheet-cancel'),
        kind: KButtonKind.neutral,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _cancelling ? null : () => unawaited(_cancelDownload()),
      ),
      UpdatePhaseView.readyToInstall ||
      UpdatePhaseView.permissionRequired => KButton(
        installLabel,
        key: const Key('update-sheet-install'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy ? null : () => _triggerInstall(context),
      ),
      UpdatePhaseView.error => KButton(
        l.commonRetry,
        key: const Key('update-sheet-retry'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () {
                if (state.error == UpdateErrorView.installFailed) {
                  _triggerInstall(context);
                  return;
                }
                unawaited(
                  _runAction(
                    state.available != null &&
                            (state.error == UpdateErrorView.cancelled ||
                                state.error == UpdateErrorView.checksumMismatch)
                        ? updateDownload
                        : () => updateCheck(manual: true),
                  ),
                );
              },
      ),
      _ => null,
    };
    if (compact) {
      return Wrap(
        alignment: WrapAlignment.end,
        spacing: KSpace.sm,
        runSpacing: KSpace.sm,
        children: [?skipAction, ?remindAction, ?primaryAction],
      );
    }
    return Row(
      spacing: KSpace.sm,
      children: [?skipAction, const Spacer(), ?remindAction, ?primaryAction],
    );
  }
}
