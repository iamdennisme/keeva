import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'shared/totp_preview_card.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

String webTotpErrorText(WebTotpBindErrorView error, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (error) {
    WebTotpBindErrorView.unsupported => l.webTotpErrorUnsupported,
    WebTotpBindErrorView.unavailable => l.webTotpErrorUnavailable,
    WebTotpBindErrorView.busy => l.webTotpErrorBusy,
    WebTotpBindErrorView.denied => l.webTotpErrorDenied,
    WebTotpBindErrorView.cancelled => l.webTotpErrorCancelled,
    WebTotpBindErrorView.timeout => l.webTotpErrorTimeout,
    WebTotpBindErrorView.readOnly => l.webTotpErrorReadOnly,
    WebTotpBindErrorView.draftActive => l.webTotpErrorDraftActive,
    WebTotpBindErrorView.saveBlocked => l.commonSaveBlockedReload,
    WebTotpBindErrorView.invalidUpload ||
    WebTotpBindErrorView.invalidImage ||
    WebTotpBindErrorView.unsupportedFormat => l.webTotpErrorInvalidImage,
    WebTotpBindErrorView.tooLarge => l.webTotpErrorTooLarge,
    WebTotpBindErrorView.noQrFound => l.webTotpErrorNoQrFound,
    WebTotpBindErrorView.notOtpAuth => l.webTotpErrorNotOtpAuth,
    WebTotpBindErrorView.unsupportedHotp => l.webTotpErrorUnsupportedHotp,
    WebTotpBindErrorView.multipleQrCodes => l.webTotpErrorMultipleQrCodes,
    WebTotpBindErrorView.invalidConfig => l.webTotpErrorInvalidConfig,
    WebTotpBindErrorView.saveFailed => l.webTotpErrorSaveFailed,
    WebTotpBindErrorView.readbackUncertain => l.webTotpErrorReadbackUncertain,
  };
}

String webTotpMatchText(WebTotpMatchLevelView level, {AppLocalizations? l10n}) {
  final l = _l10n(l10n);
  return switch (level) {
    WebTotpMatchLevelView.host => l.webTotpMatchHost,
    WebTotpMatchLevelView.site => l.webTotpMatchSite,
    WebTotpMatchLevelView.manual => l.webTotpMatchManual,
  };
}

class WebTotpNoteBox extends StatelessWidget {
  const WebTotpNoteBox({super.key, required this.text, required this.error});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => KNotice(
    tone: error ? KNoticeTone.error : KNoticeTone.warning,
    body: text,
  );
}

class WebTotpSourceCard extends StatelessWidget {
  const WebTotpSourceCard({super.key, required this.view});

  final WebTotpBindView view;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    Widget line(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        Text(value, style: ui.style(ui.type.body)),
      ],
    );
    return Container(
      key: const Key('workspace-web-totp-source'),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: kCornerDecoration(
        color: ui.colors.container,
        borderRadius: BorderRadius.circular(KRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.sm,
        children: [
          line(l.vaultInfoSourceLabel, view.topOrigin),
          if (view.crossSiteIframe)
            line(l.webTotpFrameOriginLabel, view.frameOrigin),
        ],
      ),
    );
  }
}

class WebTotpCountdownPreview extends StatelessWidget {
  const WebTotpCountdownPreview({
    super.key,
    required this.view,
    required this.countdown,
  });

  final WebTotpBindView view;
  final TotpCountdownController countdown;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: countdown,
    builder: (_, _, _) => TotpPreviewCard(
      keyPrefix: 'workspace-web-totp',
      issuer: view.issuer,
      account: view.account,
      digits: view.digits,
      period: view.period,
      code: view.currentCode,
      remainingMs: countdown.remainingMs,
    ),
  );
}

class WebTotpTargetSelector extends StatelessWidget {
  const WebTotpTargetSelector({
    super.key,
    required this.entries,
    required this.createNew,
    required this.targetId,
    required this.onSelectExisting,
    required this.onSelectNew,
    this.busy = false,
  });

