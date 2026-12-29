import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';

enum CredentialTargetMode { updateExisting, createNew }

String credentialSaveErrorText(
  CredentialSaveErrorView error, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    CredentialSaveErrorView.unsupported => l.webCredentialErrUnsupported,
    CredentialSaveErrorView.unavailable => l.webCredentialErrUnavailable,
    CredentialSaveErrorView.busy => l.webCredentialErrBusy,
    CredentialSaveErrorView.denied => l.webCredentialErrDenied,
    CredentialSaveErrorView.cancelled => l.webCredentialErrCancelled,
    CredentialSaveErrorView.timeout => l.webCredentialErrTimeout,
    CredentialSaveErrorView.readOnly ||
    CredentialSaveErrorView.offlineCache => l.webCredentialErrReadOnly,
    CredentialSaveErrorView.draftActive => l.webCredentialErrDraftActive,
    CredentialSaveErrorView.saveBlocked => l.webCredentialErrSaveBlocked,
    CredentialSaveErrorView.invalidCredential => l.webCredentialErrInvalid,
    CredentialSaveErrorView.saveFailed => l.webCredentialErrSaveFailed,
    CredentialSaveErrorView.readbackUncertain =>
      l.webCredentialErrReadbackUncertain,
  };
}

String credentialMatchText(
  CredentialMatchLevelView level, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (level) {
    CredentialMatchLevelView.app => l.autofillMatchApp,
    CredentialMatchLevelView.host => l.autofillMatchHost,
    CredentialMatchLevelView.site => l.autofillMatchSite,
    CredentialMatchLevelView.manual => l.autofillMatchManual,
  };
}

String credentialCapturedKindText(
  CredentialCaptureKindView kind, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (kind) {
    CredentialCaptureKindView.login => l.webCredentialKindLogin,
    CredentialCaptureKindView.signup => l.webCredentialKindSignup,
    CredentialCaptureKindView.changePassword =>
      l.webCredentialKindChangePassword,
  };
}

class CredentialSourceCard extends StatelessWidget {
  const CredentialSourceCard({super.key, required this.view});

  final CredentialSaveView view;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final username = view.prefillUsername.trim();
    Widget line(String label, String value, {Key? valueKey}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        Text(value, key: valueKey, style: ui.style(ui.type.body)),
      ],
    );
    return Container(
      key: const Key('credential-save-source'),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: kCornerDecoration(
        color: ui.colors.container,
        borderRadius: BorderRadius.circular(KRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.sm,
        children: [
          Row(
            spacing: KSpace.sm,
            children: [
              Expanded(
                child: line(
                  l10n.webCredentialSourceLabel,
                  view.originLabel,
                  valueKey: const Key('credential-save-origin'),
                ),
              ),
              KStatusChip(
                key: const Key('credential-save-kind'),
                label: credentialCapturedKindText(
                  view.capturedKind,
                  l10n: l10n,
                ),
                tone: KStatusTone.neutral,
                pill: true,
              ),
            ],
          ),
          if (view.crossSiteIframe &&
              view.topOrigin.isNotEmpty &&
              view.topOrigin != view.originLabel)
            line(l10n.webCredentialTopOriginLabel, view.topOrigin),
          if (username.isNotEmpty)
            line(
              l10n.webCredentialUsernameLabel,
              username,
              valueKey: const Key('credential-save-captured-username'),
            ),
          line(
            l10n.webCredentialPasswordLabel,
            l10n.webCredentialPasswordMask(view.passwordLength),
            valueKey: const Key('credential-save-password-mask'),
          ),
        ],
      ),
    );
  }
}

class CredentialModeToggle extends StatelessWidget {
  const CredentialModeToggle({
    super.key,
    required this.createNew,
    required this.busy,
    required this.onChanged,
  });

