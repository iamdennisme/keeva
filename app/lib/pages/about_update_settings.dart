import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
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

String updateInstallLabel(TargetPlatform platform) =>
    platform == TargetPlatform.android ? '安装更新' : '安装并重启';

String updateErrorTitle(UpdateStateView state) => switch (state.error) {
  UpdateErrorView.installFailed || UpdateErrorView.unsupported => '安装失败',
  UpdateErrorView.network ||
  UpdateErrorView.timeout when state.available != null => '下载失败',
  UpdateErrorView.downloadTooLarge ||
  UpdateErrorView.checksumMismatch ||
  UpdateErrorView.cancelled ||
  UpdateErrorView.io => '下载失败',
  UpdateErrorView.signatureInvalid when state.available != null => '校验失败',
  _ => '检查失败',
};

String updateErrorText(UpdateErrorView? error) => switch (error) {
  UpdateErrorView.network => '网络连接失败',
  UpdateErrorView.timeout => '连接超时',
  UpdateErrorView.signatureInvalid => '签名校验失败',
  UpdateErrorView.keyNotConfigured => '未配置更新公钥',
  UpdateErrorView.manifestInvalid => '更新清单无效',
  UpdateErrorView.artifactMissing => '暂无当前系统安装包',
  UpdateErrorView.downloadTooLarge => '安装包超出大小限制',
  UpdateErrorView.checksumMismatch => '文件校验失败',
  UpdateErrorView.cancelled => '已取消下载',
  UpdateErrorView.hostNotAllowed => '更新地址不受信任',
  UpdateErrorView.installFailed => '启动安装失败',
  UpdateErrorView.unsupported => '当前平台不支持自动更新',
  UpdateErrorView.io => '读写更新文件失败',
  null => '检查更新失败',
};

UpdateStateView? readUpdateStateSafely() {
  try {
    return updateState();
  } on Object {
    return null;
  }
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

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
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
                    child: Text(widget.notes, style: widget.style),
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
      _showError('更新操作失败');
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
      _showError('取消下载失败');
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
        _showError('无法保存设置');
      } else {
        widget.onAutoCheckChanged?.call(enabled);
      }
    } on Object {
      if (!mounted) return;
      setState(() => _autoCheck = previous);
      _showError('无法保存设置');
    } finally {
      if (mounted) {
        setState(() => _togglingAutoCheck = false);
      }
    }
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
    final trailingAction = switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking => KButton(
        '检查更新',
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
                              const KStatusChip(
                                label: '已是最新',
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
                                '版本 ${state.currentVersion}',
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
            KSwitchRow(
              key: const Key('settings-auto-check-updates'),
              fill: Colors.transparent,
              title: '自动检查更新',
              value: _autoCheck,
              onChanged: _togglingAutoCheck ? null : _toggleAutoCheck,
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
    return switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking => null,
      UpdatePhaseView.error => _statusCard(
        ui,
        semanticKey: const Key('update-error-notice'),
        glyph: Glyph.error,
        iconColor: ui.colors.error,
        title: updateErrorTitle(state),
        body: updateErrorText(state.error),
        action: KButton(
          '重试',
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
        title: '已打开下载页',
        body: state.fallbackHint ?? '请在浏览器中完成下载',
        liveRegion: false,
        action: KButton(
          '重新检查',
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
        title: '需要安装权限',
        body: '请在系统设置中允许安装未知来源应用',
        action: KButton(
          '重试',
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
    final sizeText = release != null
        ? formatUpdateBytes(release.fileSize)
        : null;
    final installLabel = updateInstallLabel(Theme.of(context).platform);
    final footerMinHeight = ui.touch
        ? ui.metrics.target
        : KControlShared.tonalFace;
    final availableActions = [
      KButton(
        '跳过',
        key: const Key('update-skip-version-button'),
        kind: KButtonKind.quiet,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(updateSkipVersion)),
      ),
      KButton(
        '立即更新',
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
            title: release != null ? '新版本 v${release.version}' : '有可用更新',
            subtitle: sizeText,
            actions: availableActions,
          ),
        ],
      );
    }
    if (notes.isEmpty && state.phase == UpdatePhaseView.readyToInstall) {
      return SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null ? 'v${release.version} 已就绪' : '更新已就绪',
            subtitle: sizeText,
            actions: [installButton],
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
        release != null ? '新版本 v${release.version}' : '有可用更新',
      UpdatePhaseView.downloading =>
        release != null ? '正在下载 v${release.version}' : '正在下载…',
      UpdatePhaseView.verifying => '正在校验…',
      UpdatePhaseView.readyToInstall =>
        release != null ? 'v${release.version} 已就绪' : '更新已就绪',
      UpdatePhaseView.installing => '正在安装…',
      _ => release != null ? '新版本 v${release.version}' : '有可用更新',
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
                  semanticLabel: '下载进度',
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
            '取消',
            key: const Key('update-cancel-button'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _cancelling ? null : () => unawaited(_cancelDownload()),
          ),
        ],
      ),
      UpdatePhaseView.verifying => const Center(
        child: KProgressBar(
          key: Key('update-progress-bar'),
          semanticLabel: '正在校验',
        ),
      ),
      UpdatePhaseView.readyToInstall => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: installButton,
      ),
      UpdatePhaseView.installing => const Center(
        child: KProgressBar(
          key: Key('update-progress-bar'),
          semanticLabel: '正在安装',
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
