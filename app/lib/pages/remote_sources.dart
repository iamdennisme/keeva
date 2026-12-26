import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/vault.dart' show settingsProjection;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_settings.dart';
import 'remote_sources_controller.dart';
import 'remote_sources_views.dart';
import 'remote_webdav_form_view.dart' show WebdavFormFooter;

export 'remote_sources_controller.dart' show RemoteFolderPick;

Future<RemoteFolderPick?> showRemoteSources(
  BuildContext context, {
  required EffectHost host,
  String? reauthorizeConnectionId,
  bool pickFolderMode = false,
  bool addStorageOnly = false,
  ConnectionSummaryView? initialConnection,
  VoidCallback? onPickLocalFile,
}) async {
  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));
  final previousFocus = FocusManager.instance.primaryFocus;
  final picked = await Navigator.of(context).push(
    confirmationRoute<RemoteFolderPick?>(
      context,
      cancelled: null,
      barrierDismissible: true,
      barrierLabel: addStorageOnly
          ? l10n.remoteCloseAddStorage
          : pickFolderMode
          ? l10n.remoteClosePickFolder
          : l10n.remoteCloseOpenVault,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (close) => RemoteSourcesPanel(
        host: host,
        reauthorizeConnectionId: reauthorizeConnectionId,
        pickFolderMode: pickFolderMode,
        addStorageOnly: addStorageOnly,
        initialConnection: initialConnection,
        onPickLocalFile: onPickLocalFile,
        onClose: () => close(null),
        onCreateVaultHere: pickFolderMode || addStorageOnly
            ? null
            : (pick) => close(pick),
        onSelectFolder: pickFolderMode ? (pick) => close(pick) : null,
      ),
    ),
  );
  if (previousFocus?.context != null) previousFocus!.requestFocus();
  return picked;
}

class RemoteSourcesPanel extends StatefulWidget {
  const RemoteSourcesPanel({
    super.key,
    required this.host,
    required this.onClose,
    this.reauthorizeConnectionId,
    this.pickFolderMode = false,
    this.addStorageOnly = false,
    this.initialConnection,
    this.onCreateVaultHere,
    this.onSelectFolder,
    this.onPickLocalFile,
  });
  final EffectHost host;
  final VoidCallback onClose;
  final String? reauthorizeConnectionId;
  final bool pickFolderMode;
  final bool addStorageOnly;
  final ConnectionSummaryView? initialConnection;
  final ValueChanged<RemoteFolderPick>? onCreateVaultHere;
  final ValueChanged<RemoteFolderPick>? onSelectFolder;
  final VoidCallback? onPickLocalFile;

  @override
  State<RemoteSourcesPanel> createState() => _RemoteSourcesPanelState();
}

class _RemoteSourcesPanelState extends State<RemoteSourcesPanel> {
  final _nameFocus = FocusNode();
  final _urlFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _moreFocus = <String, FocusNode>{};

  late final RemoteSourcesController _controller;
  bool _revealPassword = false;
  bool _showingAddStorage = false;

  bool get _effectiveAddStorageOnly =>
      widget.addStorageOnly || _showingAddStorage;

  bool get _unifiedOpenMode =>
      widget.onPickLocalFile != null &&
      !widget.pickFolderMode &&
      !widget.addStorageOnly &&
      widget.reauthorizeConnectionId == null &&
      widget.initialConnection == null;

