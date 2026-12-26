import 'package:material_ui/material_ui.dart';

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
  required RemotePage page,
  required bool pickFolderMode,
  required bool unifiedOpenMode,
  required bool reauthorizing,
  required ConnectionSummaryView? connection,
  bool addStorageOnly = false,
}) => switch (page) {
  RemotePage.connections =>
    addStorageOnly
        ? '添加存储'
        : pickFolderMode
        ? '选择存储位置'
        : '打开密码库',
  RemotePage.webdav => reauthorizing ? '重新授权' : '添加 WebDAV',
  RemotePage.browser => connection?.displayName ?? '选择密码库',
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
  return Text(
    sourceKindLabel(connectionSourceKind(connection.kind)),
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
  Widget build(BuildContext context) => switch (page) {
    RemotePage.connections => const SizedBox.shrink(),
    RemotePage.webdav =>
      modalReauthorize
          ? const SizedBox.shrink()
          : KIconAction(
              key: const Key('remote-back'),
              label: reauthorizingBrowser ? '返回选择密码库' : '返回存储',
              glyph: Glyph.back,
              onPressed: busy ? null : onCancelWebdav,
            ),
    RemotePage.browser => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.sm,
      children: [
        KIconAction(
          key: const Key('remote-back'),
          label: '返回存储',
          glyph: Glyph.back,
          onPressed: busy ? null : onBrowserBack,
        ),
        if (connection != null) KRemoteMark.provider(connection!.kind),
      ],
    ),
  };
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
  Widget build(BuildContext context) => KMenuAnchor(
    alignEnd: true,
    adaptiveSheet: true,
    sheetTitle: '存储操作',
    outerWidth: KPopover.contextWidth,
    menuChildren: [
      KMenuRow(
        key: const Key('browser-refresh'),
        leading: const GlyphIcon(Glyph.refresh),
        label: '刷新',
        onPressed: busy ? null : onRefresh,
      ),
      if (canCreateHere)
        KMenuRow(
          key: const Key('browser-create-here'),
          leading: const GlyphIcon(Glyph.plus),
          label: '在此新建密码库',
          onPressed: busy ? null : onCreateHere,
        ),
      KMenuRow(
        key: const Key('browser-reauth'),
        leading: const GlyphIcon(Glyph.globe),
        label: '重新授权',
        onPressed: busy ? null : onReauthorize,
      ),
      KMenuRow(
        key: const Key('browser-manage'),
        leading: const GlyphIcon(Glyph.settings),
        label: '切换存储',
        onPressed: busy ? null : onManageConnections,
      ),
    ],
    builder: (context, controller) => KIconAction(
      key: const Key('remote-browser-menu'),
      label: '存储操作',
      glyph: Glyph.more,
      onPressed: busy
          ? null
          : () => controller.isOpen ? controller.close() : controller.open(),
    ),
  );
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
    final affected = widget.affectedVaults;
    if (affected.isEmpty) {
      return PopScope<bool>(
        canPop: !_busy,
        child: KConfirmation(
          key: const Key('remote-delete'),
          title: '删除存储？',
          subject: widget.connection.displayName,
          detail: '仅从 Keeva 移除，不删除云端文件。',
          error: _error == null ? null : remoteErrorText(_error!),
          cancel: '取消',
          action: _busy ? '正在删除…' : '删除',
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
        title: '删除存储？',
        subtitle: Text(
          widget.connection.displayName,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        compact: compact,
        maxWidth: KLayout.dialogMax,
        closeKey: const Key('delete-connection-cancel'),
        closeLabel: '取消',
        showClose: false,
        onClose: _busy ? null : () => widget.onClose(false),
        footer: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: KSpace.sm,
          children: [
            KButton(
              '取消',
              key: const Key('delete-connection-cancel'),
              kind: KButtonKind.neutral,
              capsule: true,
              onPressed: _busy ? null : () => widget.onClose(false),
            ),
            KButton(
              _busy ? '正在删除…' : '删除',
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
              '将同时从列表移除以下密码库，云端文件不受影响。',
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
                              vault.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.style(ui.settingsRowTitle),
                            ),
                          ),
                          if (vault.id == widget.currentVaultId)
                            const KStatusChip(
                              label: '当前',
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
                body: remoteErrorText(_error!),
                liveRegion: true,
              ),
          ],
        ),
      ),
    );
  }
}
