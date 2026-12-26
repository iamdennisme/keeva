import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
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
        KStatusToast.show(context, '更新操作失败，请稍后重试', tone: KToastTone.error);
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
    final ui = KUi.of(context);
    final c = ui.colors;
    final release = state.available;
    final heading = release != null ? '发现新版本 v${release.version}' : '发现新版本';
    final detail = switch (state.phase) {
      UpdatePhaseView.downloading => () {
        final progress = updateDownloadProgress(state);
        return progress != null
            ? '正在下载 · ${(progress * 100).round()}%'
            : '正在下载更新…';
      }(),
      UpdatePhaseView.verifying => '正在校验安装包…',
      UpdatePhaseView.readyToInstall => '已下载完成，可立即安装',
      UpdatePhaseView.installing => '正在启动安装程序…',
      UpdatePhaseView.permissionRequired => '需要授予安装权限后继续',
      UpdatePhaseView.error => updateErrorText(state.error),
      _ =>
        release != null
            ? '安装包大小 ${formatUpdateBytes(release.fileSize)}'
            : '点击查看更新说明与安装选项',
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
          '查看',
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
            '稍后提醒',
            key: const Key('update-banner-remind'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_runAction(updateRemindLater)),
          ),
          KButton(
            '跳过此版本',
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
                IdentityGlyph.globe,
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
      KStatusToast.show(context, '更新操作失败，请稍后重试', tone: KToastTone.error);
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
    final title = release != null ? '发现新版本 v${release.version}' : '软件更新';
    final subtitle = release != null
        ? Text(
            '当前 v${state.currentVersion} · 新版本 ${formatUpdateBytes(release.fileSize)}',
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
                semanticLabel: '正在校验安装包签名与哈希',
              ),
              Text('正在校验安装包签名与哈希…'),
            ],
          ),
          UpdatePhaseView.installing => const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.xs,
            children: [
              KProgressBar(
                key: Key('update-sheet-progress'),
                semanticLabel: '正在启动安装程序',
              ),
              Text('正在启动安装程序…'),
            ],
          ),
          UpdatePhaseView.readyToInstall => const KNotice(
            tone: KNoticeTone.info,
            title: '更新已就绪',
            body: '安装包已通过签名与哈希校验，点击下方按钮完成安装。',
          ),
          UpdatePhaseView.permissionRequired => const KNotice(
            tone: KNoticeTone.warning,
            title: '需要安装权限',
            body: '请在系统设置中允许 Keeva 安装未知来源应用，然后重试安装。',
          ),
          UpdatePhaseView.fallbackOpened => KNotice(
            tone: KNoticeTone.info,
            title: '已打开下载页面',
            body: state.fallbackHint ?? '请在浏览器中下载并完成更新安装。',
          ),
          UpdatePhaseView.error => KNotice(
            tone: KNoticeTone.error,
            title: '更新失败',
            body: updateErrorText(state.error),
          ),
          _ => const SizedBox.shrink(),
        },
      ],
    );
  }

  Widget _buildFooter(BuildContext context, UpdateStateView state) {
    final installLabel = updateInstallLabel(Theme.of(context).platform);
    final showDismissActions = !switch (state.phase) {
      UpdatePhaseView.downloading ||
      UpdatePhaseView.verifying ||
      UpdatePhaseView.installing => true,
      _ => false,
    };
    final dismissActions = showDismissActions
        ? [
            KButton(
              '稍后提醒',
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
            ),
          ]
        : const <Widget>[];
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
        '取消下载',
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
        '重试',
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
