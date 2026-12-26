import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/core_labels.dart';
import 'shared/settings_feedback.dart';

({String title, String detail}) libraryCredentialConfirmCopy({
  required bool changingPassword,
  required LibraryKeyFilePolicy keyFilePolicy,
  required bool hasExistingKeyFile,
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  final willHaveKeyFile = switch (keyFilePolicy) {
    LibraryKeyFilePolicy.keep => hasExistingKeyFile,
    LibraryKeyFilePolicy.replace || LibraryKeyFilePolicy.generate => true,
    LibraryKeyFilePolicy.remove => false,
  };
  final backupNote =
      keyFilePolicy == LibraryKeyFilePolicy.replace ||
          keyFilePolicy == LibraryKeyFilePolicy.generate
      ? l.credentialsConfirmBackupNote
      : '';
  if (willHaveKeyFile) {
    final title = switch ((changingPassword, keyFilePolicy)) {
      (true, LibraryKeyFilePolicy.replace || LibraryKeyFilePolicy.generate) =>
        l.credentialsConfirmTitleBoth,
      (true, _) => l.credentialsConfirmTitlePassword,
      (false, LibraryKeyFilePolicy.replace || LibraryKeyFilePolicy.generate) =>
        hasExistingKeyFile
            ? l.credentialsConfirmTitleReplaceKey
            : l.credentialsConfirmTitleAddKey,
      (false, _) => l.credentialsConfirmTitleUpdateKey,
    };
    final base = changingPassword
        ? l.credentialsConfirmDetailBoth
        : l.credentialsConfirmDetailNewKey;
    return (title: title, detail: '$base$backupNote');
  }
  if (keyFilePolicy == LibraryKeyFilePolicy.remove) {
    final title = changingPassword
        ? l.credentialsConfirmTitlePasswordAndRemoveKey
        : l.credentialsConfirmTitleRemoveKey;
    final detail = changingPassword
        ? l.credentialsConfirmDetailPasswordOnly
        : l.credentialsConfirmDetailCurrentOnly;
    return (title: title, detail: detail);
  }
  return (
    title: l.credentialsConfirmTitlePassword,
    detail: l.credentialsConfirmDetailPasswordSimple,
  );
}

CredentialChangeView buildCredentialChange({
  required String currentPassword,
  required String newPassword,
  required String confirmation,
  required LibraryKeyFilePolicy keyFilePolicy,
  required BigInt? pickedReference,
}) => CredentialChangeView(
  currentPassword: currentPassword,
  newPassword: newPassword,
  confirmation: confirmation,
  keyFile: switch (keyFilePolicy) {
    LibraryKeyFilePolicy.keep => CredentialKeyFileChangeView.keep,
    LibraryKeyFilePolicy.remove => CredentialKeyFileChangeView.remove,
    LibraryKeyFilePolicy.replace ||
    LibraryKeyFilePolicy.generate => CredentialKeyFileChangeView.replace,
  },
  pickedReference: pickedReference,
);

typedef LibraryCredentialValidator = CredentialValidationErrorView? Function({
  required String currentPassword,
  required String newPassword,
  required String confirmation,
  required LibraryKeyFilePolicy keyFilePolicy,
  required BigInt? pickedReference,
});

typedef LibraryCredentialSubmitter = Future<CredentialSaveResult> Function({
  required String currentPassword,
  required String newPassword,
  required String confirmation,
  required LibraryKeyFilePolicy keyFilePolicy,
  required BigInt? pickedReference,
});

class LibraryCredentialsCallbacks {
  const LibraryCredentialsCallbacks({
    required this.onStateChanged,
    required this.onSaved,
    required this.onPickKeyFile,
    required this.onGenerateKeyFile,
    required this.onReleaseKeyFile,
    required this.onSubmit,
    required this.onVerify,
    this.onValidate,
  });

  final void Function({required bool busy, required String? issue})
  onStateChanged;
  final VoidCallback onSaved;
  final Future<LibraryKeyFile?> Function() onPickKeyFile, onGenerateKeyFile;
  final Future<void> Function(BigInt reference) onReleaseKeyFile;
  final LibraryCredentialValidator? onValidate;
  final LibraryCredentialSubmitter onSubmit;
  final Future<CredentialSaveResult> Function() onVerify;
}

LibraryCredentialsCallbacks buildLibraryCredentialsCallbacks({
  required void Function({required bool busy, required String? issue})
  onStateChanged,
  required VoidCallback onSaved,
  required Future<LibraryKeyFile?> Function() onPickKeyFile,
  required Future<LibraryKeyFile?> Function() onGenerateKeyFile,
  required Future<void> Function(BigInt reference) onReleaseKeyFile,
  required CredentialValidationErrorView? Function(CredentialChangeView change)
  validate,
  required Future<CredentialSaveResult> Function(CredentialChangeView change)
  submit,
  required Future<CredentialSaveResult> Function() verify,
}) => LibraryCredentialsCallbacks(
  onStateChanged: onStateChanged,
  onSaved: onSaved,
  onPickKeyFile: onPickKeyFile,
  onGenerateKeyFile: onGenerateKeyFile,
  onReleaseKeyFile: onReleaseKeyFile,
  onValidate:
      ({
        required currentPassword,
        required newPassword,
        required confirmation,
        required keyFilePolicy,
        required pickedReference,
      }) => validate(
        buildCredentialChange(
          currentPassword: currentPassword,
          newPassword: newPassword,
          confirmation: confirmation,
          keyFilePolicy: keyFilePolicy,
          pickedReference: pickedReference,
        ),
      ),
  onSubmit:
      ({
        required currentPassword,
        required newPassword,
        required confirmation,
        required keyFilePolicy,
        required pickedReference,
      }) => submit(
        buildCredentialChange(
          currentPassword: currentPassword,
          newPassword: newPassword,
          confirmation: confirmation,
          keyFilePolicy: keyFilePolicy,
          pickedReference: pickedReference,
        ),
      ),
  onVerify: verify,
);

class LibraryCredentialPasswordField extends StatelessWidget {
  const LibraryCredentialPasswordField({
    super.key,
    required this.label,
    required this.fieldKey,
    required this.controller,
    required this.editable,
    required this.visible,
    required this.onToggleVisibility,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.supporting,
    this.supportingGap = true,
    this.hint,
    this.error,
  });

  final String label;
  final String fieldKey;
  final TextEditingController controller;
  final bool editable;
  final bool visible;
  final VoidCallback onToggleVisibility;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final Widget? supporting;
  final bool supportingGap;
  final String? hint;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final caption = ui.type.caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: ui.style(
            ui.type.fieldLabel,
            color: ui.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: KSpace.settingsCredentialFieldGap),
        KInputSurface(
          key: Key(fieldKey),
          semanticLabel: label,
          hint: hint,
          error: error != null,
          controller: controller,
          focusNode: focusNode,
          enabled: editable,
          sensitive: true,
          obscure: !visible,
          trailing: KIconAction(
            key: Key('toggle-$fieldKey-visibility'),
            glyph: visible ? Glyph.eyeOff : Glyph.eye,
            label: visible
                ? context.l10n.commonHideField(label)
                : context.l10n.commonShowField(label),
            onPressed: editable ? onToggleVisibility : null,
          ),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
        if (error case final text?) ...[
          const SizedBox(height: KSpace.xs),
          Semantics(
            liveRegion: true,
            child: Text(text, style: ui.style(caption, color: ui.colors.error)),
          ),
        ],
        if (supporting != null) ...[
          if (supportingGap)
            const SizedBox(height: KSpace.settingsCredentialFieldGap),
          supporting!,
        ],
      ],
    );
  }
}

