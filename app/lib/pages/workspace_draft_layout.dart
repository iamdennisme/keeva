import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/fill_policy.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_draft.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'draft_editor_controller.dart';
import 'fill_policy_ui.dart'
    show safeReadFillPolicies, showFillPolicyEditorDialog;
import 'native_menu.dart';
import 'shared/entry_visuals.dart';
import 'workspace_draft_fields.dart';
import 'workspace_draft_identity.dart';
import 'workspace_draft_panels.dart';

export 'workspace_draft_identity.dart';

Map<DraftTemplateView, String> localizedDraftTemplateLabels(
  AppLocalizations l10n,
) => {
  DraftTemplateView.login: l10n.draftTemplateLogin,
  DraftTemplateView.secureNote: l10n.draftTemplateSecureNote,
  DraftTemplateView.bankCard: l10n.draftTemplateBankCard,
  DraftTemplateView.identity: l10n.draftTemplateIdentity,
  DraftTemplateView.server: l10n.draftTemplateServer,
};

class WorkspaceDraftShell extends StatelessWidget {
  const WorkspaceDraftShell({
    super.key,
    required this.session,
    required this.controller,
    required this.focus,
    this.templateLabels,
    this.entry,
    required this.compact,
    required this.single,
    required this.saveBlock,
    required this.prompt,
    this.promptDismissible = false,
    required this.fieldCallbacks,
    required this.onClosePrompt,
    required this.onCancel,
    required this.onSave,
    required this.onDiscard,
    required this.onReloadLatest,
    required this.onApply,
    required this.onSelectGroup,
    required this.onSelectTemplate,
    required this.onOpenCustomField,
    required this.onCloseCustomField,
    this.onCustomFieldDirtyChanged,
    required this.onSubmitCustomField,
    required this.onAddStandardField,
    required this.onRestoreField,
    required this.onPickTags,
    required this.onSetupTotp,
    this.onRemoveTotp,
    this.onRemovePasskey,
    required this.onPickAttachment,
    this.onRemoveAttachment,
  });

  final String session;
  final DraftEditorController controller;
  final DraftEditorFocus focus;
  final Map<DraftTemplateView, String>? templateLabels;
  final BrowseEntryView? entry;
  final bool compact, single;
  final SaveBlockKindView? saveBlock;
  final Widget Function(VoidCallback)? prompt;
  final bool promptDismissible;
  final DraftFieldCallbacks fieldCallbacks;
  final VoidCallback onClosePrompt, onCancel, onSave, onDiscard, onReloadLatest;
  final void Function(String id, String name) onSelectGroup;
  final VoidCallback onOpenCustomField, onCloseCustomField;
  final ValueChanged<bool>? onCustomFieldDirtyChanged;
  final VoidCallback onPickTags, onSetupTotp, onPickAttachment;
  final VoidCallback? onRemoveTotp, onRemovePasskey;
  final ValueChanged<String>? onRemoveAttachment;
  final bool Function(DraftChangeView change) onApply;
  final ValueChanged<DraftTemplateView> onSelectTemplate;
  final String? Function(String name, bool protect) onSubmitCustomField;
  final ValueChanged<DraftStandardFieldView> onAddStandardField;
  final ValueChanged<String> onRestoreField;

  Widget _saveButton(AppLocalizations l10n) => KButton(
    controller.retrySave ? l10n.commonRetrySave : l10n.commonSave,
    key: const Key('workspace-draft-save'),
    kind: KButtonKind.primary,
    capsule: true,
    layout: compact ? KButtonLayout.standard : KButtonLayout.compact,
    reserveLabel: compact ? null : l10n.commonRetrySave,
    busy: controller.isSaving,
    onPressed: controller.canSave(saveBlock) ? onSave : null,
  );

