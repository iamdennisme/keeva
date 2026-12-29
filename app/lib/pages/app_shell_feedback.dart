import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/ui.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'password_generator.dart';

class ShellRouteTracker extends NavigatorObserver {
  final _overlays = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _overlays.add(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute == null) return;
    final index = _overlays.indexOf(oldRoute);
    if (index < 0) return;
    if (newRoute == null) {
      _overlays.removeAt(index);
    } else {
      _overlays[index] = newRoute;
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _overlays.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _overlays.remove(route);

  void dismissOverlays() {
    for (final route in _overlays.reversed.toList(growable: false)) {
      removeRouteSafely(route);
    }
  }
}

List<Widget> buildShellGeneratorOverlay({
  required BuildContext context,
  required EffectHost host,
  required VoidCallback onClose,
}) {
  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));
  return [
    KModalScrim(semanticsLabel: l10n.shellGeneratorClose, onDismiss: onClose),
    CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: PasswordGeneratorPanel.standalone(
        host: host,
        compact: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
        onClose: onClose,
      ),
    ),
  ];
}

void showShellNoticeToast(
  BuildContext context,
  GlobalNoticeView notice, {
  required bool remoteTaskOpen,
  required bool showCopyToast,
  bool showingRecovery = false,
}) {
  final l10n =
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));
  switch (notice) {
    case GlobalNoticeView_ClipboardCopied(
      :final source,
      :final field,
      :final clearAfterMs,
    ):
      if (showCopyToast) {
        KStatusToast.show(
          context,
          clipboardCopyText(source, field, l10n: l10n),
          tone: KToastTone.success,
          clearAfter: Duration(milliseconds: clearAfterMs.toInt()),
        );
      }
    case GlobalNoticeView_ClipboardCopyFailed():
      KStatusToast.show(context, l10n.shellCopyFailed, tone: KToastTone.error);
    case GlobalNoticeView_AttachmentExported():
      KStatusToast.show(
        context,
        l10n.shellAttachmentSaved,
        tone: KToastTone.success,
      );
    case GlobalNoticeView_AttachmentExportFailed(:final error):
      final message = switch (error) {
        FileErrorView.alreadyExists => l10n.accessErrorAlreadyExists,
        FileErrorView.unsupported => l10n.accessErrorUnsupported,
        FileErrorView.permissionDenied => l10n.shellAttachmentPermissionDenied,
        FileErrorView.notFound => l10n.shellAttachmentNotFound,
        FileErrorView.tooLarge => l10n.shellAttachmentTooLarge,
        _ => l10n.shellAttachmentSaveFailed,
      };
      KStatusToast.show(context, message, tone: KToastTone.error);
    case GlobalNoticeView_WebsiteOpenFailed():
      KStatusToast.show(
        context,
        l10n.shellWebsiteOpenFailed,
        tone: KToastTone.error,
      );
    case GlobalNoticeView_ClipboardCleared():
      KStatusToast.show(
        context,
        l10n.shellClipboardCleared,
        tone: KToastTone.success,
      );
    case GlobalNoticeView_RecentSaveFailed():
      KStatusToast.show(
        context,
        l10n.shellRecentSaveFailed,
        tone: KToastTone.error,
      );
    case GlobalNoticeView_ConnectionFailed(:final error):
      final redundantWithRecovery =
          showingRecovery &&
          (error == RemoteErrorView.networkUnavailable ||
              error == RemoteErrorView.authExpired);
      if (!remoteTaskOpen && !redundantWithRecovery) {
        showToast(
          context,
          remoteErrorText(error, l10n: l10n),
          tone: KToastTone.error,
        );
      }
    case GlobalNoticeView_RemoteBrowseFailed(:final error):
      if (!remoteTaskOpen &&
          error != RemoteErrorView.authExpired &&
          error != RemoteErrorView.networkUnavailable) {
        showToast(
          context,
          remoteErrorText(error, l10n: l10n),
          tone: KToastTone.error,
        );
      }
    case GlobalNoticeView_BackupCompleted():
      showToast(
        context,
        l10n.vaultBackupSuccessToast,
        tone: KToastTone.success,
      );
    case GlobalNoticeView_BackupFailed(:final reason):
      showToast(
        context,
        l10n.vaultBackupFailedToast(backupFailureText(reason, l10n: l10n)),
        tone: KToastTone.error,
      );
    case GlobalNoticeView_Locked() ||
        GlobalNoticeView_CloseSaveSettled() ||
        GlobalNoticeView_VaultEntriesUpdated():
      break;
  }
}
