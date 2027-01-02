import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_draft.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/attachment_labels.dart';
import 'shared/core_labels.dart';
import 'shared/entry_visuals.dart';

export 'workspace_draft_pickers.dart';

AppLocalizations _l10n(AppLocalizations? l10n) =>
    l10n ?? lookupAppLocalizations(const Locale('zh'));

String orderedDraftFieldLabel(
  DraftView draft,
  String name, {
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  final item = draft.orderedFields.where((f) => f.name == name).firstOrNull;
  if (item == null) return name;
  return item.templateFieldKind != null
      ? templateFieldLabel(item.templateFieldKind!, l10n: l)
      : entryFieldLabel(item.role, name, l10n: l);
}

KConfirmation buildDraftDiscardDialog({
  required VoidCallback onCancel,
  required VoidCallback onDiscard,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    title: l.draftDiscardTitle,
    detail: l.draftDiscardDetail,
    cancel: l.commonKeepEditing,
    action: l.draftDiscardAction,
    danger: false,
    onCancel: onCancel,
    onAction: onDiscard,
  );
}

KConfirmation buildAttachmentReplaceDialog(
  DraftAttachmentStatusView_ConfirmReplacement decision, {
  required VoidCallback onCancel,
  required VoidCallback onReplace,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    title: l.draftReplaceAttachmentTitle,
    detail: l.draftReplaceAttachmentDetail(decision.name),
    cancel: l.commonCancel,
    action: l.draftReplaceAttachmentAction,
    danger: true,
    onCancel: onCancel,
    onAction: onReplace,
  );
}

KConfirmation buildTemplateConfirmDialog({
  required DraftView draft,
  required String templateLabel,
  required List<String> names,
  required VoidCallback onCancel,
  required VoidCallback onConfirm,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    title: l.draftChangeTemplateTitle,
    detail: l.draftChangeTemplateDetail(
      templateLabel,
      names
          .map((n) => orderedDraftFieldLabel(draft, n, l10n: l))
          .join(l.draftTagSeparator),
    ),
    cancel: l.commonCancel,
    action: l.draftChangeTemplateAction,
    danger: true,
    onCancel: onCancel,
    onAction: onConfirm,
  );
}

KConfirmation buildRemovePasskeyDialog({
  required String rpId,
  required VoidCallback onCancel,
  required VoidCallback onRemove,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    key: const Key('workspace-draft-remove-passkey-dialog'),
    title: l.draftRemovePasskeyTitle,
    detail: l.draftRemovePasskeyDetail,
    cancel: l.commonCancel,
    action: l.commonRemove,
    danger: true,
    onCancel: onCancel,
    onAction: onRemove,
  );
}

KConfirmation buildRemoveTotpDialog({
  required VoidCallback onCancel,
  required VoidCallback onRemove,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    key: const Key('workspace-draft-remove-totp-dialog'),
    title: l.draftRemoveTotpTitle,
    detail: l.draftRemoveTotpDetail,
    cancel: l.commonCancel,
    action: l.commonRemove,
    danger: true,
    onCancel: onCancel,
    onAction: onRemove,
  );
}

KConfirmation buildRemoveAttachmentDialog({
  required String name,
  required VoidCallback onCancel,
  required VoidCallback onRemove,
  AppLocalizations? l10n,
}) {
  final l = _l10n(l10n);
  return KConfirmation(
    key: const Key('workspace-draft-remove-attachment-dialog'),
    title: l.draftRemoveAttachmentTitle,
    detail: l.draftRemoveAttachmentDetail(name),
    cancel: l.commonCancel,
    action: l.commonRemove,
    danger: true,
    onCancel: onCancel,
    onAction: onRemove,
  );
}

class DraftRemovedFieldRow extends StatelessWidget {
  const DraftRemovedFieldRow({
    super.key,
    required this.field,
    required this.busy,
    this.restoreFocus,
    required this.onRestore,
  });

  final DraftOrderedFieldView field;
  final bool busy;
  final FocusNode? restoreFocus;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final label = field.templateFieldKind != null
        ? templateFieldLabel(field.templateFieldKind!, l10n: l)
        : entryFieldLabel(field.role, field.name, l10n: l);
    return Padding(
      key: Key('draft-removed-${field.name}'),
      padding: EdgeInsets.symmetric(vertical: workspaceFieldRowInset(context)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: KSpace.lg,
        children: [
          entryFieldBadge(ui, field.role, protected: field.isProtected),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.xs,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(
                    ui.type.fieldLabel,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  l.draftFieldRemoved,
                  style: ui.style(
                    ui.type.caption,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          KButton(
            l.commonRestore,
            key: Key('draft-restore-${field.name}'),
            kind: KButtonKind.secondary,
            capsule: true,
            layout: KButtonLayout.compact,
            focusNode: restoreFocus,
            onPressed: busy ? null : onRestore,
          ),
        ],
      ),
    );
  }
}

class DraftDetailsPanel extends StatelessWidget {
  const DraftDetailsPanel({
    super.key,
    required this.draft,
    required this.compact,
    required this.busy,
    required this.addingAttachment,
    required this.hasPendingAttachmentDecision,
    required this.tagFocus,
    required this.totpFocus,
    required this.attachmentFocus,
    required this.onPickTags,
    required this.onSetupTotp,
    required this.onRemoveTotp,
    this.onRemovePasskey,
    required this.onPickAttachment,
    required this.onRemoveAttachment,
  });

  final DraftView draft;
  final bool compact;
  final bool busy;
  final bool addingAttachment;
  final bool hasPendingAttachmentDecision;
  final FocusNode tagFocus;
  final FocusNode totpFocus;
  final FocusNode attachmentFocus;
  final VoidCallback onPickTags;
  final VoidCallback onSetupTotp;
  final VoidCallback onRemoveTotp;
  final VoidCallback? onRemovePasskey;
  final VoidCallback onPickAttachment;
  final ValueChanged<String> onRemoveAttachment;

  Widget _buildPasskeyRow(AppLocalizations l, KColors c) {
    final passkey = draft.passkey!;
    final detail = passkey.username.isNotEmpty
        ? '${passkey.rpId} · ${passkey.username}'
        : passkey.rpId;
    return DraftRelatedRow(
      title: l.commonPasskey,
      icon: GlyphIcon(Glyph.fingerprint, size: KIconSize.md, color: c.onTealC),
      detail: detail,
      fill: c.tealC,
      ink: c.onTealC,
      trailing: [
        if (onRemovePasskey != null)
          KIconAction(
            key: const Key('workspace-draft-remove-passkey'),
            glyph: Glyph.removeItem,
            style: KIconActionStyle.round,
            label: l.draftRemovePasskeyA11y,
            onPressed: busy ? null : onRemovePasskey,
          ),
      ],
    );
  }

  Widget _buildTotpRow(AppLocalizations l, KColors c) => DraftRelatedRow(
    title: l.accessClipboardTotp,
    icon: const IdentityGlyphIcon(IdentityGlyph.timer),
    detail: draft.hasTotp ? l.commonAlreadySet : l.commonNotSet,
    hasValue: draft.hasTotp,
    fill: c.tealC,
    ink: c.onTealC,
    trailing: [
      if (draft.hasTotp)
        KIconAction(
          glyph: Glyph.removeItem,
          style: KIconActionStyle.round,
          label: l.draftRemoveTotpA11y,
          onPressed: busy ? null : onRemoveTotp,
        ),
      KButton(
        draft.hasTotp ? l.draftChangeTemplateAction : l.draftSetTotp,
        key: const Key('workspace-draft-totp'),
        focusNode: totpFocus,
        kind: KButtonKind.secondary,
        capsule: true,
        layout: KButtonLayout.compact,
        onPressed: busy ? null : onSetupTotp,
      ),
    ],
  );

  Widget _buildAttachmentHeadingRow(AppLocalizations l, KColors c) =>
      DraftRelatedRow(
        title: l.commonAttachments,
        icon: const IdentityGlyphIcon(IdentityGlyph.paperclip),
        fill: c.orangeC,
        ink: c.onOrangeC,
        detail: draft.attachments.isEmpty
            ? l.draftNoAttachments
            : l.draftAttachmentCount(draft.attachments.length),
        hasValue: draft.attachments.isNotEmpty,
        trailing: [
          KButton(
            l.commonAdd,
            key: const Key('workspace-draft-add-attachment'),
            focusNode: attachmentFocus,
            kind: KButtonKind.secondary,
            capsule: true,
            layout: KButtonLayout.compact,
            busy: addingAttachment && !hasPendingAttachmentDecision,
            onPressed: busy ? null : onPickAttachment,
          ),
        ],
      );

  Widget _buildAttachmentSection(
    BuildContext context,
    AppLocalizations l,
    KUi ui,
    KColors c,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _buildAttachmentHeadingRow(l, c),
      for (final file in draft.attachments)
        _buildAttachmentRow(context, l, ui, c, file),
    ],
  );

  Widget _buildAttachmentRow(
    BuildContext context,
    AppLocalizations l,
    KUi ui,
    KColors c,
    DraftAttachmentView file,
  ) {
    final sizeText = formatAttachmentSize(
      file.size,
      slowSaveWarning: file.slowSaveWarning,
      l10n: l,
    );
    final isReplacement = file.state == DraftAttachmentStateView.replacement;
    final indent = compact
        ? KIconSize.fieldMarkCompact + KSpace.md
        : KIconSize.fieldMark + KSpace.lg;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent, bottom: KSpace.sm),
      child: Container(
        decoration: kCornerDecoration(
          color: c.container,
          borderRadius: BorderRadius.circular(KRadius.control),
          side: BorderSide(color: isReplacement ? c.orange : c.outline),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(
          KSpace.sm,
          KSpace.xs,
          KSpace.xs,
          KSpace.xs,
        ),
        child: Row(
          children: [
            IdentityGlyphIcon(
              IdentityGlyph.note,
              size: KIconSize.sm,
              color: isReplacement ? c.orange : c.onSurfaceVariant,
            ),
            const SizedBox(width: KSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: KSpace.xs,
                children: [
                  AttachmentName(name: file.name),
                  if (isReplacement)
                    KStatusChip(
                      label: l.draftAttachmentPendingOverwrite(sizeText),
                      tone: KStatusTone.warning,
                      pill: true,
                    )
                  else
                    Text(
                      sizeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            KIconAction(
              glyph: Glyph.removeItem,
              style: KIconActionStyle.round,
              label: l.commonRemoveWithName(file.name),
              onPressed: busy ? null : () => onRemoveAttachment(file.name),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTagsRow(AppLocalizations l, KColors c, String tags) =>
      DraftRelatedRow(
        title: l.commonTags,
        icon: const GlyphIcon(Glyph.tag),
        fill: c.primaryContainer,
        ink: c.onPrimaryContainer,
        detail: tags,
        hasValue: draft.tags.isNotEmpty,
        trailing: [
          KButton(
            draft.tags.isEmpty ? l.commonAdd : l.commonEdit,
            key: const Key('workspace-draft-tags'),
            focusNode: tagFocus,
            kind: KButtonKind.secondary,
            capsule: true,
            layout: KButtonLayout.compact,
            onPressed: busy ? null : onPickTags,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final tags = draft.tags.isEmpty
        ? l.draftNoTags
        : draft.tags.join(l.draftTagSeparator);
    final rows = <Widget>[
      _buildTagsRow(l, c, tags),
      if (draft.passkey != null) _buildPasskeyRow(l, c),
      if (draft.supportsTotp) _buildTotpRow(l, c),
      _buildAttachmentSection(context, l, ui, c),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        WorkspaceFieldsHeading(
          title: l.commonDetails,
          reserveTrailingHeight: false,
        ),
        workspaceGlassRows(ui, rows),
      ],
    );
  }
}

class DraftCustomField extends StatefulWidget {
  const DraftCustomField({
    super.key,
    required this.onCancel,
    required this.onSubmit,
    this.onDirtyChanged,
  });

  final VoidCallback onCancel;
  final String? Function(String, bool) onSubmit;
  final ValueChanged<bool>? onDirtyChanged;

  @override
  State<DraftCustomField> createState() => _DraftCustomFieldState();
}

class _DraftCustomFieldState extends State<DraftCustomField> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _protected = true;
  String? _issue;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      Scrollable.ensureVisible(context, alignment: .5);
    });
  }

  void _submit() {
    if (_name.text.trim().isEmpty) return;
    final issue = widget.onSubmit(_name.text, _protected);
    if (issue != null) setState(() => _issue = issue);
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    return KGlassSurface.fieldCard(
      ui,
      compact: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.sm,
          children: [
            Text(l.commonCustomField, style: ui.style(ui.type.rowTitle)),
            KField(
              label: l.commonFieldName,
              reserveValidationSpace: false,
              fieldKey: const Key('draft-custom-name'),
              controller: _name,
              focusNode: _focus,
              error: _issue,
              onChanged: (value) {
                setState(() => _issue = null);
                widget.onDirtyChanged?.call(value.trim().isNotEmpty);
              },
              onSubmitted: (_) => _submit(),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: KCheckChoice(
                label: l.draftProtectField,
                value: _protected,
                onChanged: (value) => setState(() => _protected = value),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: KSpace.sm,
              children: [
                KButton(
                  l.commonCancel,
                  kind: KButtonKind.secondary,
                  capsule: true,
                  layout: KButtonLayout.compact,
                  onPressed: widget.onCancel,
                ),
                KButton(
                  l.commonAdd,
                  key: const Key('draft-custom-apply'),
                  kind: KButtonKind.primary,
                  capsule: true,
                  layout: KButtonLayout.compact,
                  onPressed: _name.text.trim().isEmpty ? null : _submit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class DraftRelatedRow extends StatelessWidget {
  const DraftRelatedRow({
    super.key,
    required this.title,
    required this.icon,
    required this.fill,
    required this.ink,
    required this.trailing,
    this.detail,
    this.hasValue = true,
    this.attachmentName = false,
  });

  final String title;
  final bool attachmentName;
  final bool hasValue;
  final String? detail;
  final Widget icon;
  final Color fill, ink;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: workspaceFieldRowInset(context)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: KSpace.lg,
        children: [
          workspaceFieldBadge(context, icon, fill, ink),
          Expanded(
            child: attachmentName
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AttachmentName(name: title),
                      if (detail case final text?)
                        Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(
                            ui.type.caption,
                            color: ui.colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: KSpace.xs,
                    children: [
                      Text(
                        title,
                        style: ui.style(
                          ui.type.fieldLabel,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                      if (detail case final text?)
                        Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(
                            ui.type.body,
                            color: hasValue
                                ? ui.colors.onSurface
                                : ui.colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
          ),
          if (trailing.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: KSpace.xs,
              children: trailing,
            ),
        ],
      ),
    );
  }
}
