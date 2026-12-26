import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_browser_view.dart';
import 'remote_connections_view.dart';
import 'remote_sources_controller.dart';
import 'remote_webdav_form_view.dart';

String remoteDialogTitle({
  required AppLocalizations l10n,
  required RemotePage page,
  required bool pickFolderMode,
  required bool unifiedOpenMode,
  required bool reauthorizing,
  required ConnectionSummaryView? connection,
  bool addStorageOnly = false,
}) => switch (page) {
  RemotePage.connections =>
    addStorageOnly
        ? l10n.createAddStorage
        : pickFolderMode
        ? l10n.remoteTitlePickFolder
        : l10n.remoteTitleOpenVault,
  RemotePage.webdav =>
    reauthorizing ? l10n.commonReauthorize : l10n.remoteTitleWebdavAdd,
  RemotePage.browser => connection?.displayName ?? l10n.remoteTitleChooseVault,
};

Widget? remoteDialogSubtitle(
  KUi ui, {
  required RemotePage page,
  required ConnectionSummaryView? connection,
}) {
  if (page != RemotePage.browser ||
      connection == null ||
      !hasDistinctRemoteDisplayName(connection.kind, connection.displayName)) {
    return null;
  }
  final l10n =
      AppLocalizations.of(ui.context) ??
      lookupAppLocalizations(const Locale('en'));
  return Text(
    sourceKindLabel(connectionSourceKind(connection.kind), l10n: l10n),
    key: const Key('remote-browser-provider'),
    style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
  );
}

class RemoteDialogLeading extends StatelessWidget {
  const RemoteDialogLeading({
    super.key,
    required this.page,
    required this.busy,
    required this.reauthorizingBrowser,
    required this.modalReauthorize,
    required this.connection,
    required this.onCancelWebdav,
    required this.onBrowserBack,
  });

  final RemotePage page;
  final bool busy;
  final bool reauthorizingBrowser;
  final bool modalReauthorize;
  final ConnectionSummaryView? connection;
  final VoidCallback onCancelWebdav;
  final VoidCallback onBrowserBack;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return switch (page) {
      RemotePage.connections => const SizedBox.shrink(),
      RemotePage.webdav =>
        modalReauthorize
            ? const SizedBox.shrink()
            : KIconAction(
                key: const Key('remote-back'),
                label: reauthorizingBrowser
                    ? l10n.remoteBackToBrowser
                    : l10n.remoteBackToStorage,
                glyph: Glyph.back,
                onPressed: busy ? null : onCancelWebdav,
              ),
      RemotePage.browser => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.sm,
        children: [
          KIconAction(
            key: const Key('remote-back'),
            label: l10n.remoteBackToStorage,
            glyph: Glyph.back,
            onPressed: busy ? null : onBrowserBack,
          ),
          if (connection != null) KRemoteMark.provider(connection!.kind),
        ],
      ),
    };
  }
}

class RemoteBrowserActionsMenu extends StatelessWidget {
  const RemoteBrowserActionsMenu({
    super.key,
    required this.busy,
    required this.canCreateHere,
    required this.onRefresh,
    required this.onCreateHere,
    required this.onReauthorize,
    required this.onManageConnections,
  });

