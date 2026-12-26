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

  String _versionLine(UpdateStateView state) {
    final base = state.currentVersion == '—'
        ? '—'
        : 'v${state.currentVersion} (${state.currentBuild})';
    return switch (state.phase) {
      UpdatePhaseView.upToDate => '$base · 已是最新版本',
      UpdatePhaseView.checking => '$base · 正在检查…',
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
    final trailingAction = switch (state.phase) {
      UpdatePhaseView.idle || UpdatePhaseView.upToDate => KButton(
        '检查更新',
        key: const Key('update-check-button'),
        kind: KButtonKind.neutral,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_runAction(() => updateCheck(manual: true))),
      ),
      UpdatePhaseView.checking => Semantics(
        liveRegion: true,
        label: '正在检查更新',
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: KSpace.sm),
          child: KSpinner(key: Key('update-checking-spinner')),
        ),
      ),
      UpdatePhaseView.error => KButton(
        '重试',
        key: const Key('update-retry-button'),
        kind: KButtonKind.neutral,
        layout: KButtonLayout.compact,
        capsule: true,
        onPressed: _actionBusy
            ? null
            : () => unawaited(_retryFromError(context, state)),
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
                        if (state.phase == UpdatePhaseView.error)
                          Semantics(
                            liveRegion: true,
                            child: Row(
                              key: const Key('update-error-notice'),
                              mainAxisSize: MainAxisSize.min,
                              spacing: KSpace.xs,
                              children: [
                                GlyphIcon(
                                  Glyph.error,
                                  size: KIconSize.sm,
                                  color: ui.colors.error,
                                ),
                                Flexible(
                                  child: Text(
                                    updateErrorText(state.error),
                                    style: ui.style(
                                      ui.type.caption,
                                      color: ui.colors.error,
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
    final release = state.available;
    final installLabel = updateInstallLabel(Theme.of(context).platform);
    return switch (state.phase) {
      UpdatePhaseView.idle ||
      UpdatePhaseView.upToDate ||
      UpdatePhaseView.checking ||
      UpdatePhaseView.error => null,
      UpdatePhaseView.available => _buildAvailableCard(ui, release),
      UpdatePhaseView.downloading => _buildDownloadingCard(ui, state),
      UpdatePhaseView.verifying => _progressCard(
        ui,
        title: '正在校验…',
        semanticLabel: '正在校验',
      ),
      UpdatePhaseView.readyToInstall => SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null ? 'v${release.version} 已就绪' : '更新已就绪',
            subtitle: '已完成签名与校验',
            actions: [
              KButton(
                installLabel,
                key: const Key('update-install-button'),
                kind: KButtonKind.primary,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: _actionBusy
                    ? null
                    : () => unawaited(_installUpdate(context)),
              ),
            ],
          ),
        ],
      ),
      UpdatePhaseView.installing => _progressCard(
        ui,
        title: '正在安装…',
        semanticLabel: '正在安装',
      ),
      UpdatePhaseView.fallbackOpened => KNotice(
        key: const Key('update-fallback-notice'),
        tone: KNoticeTone.info,
        title: '已打开下载页',
        body: state.fallbackHint ?? '请在浏览器中完成下载',
        actions: [
          KButton(
            '重新检查',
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
        title: '需要安装权限',
        body: '请在系统设置中允许安装未知来源应用',
        actions: [
          KButton(
            '重试',
            key: const Key('update-install-button'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: _actionBusy
                ? null
                : () => unawaited(_installUpdate(context)),
          ),
        ],
      ),
    };
  }

  Widget _buildAvailableCard(KUi ui, UpdateReleaseView? release) {
    final title = release != null ? '新版本 v${release.version}' : '有可用更新';
    final sizeText = release != null
        ? formatUpdateBytes(release.fileSize)
        : null;
    final notes = release?.notes.trim() ?? '';
    final actions = [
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
    if (notes.isEmpty) {
      return SettingsRows(
        children: [
          SettingsActionRow(title: title, subtitle: sizeText, actions: actions),
        ],
      );
    }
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
                      title,
                      style: ui
                          .style(ui.settingsRowTitle)
                          .copyWith(fontWeight: KTypeTokens.semibold),
                    ),
                  ),
                  if (sizeText != null)
                    Text(
                      sizeText,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              DecoratedBox(
                decoration: kCornerDecoration(
                  color: ui.colors.container,
                  borderRadius: BorderRadius.circular(KRadius.row),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.md,
                    vertical: KSpace.sm,
                  ),
                  child: Text(
                    notes,
                    style: ui.style(
                      ui.type.caption,
                      color: ui.colors.onSurface,
                    ),
                  ),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: actions,
              ),
            ],
          ),
        ),
      ],
    );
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
                      release != null ? '正在下载 v${release.version}' : '正在下载…',
                      style: ui
                          .style(ui.settingsRowTitle)
                          .copyWith(fontWeight: KTypeTokens.semibold),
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
                semanticLabel: '下载进度',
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
                    '取消',
                    key: const Key('update-cancel-button'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: _cancelling
                        ? null
                        : () => unawaited(_cancelDownload()),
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
