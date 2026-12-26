import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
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
        KStatusToast.show(context, '更新操作失败，请稍后重试', tone: KToastTone.error);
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
    final ui = KUi.of(context);
    final c = ui.colors;
    final release = state.available;
    final heading = release != null ? '新版本 v${release.version}' : '有可用更新';
    final detail = switch (state.phase) {
      UpdatePhaseView.downloading => () {
        final progress = updateDownloadProgress(state);
        return progress != null ? '下载中 ${(progress * 100).round()}%' : '下载中…';
      }(),
      UpdatePhaseView.verifying => '校验中…',
      UpdatePhaseView.readyToInstall => '已就绪',
      UpdatePhaseView.installing => '正在安装…',
      UpdatePhaseView.permissionRequired => '需要安装权限',
      UpdatePhaseView.error => updateErrorText(state.error),
      _ => release != null ? formatUpdateBytes(release.fileSize) : '点击查看详情',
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
          '查看',
          key: const Key('update-banner-open'),
          kind: KButtonKind.primary,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: _actionBusy
              ? null
              : () => unawaited(_openDetailSheet(state)),
        ),
        if (!compact && showDismissActions)
          KIconAction(
            key: const Key('update-banner-remind'),
            glyph: Glyph.close,
            label: '稍后提醒',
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
      KStatusToast.show(context, '更新操作失败，请稍后重试', tone: KToastTone.error);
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
      KStatusToast.show(context, '取消下载失败，请稍后重试', tone: KToastTone.error);
    } finally {
      if (mounted) {
        setState(() => _cancelling = false);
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
    final title = release != null ? 'v${release.version}' : '软件更新';
    final readySuffix = state.phase == UpdatePhaseView.readyToInstall
        ? ' · 已就绪'
        : '';
    final subtitle = release != null
        ? Text(
            'v${state.currentVersion} → v${release.version} · ${formatUpdateBytes(release.fileSize)}$readySuffix',
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          )
        : state.phase == UpdatePhaseView.readyToInstall
        ? Text(
            '已就绪',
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
            semanticLabel: '下载进度',
          ),
          Text(
            state.totalBytes.toInt() > 0
                ? '${formatUpdateBytes(state.downloadedBytes)} / ${formatUpdateBytes(state.totalBytes)}'
                : formatUpdateBytes(state.downloadedBytes),
            style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
          ),
        ],
      ),
      UpdatePhaseView.verifying => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          KProgressBar(
            key: Key('update-sheet-progress'),
            semanticLabel: '正在校验',
          ),
          Text('正在校验…'),
        ],
      ),
      UpdatePhaseView.installing => const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          KProgressBar(
            key: Key('update-sheet-progress'),
            semanticLabel: '正在安装',
          ),
          Text('正在安装…'),
        ],
      ),
      UpdatePhaseView.permissionRequired => const KNotice(
        tone: KNoticeTone.warning,
        title: '需要安装权限',
        body: '请在系统设置中允许安装未知来源应用',
      ),
      UpdatePhaseView.fallbackOpened => KNotice(
        tone: KNoticeTone.info,
        title: '已打开下载页',
        body: state.fallbackHint ?? '请在浏览器中完成下载',
      ),
      UpdatePhaseView.error => KNotice(
        tone: KNoticeTone.error,
        title: updateErrorTitle(state),
        body: updateErrorText(state.error),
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
                '更新内容',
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
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final installLabel = updateInstallLabel(Theme.of(context).platform);
    final showRemindAction = !switch (state.phase) {
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.installing => true,
      _ => false,
    };
    final showSkipAction = state.phase == UpdatePhaseView.available;
    final skipAction = showSkipAction
        ? KButton(
            '跳过此版本',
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
            '稍后',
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
        '立即更新',
        key: const Key('update-sheet-download'),
        kind: KButtonKind.primary,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateDownload)),
      ),
      UpdatePhaseView.downloading => KButton(
        '取消',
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
        '重试',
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