  final bool createNew;
  final bool busy;
  final ValueChanged<CredentialTargetMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return KSegmentedChoice<CredentialTargetMode>(
      key: const Key('credential-save-mode-toggle'),
      options: {
        CredentialTargetMode.updateExisting: l10n.webCredentialModeExisting,
        CredentialTargetMode.createNew: l10n.webCredentialModeNew,
      },
      optionKeys: const {
        CredentialTargetMode.updateExisting: Key(
          'credential-save-mode-existing',
        ),
        CredentialTargetMode.createNew: Key('credential-save-mode-new'),
      },
      selected: createNew
          ? CredentialTargetMode.createNew
          : CredentialTargetMode.updateExisting,
      onSelected: busy ? null : onChanged,
    );
  }
}

class CredentialEntrySelector extends StatelessWidget {
  const CredentialEntrySelector({
    super.key,
    required this.entries,
    required this.targetId,
    required this.busy,
    required this.onSelectExisting,
  });

  final List<CredentialSaveEntryView> entries;
  final String? targetId;
  final bool busy;
  final ValueChanged<String> onSelectExisting;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        Text(
          l10n.webCredentialSelectTarget,
          style: ui.style(ui.type.fieldLabel),
        ),
        for (final entry in entries)
          KChoice(
            key: ValueKey('credential-save-target-${entry.entryId}'),
            label: _entryLabel(l10n, entry),
            selected: targetId == entry.entryId,
            onPressed: busy ? null : () => onSelectExisting(entry.entryId),
          ),
      ],
    );
  }

  String _entryLabel(AppLocalizations l10n, CredentialSaveEntryView entry) {
    final details = [
      if (entry.username.trim().isNotEmpty) entry.username.trim(),
      credentialMatchText(entry.matchLevel, l10n: l10n),
      if (entry.matchedCurrentPassword) l10n.credentialMatchedCurrentPassword,
      if (entry.sameUsername) l10n.webCredentialSameAccount,
    ].join(' · ');
    return '${entry.title}\n$details';
  }
}

class CredentialNewLoginFields extends StatelessWidget {
  const CredentialNewLoginFields({
    super.key,
    required this.busy,
    required this.titleController,
    required this.usernameController,
    required this.urlController,
    required this.onFieldChanged,
  });

  final bool busy;
  final TextEditingController titleController;
  final TextEditingController usernameController;
  final TextEditingController urlController;
  final VoidCallback onFieldChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        KField(
          label: l10n.webCredentialTitleLabel,
          fieldKey: const Key('credential-save-title'),
          controller: titleController,
          reserveValidationSpace: false,
          enabled: !busy,
          onChanged: (_) => onFieldChanged(),
        ),
        KField(
          label: l10n.webCredentialUsernameLabel,
          fieldKey: const Key('credential-save-username'),
          controller: usernameController,
          reserveValidationSpace: false,
          enabled: !busy,
          onChanged: (_) => onFieldChanged(),
        ),
        KField(
          label: l10n.webCredentialUrlLabel,
          fieldKey: const Key('credential-save-url'),
          controller: urlController,
          reserveValidationSpace: false,
          enabled: !busy,
          onChanged: (_) => onFieldChanged(),
        ),
      ],
    );
  }
}

class CredentialCrossSiteConfirm extends StatelessWidget {
  const CredentialCrossSiteConfirm({
    super.key,
    required this.crossSiteIframe,
    required this.value,
    required this.busy,
    required this.onChanged,
  });

  final bool crossSiteIframe;
  final bool value;
  final bool busy;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        if (!crossSiteIframe)
          KNotice(
            key: const Key('credential-save-target-cross-site-notice'),
            tone: KNoticeTone.warning,
            body: l10n.webCredentialTargetMismatchNotice,
          ),
        KCheckChoice(
          key: const Key('credential-save-cross-site-confirm'),
          label: l10n.webCredentialCrossSiteConfirm,
          value: value,
          onChanged: busy ? null : onChanged,
        ),
      ],
    );
  }
}

class CredentialStatusText extends StatelessWidget {
  const CredentialStatusText(this.text, {super.key});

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

class CredentialSavingStatus extends StatelessWidget {
  const CredentialSavingStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: KSpace.sm,
        children: [
          const KSpinner(key: Key('credential-save-saving-spinner')),
          Expanded(
            child: Text(
              context.l10n.webCredentialSaving,
              style: ui.style(ui.type.body),
            ),
          ),
        ],
      ),
    );
  }
}