  final List<WebTotpBindEntryView> entries;
  final bool createNew;
  final bool busy;
  final String? targetId;
  final ValueChanged<String> onSelectExisting;
  final VoidCallback onSelectNew;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        Text(
          entries.isEmpty
              ? l.webTotpNoMatchingEntries
              : l.webTotpChooseEntryToSave,
          style: ui.style(ui.type.fieldLabel),
        ),
        for (final entry in entries)
          KChoice(
            key: ValueKey('workspace-web-totp-target-${entry.entryId}'),
            label: entry.username.trim().isEmpty
                ? '${entry.title}\n${webTotpMatchText(entry.matchLevel, l10n: l)}'
                : '${entry.title}\n${entry.username} · ${webTotpMatchText(entry.matchLevel, l10n: l)}',
            selected: !createNew && targetId == entry.entryId,
            onPressed: busy ? null : () => onSelectExisting(entry.entryId),
          ),
        if (entries.isNotEmpty)
          KChoice(
            key: const Key('workspace-web-totp-target-new'),
            label: l.listNewEntry,
            selected: createNew,
            onPressed: busy ? null : onSelectNew,
          ),
      ],
    );
  }
}

class WebTotpTargetDetails extends StatelessWidget {
  const WebTotpTargetDetails({
    super.key,
    required this.view,
    required this.entry,
    required this.createNew,
    required this.busy,
    required this.overwrite,
    required this.crossSite,
    required this.titleController,
    required this.usernameController,
    required this.urlController,
    required this.onFieldChanged,
    required this.onOverwriteChanged,
    required this.onCrossSiteChanged,
  });

  final WebTotpBindView view;
  final WebTotpBindEntryView? entry;
  final bool createNew;
  final bool busy;
  final bool overwrite;
  final bool crossSite;
  final TextEditingController titleController;
  final TextEditingController usernameController;
  final TextEditingController urlController;
  final VoidCallback onFieldChanged;
  final ValueChanged<bool> onOverwriteChanged;
  final ValueChanged<bool> onCrossSiteChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final needsCross =
        (createNew && view.crossSiteIframe) ||
        (entry != null && entry!.requiresCrossSiteConfirm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        if (createNew) ...[
          KField(
            label: l.fieldTitle,
            fieldKey: const Key('workspace-web-totp-title'),
            controller: titleController,
            reserveValidationSpace: false,
            enabled: !busy,
            onChanged: (_) => onFieldChanged(),
          ),
          KField(
            label: l.fieldUsername,
            fieldKey: const Key('workspace-web-totp-username'),
            controller: usernameController,
            reserveValidationSpace: false,
            enabled: !busy,
            onChanged: (_) => onFieldChanged(),
          ),
          KField(
            label: l.fieldUrl,
            fieldKey: const Key('workspace-web-totp-url'),
            controller: urlController,
            reserveValidationSpace: false,
            enabled: false,
          ),
        ],
        if (entry != null && entry!.requiresOverwriteConfirm) ...[
          WebTotpNoteBox(text: l.webTotpOverwriteWarning, error: false),
          KCheckChoice(
            key: const Key('workspace-web-totp-overwrite-confirm'),
            label: l.webTotpOverwriteConfirm,
            value: overwrite,
            onChanged: busy ? null : onOverwriteChanged,
          ),
        ],
        if (needsCross) ...[
          WebTotpNoteBox(
            text: view.crossSiteIframe
                ? l.webTotpCrossSiteFrameWarning
                : l.webTotpMismatchWarning,
            error: false,
          ),
          KCheckChoice(
            key: const Key('workspace-web-totp-cross-site-confirm'),
            label: view.crossSiteIframe
                ? l.webTotpTrustSourceConfirm
                : l.webTotpBindEntryConfirm,
            value: crossSite,
            onChanged: busy ? null : onCrossSiteChanged,
          ),
        ],
      ],
    );
  }
}

class WebTotpStatusText extends StatelessWidget {
  const WebTotpStatusText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(text, style: ui.style(ui.type.body)),
    );
  }
}

class WebTotpSavingStatus extends StatelessWidget {
  const WebTotpSavingStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: KSpace.sm,
        children: [
          const KSpinner(key: Key('web-totp-bind-saving-spinner')),
          Expanded(
            child: Text(
              context.l10n.commonSavingEllipsis,
              style: ui.style(ui.type.body),
            ),
          ),
        ],
      ),
    );
  }
}
