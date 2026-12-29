// Synthetic bridge projections. Rust tests own remote validation and storage.
import 'dart:async';

import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/vault.dart';

import 'access_fixture.dart';

const syntheticWebdav = ConnectionSummaryView(
  id: 'dav-synthetic',
  kind: ConnectionKindView.webDav,
  displayName: '合成 WebDAV',
  authExpired: false,
);
const syntheticDropbox = ConnectionSummaryView(
  id: 'dropbox-synthetic',
  kind: ConnectionKindView.dropbox,
  displayName: '合成 Dropbox',
  authExpired: false,
);
const syntheticOnedrive = ConnectionSummaryView(
  id: 'onedrive-synthetic',
  kind: ConnectionKindView.oneDrive,
  displayName: '合成 OneDrive',
  authExpired: false,
);
const syntheticRemoteVault = VaultSummary(
  id: 'remote-synthetic',
  sourceKind: VaultSourceKindView.dropbox,
  sourceLabel: '合成 Dropbox',
  connectionId: 'dropbox-synthetic',
  displayName: '合成远端库',
  fileName: 'Synthetic.kdbx',
  directory: '/团队/凭据',
  kdbxMinor: 1,
  readOnly: false,
  canRevealInFileManager: false,
);

VaultSummary remoteVault({
  VaultSourceKindView sourceKind = VaultSourceKindView.dropbox,
  UnavailableReasonView? reason,
  bool readOnly = false,
}) => VaultSummary(
  id: syntheticRemoteVault.id,
  sourceKind: sourceKind,
  sourceLabel: switch (sourceKind) {
    VaultSourceKindView.webDav => syntheticWebdav.displayName,
    VaultSourceKindView.oneDrive => syntheticOnedrive.displayName,
    _ => syntheticDropbox.displayName,
  },
  connectionId: switch (sourceKind) {
    VaultSourceKindView.webDav => syntheticWebdav.id,
    VaultSourceKindView.oneDrive => syntheticOnedrive.id,
    _ => syntheticDropbox.id,
  },
  displayName: syntheticRemoteVault.displayName,
  fileName: syntheticRemoteVault.fileName,
  directory: syntheticRemoteVault.directory,
  kdbxMinor: 1,
  readOnly: readOnly,
  unavailableReason: reason,
  canRevealInFileManager: false,
);

RemoteSubmitOutcomeView remoteOutcome({
  RemoteSubmitNavigationView navigation =
      const RemoteSubmitNavigationView.unchanged(),
  RemoteSubmitErrorView? error,
  bool clearCredentials = false,
  bool connectionsChanged = false,
  bool needsAccessRefresh = false,
  bool cancelled = false,
  bool remoteBrowseChanged = false,
}) => RemoteSubmitOutcomeView(
  navigation: navigation,
  error: error,
  clearCredentials: clearCredentials,
  connectionsChanged: connectionsChanged,
  needsAccessRefresh: needsAccessRefresh,
  cancelled: cancelled,
  remoteBrowseChanged: remoteBrowseChanged,
);

class RemoteFixture extends AccessFixture {
  List<ConnectionSummaryView> connections = [syntheticWebdav, syntheticDropbox];
  RemoteBrowseView? folder;
  int connectionReads = 0;
  final folderRequests = <({String connectionId, String folderPath})>[];
  final opens =
      <({String connectionId, String path, String? fileId, BigInt nowMs})>[];
  final additions = <({String displayName, String baseUrl, String username})>[];
  final updates = <({String connectionId, String username})>[];
  final reauthorizations = <String>[];
  final reauthorizedProviders = <OAuthProviderKindView>[];
  final deletions = <String>[];
  final offlineOpens = <({String vaultId, BigInt nowMs})>[];
  int dropboxAuthRequests = 0;
  int onedriveAuthRequests = 0;
  bool submittedSyntheticCredential = false;
  FutureOr<RemoteSubmitOutcomeView> Function()? addReply;
  FutureOr<RemoteSubmitOutcomeView> Function()? updateReply;
  FutureOr<RemoteSubmitOutcomeView> Function()? dropboxReply;
  FutureOr<RemoteSubmitOutcomeView> Function()? onedriveReply;
  FutureOr<DeleteConnectionOutcomeView> Function()? deleteReply;
  FutureOr<RemoteSubmitOutcomeView> Function(String)? browseReplyRemote;
  FutureOr<RemoteSubmitOutcomeView> Function()? openReply;
  FutureOr<RemoteSubmitOutcomeView> Function(AccessIntent)? accessReply;
  List<AccessAction>? projectedActions;

