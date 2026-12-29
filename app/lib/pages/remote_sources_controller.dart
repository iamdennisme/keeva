import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../host/effect_host.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import 'access_feedback.dart';
import 'remote_sources_outcome.dart';

export 'remote_sources_outcome.dart'
    show RemoteActionOutcome, RemoteBusyKind, RemoteFolderPick, RemotePage;

class RemoteSourcesController extends ChangeNotifier {
  RemoteSourcesController({
    required this._host,
    this.reauthorizeConnectionId,
    this.pickFolderMode = false,
    this.initialConnection,
    this.unifiedOpenMode = false,
    this.addStorageOnly = false,
    AccessView Function()? readAccess,
    List<ConnectionSummaryView> Function()? readConnections,
    RemoteBrowseView? Function()? readBrowse,
  }) : _readAccess = readAccess ?? accessView,
       _readConnections = readConnections ?? listConnections,
       _readBrowse = readBrowse ?? remoteBrowse {
    _connections = _readConnections();
    _access = _readAccess();
    _changes = _host.accessChanges.listen((_) => refresh());
    _initializeRoute();
  }

  final EffectHost _host;
  final String? reauthorizeConnectionId;
  final bool pickFolderMode;
  final ConnectionSummaryView? initialConnection;
  final bool unifiedOpenMode;
  final bool addStorageOnly;
  final AccessView Function() _readAccess;
  final List<ConnectionSummaryView> Function() _readConnections;
  final RemoteBrowseView? Function() _readBrowse;

  late final StreamSubscription<void> _changes;
  List<ConnectionSummaryView> _connections = const [];
  ConnectionSummaryView? _connection;
  ConnectionSummaryView? _pendingInitialBrowse;
  RemoteBrowseView? _browse;
  RemotePage _page = RemotePage.connections;
  RemoteErrorView? _error;
  bool _dropboxDisabled = false;
  bool _onedriveDisabled = false;
  RemoteBusyKind? _busyKind;
  String? _busyConnectionId;
  String? _failedBrowsePath;
  AccessIntentKind? _busyRecoveryAction;
  late AccessView _access;
  bool _reauthorizing = false;
  bool _reauthorizingBrowser = false;
  String? _reauthorizeId;
  bool _disposed = false;

  List<ConnectionSummaryView> get connections => _connections;
  ConnectionSummaryView? get connection => _connection;
  RemoteBrowseView? get browse => _browse;
  RemoteBrowseView? get browseForCurrentConnection =>
      _connection != null && _browse?.connectionId == _connection!.id
      ? _browse
      : null;
  RemotePage get page => _page;
  RemoteErrorView? get error => _error;
  bool get dropboxDisabled => _dropboxDisabled;
  bool get onedriveDisabled => _onedriveDisabled;
  RemoteBusyKind? get busyKind => _busyKind;
  String? get busyConnectionId => _busyConnectionId;
  AccessIntentKind? get busyRecoveryAction => _busyRecoveryAction;
  bool get busy => _busyKind != null;
  AccessView get access => _access;
  bool get reauthorizing => _reauthorizing;
  bool get reauthorizingBrowser => _reauthorizingBrowser;

  String get retryBrowsePath =>
      _failedBrowsePath ?? browseForCurrentConnection?.folderPath ?? '/';

  bool get persistentBrowserError => _isPersistentBrowserError(_error);

  static bool _isPersistentBrowserError(RemoteErrorView? error) =>
      error != null;

  bool get isNetworkRecovery =>
      _reauthorizing &&
      _error == RemoteErrorView.networkUnavailable &&
      _access.target?.connectionId == _reauthorizeId;

  bool get hasBrowserEntries =>
      _page == RemotePage.browser &&
      _connection != null &&
      !busy &&
      browseForCurrentConnection != null &&
      browseForCurrentConnection!.entries.isNotEmpty;