  Widget _buildDesktopActions(AppLocalizations l10n) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: KSpace.sm,
    children: [
      KButton(
        l10n.commonCancel,
        key: const Key('workspace-draft-cancel'),
        capsule: true,
        layout: KButtonLayout.compact,
        kind: KButtonKind.secondary,
        onPressed: controller.isBusy ? null : onCancel,
      ),
      _saveButton(l10n),
    ],
  );

  Widget _issueMessage(KUi ui, String message) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: ui.metrics.pageInset,
      vertical: KSpace.xs,
    ),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: ui.style(ui.type.caption, color: ui.colors.error),
      ),
    ),
  );

  Widget _buildFieldsSection() => WorkspaceDraftFieldsSection(
    controller: controller,
    addFieldFocus: focus.addField,
    restoreFocus: focus.restore,
    generatorFocus: focus.generator,
    fieldCallbacks: fieldCallbacks,
    onOpenCustomField: onOpenCustomField,
    onCloseCustomField: onCloseCustomField,
    onCustomFieldDirtyChanged: onCustomFieldDirtyChanged,
    onSubmitCustomField: onSubmitCustomField,
    onAddStandardField: onAddStandardField,
    onRestoreField: onRestoreField,
  );

  Widget _buildDetailsPanel() => DraftDetailsPanel(
    draft: controller.draft,
    compact: compact,
    busy: controller.isBusy,
    addingAttachment: controller.isAddingAttachment,
    hasPendingAttachmentDecision: controller.attachmentDecision != null,
    tagFocus: focus.tag,
    totpFocus: focus.totp,
    attachmentFocus: focus.attachment,
    onPickTags: onPickTags,
    onSetupTotp: onSetupTotp,
    onRemoveTotp:
        onRemoveTotp ??
        () => onApply(
          const DraftChangeView(kind: DraftChangeKindView.removeTotp),
        ),
    onRemovePasskey: onRemovePasskey,
    onPickAttachment: onPickAttachment,
    onRemoveAttachment:
        onRemoveAttachment ??
        (name) => onApply(
          DraftChangeView(
            kind: DraftChangeKindView.removeAttachment,
            text: name,
          ),
        ),
  );

  bool get _showAutoTypeSection {
    final template = controller.draft.template;
    if (template == DraftTemplateView.login ||
        template == DraftTemplateView.server) {
      return true;
    }
    final autotype = controller.draft.autotype;
    return autotype.policyId != null ||
        autotype.urlMatchMode != null ||
        !autotype.enabled ||
        autotype.defaultSequence.trim().isNotEmpty ||
        autotype.associations.isNotEmpty;
  }

  Widget _buildScrollBody(BuildContext context, bool singleCompact) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final list = ListView(
      key: PageStorageKey('draft-${controller.draft.draftId}'),
      padding: workspaceEntryPadding(context, ui, hasToolbar: singleCompact),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (saveBlock case final kind?) ...[
          SaveBlockBanner(
            kind: kind,
            onReload: onReloadLatest,
            onDiscard: onDiscard,
            busy: controller.isBusy,
          ),
          const SizedBox(height: KSpace.lg),
        ],
        WorkspaceDraftIdentity(
          session: session,
          controller: controller,
          focus: focus,
          templateLabels: templateLabels ?? localizedDraftTemplateLabels(l10n),
          entry: entry,
          onApply: onApply,
          onSelectGroup: onSelectGroup,
          onSelectTemplate: onSelectTemplate,
          actions: null,
        ),
        const SizedBox(height: KSpace.fieldGap),
        _buildFieldsSection(),
        const SizedBox(height: KSpace.lg),
        _buildDetailsPanel(),
        if (_showAutoTypeSection) ...[
          const SizedBox(height: KSpace.lg),
          WorkspaceDraftAutoTypeSection(
            draftId: controller.draft.draftId,
            autotype: controller.draft.autotype,
            readOnly: controller.isBusy,
            onChanged: controller.updateAutoType,
            policies: safeReadFillPolicies(session),
            inherited: controller.draft.inheritedFillPolicy,
            customFieldNames: [
              for (final field in controller.draft.orderedFields)
                if (!field.isRemoved && field.role == FieldRoleView.custom)
                  field.name,
            ],
            showAutoTypeControls: usesDesktopWindows(
              Theme.of(context).platform,
            ),
            onSaveAsPolicy: controller.isBusy
                ? null
                : () => _saveDraftAsPolicy(context, session),
          ),
        ],
      ],
    );
    return FocusScope(
      node: focus.form,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
          child: compact
              ? list
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: list),
                    Divider(
                      height: KStroke.border,
                      thickness: KStroke.border,
                      color: ui.colors.outline,
                    ),
                    Padding(
                      key: const Key('workspace-draft-sticky-bar'),
                      padding: EdgeInsetsDirectional.fromSTEB(
                        ui.metrics.pageInset,
                        KSpace.sm,
                        ui.metrics.pageInset,
                        KSpace.sm + KWindowChrome.paddingOf(context).bottom,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: _buildDesktopActions(l10n),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Future<void> _saveDraftAsPolicy(
    BuildContext context,
    String activeSession,
  ) async {
    final autotype = controller.draft.autotype;
    final inherited = controller.draft.inheritedFillPolicy;
    final showAutoType = usesDesktopWindows(Theme.of(context).platform);
    String? savedName;
    final template = FillPolicyView(
      id: '',
      name: '',
      builtin: false,
      autotypeEnabled: autotype.enabled,
      autotypeSequence: autotype.defaultSequence,
      urlMatchMode: autotype.urlMatchMode ?? inherited.effectiveUrlMatchMode,
    );
    final saved = await showFillPolicyEditorDialog(
      context,
      template: template,
      showAutoTypeControls: showAutoType,
      onSubmit: (input) async {
        final result = await saveFillPolicy(
          session: activeSession,
          input: input,
        );
        savedName = input.name.trim();
        return result;
      },
    );
    if (saved != true || !context.mounted) return;
    final refreshed = safeReadFillPolicies(activeSession);
    if (savedName case final name? when name.isNotEmpty) {
      for (final policy in refreshed) {
        if (!policy.builtin && policy.name.trim() == name) {
          controller.updateAutoType(
            DraftAutoTypeView(
              enabled: policy.autotypeEnabled,
              defaultSequence: policy.autotypeSequence,
              associations: controller.draft.autotype.associations,
              policyId: policy.id,
              urlMatchMode: policy.urlMatchMode,
            ),
          );
          break;
        }
      }
    }
    KStatusToast.show(context, context.l10n.fillPolicySavedToast);
  }

  Widget _buildCompactToolbar(AppLocalizations l10n) => WorkspaceEntryToolbar(
    children: [
      KIconAction(
        key: const Key('workspace-draft-cancel'),
        label: l10n.commonBack,
        glyph: Glyph.back,
        style: KIconActionStyle.liquidToolbar,
        onPressed: controller.isBusy ? null : onCancel,
      ),
      const Spacer(),
      _saveButton(l10n),
    ],
  );

  String? _saveDisabledHint(AppLocalizations l10n) {
    if (saveBlock != null || controller.isBusy || !controller.draft.dirty) {
      return null;
    }
    if (controller.customFieldDirty) return l10n.draftSaveHintCustomDirty;
    if (controller.customField) return l10n.draftSaveHintCustomOpen;
    if (controller.hasUnsubmittedInput) return l10n.draftSaveHintUnsubmitted;
    return null;
  }

  Widget _saveHintMessage(KUi ui, String message) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: ui.metrics.pageInset,
      vertical: KSpace.xs,
    ),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
      ),
    ),
  );

  Widget _buildMainBody(BuildContext context, KUi ui) {
    final l = context.l10n;
    final singleCompact = single && compact;
    final issue = controller.issue;
    final hint = _saveDisabledHint(l);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (singleCompact)
          Expanded(
            child: KScrollUnderBar(
              header: _buildCompactToolbar(l),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (issue != null) _issueMessage(ui, issue),
                  if (hint != null) _saveHintMessage(ui, hint),
                  Expanded(child: _buildScrollBody(context, singleCompact)),
                ],
              ),
            ),
          )
        else ...[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (KWindowChrome.paddingOf(context).top > 0)
                  SizedBox(
                    height: KWindowChrome.paddingOf(context).top,
                    child: const KWindowDragArea(),
                  ),
                if (issue != null) _issueMessage(ui, issue),
                if (hint != null) _saveHintMessage(ui, hint),
                Expanded(child: _buildScrollBody(context, singleCompact)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final activePrompt = prompt;
    return Stack(
      fit: StackFit.expand,
      key: const Key('workspace-draft-editor'),
      children: [
        ExcludeFocus(
          excluding: activePrompt != null,
          child: ExcludeSemantics(
            excluding: activePrompt != null,
            child: CallbackShortcuts(
              bindings: {
                if (!NativeMenuHost.handlesShortcutsOf(context))
                  const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                      onSave,
              },
              child: _buildMainBody(context, ui),
            ),
          ),
        ),
        if (activePrompt != null) ...[
          KModalScrim(
            dismissible: promptDismissible,
            onDismiss: promptDismissible ? onClosePrompt : null,
          ),
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): onCancel,
            },
            child: FocusScope(child: activePrompt(onClosePrompt)),
          ),
        ],
      ],
    );
  }
}