  void resetRemote() {
    connections = [syntheticWebdav, syntheticDropbox];
    folder = null;
    connectionReads = 0;
    folderRequests.clear();
    opens.clear();
    additions.clear();
    updates.clear();
    reauthorizations.clear();
    reauthorizedProviders.clear();
    deletions.clear();
    offlineOpens.clear();
    intents.clear();
    accessTimes.clear();
    dropboxAuthRequests = 0;
    onedriveAuthRequests = 0;
    submittedSyntheticCredential = false;
    addReply = null;
    updateReply = null;
    dropboxReply = null;
    onedriveReply = null;
    deleteReply = null;
    browseReplyRemote = null;
    openReply = null;
    projectedActions = null;
    accessReply = null;
    recent = [];
    startup = null;
    hang = false;
    quick = false;
    unlockError = OpenErrorView.wrongPassword;
    recovery = [AccessIntentKind.retry];
    dropboxEnabled = true;
    hasBuiltinDropboxAppKey = true;
    customDropboxAppKey = '';
    canChangeDropboxAppKey = true;
    onedriveEnabled = true;
    hasBuiltinOnedriveClientId = true;
    customOnedriveClientId = '';
    canChangeOnedriveClientId = true;
    createDestinations.clear();
    remoteCreateReply = null;
  }

