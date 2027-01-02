import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/vault.dart' show UnavailableReasonView;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';
import 'access_feedback.dart';

class AccessRecoveryCard extends StatelessWidget {
  const AccessRecoveryCard({
    super.key,
    required this.target,
    required this.recovery,
    required this.busy,
    this.busyAction,
    required this.onOpenOther,
    required this.onIntent,
    this.onReauthorizeWebdav,
    this.onRecoveryAction,
  });

  final VaultSummary target;
  final AccessRecoveryView? recovery;
  final bool busy;
  final RecoveryActionKindView? busyAction;
  final VoidCallback onOpenOther;
  final ValueChanged<AccessIntent> onIntent;
  final ValueChanged<String>? onReauthorizeWebdav;
  final ValueChanged<RecoveryActionKindView>? onRecoveryAction;

  int? _busyActionIndex(List<RecoveryActionView> actions) {
    if (!busy || actions.isEmpty) return null;
    if (busyAction case final active?) {
      final match = actions.indexWhere((a) => a.kind == active);
      if (match >= 0) return match;
    }
    final primary = actions.indexWhere((a) => a.isPrimary);
    return primary >= 0 ? primary : 0;
  }

  @override
  Widget build(BuildContext context) {
    final reason = recovery?.reason ?? target.unavailableReason;
    final actions = recovery?.actions ?? const <RecoveryActionView>[];
    final busyIndex = _busyActionIndex(actions);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RecoveryReasonBanner(
          key: const Key('unavailable-reason'),
          reason: reason,
          target: target,
        ),
        if (actions.isNotEmpty) const SizedBox(height: KSpace.lg),
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: KSpace.md),
          _buildAction(context, actions[i], isBusy: busyIndex == i),
        ],
      ],
    );
  }

  Widget _buildAction(
    BuildContext context,
    RecoveryActionView action, {
    required bool isBusy,
  }) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final targetId = action.id ?? target.id;
    final (
      String label,
      Key key,
      Glyph? glyph,
      VoidCallback? onPressed,
    ) = switch (action.kind) {
      RecoveryActionKindView_PickOriginalFile() => (
        l10n.accessPickOriginalFile,
        const Key('reauthorize'),
        Glyph.folder,
        () => onIntent(
          AccessIntent(kind: AccessIntentKind.reauthorize, id: targetId),
        ),
      ),
      RecoveryActionKindView_Relocate() => (
        l10n.commonRelocate,
        const Key('relocate'),
        Glyph.folder,
        () => onIntent(
          AccessIntent(kind: AccessIntentKind.relocate, id: targetId),
        ),
      ),
      RecoveryActionKindView_ReauthorizeDropbox() ||
      RecoveryActionKindView_ReauthorizeOneDrive() => (
        l10n.commonReauthorize,
        const Key('reauthorize'),
        Glyph.globe,
        () => onIntent(
          AccessIntent(kind: AccessIntentKind.reauthorize, id: targetId),
        ),
      ),
      RecoveryActionKindView_ReauthorizeWebDav(:final connectionId) => (
        l10n.commonReauthorize,
        const Key('reauthorize'),
        Glyph.globe,
        onReauthorizeWebdav == null
            ? null
            : () => onReauthorizeWebdav!(connectionId),
      ),
      RecoveryActionKindView_Retry() => (
        l10n.commonRetry,
        const Key('retry'),
        null,
        () =>
            onIntent(AccessIntent(kind: AccessIntentKind.retry, id: targetId)),
      ),
      RecoveryActionKindView_OpenOfflineCache() => (
        l10n.commonOpenOfflineCache,
        const Key('offline-cache'),
        Glyph.eye,
        () => onIntent(
          AccessIntent(kind: AccessIntentKind.openOfflineCache, id: targetId),
        ),
      ),
      RecoveryActionKindView_ChooseAnother() => (
        l10n.accessChooseAnotherVault,
        const Key('reselect'),
        Glyph.folder,
        onOpenOther,
      ),
    };
    final VoidCallback? effectivePressed =
        !busy && action.enabled && onPressed != null
        ? () {
            onRecoveryAction?.call(action.kind);
            onPressed();
          }
        : null;
    return KButton(
      label,
      key: key,
      kind: action.isPrimary ? KButtonKind.primary : KButtonKind.tonal,
      glyph: glyph,
      layout: KButtonLayout.form,
      busy: isBusy,
      onPressed: effectivePressed,
    );
  }
}

class _RecoveryReasonBanner extends StatelessWidget {
  const _RecoveryReasonBanner({
    super.key,
    required this.reason,
    required this.target,
  });

  final UnavailableReasonView? reason;
  final VaultSummary target;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final copy = unavailableCopy(reason, l10n: l10n);
    final isPermission = reason == UnavailableReasonView.permissionDenied;
    final sourceLabel = target.sourceLabel?.trim();
    final heading =
        reason == UnavailableReasonView.authExpired &&
            sourceLabel != null &&
            sourceLabel.isNotEmpty
        ? l10n.accessUnavailableAuthExpiredSource(sourceLabel)
        : copy.heading;
    final showOriginalPath =
        reason == UnavailableReasonView.notFound ||
        reason == UnavailableReasonView.permissionDenied;
    final body = showOriginalPath && target.directory.trim().isNotEmpty
        ? l10n.accessUnavailableOriginalPath(
            copy.description,
            target.directory.trim(),
          )
        : copy.description;
    return KNotice(
      tone: isPermission ? KNoticeTone.warning : KNoticeTone.error,
      density: KNoticeDensity.hero,
      glyph: isPermission ? Glyph.lock : Glyph.error,
      title: heading,
      titleKey: const Key('unavailable-heading'),
      body: body,
    );
  }
}
