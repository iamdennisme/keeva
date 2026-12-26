import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'about_update_settings.dart';

Future<void> showUpdateDetailSheet(
  BuildContext context, {
  required EffectHost host,
  UpdateStateView? initialState,
}) {
  final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
  return Navigator.of(context).push<void>(
    KModalRoute<void>(
      context: context,
      barrierDismissible: true,
      sheetTransition: compact,
      builder: (routeContext) => UpdateDetailSheet(
        host: host,
        initialState: initialState,
        onClose: () => Navigator.of(routeContext).maybePop(),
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
      UpdatePhaseView.permissionRequired => l.updatePermissionTitle,
      UpdatePhaseView.error => updateErrorText(state.error, l10n: l),
      _ =>
        release != null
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
    final actions = Wrap(
      spacing: KSpace.xs,
      runSpacing: KSpace.xs,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        KButton(
          l.commonView,
          key: const Key('update-banner-open'),
          kind: KButtonKind.primary,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(
                  showUpdateDetailSheet(
                    context,
                    host: widget.host,
                    initialState: state,
                  ),
                ),
        ),
        if (showDismissActions) ...[
          KButton(
            l.commonLater,
            key: const Key('update-banner-remind'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(updateRemindLater)),
          ),
          KButton(
            l.commonSkip,
            key: const Key('update-banner-skip'),
            kind: KButtonKind.quiet,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(updateSkipVersion)),
          ),
        ],
      ],
    );
    final header = Row(
      spacing: KSpace.sm,
      children: [
        DecoratedBox(
          decoration: kCornerDecoration(
            color: c.primaryContainer,
            borderRadius: BorderRadius.circular(KRadius.tag),
          ),
          child: SizedBox.square(
            dimension: KIconSize.entrySlot,
            child: Center(
              child: IdentityGlyphIcon(
                IdentityGlyph.star,
                size: KIconSize.md,
                color: c.onPrimaryContainer,
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                style: ui
                    .style(ui.type.control, color: c.onSurface)
                    .copyWith(fontWeight: KTypeTokens.semibold),
              ),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );

    return Semantics(
      key: const Key('update-banner'),
      container: true,
      liveRegion: true,
      label: heading,
      child: KGlassSurface(
        kind: KGlassKind.toast,
        borderRadius: BorderRadius.circular(KRadius.notice),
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
                    compact || constraints.maxWidth < KBreakpoint.medium;
                return stacked
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: KSpace.sm,
                        children: [header, actions],
                      )
                    : Row(
                        spacing: KSpace.md,
                        children: [
                          Expanded(child: header),
                          Flexible(flex: 0, child: actions),
                        ],
                      );
              },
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
  });

  final EffectHost host;
  final VoidCallback onClose;
  final UpdateStateView? initialState;

  @override
  State<UpdateDetailSheet> createState() => _UpdateDetailSheetState();
}

class _UpdateDetailSheetState extends State<UpdateDetailSheet> {
  StreamSubscription<void>? _updateSub;
  UpdateStateView? _state;
  bool _actionBusy = false;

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

  @override
  Widget build(BuildContext context) {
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
        : context.l10n.updateDialogFallbackTitle;
    final subtitle = release != null
        ? Text(
            'v${state.currentVersion} → v${release.version} · ${formatUpdateBytes(release.fileSize)}',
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
              Text(
                release.notes.trim(),
                style: ui.style(ui.type.body, color: c.onSurface),
              ),
            ],
          ),
        switch (state.phase) {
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
          UpdatePhaseView.readyToInstall => KNotice(
            tone: KNoticeTone.info,
            title: l.updateReadyShort,
            body: l.updateReadyBody,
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
            title: l.updateCheckFailedTitle,
            body: updateErrorText(state.error, l10n: l),
          ),
          _ => const SizedBox.shrink(),
        },
      ],
    );
  }

  Widget _buildFooter(BuildContext context, UpdateStateView state) {
    final l = context.l10n;
    final installLabel = updateInstallLabel(
      Theme.of(context).platform,
      l10n: l,
    );
    final showDismissActions = !switch (state.phase) {
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.installing => true,
      _ => false,
    };
    final dismissActions = showDismissActions
        ? [
            KButton(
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
            ),
            KButton(
              l.commonSkip,
              key: const Key('update-sheet-skip'),
              kind: KButtonKind.quiet,
              layout: KButtonLayout.compact,
              capsule: true,
              onPressed: _actionBusy
                  ? null
                  : () => unawaited(
                      _runAction(updateSkipVersion, closeAfter: true),
                    ),
            ),
          ]
        : const <Widget>[];
    final primaryAction = switch (state.phase) {
      UpdatePhaseView.available => KButton(
        l.updateNowButton,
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
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateCancelDownload)),
      ),
      UpdatePhaseView.readyToInstall ||
      UpdatePhaseView.permissionRequired => KButton(
        installLabel,
        key: const Key('update-sheet-install'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateInstall)),
      ),
      UpdatePhaseView.error => KButton(
        l.commonRetry,
        key: const Key('update-sheet-retry'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(
                _runAction(
                  state.error == UpdateErrorView.installFailed
                      ? updateInstall
                      : (state.available != null &&
                                (state.error == UpdateErrorView.cancelled ||
                                    state.error ==
                                        UpdateErrorView.checksumMismatch)
                            ? updateDownload
                            : () => updateCheck(manual: true)),
                ),
              ),
      ),
      _ => null,
    };
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: KSpace.sm,
      runSpacing: KSpace.sm,
      children: [...dismissActions, ?primaryAction],
    );
  }
}
