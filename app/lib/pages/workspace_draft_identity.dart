import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_draft.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'draft_editor_controller.dart';
import 'shared/core_labels.dart';
import 'shared/entry_visuals.dart';
import 'workspace_draft_fields.dart';
import 'workspace_draft_pickers.dart';

class DraftEditorFocus {
  final title = FocusNode();
  final form = FocusScopeNode();
  final generator = FocusNode();
  final attachment = FocusNode();
  final addField = FocusNode();
  final restore = FocusNode();
  final group = FocusNode();
  final tag = FocusNode();
  final totp = FocusNode();
  final template = FocusNode();

  void dispose() {
    for (final node in [
      title,
      form,
      generator,
      attachment,
      addField,
      restore,
      group,
      tag,
      totp,
      template,
    ]) {
      node.dispose();
    }
  }
}

class WorkspaceDraftIdentity extends StatelessWidget {
  const WorkspaceDraftIdentity({
    super.key,
    required this.session,
    required this.controller,
    required this.focus,
    required this.templateLabels,
    this.entry,
    required this.onApply,
    required this.onSelectGroup,
    required this.onSelectTemplate,
    this.actions,
  });

  final String session;
  final DraftEditorController controller;
  final DraftEditorFocus focus;
  final Map<DraftTemplateView, String> templateLabels;
  final BrowseEntryView? entry;
  final bool Function(DraftChangeView change) onApply;
  final void Function(String id, String name) onSelectGroup;
  final ValueChanged<DraftTemplateView> onSelectTemplate;
  final Widget? actions;

  Widget _templateOptionIcon(BuildContext context, DraftTemplateView choice) {
    final c = KUi.of(context).colors;
    final (glyph, fill, ink) = switch (choice) {
      DraftTemplateView.login => (IdentityGlyph.key, c.blueC, c.onBlueC),
      DraftTemplateView.secureNote => (
        IdentityGlyph.note,
        c.orangeC,
        c.onOrangeC,
      ),
      DraftTemplateView.bankCard => (IdentityGlyph.card, c.roseC, c.onRoseC),
      DraftTemplateView.identity => (
        IdentityGlyph.identity,
        c.tealC,
        c.onTealC,
      ),
      DraftTemplateView.server => (
        IdentityGlyph.terminal,
        c.neutralC,
        c.onNeutralC,
      ),
    };
    return workspaceFieldBadge(context, IdentityGlyphIcon(glyph), fill, ink);
  }

  Widget _buildMetadata(BuildContext context, KUi ui, DraftView draft) {
    final currentGroup = controller.currentGroupName(
      entryGroupId: entry?.groupId,
      entryGroupName: entry?.groupName,
    );
    return Wrap(
      spacing: KSpace.sm,
      runSpacing: KSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DraftGroupMenu(
          session: session,
          groupId: draft.groupId,
          currentGroupLabel: currentGroup,
          focusNode: focus.group,
          enabled: !controller.isBusy,
          onSelect: onSelectGroup,
        ),
        if (draft.template case final template? when draft.entryId == null)
          KOptionMenu<DraftTemplateView>(
            focusNode: focus.template,
            value: template,
            options: templateLabels,
            optionLeading: (choice) => _templateOptionIcon(context, choice),
            openOnArrow: !controller.isBusy,
            sheetTitle: context.l10n.draftChooseTemplateTitle,
            onChanged: (choice) {
              if (!controller.isBusy) onSelectTemplate(choice);
            },
            builder: (_, menu, fieldFocus) => KSelectionTrigger(
              key: const Key('workspace-draft-template'),
              style: KSelectionTriggerStyle.inline,
              focusNode: fieldFocus,
              open: menu.isOpen,
              label: templateLabels[template]!,
              onPressed: controller.isBusy
                  ? null
                  : () => menu.isOpen ? menu.close() : menu.open(),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final draft = controller.draft;
    final title = controller.titleField!;
    final titleText = title.value ?? '';
    final l = context.l10n;
    final titleLabel = title.templateFieldKind != null
        ? templateFieldLabel(title.templateFieldKind!, l10n: l)
        : entryFieldLabel(title.role, title.name, l10n: l);
    return WorkspaceEntryIdentity(
      badge: EntryBadge(
        entry: entry,
        draft: draft,
        glyph: draft.glyph,
        toneSlot: draft.toneSlot,
        visibleTitle: title.isSecret ? null : titleText,
        session: session,
        large: true,
        compact: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      ),
      title: DraftText(
        key: const Key('workspace-draft-title'),
        identity: focus.title,
        draftId: draft.draftId,
        accepted: titleText,
        readOnly: controller.isBusy,
        label: titleLabel,
        showHint: true,
        quiet: true,
        focus: focus.title,
        sensitive: title.isSecret,
        obscure: title.isSecret,
        grow: !title.isSecret,
        invalid: controller.titleIssue != null,
        title: true,
        unaccepted: controller.setLocalInput,
        nextEditGroup: controller.nextEditGroup,
        onInput: (value, group) => onApply(
          DraftChangeView(
            kind: DraftChangeKindView.setValue,
            field: title.name,
            text: value,
            editGroup: group,
          ),
        ),
      ),
      actions: actions,
      fixedActionsWidth: false,
      contentSpacing: KSpace.xs,
      issue: switch (controller.titleIssue) {
        final issue? => Padding(
          padding: const EdgeInsetsDirectional.only(start: KSpace.sm),
          child: Semantics(
            liveRegion: true,
            child: Text(
              issue,
              style: ui.style(ui.type.caption, color: ui.colors.error),
            ),
          ),
        ),
        _ => null,
      },
      metadata: _buildMetadata(context, ui, draft),
    );
  }
}
