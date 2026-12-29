import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import 'access_feedback.dart';

class RemoteFolderPick {
  const RemoteFolderPick({
    required this.connection,
    required this.folderPath,
    String? displayPath,
  }) : displayPath = displayPath ?? folderPath;
  final ConnectionSummaryView connection;
  final String folderPath;
  final String displayPath;
}

enum RemotePage { connections, webdav, browser }

enum RemoteBusyKind {
  connectDropbox,
  reauthorizeDropbox,
  connectOnedrive,
  reauthorizeOnedrive,
  submitWebdav,
  reauthorizeWebdav,
  browse,
  openVault,
  recover,
}

class RemoteActionOutcome {
  const RemoteActionOutcome({
    this.closed = false,
    this.clearCredentials = false,
    this.dropboxDisabled = false,
    this.onedriveDisabled = false,
    this.storageAdded = false,
    this.toastMessage,
    this.toastIsError = true,
  });

  final bool closed;
  final bool clearCredentials;
  final bool dropboxDisabled;
  final bool onedriveDisabled;
  final bool storageAdded;
  final String? toastMessage;
  final bool toastIsError;
}

typedef RemoteBrowseRefresh = ({
  ConnectionSummaryView connection,
  String folderPath,
});

({
  RemoteErrorView? error,
  bool dropboxDisabled,
  bool onedriveDisabled,
  String? toastMessage,
  bool toastIsError,
})
mapRemoteSubmitError(
  RemoteSubmitErrorView submitError, {
  required AccessView access,
  required RemotePage page,
  required bool Function(RemoteErrorView error) isPersistentBrowserError,
}) {
  String? transientToast(RemoteErrorView error) {
    if (page == RemotePage.browser && !isPersistentBrowserError(error)) {
      return remoteErrorText(error);
    }
    return null;
  }

  switch (submitError) {
    case RemoteSubmitErrorView_OAuthDisabled(:final provider):
      return (
        error: null,
        dropboxDisabled: provider == OAuthProviderKindView.dropbox,
        onedriveDisabled: provider == OAuthProviderKindView.oneDrive,
        toastMessage: null,
        toastIsError: true,
      );
    case RemoteSubmitErrorView_Remote(:final error):
      final toast = transientToast(error);
      return (
        error: toast == null ? error : null,
        dropboxDisabled: false,
        onedriveDisabled: false,
        toastMessage: toast,
        toastIsError: true,
      );
    case RemoteSubmitErrorView_AccessIssue(
      :final issue,
      :final unavailableReason,
    ):
      final text = accessToastText(
        issue,
        biometricName(access.biometric),
        unavailableReason: unavailableReason,
      );
      if (text != null) {
        return (
          error: null,
          dropboxDisabled: false,
          onedriveDisabled: false,
          toastMessage: text,
          toastIsError: true,
        );
      }
      if (unavailableReason != null) {
        final mapped = remoteErrorForUnavailable(reason: unavailableReason);
        final toast = transientToast(mapped);
        return (
          error: toast == null ? mapped : null,
          dropboxDisabled: false,
          onedriveDisabled: false,
          toastMessage: toast,
          toastIsError: true,
        );
      }
      return (
        error: null,
        dropboxDisabled: false,
        onedriveDisabled: false,
        toastMessage: null,
        toastIsError: true,
      );
  }
}
