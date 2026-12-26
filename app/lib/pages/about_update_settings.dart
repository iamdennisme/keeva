import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../src/rust/api/update.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';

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
    platform == TargetPlatform.android ? '安装更新' : '立即安装并重启';

String updateErrorText(UpdateErrorView? error) => switch (error) {
  UpdateErrorView.network => '网络连接失败，请检查网络后重试',
  UpdateErrorView.timeout => '请求超时，请稍后重试',
  UpdateErrorView.signatureInvalid => '安装包签名校验失败，已拒绝安装',
  UpdateErrorView.keyNotConfigured => '当前构建未配置生产更新签名公钥',
  UpdateErrorView.manifestInvalid => '更新清单无效，请稍后重试',
  UpdateErrorView.artifactMissing => '未找到适用于当前系统的安装包',
  UpdateErrorView.downloadTooLarge => '安装包超出安全大小限制，已取消下载',
  UpdateErrorView.checksumMismatch => '安装包哈希校验失败，请重新下载',
  UpdateErrorView.cancelled => '已取消下载',
  UpdateErrorView.hostNotAllowed => '更新地址不在允许的安全域名范围内',
  UpdateErrorView.installFailed => '启动安装程序失败，请稍后重试',
  UpdateErrorView.unsupported => '当前平台不支持自动更新',
  UpdateErrorView.io => '读写更新文件失败，请检查存储空间与权限',
  null => '更新过程中出现未知错误，请稍后重试',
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
      _showError('更新操作失败，请稍后重试');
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
        _showError('无法保存自动检查更新设置，已恢复原值');
      } else {
        widget.onAutoCheckChanged?.call(enabled);
      }
    } on Object {
      if (!mounted) return;
      setState(() => _autoCheck = previous);
      _showError('无法保存自动检查更新设置，已恢复原值');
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
    final versionText = state.currentVersion == '—'
        ? '版本信息暂不可用'
        : 'v${state.currentVersion} (Build ${state.currentBuild})';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: '版本信息',
          child: SettingsRows(
            children: [
              SettingsActionRow(
                title: 'Keeva',
                subtitle: versionText,
                actions: const [
                  KStatusChip(
                    key: Key('update-channel-chip'),
                    label: '稳定版',
                    tone: KStatusTone.neutral,
                    pill: true,
                  ),
                ],
              ),
              KSwitchRow(
                key: const Key('settings-auto-check-updates'),
                fill: Colors.transparent,
                title: '自动检查更新',
                subtitle: '启动时静默检查新版本，不打断当前操作',
                value: _autoCheck,
                onChanged: _togglingAutoCheck ? null : _toggleAutoCheck,
              ),
            ],
          ),
        ),
        gap,
        SettingsSection(
          title: '软件更新',
          child: _buildStatusContent(context, ui, state),
        ),
      ],
    );
  }

  Widget _buildStatusContent(
    BuildContext context,
    KUi ui,
    UpdateStateView state,
  ) {
    final release = state.available;
    final installLabel = updateInstallLabel(Theme.of(context).platform);
    return switch (state.phase) {
      UpdatePhaseView.idle => SettingsRows(
        children: [
          SettingsActionRow(
            title: '检查新版本',
            subtitle: '获取安全签名验证的稳定版更新',
            actions: [
              const KStatusChip(
                key: Key('update-status-chip'),
                label: '稳定版',
                tone: KStatusTone.neutral,
                pill: true,
              ),
              KButton(
                '检查更新',
                key: const Key('update-check-button'),
                kind: KButtonKind.primary,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: _actionBusy
                    ? null
                    : () => unawaited(
                        _runAction(() => updateCheck(manual: true)),
                      ),
              ),
            ],
          ),
        ],
      ),
      UpdatePhaseView.upToDate => SettingsRows(
        children: [
          SettingsActionRow(
            title: '已是最新版本',
            subtitle: '当前版本 v${state.currentVersion}',
            actions: [
              const KStatusChip(
                key: Key('update-status-chip'),
                label: '最新',
                tone: KStatusTone.success,
                pill: true,
              ),
              KButton(
                '检查更新',
                key: const Key('update-check-button'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: _actionBusy
                    ? null
                    : () => unawaited(
                        _runAction(() => updateCheck(manual: true)),
                      ),
              ),
            ],
          ),
        ],
      ),
      UpdatePhaseView.checking => _progressCard(
        ui,
        title: '正在检查更新…',
        semanticLabel: '正在检查更新',
      ),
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
                        release != null ? '发现新版本 v${release.version}' : '发现新版本',
                        style: ui
                            .style(ui.settingsRowTitle)
                            .copyWith(fontWeight: KTypeTokens.semibold),
                      ),
                    ),
                    if (release != null)
                      KStatusChip(
                        label: formatUpdateBytes(release.fileSize),
                        tone: KStatusTone.neutral,
                        pill: true,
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
                      '立即更新',
                      key: const Key('update-download-button'),
                      kind: KButtonKind.primary,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _actionBusy
                          ? null
                          : () => unawaited(_runAction(updateDownload)),
                    ),
                    KButton(
                      '稍后提醒',
                      key: const Key('update-remind-later-button'),
                      kind: KButtonKind.neutral,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _actionBusy
                          ? null
                          : () => unawaited(_runAction(updateRemindLater)),
                    ),
                    KButton(
                      '跳过此版本',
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
        title: '正在校验安装包签名与哈希…',
        semanticLabel: '正在校验安装包签名与哈希',
      ),
      UpdatePhaseView.readyToInstall => SettingsRows(
        children: [
          SettingsActionRow(
            title: release != null ? '新版本 v${release.version} 已就绪' : '更新已就绪',
            subtitle: release != null
                ? '安装包已通过签名与哈希校验（${formatUpdateBytes(release.fileSize)}）'
                : '安装包已通过签名与哈希校验',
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
        title: '正在启动安装程序…',
        semanticLabel: '正在启动安装程序',
      ),
      UpdatePhaseView.fallbackOpened => KNotice(
        key: const Key('update-fallback-notice'),
        tone: KNoticeTone.info,
        title: '已打开下载页面',
        body: state.fallbackHint ?? '请在浏览器中下载并完成更新安装。',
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
        body: '请在系统设置中允许 Keeva 安装未知来源应用，然后重试安装。',
        actions: [
          KButton(
            '重试安装',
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
        title: '更新失败',
        body: updateErrorText(state.error),
        actions: [
          KButton(
            '重试',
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
                      release != null ? '正在下载 v${release.version}…' : '正在下载更新…',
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
                    '取消下载',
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
