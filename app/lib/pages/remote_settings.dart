import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart' show OAuthProviderKindView;
import '../src/rust/api/ui.dart' show ClipboardCopyOutcomeView_Copied;
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';

/// 设置 → 高级中的云同步 OAuth 客户端标识配置入口（Dropbox / OneDrive）。
class DropboxAppKeySettingsSection extends StatelessWidget {
  const DropboxAppKeySettingsSection({
    super.key,
    required this.host,
    required this.projection,
  });

  final EffectHost host;
  final SettingsProjectionView projection;

  String _dropboxStatusValue(AppLocalizations l10n) {
    if ((projection.customDropboxAppKey ?? '').isNotEmpty) {
      return l10n.remoteDropboxStatusCustomShort;
    }
    if (projection.hasBuiltinDropboxAppKey) {
      return l10n.remoteDropboxStatusBuiltinShort;
    }
    return l10n.remoteDropboxStatusUnconfiguredShort;
  }

  String _onedriveStatusValue(AppLocalizations l10n) {
    if ((projection.customOnedriveClientId ?? '').isNotEmpty) {
      return l10n.remoteDropboxStatusCustomShort;
    }
    if (projection.hasBuiltinOnedriveClientId) {
      return l10n.remoteDropboxStatusBuiltinShort;
    }
    return l10n.remoteDropboxStatusUnconfiguredShort;
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return SettingsSection(
      title: l10n.settingsSectionSync,
      child: SettingsRows(
        children: [
          SettingsDisclosureRow(
            key: const Key('settings-dropbox-app-key'),
            title: l10n.remoteDropboxRowTitle,
            value: _dropboxStatusValue(l10n),
            onPressed: () =>
                unawaited(showDropboxAppKeyDialog(context, host: host)),
          ),
          SettingsDisclosureRow(
            key: const Key('settings-onedrive-client-id'),
            title: l10n.remoteOnedriveRowTitle,
            value: _onedriveStatusValue(l10n),
            onPressed: () =>
                unawaited(showOnedriveClientIdDialog(context, host: host)),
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

/// 自定义 OneDrive Client ID 覆盖对话框（桌面）或底部面板（手机）。
/// 若保存成功或恢复默认后 OneDrive 可用，返回 `true`。
Future<bool> showOnedriveClientIdDialog(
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
      barrierLabel: l10n.remoteOnedriveCloseDialog,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (close) => OnedriveClientIdDialog(host: host, onClose: close),
    ),
  );
  if (previousFocus?.context != null) previousFocus!.requestFocus();
  return saved ?? false;
}

class DropboxAppKeyDialog extends StatelessWidget {
  const DropboxAppKeyDialog({
    super.key,
    required this.host,
    required this.onClose,
  });

  final EffectHost host;
  final ValueChanged<bool> onClose;

  @override
  Widget build(BuildContext context) => _OAuthClientIdDialog(
    provider: OAuthProviderKindView.dropbox,
    host: host,
    onClose: onClose,
  );
}

class OnedriveClientIdDialog extends StatelessWidget {
  const OnedriveClientIdDialog({
    super.key,
    required this.host,
    required this.onClose,
  });

  final EffectHost host;
  final ValueChanged<bool> onClose;

  @override
  Widget build(BuildContext context) => _OAuthClientIdDialog(
    provider: OAuthProviderKindView.oneDrive,
    host: host,
    onClose: onClose,
  );
}

class _OAuthClientIdDialog extends StatefulWidget {
  const _OAuthClientIdDialog({
    required this.provider,
    required this.host,
    required this.onClose,
  });

  final OAuthProviderKindView provider;
  final EffectHost host;
  final ValueChanged<bool> onClose;

  @override
  State<_OAuthClientIdDialog> createState() => _OAuthClientIdDialogState();
}

class _OAuthClientIdDialogState extends State<_OAuthClientIdDialog> {
  late SettingsProjectionView _settings;
  late final StreamSubscription<void> _settingsChanges;
  late final StreamSubscription<void> _accessChanges;
  final _clientId = TextEditingController();
  final _clientIdFocus = FocusNode();
  bool _saving = false;
  bool _resetting = false;
  bool _copying = false;
  String? _clientIdError;
  String? _feedback;
  bool _feedbackError = false;

  bool get _isOnedrive => widget.provider == OAuthProviderKindView.oneDrive;

  String get _keyPrefix =>
      _isOnedrive ? 'onedrive-client-id' : 'dropbox-app-key';

  String get _providerKeyPrefix => _isOnedrive ? 'onedrive' : 'dropbox';

  String? _currentCustomValue(SettingsProjectionView s) =>
      _isOnedrive ? s.customOnedriveClientId : s.customDropboxAppKey;

  bool _hasBuiltin(SettingsProjectionView s) =>
      _isOnedrive ? s.hasBuiltinOnedriveClientId : s.hasBuiltinDropboxAppKey;

  bool _canChange(SettingsProjectionView s) =>
      _isOnedrive ? s.canChangeOnedriveClientId : s.canChangeDropboxAppKey;

  bool _canReset(SettingsProjectionView s) =>
      _isOnedrive ? s.canResetOnedriveClientId : s.canResetDropboxAppKey;

  OAuthClientIdBlockReasonView? _blockReason(SettingsProjectionView s) =>
      _isOnedrive ? s.onedriveClientIdBlockReason : s.dropboxAppKeyBlockReason;

  bool _isEnabled(SettingsProjectionView s) =>
      _isOnedrive ? s.onedriveEnabled : s.dropboxEnabled;

  bool get _busy => _saving || _resetting;

  bool get _canSave {
    if (_busy || !_canChange(_settings)) return false;
    final trimmed = _clientId.text.trim();
    if (trimmed.isEmpty) return false;
    return trimmed != (_currentCustomValue(_settings) ?? '').trim();
  }

  @override
  void initState() {
    super.initState();
    _settings = settingsProjection();
    _clientId.text = _currentCustomValue(_settings) ?? '';
    _settingsChanges = widget.host.settingsChanges.listen((_) => _refresh());
    _accessChanges = widget.host.accessChanges.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _clientId.dispose();
    _clientIdFocus.dispose();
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

  Future<void> _copyRedirect(OAuthRedirectKindView kind) async {
    if (_copying) return;
    setState(() => _copying = true);
    try {
      final outcome = await copyOauthRedirectUri(
        provider: widget.provider,
        kind: kind,
      );
      if (!mounted) return;
      final copied = outcome is ClipboardCopyOutcomeView_Copied;
      KStatusToast.show(
        context,
        copied
            ? _l10n.remoteDropboxRedirectCopied
            : _l10n.remoteDropboxRedirectCopyFailed,
        tone: copied ? KToastTone.success : KToastTone.error,
      );
    } on Object {
      if (!mounted) return;
      KStatusToast.show(
        context,
        _l10n.remoteDropboxRedirectCopyFailed,
        tone: KToastTone.error,
      );
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _save({required bool resetToDefault}) async {
    final allowed = resetToDefault
        ? _canReset(_settings)
        : _canChange(_settings);
    if (_busy || !allowed) return;
    final trimmed = _clientId.text.trim();
    if (!resetToDefault && trimmed.isEmpty) {
      setState(
        () => _clientIdError = _isOnedrive
            ? _l10n.remoteOnedriveKeyRequired
            : _l10n.remoteDropboxKeyRequired,
      );
      _clientIdFocus.requestFocus();
      return;
    }
    setState(() {
      if (resetToDefault) {
        _resetting = true;
      } else {
        _saving = true;
      }
      _clientIdError = null;
      _feedback = null;
      _feedbackError = false;
    });
    try {
      await setCustomOauthClientId(
        provider: widget.provider,
        clientId: resetToDefault ? null : trimmed,
      );
      if (!mounted) return;
      final next = settingsProjection();
      final toastText = resetToDefault
          ? (_hasBuiltin(_settings)
                ? (_isOnedrive
                      ? _l10n.remoteOnedriveResetDone
                      : _l10n.remoteDropboxResetDone)
                : (_isOnedrive
                      ? _l10n.remoteOnedriveClearedDone
                      : _l10n.remoteDropboxClearedDone))
          : (_isOnedrive
                ? _l10n.remoteOnedriveSavedDone
                : _l10n.remoteDropboxSavedDone);
      KStatusToast.show(context, toastText, tone: KToastTone.success);
      widget.onClose(_isEnabled(next));
    } on OAuthSupportErrorView catch (error) {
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

  void _handleSaveError(OAuthSupportErrorView error) {
    switch (error) {
      case OAuthSupportErrorView.invalidClientId:
        setState(
          () => _clientIdError = _isOnedrive
              ? _l10n.remoteOnedriveKeyInvalid
              : _l10n.remoteDropboxKeyInvalid,
        );
        _clientIdFocus.requestFocus();
      case OAuthSupportErrorView.activeVault:
        final next = settingsProjection();
        setState(() {
          _settings = next;
          _feedback = _isOnedrive
              ? _l10n.remoteOnedriveLockFirst
              : _l10n.remoteDropboxLockFirst;
          _feedbackError = false;
        });
      case OAuthSupportErrorView.storage:
        setState(() {
          _feedback = _l10n.remoteDropboxSaveFailed;
          _feedbackError = true;
        });
    }
  }

  static String _redirectPlatformLabel(OAuthRedirectKindView kind) =>
      switch (kind) {
        OAuthRedirectKindView.customScheme => 'macOS / Android',
        OAuthRedirectKindView.loopback => 'Windows / Linux',
      };

  Widget _buildFooter({required bool canReset}) {
    final hasCustom = (_currentCustomValue(_settings) ?? '').isNotEmpty;
    return Row(
      spacing: KSpace.sm,
      children: [
        if (hasCustom || _canReset(_settings))
          KButton(
            _hasBuiltin(_settings)
                ? _l10n.remoteDropboxResetDefault
                : _l10n.remoteDropboxClearCustom,
            key: Key('$_keyPrefix-reset'),
            kind: KButtonKind.neutral,
            capsule: true,
            busy: _resetting,
            onPressed: canReset ? () => _save(resetToDefault: true) : null,
          ),
        const Spacer(),
        KButton(
          _l10n.commonCancel,
          key: Key('$_keyPrefix-cancel'),
          kind: KButtonKind.neutral,
          capsule: true,
          onPressed: _busy ? null : () => widget.onClose(false),
        ),
        KButton(
          _l10n.commonSave,
          key: Key('$_keyPrefix-save'),
          kind: KButtonKind.primary,
          capsule: true,
          busy: _saving,
          onPressed: _canSave ? () => _save(resetToDefault: false) : null,
        ),
      ],
    );
  }

  Widget _buildRedirectRow(KUi ui, OAuthRedirectUriView item) {
    final platform = _redirectPlatformLabel(item.kind);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        ui.metrics.fieldPadH,
        KSpace.xs,
        KSpace.xs,
        KSpace.xs,
      ),
      child: Row(
        spacing: KSpace.sm,
        children: [
          Expanded(
            child: SelectableText(
              item.uri,
              maxLines: 1,
              style: ui
                  .monospace(ui.type.caption)
                  .copyWith(color: ui.colors.onSurface),
            ),
          ),
          KIconAction(
            key: Key('$_providerKeyPrefix-copy-redirect-${item.kind.name}'),
            glyph: Glyph.copy,
            label: _l10n.remoteDropboxRedirectCopyFor(platform),
            onPressed: _copying
                ? null
                : () => unawaited(_copyRedirect(item.kind)),
          ),
        ],
      ),
    );
  }

  Widget _buildRedirectSection(KUi ui) {
    final uris = oauthRedirectUris(provider: widget.provider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.labelField,
      children: [
        Text(
          _l10n.remoteDropboxRedirectLabel,
          style: ui.style(
            ui.type.fieldLabel,
            color: ui.colors.onSurfaceVariant,
          ),
        ),
        DecoratedBox(
          key: Key('$_providerKeyPrefix-redirect'),
          decoration: kCornerDecoration(
            color: ui.colors.container,
            borderRadius: BorderRadius.circular(KRadius.row),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, item) in uris.indexed) ...[
                if (index != 0)
                  Divider(
                    height: KStroke.border,
                    color: ui.colors.outline,
                    indent: ui.metrics.fieldPadH,
                    endIndent: ui.metrics.fieldPadH,
                  ),
                _buildRedirectRow(ui, item),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBody(KUi ui, {required bool canEdit}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.md,
    children: [
      if (!_canChange(_settings))
        KNotice(
          key: Key('$_keyPrefix-locked-notice'),
          tone: KNoticeTone.info,
          body: switch (_blockReason(_settings)) {
            OAuthClientIdBlockReasonView.activeVault =>
              _isOnedrive
                  ? _l10n.remoteOnedriveLockFirstDetail
                  : _l10n.remoteDropboxLockFirstDetail,
            OAuthClientIdBlockReasonView.unavailable =>
              _isOnedrive
                  ? _l10n.remoteOnedriveChangeUnavailable
                  : _l10n.remoteDropboxChangeUnavailable,
            null =>
              _isOnedrive
                  ? _l10n.remoteOnedriveChangeUnavailableShort
                  : _l10n.remoteDropboxChangeUnavailableShort,
          },
        ),
      KField(
        label: _isOnedrive ? _l10n.remoteOnedriveFieldLabel : 'App Key',
        fieldKey: Key('$_keyPrefix-input'),
        controller: _clientId,
        focusNode: _clientIdFocus,
        hint: _hasBuiltin(_settings)
            ? _l10n.remoteDropboxStatusBuiltinShort
            : _l10n.remoteDropboxStatusUnconfiguredShort,
        error: _clientIdError,
        enabled: canEdit,
        reserveValidationSpace: false,
        onChanged: (_) => setState(() {
          if (_clientIdError != null) _clientIdError = null;
        }),
        onSubmitted: (_) {
          if (_canSave) unawaited(_save(resetToDefault: false));
        },
      ),
      _buildRedirectSection(ui),
      if (_feedback case final message?)
        KNotice(
          key: Key('$_keyPrefix-feedback'),
          tone: _feedbackError ? KNoticeTone.error : KNoticeTone.info,
          body: message,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final canEdit = !_busy && _canChange(_settings);
    final canReset = !_busy && _canReset(_settings);
    final closeLabel = _isOnedrive
        ? _l10n.remoteOnedriveCloseDialog
        : _l10n.remoteDropboxCloseDialog;
    return PopScope<bool>(
      canPop: !_busy,
      child: KDialogShell(
        key: Key('$_keyPrefix-dialog'),
        title: _isOnedrive
            ? _l10n.remoteOnedriveRowTitle
            : _l10n.remoteDropboxRowTitle,
        compact: compact,
        showClose: !compact,
        showHandle: true,
        maxWidth: KLayout.dialogMax,
        bodyPadding: const EdgeInsets.fromLTRB(
          KSpace.lg,
          KSpace.md,
          KSpace.lg,
          KSpace.xs,
        ),
        closeKey: Key('$_keyPrefix-close'),
        closeLabel: closeLabel,
        onClose: _busy ? null : () => widget.onClose(false),
        footer: _buildFooter(canReset: canReset),
        child: _buildBody(ui, canEdit: canEdit),
      ),
    );
  }
}