  @override
  void initState() {
    super.initState();
    _controller = RemoteSourcesController(
      host: widget.host,
      reauthorizeConnectionId: widget.reauthorizeConnectionId,
      pickFolderMode: widget.pickFolderMode,
      initialConnection: widget.initialConnection,
      unifiedOpenMode: _unifiedOpenMode,
      addStorageOnly: widget.addStorageOnly,
    )..addListener(_onControllerChanged);

    if (_controller.page == RemotePage.webdav) {
      _focusForm();
    } else if (_controller.takeInitialBrowse() case final initialConn?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_folder(initialConn, '/'));
      });
    }
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void _focusForm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (_controller.reauthorizing ? _usernameFocus : _nameFocus).requestFocus();
    });
  }

  FocusNode? _activeWebdavFieldFocus() {
    for (final node in [
      _nameFocus,
      _urlFocus,
      _usernameFocus,
      _passwordFocus,
    ]) {
      if (node.hasFocus) return node;
    }
    return null;
  }

  FocusNode? _specificFieldFocusForError(RemoteErrorView error) =>
      switch (error) {
        RemoteErrorView.invalidUrl ||
        RemoteErrorView.insecureTransport => _urlFocus,
        RemoteErrorView.invalidConnection when !_controller.reauthorizing =>
          _nameFocus,
        RemoteErrorView.authExpired ||
        RemoteErrorView.invalidConnection => _passwordFocus,
        _ => null,
      };

  void _clearCredentials() {
    _username.clear();
    _password.clear();
    _revealPassword = false;
  }

  void _clearWebdavForm() {
    _name.clear();
    _url.clear();
    _clearCredentials();
  }

  void _showOutcomeToast(RemoteActionOutcome outcome) {
    if (!mounted) return;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final message = outcome.storageAdded
        ? l10n.remoteStorageAdded
        : outcome.toastMessage;
    if (message != null) {
      showToast(
        context,
        message,
        tone: outcome.storageAdded
            ? KToastTone.success
            : outcome.toastIsError
            ? KToastTone.error
            : KToastTone.info,
      );
    }
  }

  void _back() {
    _clearWebdavForm();
    _showingAddStorage = false;
    _controller.backToConnections();
  }

  /// The browser back button returns to the connection list. An empty list
  /// has nothing to show, so the panel closes instead.
  void _browserBack() {
    if (_controller.connections.isEmpty && !_unifiedOpenMode) {
      widget.onClose();
    } else {
      _back();
    }
  }

  void _cancelWebdav() {
    if (_controller.reauthorizingBrowser) {
      _clearCredentials();
      _controller.backToBrowser();
    } else if (widget.reauthorizeConnectionId != null) {
      widget.onClose();
    } else {
      _back();
    }
  }

  void _openAddWebdav() {
    if (_controller.busy) return;
    _controller.openAddWebdav();
    _focusForm();
  }

  Future<void> _folder(ConnectionSummaryView connection, String path) async {
    final toast = await _controller.browseFolder(connection, path);
    if (mounted && toast != null) {
      showToast(context, toast, tone: KToastTone.error);
    }
  }

  Future<void> _open(RemoteEntryView entry) async {
    final outcome = await _controller.openVault(entry);
    if (!mounted) return;
    _showOutcomeToast(outcome);
    if (outcome.closed) widget.onClose();
  }

  Future<void> _submitWebdav() async {
    final activeFocus = _activeWebdavFieldFocus();
    if (_revealPassword) {
      setState(() => _revealPassword = false);
    }
    final outcome = await _controller.submitWebdav(
      displayName: _name.text,
      baseUrl: _url.text,
      username: _username.text,
      password: _password.text,
      pureAddStorage: _effectiveAddStorageOnly,
    );
    if (!mounted) return;
    if (outcome.clearCredentials) _clearCredentials();
    _showOutcomeToast(outcome);
    if (outcome.storageAdded) {
      _clearWebdavForm();
      if (widget.addStorageOnly) {
        widget.onClose();
      } else {
        setState(() => _showingAddStorage = false);
      }
      return;
    }
    if (!outcome.closed &&
        _controller.page == RemotePage.webdav &&
        _controller.error != null) {
      final target =
          _specificFieldFocusForError(_controller.error!) ??
          activeFocus ??
          _usernameFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_controller.busy &&
            target.context != null &&
            target.canRequestFocus) {
          target.requestFocus();
        }
      });
    }
    if (outcome.closed) widget.onClose();
  }

  Future<void> _configureDropbox() async {
    final saved = await showDropboxAppKeyDialog(context, host: widget.host);
    if (!mounted) return;
    if (saved) _controller.clearDropboxDisabled();
  }

  void _openAddStorageInline() {
    if (_controller.busy) return;
    setState(() => _showingAddStorage = true);
  }

  Future<void> _dropbox() async {
    if (!settingsProjection().dropboxEnabled) return;
    final outcome = await _controller.connectDropbox(
      pureAddStorage: _effectiveAddStorageOnly,
    );
    if (!mounted) return;
    _showOutcomeToast(outcome);
    if (outcome.storageAdded) {
      if (widget.addStorageOnly) {
        widget.onClose();
      } else {
        setState(() => _showingAddStorage = false);
      }
    }
  }

  Future<void> _recoverAccess(AccessAction action) async {
    final outcome = await _controller.recoverAccess(action);
    if (!mounted) return;
    _showOutcomeToast(outcome);
    if (outcome.closed) widget.onClose();
  }

  void _createHere() {
    if (_controller.connection case final conn?) {
      final current = _controller.browseForCurrentConnection;
      widget.onCreateVaultHere?.call(
        RemoteFolderPick(
          connection: conn,
          folderPath: current?.folderPath ?? '/',
          displayPath: current?.displayPath ?? '/',
        ),
      );
    }
  }

  void _openWebdavReauth(
    ConnectionSummaryView connection, {
    required bool fromBrowser,
  }) {
    _clearCredentials();
    _controller.openWebdavReauth(connection, fromBrowser: fromBrowser);
    _focusForm();
  }

  Future<void> _reauthorizeDropbox(
    ConnectionSummaryView connection, {
    bool browseAfter = false,
  }) async {
    final toast = await _controller.reauthorizeDropbox(
      connection,
      browseAfter: browseAfter,
    );
    if (mounted && toast != null) {
      showToast(context, toast, tone: KToastTone.error);
    }
  }

  Future<void> _reauthorizeConnection(ConnectionSummaryView connection) async {
    switch (connection.kind) {
      case ConnectionKindView.webDav:
        _openWebdavReauth(connection, fromBrowser: false);
      case ConnectionKindView.dropbox:
        await _reauthorizeDropbox(connection);
    }
  }

  Future<void> _reauthorizeBrowser() async {
    final connection = _controller.connection;
    if (connection == null) return;
    switch (connection.kind) {
      case ConnectionKindView.webDav:
        _openWebdavReauth(connection, fromBrowser: true);
      case ConnectionKindView.dropbox:
        await _reauthorizeDropbox(connection, browseAfter: true);
    }
  }

  Future<void> _delete(ConnectionSummaryView connection) async {
    final access = _controller.access;
    final affected = access.recent
        .where((v) => v.connectionId == connection.id)
        .toList();
    await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (close) => RemoteDeleteConfirmationDialog(
          connection: connection,
          affectedVaults: affected,
          currentVaultId: access.target?.id,
          onDelete: _controller.deleteConnectionById,
          onClose: close,
        ),
      ),
    );
    if (!mounted) return;
    if (_controller.connections.any((item) => item.id == connection.id)) {
      _moreFocus[connection.id]?.requestFocus();
    } else {
      _moreFocus.remove(connection.id)?.dispose();
    }
  }

  Widget? _buildLeading(RemotePage page, ConnectionSummaryView? connection) {
    if (page == RemotePage.connections) {
      if (_showingAddStorage && !widget.addStorageOnly) {
        return KIconAction(
          key: const Key('remote-back'),
          label:
              (AppLocalizations.of(context) ??
                      lookupAppLocalizations(const Locale('en')))
                  .remoteBackToBrowser,
          glyph: Glyph.back,
          onPressed: _controller.busy
              ? null
              : () => setState(() => _showingAddStorage = false),
        );
      }
      return null;
    }
    if (page == RemotePage.webdav && widget.reauthorizeConnectionId != null) {
      return null;
    }
    return RemoteDialogLeading(
      page: page,
      busy: _controller.busy,
      reauthorizingBrowser: _controller.reauthorizingBrowser,
      modalReauthorize: widget.reauthorizeConnectionId != null,
      connection: connection,
      onCancelWebdav: _cancelWebdav,
      onBrowserBack: _browserBack,
    );
  }

  Widget? _buildFooter(
    bool showPickFooter,
    bool showWebdavFooter,
    bool compact,
    ConnectionSummaryView? connection,
  ) {
    if (showWebdavFooter) {
      return WebdavFormFooter(
        reauthorizing: _controller.reauthorizing,
        busy: _controller.busy,
        busyKind: _controller.busyKind,
        showCancel: !compact || widget.reauthorizeConnectionId != null,
        onSubmit: _submitWebdav,
        onCancel: _cancelWebdav,
      );
    }
    if (!showPickFooter || connection == null) return null;
    final current = _controller.browseForCurrentConnection;
    final canPick =
        !_controller.busy && current != null && _controller.error == null;
    return KButton(
      (AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en')))
          .remoteUseThisFolder,
      key: const Key('remote-use-folder'),
      kind: KButtonKind.primary,
      layout: KButtonLayout.form,
      onPressed: canPick
          ? () => widget.onSelectFolder?.call(
              RemoteFolderPick(
                connection: connection,
                folderPath: current.folderPath,
                displayPath: current.displayPath,
              ),
            )
          : null,
    );
  }

  Widget _buildBody({required bool compact, required bool canCreateHere}) =>
      RemotePanelBody(
        controller: _controller,
        compact: compact,
        showCompactCancel: widget.reauthorizeConnectionId != null,
        pickFolderMode: widget.pickFolderMode,
        addStorageOnly: _effectiveAddStorageOnly,
        unifiedOpenMode: _unifiedOpenMode && !_showingAddStorage,
        dropboxEnabled: settingsProjection().dropboxEnabled,
        canCreateHere: canCreateHere,
        nameController: _name,
        urlController: _url,
        usernameController: _username,
        passwordController: _password,
        nameFocus: _nameFocus,
        urlFocus: _urlFocus,
        usernameFocus: _usernameFocus,
        passwordFocus: _passwordFocus,
        revealPassword: _revealPassword,
        onToggleRevealPassword: () =>
            setState(() => _revealPassword = !_revealPassword),
        moreFocusFor: (id) => _moreFocus.putIfAbsent(id, FocusNode.new),
        onBrowseFolder: _folder,
        onReauthorizeConnection: _reauthorizeConnection,
        onDeleteConnection: _delete,
        onConnectDropbox: _dropbox,
        onAddWebdav: _openAddWebdav,
        onSubmitWebdav: _submitWebdav,
        onCancelWebdav: _cancelWebdav,
        onRecoverAccess: _recoverAccess,
        onClose: widget.onClose,
        onCreateHere: _createHere,
        onReauthorizeBrowser: _reauthorizeBrowser,
        onOpenVault: _open,
        onConfigureDropbox: _configureDropbox,
        onOpenAddStorage: _openAddStorageInline,
        onPickLocalFile: widget.onPickLocalFile == null
            ? null
            : () {
                widget.onClose();
                widget.onPickLocalFile!();
              },
      );

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final page = _controller.page;
    final connection = _controller.connection;
    final isBrowser = page == RemotePage.browser;
    final useStableHeight =
        isBrowser ||
        (!compact &&
            !widget.addStorageOnly &&
            widget.reauthorizeConnectionId == null);
    final dialogHeight = compact
        ? KGenerator.compactHeight
        : KReadMedia.historyHeight;
    final showPickFooter =
        widget.pickFolderMode &&
        page == RemotePage.browser &&
        connection != null;
    final showWebdavFooter =
        page == RemotePage.webdav && !_controller.isNetworkRecovery;
    final showFooterDivider = showPickFooter || showWebdavFooter;
    final canCreateHere =
        !widget.pickFolderMode &&
        widget.onCreateVaultHere != null &&
        _controller.error != RemoteErrorView.networkUnavailable;
    return PopScope<Object?>(
      canPop: !_controller.busy,
      child: KDialogShell(
        key: Key(
          page == RemotePage.browser ? 'remote-browser' : 'remote-manager',
        ),
        headerDivider: true,
        footerDivider: showFooterDivider,
        scrollable: !isBrowser,
        expandBody: useStableHeight,
        maxHeight: useStableHeight ? dialogHeight : double.infinity,
        footer: _buildFooter(
          showPickFooter,
          showWebdavFooter,
          compact,
          connection,
        ),
        title: remoteDialogTitle(
          l10n:
              AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en')),
          page: page,
          pickFolderMode: widget.pickFolderMode,
          unifiedOpenMode: _unifiedOpenMode,
          addStorageOnly: _effectiveAddStorageOnly,
          reauthorizing: _controller.reauthorizing,
          connection: connection,
        ),
        subtitle: remoteDialogSubtitle(ui, page: page, connection: connection),
        compact: compact,
        maxWidth: KLayout.dialogMax,
        onClose: _controller.busy ? null : widget.onClose,
        closeKey: const Key('remote-close'),
        closeLabel: _effectiveAddStorageOnly
            ? (AppLocalizations.of(context) ??
                      lookupAppLocalizations(const Locale('en')))
                  .remoteCloseAddStorage
            : widget.pickFolderMode
            ? (AppLocalizations.of(context) ??
                      lookupAppLocalizations(const Locale('en')))
                  .remoteClosePickFolder
            : (AppLocalizations.of(context) ??
                      lookupAppLocalizations(const Locale('en')))
                  .remoteCloseOpenVault,
        focusClose: page == RemotePage.connections,
        leading: _buildLeading(page, connection),
        trailing: page == RemotePage.browser && connection != null
            ? RemoteBrowserActionsMenu(
                busy: _controller.busy,
                canCreateHere: canCreateHere,
                onRefresh: () => unawaited(
                  _folder(
                    connection,
                    _controller.browseForCurrentConnection?.folderPath ?? '/',
                  ),
                ),
                onCreateHere: _createHere,
                onReauthorize: _reauthorizeBrowser,
                onManageConnections: _back,
              )
            : null,
        child: _buildBody(compact: compact, canCreateHere: canCreateHere),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _clearCredentials();
    _nameFocus.dispose();
    _urlFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _name.dispose();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    for (final node in _moreFocus.values) {
      node.dispose();
    }
    super.dispose();
  }
}