  RemoteSubmitOutcomeView _publishRemoteOutcome(
    RemoteSubmitOutcomeView res, {
    bool isBrowse = false,
  }) {
    uiHub.bump(access: true);
    if (res.error case RemoteSubmitErrorView_Remote(:final error)) {
      uiHub.emitNotice(
        isBrowse
            ? GlobalNoticeView.remoteBrowseFailed(error: error)
            : GlobalNoticeView.connectionFailed(error: error),
      );
    }
    return res;
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiAccessSubmitAccessAt({
    required AccessIntent intent,
    BigInt? nowMs,
  }) async {
    final reply = await super.crateApiAccessSubmitAccessAt(
      intent: intent,
      nowMs: nowMs,
    );
    if (accessReply case final handler?) {
      return _publishRemoteOutcome(await handler(intent));
    }
    return reply;
  }

  AccessRecoveryView? _recoveryFromProjectedActions(VaultSummary vault) {
    final custom = projectedActions;
    final reason = vault.unavailableReason;
    if (custom == null || reason == null) return null;
    RecoveryActionKindView? mapKind(AccessIntentKind kind) => switch (kind) {
      AccessIntentKind.retry => const RecoveryActionKindView.retry(),
      AccessIntentKind.reauthorize => switch (vault.sourceKind) {
        VaultSourceKindView.local =>
          const RecoveryActionKindView.pickOriginalFile(),
        VaultSourceKindView.dropbox =>
          const RecoveryActionKindView.reauthorizeDropbox(),
        VaultSourceKindView.oneDrive =>
          const RecoveryActionKindView.reauthorizeOneDrive(),
        VaultSourceKindView.webDav => RecoveryActionKindView.reauthorizeWebDav(
          connectionId: vault.connectionId ?? '',
        ),
      },
      AccessIntentKind.openOfflineCache =>
        const RecoveryActionKindView.openOfflineCache(),
      AccessIntentKind.openFile => const RecoveryActionKindView.chooseAnother(),
      _ => null,
    };
    final items = <(AccessAction, RecoveryActionKindView)>[
      for (final action in custom)
        if (action.enabled && mapKind(action.kind) != null)
          (action, mapKind(action.kind)!),
    ];
    return AccessRecoveryView(
      reason: reason,
      actions: [
        for (var i = 0; i < items.length; i++)
          RecoveryActionView(
            kind: items[i].$2,
            id: items[i].$1.id,
            enabled: items[i].$1.enabled,
            isPrimary: i == 0,
          ),
      ],
    );
  }

  @override
  AccessView crateApiAccessAccessView() {
    final view = super.crateApiAccessAccessView();
    final target = view.target;
    final customRecovery = target == null
        ? null
        : _recoveryFromProjectedActions(target);
    return AccessView(
      biometric: view.biometric,
      phase: view.phase,
      target: target,
      recent: view.recent,
      actions: projectedActions ?? view.actions,
      recovery: customRecovery ?? view.recovery,
      issue: view.issue,
      autoQuickUnlockReady: view.autoQuickUnlockReady,
    );
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteBeginOauthConnect({
    required OAuthProviderKindView provider,
  }) async {
    if (provider == OAuthProviderKindView.oneDrive) {
      if (!onedriveEnabled) {
        throw const RemoteSubmitErrorView.oAuthDisabled(
          provider: OAuthProviderKindView.oneDrive,
        );
      }
      onedriveAuthRequests++;
      return _publishRemoteOutcome(
        await (onedriveReply?.call() ?? remoteOutcome(cancelled: true)),
      );
    }
    if (!dropboxEnabled) {
      throw const RemoteSubmitErrorView.oAuthDisabled(
        provider: OAuthProviderKindView.dropbox,
      );
    }
    dropboxAuthRequests++;
    return _publishRemoteOutcome(
      await (dropboxReply?.call() ?? remoteOutcome(cancelled: true)),
    );
  }

  @override
  RemoteErrorView crateApiRemoteRemoteErrorForUnavailable({
    required UnavailableReasonView reason,
  }) => switch (reason) {
    UnavailableReasonView.authExpired => RemoteErrorView.authExpired,
    UnavailableReasonView.networkUnavailable =>
      RemoteErrorView.networkUnavailable,
    UnavailableReasonView.notFound => RemoteErrorView.notFound,
    UnavailableReasonView.permissionDenied ||
    UnavailableReasonView.unreadable => RemoteErrorView.invalidResponse,
  };

  @override
  List<ConnectionSummaryView> crateApiRemoteListConnections() {
    connectionReads++;
    return connections.where((connection) {
      if (connection.kind == ConnectionKindView.dropbox && !dropboxEnabled) {
        return false;
      }
      if (connection.kind == ConnectionKindView.oneDrive && !onedriveEnabled) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  RemoteBrowseView? crateApiRemoteRemoteBrowse() => folder;

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteBrowseRemoteFolder({
    required String connectionId,
    required String folderPath,
  }) async {
    folderRequests.add((connectionId: connectionId, folderPath: folderPath));
    if (browseReplyRemote != null) {
      return _publishRemoteOutcome(
        await browseReplyRemote!(folderPath),
        isBrowse: true,
      );
    }
    final segments = folderPath.split('/').where((s) => s.isNotEmpty);
    var accum = '';
    final crumbs = <RemoteBreadcrumbView>[
      const RemoteBreadcrumbView(label: 'Synthetic', path: '/'),
    ];
    for (final segment in segments) {
      accum = '$accum/$segment';
      crumbs.add(RemoteBreadcrumbView(label: segment, path: accum));
    }
    folder = RemoteBrowseView(
      connectionId: connectionId,
      folderPath: folderPath,
      displayPath: folderPath,
      breadcrumbs: crumbs,
      entries: folderPath == '/'
          ? const [
              RemoteEntryView(
                path: '/团队',
                displayName: '团队',
                kind: RemoteEntryKindView.folder,
              ),
            ]
          : const [
              RemoteEntryView(
                path: '/团队/凭据',
                displayName: '凭据',
                kind: RemoteEntryKindView.folder,
              ),
              RemoteEntryView(
                path: '/团队/Synthetic.kdbx',
                displayName: 'Synthetic.kdbx',
                kind: RemoteEntryKindView.vault,
                fileId: 'file-synthetic-stable',
              ),
            ],
    );
    return _publishRemoteOutcome(
      remoteOutcome(remoteBrowseChanged: true),
      isBrowse: true,
    );
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteAddWebdavConnection({
    required String displayName,
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    additions.add((
      displayName: displayName,
      baseUrl: baseUrl,
      username: username,
    ));
    submittedSyntheticCredential = password == 'synthetic-credential';
    if (addReply != null) return _publishRemoteOutcome(await addReply!());
    const addedId = 'dav-added-synthetic';
    connections = [
      ...connections,
      ConnectionSummaryView(
        id: addedId,
        kind: ConnectionKindView.webDav,
        displayName: displayName,
        authExpired: false,
        lanHttp: crateApiRemoteIsLanHttpWebdavUrl(url: baseUrl) ? true : null,
      ),
    ];
    folder = const RemoteBrowseView(
      connectionId: addedId,
      folderPath: '/',
      displayPath: '/',
      breadcrumbs: [RemoteBreadcrumbView(label: 'Synthetic', path: '/')],
      entries: [
        RemoteEntryView(
          path: '/团队',
          displayName: '团队',
          kind: RemoteEntryKindView.folder,
        ),
      ],
    );
    return _publishRemoteOutcome(
      remoteOutcome(
        navigation: const RemoteSubmitNavigationView.browser(
          connectionId: addedId,
          browseFolder: '/',
        ),
        clearCredentials: true,
        connectionsChanged: true,
        remoteBrowseChanged: true,
      ),
    );
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteUpdateWebdavCredentials({
    required String connectionId,
    required String username,
    required String password,
    required bool fromBrowser,
    required String browseFolder,
    required bool modalReauthorize,
  }) async {
    updates.add((connectionId: connectionId, username: username));
    submittedSyntheticCredential = password == 'synthetic-credential';
    return _publishRemoteOutcome(
      await (updateReply?.call() ??
          remoteOutcome(
            navigation: modalReauthorize
                ? const RemoteSubmitNavigationView.close()
                : fromBrowser
                ? RemoteSubmitNavigationView.browser(
                    connectionId: connectionId,
                    browseFolder: browseFolder.isEmpty ? '/' : browseFolder,
                  )
                : const RemoteSubmitNavigationView.connections(),
            clearCredentials: true,
            connectionsChanged: true,
            needsAccessRefresh: modalReauthorize,
          )),
    );
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteReauthorizeOauthConnection({
    required OAuthProviderKindView provider,
    required String connectionId,
    required bool fromBrowser,
    required String browseFolder,
  }) async {
    reauthorizations.add(connectionId);
    reauthorizedProviders.add(provider);
    final handler = provider == OAuthProviderKindView.oneDrive
        ? (onedriveReply ?? dropboxReply)
        : dropboxReply;
    return _publishRemoteOutcome(
      await (handler?.call() ?? remoteOutcome(cancelled: true)),
    );
  }

  @override
  Future<DeleteConnectionOutcomeView> crateApiRemoteDeleteConnection({
    required String connectionId,
  }) async {
    deletions.add(connectionId);
    final res =
        await (deleteReply?.call() ??
            const DeleteConnectionOutcomeView.deleted());
    uiHub.bump(access: true);
    if (res case DeleteConnectionOutcomeView_Failed(:final error)) {
      uiHub.emitNotice(GlobalNoticeView.connectionFailed(error: error));
    }
    return res;
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteOpenRemoteVault({
    required String connectionId,
    required String path,
    String? fileId,
    BigInt? nowMs,
  }) async {
    opens.add((
      connectionId: connectionId,
      path: path,
      fileId: fileId,
      nowMs: nowMs ?? BigInt.zero,
    ));
    if (openReply != null) return _publishRemoteOutcome(await openReply!());
    recent = [
      remoteVault(
        sourceKind: connectionId == syntheticWebdav.id
            ? VaultSourceKindView.webDav
            : connectionId == syntheticOnedrive.id
            ? VaultSourceKindView.oneDrive
            : VaultSourceKindView.dropbox,
      ),
    ];
    startup = syntheticRemoteVault.id;
    return _publishRemoteOutcome(
      remoteOutcome(
        navigation: const RemoteSubmitNavigationView.close(),
        needsAccessRefresh: true,
      ),
    );
  }
}