class LibraryCredentialKeyPolicyField extends StatelessWidget {
  const LibraryCredentialKeyPolicyField({
    super.key,
    required this.compact,
    required this.editable,
    required this.policy,
    required this.hasExistingKeyFile,
    required this.onChanged,
  });

  final bool compact;
  final bool editable;
  final LibraryKeyFilePolicy policy;
  final bool hasExistingKeyFile;
  final ValueChanged<LibraryKeyFilePolicy> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final options = {
      LibraryKeyFilePolicy.keep: l.commonKeepUnchanged,
      LibraryKeyFilePolicy.replace: hasExistingKeyFile
          ? l.credentialsPolicyReplaceExisting
          : l.credentialsPolicyChooseExisting,
      LibraryKeyFilePolicy.generate: l.credentialsPolicyGenerateNew,
      if (hasExistingKeyFile) LibraryKeyFilePolicy.remove: l.commonRemove,
    };
    final label = options[policy]!;
    return Column(
      key: const Key('library-credentials-key-policy'),
      crossAxisAlignment: compact
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      spacing: KSpace.settingsCredentialFieldGap,
      children: [
        Text(
          l.commonKeyFile,
          style: ui.style(
            ui.type.fieldLabel,
            color: ui.colors.onSurfaceVariant,
          ),
        ),
        KOptionMenu<LibraryKeyFilePolicy>(
          value: policy,
          options: options,
          onChanged: onChanged,
          openOnArrow: editable,
          sheetTitle: l.commonKeyFile,
          builder: (context, menu, focus) => KSelectionTrigger(
            label: label,
            semanticLabel: l.credentialsKeyFileA11y(label),
            style: KSelectionTriggerStyle.field,
            fullWidth: compact,
            open: menu.isOpen,
            muted: !editable,
            focusNode: focus,
            onPressed: editable ? (menu.isOpen ? menu.close : menu.open) : null,
          ),
        ),
      ],
    );
  }
}

