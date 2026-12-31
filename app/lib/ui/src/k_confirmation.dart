import 'dart:async' show Completer;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../theme/theme.dart';
import '../glyphs.dart';
import 'k_action.dart';
import 'k_chrome.dart';
import 'k_context.dart';
import 'k_modal_route.dart';
import 'k_surface.dart';
import 'k_toast.dart';

/// Calls that must revoke a pending confirmation keep this route handle.
KModalRoute<T> confirmationRoute<T>(
  BuildContext context, {
  required T cancelled,
  required Widget Function(ValueChanged<T> close) builder,
  bool barrierDismissible = false,
  String? barrierLabel,
  bool sheetTransition = false,
}) => KModalRoute<T>(
  context: context,
  dismissResult: cancelled,
  barrierDismissible: barrierDismissible,
  barrierLabel: barrierLabel,
  sheetTransition: sheetTransition,
  builder: (context) {
    var closed = false;
    void close(T result) {
      if (closed) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      closed = true;
      Navigator.of(context).pop(result);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(cancelled),
      },
      child: builder(close),
    );
  },
);

/// Dismisses the confirmation when its owning page or session is disposed.
class KConfirmationController {
  PopupRoute<bool>? _route;
  Completer<bool>? _cancel;

  Future<bool> ask(
    BuildContext context, {
    required String title,
    String? subject,
    String? detail,
    Widget? content,
    required String action,
    String? cancel,
    bool danger = false,
    Glyph? glyph,
  }) async {
    if (_route != null) return false;
    KStatusToast.dismiss(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final navigator = Navigator.of(context);
    final cancelled = Completer<bool>();
    final route = confirmationRoute<bool>(
      context,
      cancelled: false,
      builder: (close) => KConfirmation(
        title: title,
        subject: subject,
        detail: detail,
        content: content,
        cancel: cancel ?? l10n.commonCancel,
        action: action,
        danger: danger,
        glyph: glyph,
        onCancel: () => close(false),
        onAction: () => close(true),
      ),
    );
    _route = route;
    _cancel = cancelled;
    try {
      return await Future.any<bool>([
        navigator.push(route).then((value) => value ?? false),
        cancelled.future,
      ]);
    } finally {
      if (identical(_route, route)) _route = null;
      if (identical(_cancel, cancelled)) _cancel = null;
    }
  }

  /// Immediately dismisses any active confirmation route and clears state.
  void dismiss() {
    final route = _route;
    final cancelled = _cancel;
    _route = null;
    _cancel = null;
    if (cancelled != null && !cancelled.isCompleted) {
      cancelled.complete(false);
    }
    removeRouteSafely(route);
  }

  void dispose() {
    final route = _route;
    final cancelled = _cancel;
    _route = null;
    _cancel = null;
    if (cancelled != null && !cancelled.isCompleted) {
      cancelled.complete(false);
    }
    scheduleSafeRouteRemoval(route);
  }
}

const _confirmLabelFitCacheLimit = 64;
final _confirmLabelFitCache =
    <(String, TextStyle, double, TextScaler, TextDirection), bool>{};

bool _confirmationLabelFits(
  String text,
  TextStyle labelStyle,
  double labelBudget,
  TextScaler textScaler,
  TextDirection direction,
) {
  final key = (text, labelStyle, labelBudget, textScaler, direction);
  final cached = _confirmLabelFitCache.remove(key);
  if (cached != null) {
    _confirmLabelFitCache[key] = cached;
    return cached;
  }
  final painter = TextPainter(
    text: TextSpan(text: text, style: labelStyle),
    textDirection: direction,
    textScaler: textScaler,
    maxLines: 1,
  )..layout(maxWidth: labelBudget);
  final ok = !painter.didExceedMaxLines;
  painter.dispose();
  if (_confirmLabelFitCache.length >= _confirmLabelFitCacheLimit) {
    _confirmLabelFitCache.remove(_confirmLabelFitCache.keys.first);
  }
  return _confirmLabelFitCache[key] = ok;
}

/// Responsive two-button confirmation footer using cached single-line fit checks.
Widget buildCompactConfirmationActions({
  required KUi ui,
  required String cancelLabel,
  required Widget cancelButton,
  required String actionLabel,
  required Widget actionButton,
}) => LayoutBuilder(
  builder: (context, constraints) {
    final slotWidth = (constraints.maxWidth - KSpace.sm) / 2;
    final labelBudget = slotWidth - 2 * KSpace.lg;
    final labelStyle = ui.style(ui.type.confirmAction);
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    bool fits(String text) => _confirmationLabelFits(
      text,
      labelStyle,
      labelBudget,
      textScaler,
      direction,
    );

    if (labelBudget > 0 && fits(cancelLabel) && fits(actionLabel)) {
      return Row(
        spacing: KSpace.sm,
        children: [
          Expanded(child: cancelButton),
          Expanded(child: actionButton),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KConfirm.stackGap,
      children: [actionButton, cancelButton],
    );
  },
);

/// Confirmation content can also be contained within a session-bound page.
class KConfirmation extends StatelessWidget {
  const KConfirmation({
    super.key,
    required this.title,
    required this.action,
    required this.onAction,
    this.cancel,
    this.onCancel,
    this.subject,
    this.detail,
    this.content,
    this.danger = false,
    this.busy = false,
    this.glyph,
    this.alternative,
    this.error,
    this.cancelKey,
    this.actionKey,
  }) : assert(cancel == null || onCancel != null);

  final String title, action;
  final String? cancel, subject, detail;
  final Widget? content;
  final String? error;
  final Key? cancelKey, actionKey;
  final bool danger, busy;
  final Glyph? glyph;
  final VoidCallback? onCancel, onAction;
  final ({String label, VoidCallback onPressed})? alternative;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final triple = alternative != null;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final inset = compact
        ? KControlMetrics.touch.pageInset
        : KControlMetrics.pointer.pageInset;
    final effectiveCancel = onCancel == null
        ? null
        : (cancel ?? l10n.commonCancel);
    final cancelButton = switch (effectiveCancel) {
      final label? => KButton(
        label,
        key: cancelKey,
        kind: KButtonKind.neutral,
        layout: KButtonLayout.confirmation,
        autofocus: true,
        onPressed: busy ? null : onCancel,
      ),
      null => null,
    };
    final discardButton = switch (alternative) {
      final choice? => KButton(
        choice.label,
        kind: KButtonKind.danger,
        layout: KButtonLayout.confirmation,
        onPressed: busy ? null : choice.onPressed,
      ),
      null => null,
    };
    final actionButton = KButton(
      action,
      key: actionKey,
      autofocus: effectiveCancel == null,
      kind: danger ? KButtonKind.destructive : KButtonKind.primary,
      layout: KButtonLayout.confirmation,
      busy: busy,
      onPressed: busy ? null : onAction,
    );
    final dialogMaxWidth = compact
        ? KConfirm.compactMax
        : triple
        ? KLayout.dialogMax
        : KConfirm.desktopMax;
    final badgeFill = danger
        ? ui.colors.errorContainer
        : ui.colors.primaryContainer;
    final badgeInk = danger ? ui.colors.error : ui.colors.primary;
    final badgeGlyph = glyph ?? (danger ? Glyph.error : Glyph.info);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      insetPadding:
          KWindowChrome.paddingOf(context) +
          EdgeInsets.all(compact ? KSpace.xl : KSpace.lg),
      constraints: BoxConstraints(maxWidth: dialogMaxWidth),
      child: KGlassSurface(
        kind: KGlassKind.dialog,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(inset),
          child: triple
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: ui.style(KTypeTokens.dialogTitle)),
                    if (subject case final subject?) ...[
                      const SizedBox(height: KSpace.sm),
                      Text(
                        subject,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(KTypeTokens.confirmSubject),
                      ),
                    ],
                    if (detail case final message?) ...[
                      const SizedBox(height: KSpace.md),
                      Text(
                        message,
                        style: ui.style(
                          KTypeTokens.entrySubtitle,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (content case final extra?) ...[
                      const SizedBox(height: KSpace.md),
                      extra,
                    ],
                    if (error case final message?) ...[
                      const SizedBox(height: KSpace.md),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: ui.style(
                            KTypeTokens.entrySubtitle,
                            color: ui.colors.error,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: compact ? KSpace.lg : KSpace.xl),
                    if (compact)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: KConfirm.stackGap,
                        children: [actionButton, ?discardButton, ?cancelButton],
                      )
                    else
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        spacing: KSpace.sm,
                        overflowAlignment: OverflowBarAlignment.end,
                        overflowSpacing: KConfirm.stackGap,
                        children: [
                          ?cancelButton,
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: KSpace.sm,
                            runSpacing: KConfirm.stackGap,
                            children: [?discardButton, actionButton],
                          ),
                        ],
                      ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: SizedBox.square(
                        dimension: KConfirm.badge,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: badgeFill,
                          ),
                          child: Center(
                            child: GlyphIcon(
                              badgeGlyph,
                              size: KIconSize.md,
                              color: badgeInk,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: KSpace.md),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(KTypeTokens.workspaceHeading),
                    ),
                    if (subject case final subject?) ...[
                      const SizedBox(height: KSpace.xs),
                      Text(
                        subject,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(
                          KTypeTokens.confirmSubject,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (detail case final message?) ...[
                      const SizedBox(height: KSpace.sm),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: ui.style(
                          ui.type.caption,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (content case final extra?) ...[
                      const SizedBox(height: KSpace.md),
                      extra,
                    ],
                    if (error case final message?) ...[
                      const SizedBox(height: KSpace.sm),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          textAlign: TextAlign.center,
                          style: ui.style(
                            ui.type.caption,
                            color: ui.colors.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: KSpace.lg),
                    if (cancelButton != null)
                      buildCompactConfirmationActions(
                        ui: ui,
                        cancelLabel: effectiveCancel!,
                        cancelButton: cancelButton,
                        actionLabel: action,
                        actionButton: actionButton,
                      )
                    else
                      actionButton,
                  ],
                ),
        ),
      ),
    );
  }
}
