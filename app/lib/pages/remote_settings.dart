import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart' show ConnectionKindView;
import '../src/rust/api/ui.dart' show ClipboardCopyOutcomeView_Copied;
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';

/// 设置 → 高级中的 Dropbox App Key 配置入口。
class DropboxAppKeySettingsSection extends StatefulWidget {
  const DropboxAppKeySettingsSection({
    super.key,
    required this.host,
    this.compact = false,
  });

  final EffectHost host;
  final bool compact;

  @override
  State<DropboxAppKeySettingsSection> createState() =>
      _DropboxAppKeySettingsSectionState();
}

class _DropboxAppKeySettingsSectionState
    extends State<DropboxAppKeySettingsSection> {
  late SettingsProjectionView _settings;
  late final StreamSubscription<void> _settingsChanges;
  late final StreamSubscription<void> _accessChanges;

  @override
  void initState() {
    super.initState();
    _settings = settingsProjection();
    _settingsChanges = widget.host.settingsChanges.listen((_) => _refresh());
    _accessChanges = widget.host.accessChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    unawaited(_settingsChanges.cancel());
    unawaited(_accessChanges.cancel());
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _settings = settingsProjection());
  }

  String _statusLabel(AppLocalizations l10n) {
    if ((_settings.customDropboxAppKey ?? '').isNotEmpty) {
      return l10n.remoteDropboxStatusCustom;
    }
    if (_settings.hasBuiltinDropboxAppKey) {
      return l10n.remoteDropboxStatusBuiltin;
    }
    return l10n.remoteDropboxStatusUnconfigured;
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return SettingsSection(
      title: 'Dropbox',
      child: SettingsRows(
        children: [
          SettingsActionRow(
            title: 'Dropbox App Key',
            subtitle: _statusLabel(l10n),
            compact: widget.compact,
            actions: [
              KButton(
                l10n.remoteDropboxConfigure,
                key: const Key('settings-dropbox-app-key'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: () => unawaited(
                  showDropboxAppKeyDialog(context, host: widget.host).then((_) {
                    if (mounted) _refresh();
                  }),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 自定义 Dropbox App Key 覆盖对话框（桌面）或底部面板（手机）。
/// 若保存成功或恢复默认后 Dropbox 可用，返回 `true`。
Future<bool> showDropboxAppKeyDialog(
  BuildContext context, {
  required EffectHost host,
}) async {
  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));
  final previousFocus = FocusManager.instance.primaryFocus;
  final saved = await Navigator.of(context).push(
    confirmationRoute<bool>(
      context,
      cancelled: false,
      barrierDismissible: true,
      barrierLabel: l10n.remoteDropboxCloseDialog,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (close) => DropboxAppKeyDialog(host: host, onClose: close),
    ),
  );
  if (previousFocus?.context != null) previousFocus!.requestFocus();
  return saved ?? false;
}

class DropboxAppKeyDialog extends StatefulWidget {
  const DropboxAppKeyDialog({
    super.key,
    required this.host,
    required this.onClose,
  });

  final EffectHost host;
  final ValueChanged<bool> onClose;

  @override
  State<DropboxAppKeyDialog> createState() => _DropboxAppKeyDialogState();
}

class _DropboxAppKeyDialogState extends State<DropboxAppKeyDialog> {
  late SettingsProjectionView _settings;
  late final StreamSubscription<void> _settingsChanges;
  late final StreamSubscription<void> _accessChanges;
  final _appKey = TextEditingController();
  final _appKeyFocus = FocusNode();
  bool _saving = false;
  bool _resetting = false;
  bool _copying = false;
  String? _appKeyError;
  String? _feedback;
  bool _feedbackError = false;

  bool get _busy => _saving || _resetting;

  @override
  void initState() {
    super.initState();
    _settings = settingsProjection();
    _appKey.text = _settings.customDropboxAppKey ?? '';
    _settingsChanges = widget.host.settingsChanges.listen((_) => _refresh());
    _accessChanges = widget.host.accessChanges.listen((_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _settings.canChangeDropboxAppKey &&
          _appKeyFocus.canRequestFocus) {
        _appKeyFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _appKey.dispose();
    _appKeyFocus.dispose();
    _settingsChanges.cancel();
    _accessChanges.cancel();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    final next = settingsProjection();
    setState(() {
      _settings = next;
    });
  }

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  Future<void> _copyRedirect() async {
    if (_copying) return;
    setState(() => _copying = true);
    try {
      final outcome = await copyDropboxRedirectUri();
      if (!mounted) return;
      final copied = outcome is ClipboardCopyOutcomeView_Copied;
      setState(() {
        _feedback = copied
            ? _l10n.remoteDropboxRedirectCopied
            : _l10n.remoteDropboxRedirectCopyFailed;
        _feedbackError = !copied;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _feedback = _l10n.remoteDropboxRedirectCopyFailed;
        _feedbackError = true;
      });
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _save({required bool resetToDefault}) async {
    final allowed = resetToDefault
        ? _settings.canResetDropboxAppKey
        : _settings.canChangeDropboxAppKey;
    if (_busy || !allowed) return;
    final trimmed = _appKey.text.trim();
    if (!resetToDefault && trimmed.isEmpty) {
      setState(() => _appKeyError = _l10n.remoteDropboxKeyRequired);
      _appKeyFocus.requestFocus();
      return;
    }
    setState(() {
      if (resetToDefault) {
        _resetting = true;
      } else {
        _saving = true;
      }
      _appKeyError = null;
      _feedback = null;
      _feedbackError = false;
    });
    try {
      await setCustomDropboxAppKey(appKey: resetToDefault ? null : trimmed);
      if (!mounted) return;
      final next = settingsProjection();
      KStatusToast.show(
        context,
        resetToDefault
            ? (_settings.hasBuiltinDropboxAppKey
                  ? _l10n.remoteDropboxResetDone
                  : _l10n.remoteDropboxClearedDone)
            : _l10n.remoteDropboxSavedDone,
        tone: KToastTone.success,
      );
      widget.onClose(next.dropboxEnabled);
    } on DropboxSupportErrorView catch (error) {
      if (!mounted) return;
      _handleSaveError(error);
    } on Object {
      if (!mounted) return;
      setState(() {
        _feedback = _l10n.remoteDropboxSaveFailed;
        _feedbackError = true;
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _resetting = false;
        });
      }
    }
  }

  void _handleSaveError(DropboxSupportErrorView error) {
    switch (error) {
      case DropboxSupportErrorView.invalidAppKey:
        setState(() => _appKeyError = _l10n.remoteDropboxKeyInvalid);
        _appKeyFocus.requestFocus();
      case DropboxSupportErrorView.activeDropboxVault:
        final next = settingsProjection();
        setState(() {
          _settings = next;
          _feedback = _l10n.remoteDropboxLockFirst;
          _feedbackError = false;
        });
      case DropboxSupportErrorView.storage:
        setState(() {
          _feedback = _l10n.remoteDropboxSaveFailed;
          _feedbackError = true;
        });
    }
  }

  String _statusSummary() {
    if ((_settings.customDropboxAppKey ?? '').isNotEmpty) {
      return _l10n.remoteDropboxStatusCustom;
    }
    if (_settings.hasBuiltinDropboxAppKey) {
      return _l10n.remoteDropboxStatusBuiltin;
    }
    return _l10n.remoteDropboxStatusUnconfiguredLong;
  }

  Widget _buildFooter({required bool canEdit, required bool canReset}) {
    final hasCustom = (_settings.customDropboxAppKey ?? '').isNotEmpty;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: KSpace.sm,
      children: [
        if (hasCustom || _settings.canResetDropboxAppKey)
          KButton(
            _settings.hasBuiltinDropboxAppKey
                ? _l10n.remoteDropboxResetDefault
                : _l10n.remoteDropboxClearCustom,
            key: const Key('dropbox-app-key-reset'),
            kind: KButtonKind.neutral,
            capsule: true,
            busy: _resetting,
            onPressed: canReset ? () => _save(resetToDefault: true) : null,
          ),
        KButton(
          _l10n.commonSave,
          key: const Key('dropbox-app-key-save'),
          kind: KButtonKind.primary,
          capsule: true,
          busy: _saving,
          onPressed: canEdit ? () => _save(resetToDefault: false) : null,
        ),
      ],
    );
  }

  Widget _buildRedirectSection(KUi ui) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.labelField,
    children: [
      Text(
        _l10n.remoteDropboxRedirectLabel,
        style: ui.style(ui.type.fieldLabel, color: ui.colors.onSurfaceVariant),
      ),
      KRemoteCopyBar(
        key: const Key('dropbox-redirect'),
        copyKey: const Key('dropbox-copy-redirect'),
        value: dropboxRedirectUri(),
        copyLabel: _l10n.remoteDropboxRedirectCopy,
        onCopy: _copyRedirect,
      ),
      Text(
        _l10n.remoteDropboxRedirectHelper,
        style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
      ),
    ],
  );

  Widget _buildBody(KUi ui, {required bool canEdit}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.fieldGap,
    children: [
      Text(
        _statusSummary(),
        key: const Key('dropbox-app-key-status'),
        style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
      ),
      if (!_settings.canChangeDropboxAppKey)
        KRemoteStatus(
          key: const Key('dropbox-app-key-locked-notice'),
          message: switch (_settings.dropboxAppKeyBlockReason) {
            DropboxAppKeyBlockReasonView.activeDropboxVault =>
              _l10n.remoteDropboxLockFirstDetail,
            DropboxAppKeyBlockReasonView.unavailable =>
              _l10n.remoteDropboxChangeUnavailable,
            null => _l10n.remoteDropboxChangeUnavailableShort,
          },
          error: false,
        ),
      KField(
        label: _l10n.remoteDropboxCustomKeyLabel,
        fieldKey: const Key('dropbox-app-key-input'),
        controller: _appKey,
        focusNode: _appKeyFocus,
        error: _appKeyError,
        enabled: canEdit,
        reserveValidationSpace: false,
        onChanged: (_) {
          if (_appKeyError != null) setState(() => _appKeyError = null);
        },
        onSubmitted: (_) => _save(resetToDefault: false),
      ),
      _buildRedirectSection(ui),
      if (_feedback case final message?)
        KRemoteStatus(
          key: const Key('dropbox-app-key-feedback'),
          message: message,
          error: _feedbackError,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final canEdit = !_busy && _settings.canChangeDropboxAppKey;
    final canReset = !_busy && _settings.canResetDropboxAppKey;
    return PopScope<bool>(
      canPop: !_busy,
      child: KDialogShell(
        key: const Key('dropbox-app-key-dialog'),
        title: 'Dropbox App Key',
        compact: compact,
        maxWidth: KLayout.dialogMax,
        leading: const KRemoteMark.provider(ConnectionKindView.dropbox),
        closeKey: const Key('dropbox-app-key-close'),
        closeLabel: _l10n.remoteDropboxCloseDialog,
        onClose: _busy ? null : () => widget.onClose(false),
        footer: _buildFooter(canEdit: canEdit, canReset: canReset),
        child: _buildBody(ui, canEdit: canEdit),
      ),
    );
  }
}
