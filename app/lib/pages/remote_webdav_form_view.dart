import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources_controller.dart';

class WebdavFormView extends StatelessWidget {
  const WebdavFormView({
    super.key,
    required this.compact,
    required this.reauthorizing,
    required this.networkRecovery,
    required this.busy,
    required this.busyKind,
    required this.connection,
    required this.access,
    required this.error,
    required this.nameController,
    required this.urlController,
    required this.usernameController,
    required this.passwordController,
    required this.nameFocus,
    this.urlFocus,
    required this.usernameFocus,
    this.passwordFocus,
    required this.revealPassword,
    required this.onToggleRevealPassword,
    required this.onSubmit,
    required this.onCancel,
    required this.onRecoverAccess,
    required this.onClose,
    this.showCompactCancel = false,
    this.busyRecoveryAction,
  });

  final bool compact;
  final bool showCompactCancel;
  final AccessIntentKind? busyRecoveryAction;
  final bool reauthorizing;
  final bool networkRecovery;
  final bool busy;
  final RemoteBusyKind? busyKind;
  final ConnectionSummaryView? connection;
  final AccessView access;
  final RemoteErrorView? error;
  final TextEditingController nameController;
  final TextEditingController urlController;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final FocusNode nameFocus;
  final FocusNode? urlFocus;
  final FocusNode usernameFocus;
  final FocusNode? passwordFocus;
  final bool revealPassword;
  final VoidCallback onToggleRevealPassword;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;
  final ValueChanged<AccessAction> onRecoverAccess;
  final VoidCallback onClose;

  Widget? _recoveryButton(AppLocalizations l10n, RecoveryActionView action) {
    final (
      String label,
      Key key,
      AccessIntentKind intentKind,
    ) = switch (action.kind) {
      RecoveryActionKindView_Retry() => (
        l10n.commonRetry,
        const Key('retry'),
        AccessIntentKind.retry,
      ),
      RecoveryActionKindView_OpenOfflineCache() => (
        l10n.commonOpenOfflineCache,
        const Key('offline-cache'),
        AccessIntentKind.openOfflineCache,
      ),
      _ => ('', const Key(''), AccessIntentKind.retry),
    };
    if (label.isEmpty) return null;
    final intent = AccessAction(
      kind: intentKind,
      id: action.id ?? access.target?.id,
      enabled: action.enabled,
    );
    return KButton(
      label,
      key: key,
      kind: action.isPrimary ? KButtonKind.primary : KButtonKind.tonal,
      layout: KButtonLayout.form,
      busy: busy && busyRecoveryAction == intentKind,
      onPressed: !busy && action.enabled ? () => onRecoverAccess(intent) : null,
    );
  }

