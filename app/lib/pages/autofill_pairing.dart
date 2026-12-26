import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/autofill.dart';
import '../ui/ui.dart';

class PairingConfirmationPresenter {
  PairingConfirmationPresenter({
    required this._contextGetter,
    required this._canPresent,
    required this._readPending,
  });

  final BuildContext? Function() _contextGetter;
  final bool Function() _canPresent;
  final AutofillPairingView? Function() _readPending;

  AutofillPairingView? _pending;
  PopupRoute<bool>? _route;
  String? _displayedRequestId;
  bool _queued = false;
  bool _disposed = false;

  void refresh(AutofillPairingView? pending) {
    if (_disposed) return;
    _pending = pending;
    schedule();
  }

  void schedule() {
    if (_disposed || _queued || (_pending == null && _route == null)) return;
    _queued = true;
    // The main window can receive pairing requests while rendering is paused.
    scheduleMicrotask(() {
      _queued = false;
      if (_disposed) return;
      final context = _contextGetter();
      if (context != null && context.mounted) unawaited(_present());
    });
  }

  Future<void> _present() async {
    if (_disposed) return;
    final pending = _pending;
    final route = _route;
    if (route != null) {
      if (pending?.id != _displayedRequestId) {
        removeRouteSafely(route);
      }
      return;
    }
    if (pending == null || !_canPresent()) return;
    final context = _contextGetter();
    if (context == null || !context.mounted) return;
    final shortId = pending.id.length <= 8
        ? pending.id
        : pending.id.substring(0, 8);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final dialog = confirmationRoute<bool>(
      context,
      cancelled: false,
      builder: (close) => KConfirmation(
        title: l10n.autofillPairingTitle,
        subject: l10n.autofillPairingSubject(shortId),
        detail: l10n.autofillPairingDetail,
        cancel: l10n.commonDeny,
        onCancel: () => close(false),
        action: l10n.commonAllow,
        onAction: () => close(true),
      ),
    );
    _displayedRequestId = pending.id;
    _route = dialog;
    var failed = false;
    try {
      final choice = await Navigator.of(context).push(dialog);
      if (choice != null &&
          !_disposed &&
          (_contextGetter()?.mounted ?? false)) {
        try {
          await autofillDecidePairing(id: pending.id, approved: choice);
        } on Object {
          failed = true;
          final ctx = _contextGetter();
          if (!_disposed && ctx != null && ctx.mounted) {
            KStatusToast.show(
              ctx,
              (AppLocalizations.of(ctx) ??
                      lookupAppLocalizations(const Locale('en')))
                  .autofillPairingFailed,
              tone: KToastTone.error,
            );
          }
        }
      }
    } finally {
      if (identical(_route, dialog)) {
        _route = null;
        _displayedRequestId = null;
      }
      if (!_disposed && (_contextGetter()?.mounted ?? false)) {
        final next = _readPending();
        if (!failed || next?.id != pending.id) refresh(next);
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pending = null;
    final route = _route;
    _route = null;
    _displayedRequestId = null;
    scheduleSafeRouteRemoval(route);
  }
}