Widget Function(VoidCallback) draftTemplateConfirmPrompt({
  required DraftEditorController controller,
  required DraftTemplateView choice,
  required List<String> names,
  required AppLocalizations l10n,
  required bool Function(DraftEditorController) isCurrent,
  required bool Function(DraftChangeView) onApply,
}) =>
    (close) => buildTemplateConfirmDialog(
      draft: controller.draft,
      templateLabel: localizedDraftTemplateLabels(l10n)[choice]!,
      names: names,
      l10n: l10n,
      onCancel: close,
      onConfirm: () {
        if (isCurrent(controller) &&
            onApply(
              DraftChangeView(
                kind: DraftChangeKindView.setTemplate,
                template: choice,
                flag: true,
              ),
            )) {
          close();
        }
      },
    );

Widget Function(VoidCallback) draftTagPickerPrompt({
  required DraftEditorController controller,
  required List<String> available,
  required bool compact,
  required AppLocalizations l10n,
  required bool Function(DraftEditorController) isCurrent,
  required bool Function(DraftChangeView, {ValueChanged<String>? onIssue})
  onApply,
}) =>
    (close) => DraftTagPicker(
      initial: controller.draft.tags,
      available: available,
      compact: compact,
      onClose: close,
      onSelect: (tags) {
        if (!isCurrent(controller)) return (tags: null, error: null);
        String? error;
        final accepted = onApply(
          DraftChangeView(kind: DraftChangeKindView.setTags, tags: tags),
          onIssue: (message) => error = message,
        );
        return accepted
            ? (tags: controller.draft.tags, error: null)
            : (tags: null, error: error ?? l10n.draftIssueInvalidTag);
      },
    );