  Widget _networkRecoveryView(AppLocalizations l10n) {
    final actions = access.recovery?.actions ?? const <RecoveryActionView>[];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KRemoteStatus(
          message: remoteErrorText(
            error ?? RemoteErrorView.networkUnavailable,
            l10n: l10n,
          ),
        ),
        const SizedBox(height: KSpace.md),
        for (final action in actions)
          if (_recoveryButton(l10n, action) case final button?) ...[
            button,
            const SizedBox(height: KSpace.md),
          ],
        KButton(
          l10n.commonCancel,
          key: const Key('webdav-cancel'),
          kind: KButtonKind.neutral,
          layout: KButtonLayout.form,
          onPressed: busy ? null : onCancel,
        ),
      ],
    );
  }

  Widget _lanHttpWarning(AppLocalizations l10n) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: urlController,
        builder: (context, value, _) {
          final usesLanHttp =
              (reauthorizing && (connection?.lanHttp ?? false)) ||
              isLanHttpWebdavUrl(url: value.text.trim());
          if (!usesLanHttp) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(
              top: reauthorizing ? 0 : KSpace.md,
              bottom: reauthorizing ? KSpace.md : 0,
            ),
            child: KNotice(
              key: const Key('webdav-lan-http-warning'),
              tone: KNoticeTone.warning,
              body: l10n.remoteWebdavLanHttpWarning,
            ),
          );
        },
      );

  List<Widget> _connectionFields(KUi ui, AppLocalizations l10n) => [
    KField(
      label: l10n.remoteWebdavName,
      fieldKey: const Key('webdav-name'),
      focusNode: nameFocus,
      controller: nameController,
      reserveValidationSpace: false,
      error: error == RemoteErrorView.invalidConnection
          ? l10n.remoteWebdavNameError
          : null,
      enabled: !busy,
      autofocus: !ui.touch,
      onSubmitted: (_) => urlFocus?.requestFocus(),
    ),
    const SizedBox(height: KSpace.md),
    KField(
      label: l10n.remoteWebdavUrl,
      hint: 'https://example.com/dav/',
      fieldKey: const Key('webdav-url'),
      focusNode: urlFocus,
      controller: urlController,
      keyboardType: TextInputType.url,
      reserveValidationSpace: false,
      enabled: !busy,
      error:
          error == RemoteErrorView.invalidUrl ||
              error == RemoteErrorView.insecureTransport
          ? remoteErrorText(error!, l10n: l10n)
          : null,
      onSubmitted: (_) => usernameFocus.requestFocus(),
    ),
    _lanHttpWarning(l10n),
    const SizedBox(height: KSpace.md),
  ];

  List<Widget> _credentialFields(KUi ui, AppLocalizations l10n) {
    final credentialError = error == RemoteErrorView.authExpired
        ? l10n.remoteWebdavCredentialsError
        : reauthorizing && error == RemoteErrorView.invalidConnection
        ? l10n.remoteWebdavCredentialsFormatError
        : null;
    return [
      KField(
        label: l10n.fieldUsername,
        fieldKey: const Key('webdav-username'),
        focusNode: usernameFocus,
        controller: usernameController,
        reserveValidationSpace: false,
        enabled: !busy,
        autofocus: !ui.touch && reauthorizing,
        onSubmitted: (_) => passwordFocus?.requestFocus(),
      ),
      const SizedBox(height: KSpace.md),
      KField(
        label: l10n.fieldPassword,
        fieldKey: const Key('webdav-password'),
        focusNode: passwordFocus,
        controller: passwordController,
        reserveValidationSpace: false,
        enabled: !busy,
        sensitive: true,
        obscure: !revealPassword,
        trailing: KIconAction(
          key: const Key('toggle-webdav-password'),
          glyph: revealPassword ? Glyph.eyeOff : Glyph.eye,
          label: revealPassword
              ? l10n.remoteWebdavHidePassword
              : l10n.remoteWebdavShowPassword,
          onPressed: busy ? null : onToggleRevealPassword,
        ),
        error: credentialError,
        onSubmitted: (_) {
          if (!busy) onSubmit();
        },
      ),
    ];
  }

  bool get _hasFieldError => switch (error) {
    RemoteErrorView.invalidUrl ||
    RemoteErrorView.insecureTransport ||
    RemoteErrorView.authExpired ||
    RemoteErrorView.invalidConnection => true,
    _ => false,
  };

  Widget _formFields(KUi ui, AppLocalizations l10n) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!reauthorizing) ..._connectionFields(ui, l10n),
      ..._credentialFields(ui, l10n),
      if (error != null && !_hasFieldError) ...[
        const SizedBox(height: KSpace.fieldGap),
        KRemoteStatus(message: remoteErrorText(error!, l10n: l10n)),
      ] else if (busyKind == RemoteBusyKind.submitWebdav ||
          busyKind == RemoteBusyKind.reauthorizeWebdav) ...[
        const SizedBox(height: KSpace.fieldGap),
        KRemoteStatus(
          key: const Key('webdav-loading'),
          message: reauthorizing
              ? l10n.remoteWebdavUpdatingAuth
              : l10n.remoteWebdavConnecting,
          error: false,
          loading: true,
        ),
      ],
    ],
  );

  Widget _reauthCard(KUi ui) {
    final subtitle = connection?.subtitle?.trim();
    return Container(
      padding: const EdgeInsets.all(KSpace.md),
      decoration: kCornerDecoration(
        color: ui.colors.container,
        borderRadius: BorderRadius.circular(KRadius.liquidCard),
        side: BorderSide(color: ui.colors.outline, width: KStroke.border),
      ),
      child: Row(
        spacing: KSpace.md,
        children: [
          const KRemoteMark.provider(ConnectionKindView.webDav),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  connection?.displayName ?? 'WebDAV',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui
                      .style(ui.type.control)
                      .copyWith(fontWeight: KTypeTokens.medium),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(
                      ui.type.caption,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    if (networkRecovery) return _networkRecoveryView(l10n);
    final ui = KUi.of(context);
    final fields = _formFields(ui, l10n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reauthorizing) ...[
          _reauthCard(ui),
          const SizedBox(height: KSpace.md),
          _lanHttpWarning(l10n),
        ],
        fields,
      ],
    );
  }
}

class WebdavFormFooter extends StatelessWidget {
  const WebdavFormFooter({
    super.key,
    required this.reauthorizing,
    required this.busy,
    required this.busyKind,
    required this.onSubmit,
    required this.onCancel,
    this.showCancel = true,
    this.formListenable,
    this.canSubmit,
  });

  final bool reauthorizing;
  final bool busy;
  final RemoteBusyKind? busyKind;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;
  final bool showCancel;
  final Listenable? formListenable;
  final bool Function()? canSubmit;

  Widget _buildSubmit(AppLocalizations l10n) {
    final enabled = !busy && (canSubmit?.call() ?? true);
    return KButton(
      reauthorizing ? l10n.remoteWebdavUpdateAuth : l10n.commonAdd,
      key: const Key('webdav-submit'),
      kind: KButtonKind.primary,
      capsule: true,
      busy:
          busy &&
          busyKind != RemoteBusyKind.submitWebdav &&
          busyKind != RemoteBusyKind.reauthorizeWebdav,
      onPressed: enabled ? onSubmit : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final submit = formListenable == null
        ? _buildSubmit(l10n)
        : ListenableBuilder(
            listenable: formListenable!,
            builder: (_, _) => _buildSubmit(l10n),
          );
    if (!showCancel) return submit;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: KSpace.sm,
      children: [
        KButton(
          l10n.commonCancel,
          key: const Key('webdav-cancel'),
          kind: KButtonKind.neutral,
          capsule: true,
          onPressed: busy ? null : onCancel,
        ),
        submit,
      ],
    );
  }
}