  final bool busy;
  final bool canCreateHere;
  final VoidCallback onRefresh;
  final VoidCallback onCreateHere;
  final VoidCallback onReauthorize;
  final VoidCallback onManageConnections;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return KMenuAnchor(
      alignEnd: true,
      adaptiveSheet: true,
      sheetTitle: l10n.remoteStorageActions,
      outerWidth: KPopover.contextWidth,
      menuChildren: [
        KMenuRow(
          key: const Key('browser-refresh'),
          leading: const GlyphIcon(Glyph.refresh),
          label: l10n.commonRefresh,
          onPressed: busy ? null : onRefresh,
        ),
        if (canCreateHere)
          KMenuRow(
            key: const Key('browser-create-here'),
            leading: const GlyphIcon(Glyph.plus),
            label: l10n.uiRemoteCreateHere,
            onPressed: busy ? null : onCreateHere,
          ),
        KMenuRow(
          key: const Key('browser-reauth'),
          leading: const GlyphIcon(Glyph.globe),
          label: l10n.commonReauthorize,
          onPressed: busy ? null : onReauthorize,
        ),
        KMenuRow(
          key: const Key('browser-manage'),
          leading: const GlyphIcon(Glyph.settings),
          label: l10n.remoteSwitchStorage,
          onPressed: busy ? null : onManageConnections,
        ),
      ],
      builder: (context, controller) => KIconAction(
        key: const Key('remote-browser-menu'),
        label: l10n.remoteStorageActions,
        glyph: Glyph.more,
        onPressed: busy
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

class RemotePanelBody extends StatelessWidget {
  const RemotePanelBody({
    super.key,
    required this.controller,
    required this.compact,
    required this.showCompactCancel,
    required this.pickFolderMode,
    required this.canCreateHere,
    required this.nameController,
    required this.urlController,
    required this.usernameController,
    required this.passwordController,
    required this.nameFocus,
    required this.urlFocus,
    required this.usernameFocus,
    required this.passwordFocus,
    required this.revealPassword,
    required this.onToggleRevealPassword,
    required this.moreFocusFor,
    required this.onBrowseFolder,
    required this.onReauthorizeConnection,
    required this.onDeleteConnection,
    required this.onConnectDropbox,
    required this.onAddWebdav,
    required this.onSubmitWebdav,
    required this.onCancelWebdav,
    required this.onRecoverAccess,
    required this.onClose,
    required this.onCreateHere,
    required this.onReauthorizeBrowser,
    required this.onOpenVault,
    this.addStorageOnly = false,
    this.unifiedOpenMode = false,
    this.dropboxEnabled = true,
    this.onConfigureDropbox,
    this.onPickLocalFile,
    this.onOpenAddStorage,
  });

  final RemoteSourcesController controller;
  final bool compact;
  final bool showCompactCancel;
  final bool pickFolderMode;
  final bool addStorageOnly;
  final bool unifiedOpenMode;
  final bool dropboxEnabled;
  final bool canCreateHere;
  final TextEditingController nameController;
  final TextEditingController urlController;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final FocusNode nameFocus;
  final FocusNode urlFocus;
  final FocusNode usernameFocus;
  final FocusNode passwordFocus;
  final bool revealPassword;
  final VoidCallback onToggleRevealPassword;
  final FocusNode Function(String id) moreFocusFor;
  final void Function(ConnectionSummaryView connection, String path)
  onBrowseFolder;
  final ValueChanged<ConnectionSummaryView> onReauthorizeConnection;
  final ValueChanged<ConnectionSummaryView> onDeleteConnection;
  final VoidCallback onConnectDropbox;
  final VoidCallback onAddWebdav;
  final VoidCallback onSubmitWebdav;
  final VoidCallback onCancelWebdav;
  final ValueChanged<AccessAction> onRecoverAccess;
  final VoidCallback onClose;
  final VoidCallback onCreateHere;
  final VoidCallback onReauthorizeBrowser;
  final ValueChanged<RemoteEntryView> onOpenVault;
  final VoidCallback? onConfigureDropbox;
  final VoidCallback? onPickLocalFile;
  final VoidCallback? onOpenAddStorage;

  @override
  Widget build(BuildContext context) {
    final connection = controller.connection;
    final busy = controller.busy;
    return switch (controller.page) {
      RemotePage.connections => RemoteConnectionsView(
        connections: controller.connections,
        busy: busy,
        busyKind: controller.busyKind,
        busyConnectionId: controller.busyConnectionId,
        error: controller.error,
        dropboxDisabled: controller.dropboxDisabled,
        dropboxEnabled: dropboxEnabled,
        pickFolderMode: pickFolderMode,
        addStorageOnly: addStorageOnly,
        unifiedOpenMode: unifiedOpenMode,
        onConfigureDropbox: onConfigureDropbox,
        onPickLocalFile: onPickLocalFile,
        onOpenAddStorage: onOpenAddStorage,
        onBrowseConnection: (conn) => onBrowseFolder(conn, '/'),
        onReauthorizeConnection: onReauthorizeConnection,
        onDeleteConnection: onDeleteConnection,
        onConnectDropbox: onConnectDropbox,
        onAddWebdav: onAddWebdav,
        moreFocusFor: moreFocusFor,
      ),
      RemotePage.webdav => WebdavFormView(
        compact: compact,
        showCompactCancel: showCompactCancel,
        busyRecoveryAction: controller.busyRecoveryAction,
        reauthorizing: controller.reauthorizing,
        networkRecovery: controller.isNetworkRecovery,
        busy: busy,
        busyKind: controller.busyKind,
        connection: connection,
        access: controller.access,
        error: controller.error,
        nameController: nameController,
        urlController: urlController,
        usernameController: usernameController,
        passwordController: passwordController,
        nameFocus: nameFocus,
        urlFocus: urlFocus,
        usernameFocus: usernameFocus,
        passwordFocus: passwordFocus,
        revealPassword: revealPassword,
        onToggleRevealPassword: onToggleRevealPassword,
        onSubmit: onSubmitWebdav,
        onCancel: onCancelWebdav,
        onRecoverAccess: onRecoverAccess,
        onClose: onClose,
      ),
      RemotePage.browser => RemoteBrowserView(
        connection: connection,
        browse: controller.browseForCurrentConnection,
        busy: busy,
        busyKind: controller.busyKind,
        persistentError: controller.persistentBrowserError
            ? controller.error
            : null,
        onRetry:
            controller.error != null &&
                controller.error != RemoteErrorView.authExpired &&
                connection != null
            ? () => onBrowseFolder(connection, controller.retryBrowsePath)
            : null,
        onReauthorize: controller.error == RemoteErrorView.authExpired
            ? onReauthorizeBrowser
            : null,
        pickFolderMode: pickFolderMode,
        onCreateHere: canCreateHere ? onCreateHere : null,
        onFolder: (path) => onBrowseFolder(connection!, path),
        onVault: onOpenVault,
      ),
    };
  }
}

class RemoteDeleteConfirmationDialog extends StatefulWidget {
  const RemoteDeleteConfirmationDialog({
    super.key,
    required this.connection,
    required this.onDelete,
    required this.onClose,
    this.affectedVaults = const [],
    this.currentVaultId,
  });

  final ConnectionSummaryView connection;
  final List<VaultSummary> affectedVaults;
  final String? currentVaultId;
  final Future<({bool deleted, RemoteErrorView? error})> Function(String id)
  onDelete;
  final ValueChanged<bool> onClose;

  @override
  State<RemoteDeleteConfirmationDialog> createState() =>
      _RemoteDeleteConfirmationDialogState();
}

class _RemoteDeleteConfirmationDialogState
    extends State<RemoteDeleteConfirmationDialog> {
  bool _busy = false;
  RemoteErrorView? _error;

  Future<void> _confirm() async {
    setState(() => _busy = true);
    final result = await widget.onDelete(widget.connection.id);
    if (!mounted) return;
    if (result.error != null) {
      setState(() {
        _error = result.error;
        _busy = false;
      });
    } else if (result.deleted) {
      widget.onClose(true);
    } else {
      setState(() => _busy = false);
    }
  }

  KVaultBadge _vaultBadge(KColors c, VaultSummary vault) {
    if (vault.id == widget.currentVaultId) {
      return KVaultBadge(fill: c.primary, ink: c.onPrimary, compact: true);
    }
    var h = 0;
    for (final u in vault.id.codeUnits) {
      h = (h * 31 + u) % 3;
    }
    final (fill, ink) = switch (h) {
      0 => (c.roseC, c.onRoseC),
      1 => (c.tealC, c.onTealC),
      _ => (c.orangeC, c.onOrangeC),
    };
    return KVaultBadge(fill: fill, ink: ink, compact: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final affected = widget.affectedVaults;
    if (affected.isEmpty) {
      return PopScope<bool>(
        canPop: !_busy,
        child: KConfirmation(
          key: const Key('remote-delete'),
          title: l10n.remoteDeleteConfirmTitle,
          subject: widget.connection.displayName,
          detail: l10n.remoteDeleteConfirmDetail,
          error: _error == null ? null : remoteErrorText(_error!, l10n: l10n),
          cancel: l10n.commonCancel,
          action: _busy ? l10n.commonDeleting : l10n.commonDelete,
          danger: true,
          cancelKey: const Key('delete-connection-cancel'),
          actionKey: const Key('delete-connection-confirm'),
          onCancel: () {
            if (!_busy) widget.onClose(false);
          },
          onAction: _busy ? null : _confirm,
        ),
      );
    }
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    return PopScope<bool>(
      canPop: !_busy,
      child: KDialogShell(
        key: const Key('remote-delete'),
        title: l10n.remoteDeleteConfirmTitle,
        subtitle: Text(
          widget.connection.displayName,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        compact: compact,
        maxWidth: KLayout.dialogMax,
        closeKey: const Key('delete-connection-cancel'),
        closeLabel: l10n.commonCancel,
        showClose: false,
        onClose: _busy ? null : () => widget.onClose(false),
        footer: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: KSpace.sm,
          children: [
            KButton(
              l10n.commonCancel,
              key: const Key('delete-connection-cancel'),
              kind: KButtonKind.neutral,
              capsule: true,
              onPressed: _busy ? null : () => widget.onClose(false),
            ),
            KButton(
              _busy ? l10n.commonDeleting : l10n.commonDelete,
              key: const Key('delete-connection-confirm'),
              kind: KButtonKind.danger,
              capsule: true,
              busy: _busy,
              onPressed: _busy ? null : _confirm,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.md,
          children: [
            Text(
              l10n.remoteDeleteConfirmAffected,
              style: ui.style(ui.type.body, color: ui.colors.onSurfaceVariant),
            ),
            SettingsRows(
              children: [
                for (final vault in affected)
                  ConstrainedBox(
                    key: Key('delete-affected-vault-${vault.id}'),
                    constraints: BoxConstraints(
                      minHeight: ui.metrics.settingsRow,
                    ),
                    child: Padding(
                      padding: ui.settingsRowPadding,
                      child: Row(
                        spacing: KSpace.md,
                        children: [
                          _vaultBadge(ui.colors, vault),
                          Expanded(
                            child: Text(
                              vault.localizedLabel(l10n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.style(ui.settingsRowTitle),
                            ),
                          ),
                          if (vault.id == widget.currentVaultId)
                            KStatusChip(
                              label: l10n.commonCurrent,
                              tone: KStatusTone.accent,
                              pill: true,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_error != null)
              KNotice(
                tone: KNoticeTone.error,
                body: remoteErrorText(_error!, l10n: l10n),
                liveRegion: true,
              ),
          ],
        ),
      ),
    );
  }
}