class LibraryCredentialKeyFileField extends StatelessWidget {
  const LibraryCredentialKeyFileField({
    super.key,
    required this.policy,
    required this.editable,
    required this.picked,
    required this.existingKeyFileName,
    required this.focusNode,
    required this.onPickKeyFile,
  });

  final LibraryKeyFilePolicy policy;
  final bool editable;
  final LibraryKeyFile? picked;
  final String? existingKeyFileName;
  final FocusNode focusNode;
  final VoidCallback onPickKeyFile;

  static bool showsContent(
    LibraryKeyFilePolicy policy,
    String? existingKeyFileName,
    LibraryKeyFile? picked,
  ) =>
      ((policy == LibraryKeyFilePolicy.replace ||
              policy == LibraryKeyFilePolicy.generate) &&
          picked != null) ||
      (policy == LibraryKeyFilePolicy.keep && existingKeyFileName != null);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final generating = policy == LibraryKeyFilePolicy.generate;
    final needsKeyFile = policy == LibraryKeyFilePolicy.replace || generating;
    if (needsKeyFile) {
      if (picked == null) return const SizedBox.shrink();
      final pickedLabel = fallbackFileName(picked!.name, l10n: l);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.settingsCredentialGap,
        children: [
          KFileButton(
            key: generating
                ? const Key('library-credentials-generate-key-file')
                : const Key('library-credentials-key-file'),
            label: pickedLabel,
            actionLabel: generating
                ? l.credentialsRegenerateFile(pickedLabel)
                : l.credentialsReplaceFile(pickedLabel),
            identityGlyph: IdentityGlyph.keyFile,
            focusNode: focusNode,
            onPressed: editable ? onPickKeyFile : null,
          ),
          if (generating)
            KNotice(
              key: const Key('library-credentials-generate-note'),
              tone: KNoticeTone.info,
              body: l.credentialsGenerateNote,
            ),
        ],
      );
    }
    if (policy == LibraryKeyFilePolicy.keep && existingKeyFileName != null) {
      final existingLabel = fallbackFileName(existingKeyFileName, l10n: l);
      return KTooltip(
        message: existingLabel,
        excludeFromSemantics: true,
        child: KFileNameText(
          existingLabel,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class LibraryCredentialSubmitButton extends StatelessWidget {
  const LibraryCredentialSubmitButton({
    super.key,
    required this.compact,
    required this.verifying,
    required this.saving,
    required this.focusNode,
    required this.onPressed,
  });

  final bool compact;
  final bool verifying;
  final bool saving;
  final FocusNode focusNode;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox(
        width: compact ? double.infinity : null,
        child: KButton(
          verifying
              ? context.l10n.credentialsCheckSaveResult
              : context.l10n.credentialsSaveChanges,
          key: const Key('library-credentials-save'),
          kind: KButtonKind.primary,
          busy: saving,
          focusNode: focusNode,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