  void _initializeRoute() {
    final id = reauthorizeConnectionId;
    if (id != null) {
      _connection = _findConnection(id) ?? initialConnection;
      _reauthorizing = true;
      _reauthorizeId = id;
      _page = RemotePage.webdav;
    } else if (initialConnection case final conn?) {
      _connection = _findConnection(conn.id) ?? conn;
      _page = RemotePage.browser;
      _pendingInitialBrowse = _connection;
    } else if (!unifiedOpenMode &&
        !addStorageOnly &&
        _connections.length == 1 &&
        !pickFolderMode) {
      _connection = _connections.single;
      _page = RemotePage.browser;
      _pendingInitialBrowse = _connection;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void refresh() {
    if (_disposed) return;
    _connections = _readConnections();
    _access = _readAccess();
    if (_connection case final current?) {
      _connection = _findConnection(current.id);
    }
    _notify();
  }

  ConnectionSummaryView? takeInitialBrowse() {
    final next = _pendingInitialBrowse;
    _pendingInitialBrowse = null;
    return next;
  }

  void backToConnections() {
    _reauthorizing = false;
    _reauthorizingBrowser = false;
    _reauthorizeId = null;
    _error = null;
    _dropboxDisabled = false;
    _onedriveDisabled = false;
    _page = RemotePage.connections;
    _notify();
  }

  void clearDropboxDisabled() {
    if (!_dropboxDisabled) return;
    _dropboxDisabled = false;
    _notify();
  }

  void clearOnedriveDisabled() {
    if (!_onedriveDisabled) return;
    _onedriveDisabled = false;
    _notify();
  }

  void backToBrowser() {
    _page = RemotePage.browser;
    _reauthorizing = false;
    _reauthorizingBrowser = false;
    _reauthorizeId = null;
    _error = null;
    _notify();
  }

  void openAddWebdav() {
    if (busy) return;
    _reauthorizing = false;
    _reauthorizingBrowser = false;
    _reauthorizeId = null;
    _error = null;
    _page = RemotePage.webdav;
    _notify();
  }

  void openWebdavReauth(
    ConnectionSummaryView connection, {
    required bool fromBrowser,
  }) {
    _connection = connection;
    _reauthorizing = true;
    _reauthorizingBrowser = fromBrowser;
    _reauthorizeId = connection.id;
    _error = null;
    _page = RemotePage.webdav;
    _notify();
  }

  ConnectionSummaryView? _findConnection(String id) =>
      _connections.where((c) => c.id == id).firstOrNull;

  String? _transientBrowserToast() {
    if (_page == RemotePage.browser &&
        _error != null &&
        !persistentBrowserError) {
      return remoteErrorText(_error!);
    }
    return null;
  }

  RemoteActionOutcome _applySubmitError(RemoteSubmitErrorView submitError) {
    final mapped = mapRemoteSubmitError(
      submitError,
      access: _access,
      page: _page,
      isPersistentBrowserError: _isPersistentBrowserError,
    );
    if (mapped.error != null) _error = mapped.error;
    _dropboxDisabled = mapped.dropboxDisabled;
    _onedriveDisabled = mapped.onedriveDisabled;
    return RemoteActionOutcome(
      clearCredentials: false,
      dropboxDisabled: mapped.dropboxDisabled,
      onedriveDisabled: mapped.onedriveDisabled,
      toastMessage: mapped.toastMessage,
      toastIsError: mapped.toastIsError,
    );
  }

  RemoteBrowseRefresh? _applyBrowserNavigation(
    String connectionId,
    String browseFolder,
    bool browseChanged,
    bool connectionsChanged, {
    required bool reauthFromBrowser,
  }) {
    _reauthorizing = false;
    _reauthorizingBrowser = false;
    _reauthorizeId = null;
    var target = _findConnection(connectionId);
    if (target == null && !connectionsChanged) {
      _connections = _readConnections();
      target = _findConnection(connectionId);
    }
    target ??= _connection;
    if (target != null) _connection = target;
    _page = RemotePage.browser;
    if (reauthFromBrowser && !browseChanged && target != null) {
      return (connection: target, folderPath: browseFolder);
    }
    return null;
  }

  ({RemoteActionOutcome outcome, RemoteBrowseRefresh? refreshBrowse})
  _applySubmitOutcome(
    RemoteSubmitOutcomeView resolved, {
    required bool reauthFromBrowser,
    bool pureAddStorage = false,
  }) {
    if (resolved.connectionsChanged) {
      _connections = _readConnections();
      if (_connection case final current?) {
        _connection = _findConnection(current.id) ?? current;
      }
      refresh();
    }
    if (resolved.needsAccessRefresh) _access = _readAccess();
    if (resolved.cancelled) {
      _notify();
      return (
        outcome: RemoteActionOutcome(
          clearCredentials: resolved.clearCredentials,
        ),
        refreshBrowse: null,
      );
    }
    final browseChanged = resolved.remoteBrowseChanged;
    if (browseChanged) _browse = _readBrowse();
    RemoteBrowseRefresh? refreshBrowse;
    var closed = false;
    var storageAdded = false;
    if (pureAddStorage &&
        resolved.connectionsChanged &&
        resolved.error == null &&
        resolved.navigation is RemoteSubmitNavigationView_Browser) {
      storageAdded = true;
      backToConnections();
    } else {
      switch (resolved.navigation) {
        case RemoteSubmitNavigationView_Unchanged():
          break;
        case RemoteSubmitNavigationView_Connections():
          backToConnections();
        case RemoteSubmitNavigationView_Browser(
          :final connectionId,
          :final browseFolder,
        ):
          refreshBrowse = _applyBrowserNavigation(
            connectionId,
            browseFolder,
            browseChanged,
            resolved.connectionsChanged,
            reauthFromBrowser: reauthFromBrowser,
          );
        case RemoteSubmitNavigationView_Close():
          closed = true;
      }
    }
    if (!resolved.cancelled) _error = null;
    RemoteActionOutcome? errorOutcome;
    if (resolved.error case final submitError?) {
      errorOutcome = _applySubmitError(submitError);
    }
    _notify();
    return (
      outcome: RemoteActionOutcome(
        closed: closed,
        clearCredentials: resolved.clearCredentials,
        storageAdded: storageAdded,
        toastMessage: storageAdded ? null : errorOutcome?.toastMessage,
        toastIsError: storageAdded
            ? false
            : (errorOutcome?.toastIsError ?? true),
      ),
      refreshBrowse: refreshBrowse,
    );
  }

  Future<RemoteActionOutcome> _executeSubmit({
    required RemoteBusyKind busyKind,
    required Future<RemoteSubmitOutcomeView> Function() command,
    String? connectionId,
    bool reauthFromBrowser = false,
    bool pureAddStorage = false,
    AccessIntentKind? recoveryAction,
    bool preserveErrorWhileBusy = false,
  }) async {
    if (busy) return const RemoteActionOutcome();
    _busyKind = busyKind;
    _busyConnectionId = connectionId;
    _busyRecoveryAction = recoveryAction;
    if (!preserveErrorWhileBusy) {
      _error = null;
      _dropboxDisabled = false;
      _onedriveDisabled = false;
    }
    _notify();
    ({RemoteActionOutcome outcome, RemoteBrowseRefresh? refreshBrowse})?
    pending;
    try {
      final resolved = await command();
      if (_disposed) return const RemoteActionOutcome();
      pending = _applySubmitOutcome(
        resolved,
        reauthFromBrowser: reauthFromBrowser,
        pureAddStorage: pureAddStorage,
      );
      if (pending.refreshBrowse == null) return pending.outcome;
    } on RemoteSubmitErrorView catch (error) {
      if (_disposed) return const RemoteActionOutcome();
      if (preserveErrorWhileBusy) _error = null;
      final outcome = _applySubmitError(error);
      _notify();
      return outcome;
    } on RemoteErrorView catch (error) {
      if (_disposed) return const RemoteActionOutcome();
      _error = error;
      final toast = _transientBrowserToast();
      _notify();
      return RemoteActionOutcome(clearCredentials: false, toastMessage: toast);
    } finally {
      if (!_disposed) {
        _busyKind = null;
        _busyConnectionId = null;
        _busyRecoveryAction = null;
        _notify();
      }
    }
    final refresh = pending.refreshBrowse!;
    final browseToast = await browseFolder(
      refresh.connection,
      refresh.folderPath,
    );
    if (_disposed) return const RemoteActionOutcome();
    return RemoteActionOutcome(
      closed: pending.outcome.closed,
      clearCredentials: pending.outcome.clearCredentials,
      toastMessage: browseToast ?? pending.outcome.toastMessage,
      toastIsError: browseToast != null ? true : pending.outcome.toastIsError,
    );
  }

  Future<String?> browseFolder(
    ConnectionSummaryView connection,
    String path,
  ) async {
    if (busy) return null;
    if (_connection?.id != connection.id) {
      _browse = null;
      _failedBrowsePath = null;
    }
    _connection = connection;
    _page = RemotePage.browser;
    final outcome = await _executeSubmit(
      busyKind: RemoteBusyKind.browse,
      connectionId: connection.id,
      command: () =>
          browseRemoteFolder(connectionId: connection.id, folderPath: path),
    );
    if (_error != null) {
      _failedBrowsePath = path;
    } else {
      _failedBrowsePath = null;
    }
    return outcome.toastMessage;
  }

  Future<RemoteActionOutcome> openVault(RemoteEntryView entry) async {
    final conn = _connection;
    if (conn == null) return const RemoteActionOutcome();
    return _executeSubmit(
      busyKind: RemoteBusyKind.openVault,
      connectionId: conn.id,
      command: () => _host.openRemoteVaultAt(
        connectionId: conn.id,
        path: entry.path,
        fileId: entry.fileId,
      ),
    );
  }

  Future<RemoteActionOutcome> submitWebdav({
    required String displayName,
    required String baseUrl,
    required String username,
    required String password,
    bool pureAddStorage = false,
  }) {
    final id = _reauthorizeId;
    final reauthorizing = _reauthorizing;
    final fromBrowser = _reauthorizingBrowser;
    final browseFolder = browseForCurrentConnection?.folderPath ?? '/';
    final modalReauthorize = reauthorizeConnectionId != null;
    return _executeSubmit(
      busyKind: reauthorizing
          ? RemoteBusyKind.reauthorizeWebdav
          : RemoteBusyKind.submitWebdav,
      connectionId: id,
      reauthFromBrowser: reauthorizing && fromBrowser,
      pureAddStorage: !reauthorizing && pureAddStorage,
      command: () => reauthorizing
          ? updateWebdavCredentials(
              connectionId: id!,
              username: username,
              password: password,
              fromBrowser: fromBrowser,
              browseFolder: browseFolder,
              modalReauthorize: modalReauthorize,
            )
          : addWebdavConnection(
              displayName: displayName,
              baseUrl: baseUrl,
              username: username,
              password: password,
            ),
    );
  }

  Future<RemoteActionOutcome> connectDropbox({bool pureAddStorage = false}) =>
      _executeSubmit(
        busyKind: RemoteBusyKind.connectDropbox,
        pureAddStorage: pureAddStorage,
        command: () =>
            beginOauthConnect(provider: OAuthProviderKindView.dropbox),
      );

  Future<RemoteActionOutcome> connectOnedrive({bool pureAddStorage = false}) =>
      _executeSubmit(
        busyKind: RemoteBusyKind.connectOnedrive,
        pureAddStorage: pureAddStorage,
        command: () =>
            beginOauthConnect(provider: OAuthProviderKindView.oneDrive),
      );

  Future<RemoteActionOutcome> recoverAccess(AccessAction action) =>
      _executeSubmit(
        busyKind: RemoteBusyKind.recover,
        recoveryAction: action.kind,
        preserveErrorWhileBusy: isNetworkRecovery,
        command: () => _host.submitAccessIntent(
          AccessIntent(kind: action.kind, id: action.id),
        ),
      );

  Future<String?> reauthorizeDropbox(
    ConnectionSummaryView connection, {
    bool browseAfter = false,
  }) async {
    final folderPath = _browse?.connectionId == connection.id
        ? _browse!.folderPath
        : '/';
    final outcome = await _executeSubmit(
      busyKind: RemoteBusyKind.reauthorizeDropbox,
      connectionId: connection.id,
      reauthFromBrowser: browseAfter,
      command: () => reauthorizeOauthConnection(
        provider: OAuthProviderKindView.dropbox,
        connectionId: connection.id,
        fromBrowser: browseAfter,
        browseFolder: folderPath,
      ),
    );
    return outcome.toastMessage;
  }

  Future<String?> reauthorizeOnedrive(
    ConnectionSummaryView connection, {
    bool browseAfter = false,
  }) async {
    final folderPath = _browse?.connectionId == connection.id
        ? _browse!.folderPath
        : '/';
    final outcome = await _executeSubmit(
      busyKind: RemoteBusyKind.reauthorizeOnedrive,
      connectionId: connection.id,
      reauthFromBrowser: browseAfter,
      command: () => reauthorizeOauthConnection(
        provider: OAuthProviderKindView.oneDrive,
        connectionId: connection.id,
        fromBrowser: browseAfter,
        browseFolder: folderPath,
      ),
    );
    return outcome.toastMessage;
  }

  Future<({bool deleted, RemoteErrorView? error})> deleteConnectionById(
    String id,
  ) async {
    if (busy) return (deleted: false, error: null);
    try {
      final outcome = await deleteConnection(connectionId: id);
      if (_disposed) return (deleted: false, error: null);
      switch (outcome) {
        case DeleteConnectionOutcomeView_Deleted():
          _connections = _readConnections();
          if (_connection?.id == id) _connection = null;
          _notify();
          return (deleted: true, error: null);
        case DeleteConnectionOutcomeView_Failed(:final error):
          _connections = _readConnections();
          if (_connection case final current?) {
            _connection = _findConnection(current.id);
          }
          _notify();
          return (deleted: false, error: error);
      }
    } on RemoteErrorView catch (error) {
      if (_disposed) return (deleted: false, error: null);
      return (deleted: false, error: error);
    } on Object {
      if (_disposed) return (deleted: false, error: null);
      return (deleted: false, error: RemoteErrorView.storage);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes.cancel());
    super.dispose();
  }
}
