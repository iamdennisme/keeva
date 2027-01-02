import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_structure.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';

class StructureRequest {
  const StructureRequest(this.intent, {this.nameTitle, this.initialName});

  StructureRequest.entry(StructureIntentKindView action, String entry)
    : this(
        StructureIntentView(
          kind: action,
          object: StructureObjectView(
            kind: StructureObjectKindView.entry,
            id: entry,
          ),
        ),
      );

  StructureRequest.group(StructureIntentKindView action, String group)
    : this(
        StructureIntentView(
          kind: action,
          object: StructureObjectView(
            kind: StructureObjectKindView.group,
            id: group,
          ),
        ),
      );

  final StructureIntentView intent;
  final String? nameTitle, initialName;
}

String structureSuccessText(
  StructureActionView action, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (action) {
    StructureActionView.createGroup => l.structureSuccessCreateGroup,
    StructureActionView.renameGroup => l.structureSuccessRenameGroup,
    StructureActionView.move => l.structureSuccessMove,
    StructureActionView.trash => l.structureSuccessTrash,
    StructureActionView.deletePermanently => l.structureSuccessDelete,
    StructureActionView.restore => l.structureSuccessRestore,
    StructureActionView.emptyRecycle => l.structureSuccessEmpty,
    StructureActionView.undo => l.structureSuccessUndo,
    StructureActionView.redo => l.structureSuccessRedo,
  };
}

class StructureMenu extends StatelessWidget {
  const StructureMenu({
    super.key,
    required this.label,
    required this.items,
    this.child,
    this.buttonKey,
  });

  final String label;
  final List<Widget> items;
  final Widget? child;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) => KMenuAnchor(
    outerWidth: KPopover.contextWidth,
    alignEnd: child == null,
    adaptiveSheet: true,
    sheetTitle: context.l10n.commonOperation,
    menuChildren: items,
    builder: (_, menu) {
      final row = child;
      if (row == null) {
        return KIconAction(
          key: buttonKey,
          label: label,
          glyph: Glyph.more,
          style: KIconActionStyle.liquidToolbar,
          onPressed: menu.open,
        );
      }
      final ui = KUi.of(context);
      final target = menu.isOpen
          ? DecoratedBox(
              key: const Key('structure-menu-target-highlight'),
              position: DecorationPosition.foreground,
              decoration: kCornerDecoration(
                borderRadius: BorderRadius.circular(
                  ui.liquid ? KRadius.liquidRow : KRadius.row,
                ),
                side: BorderSide(
                  color: ui.colors.primary,
                  width: KStroke.focus,
                ),
              ),
              child: row,
            )
          : row;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.contextMenu): menu.open,
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): menu.open,
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (event) => menu.open(position: event.localPosition),
          onLongPressStart: ui.touch
              ? (event) => menu.open(position: event.localPosition)
              : null,
          child: target,
        ),
      );
    },
  );
}

KMenuRow _removeMenuRow(
  AppLocalizations l10n, {
  Key? key,
  required RemoveMenuKindView removeMenu,
  required bool compact,
  required VoidCallback onPressed,
}) => KMenuRow(
  minHeight: KPopover.contextRow,
  key: key,
  label: switch (removeMenu) {
    RemoveMenuKindView.moveToRecycle =>
      compact ? l10n.structureActionTrash : l10n.structureActionTrashEllipsis,
    RemoveMenuKindView.deletePermanently =>
      compact ? l10n.structureActionDelete : l10n.structureActionDeleteEllipsis,
  },
  destructive: removeMenu == RemoveMenuKindView.deletePermanently,
  leading: const GlyphIcon(Glyph.trash),
  onPressed: onPressed,
);

class EntryStructureMenu extends StatelessWidget {
  const EntryStructureMenu({
    super.key,
    required this.entry,
    required this.onOpen,
    this.child,
  });

  final BrowseEntryView entry;
  final ValueChanged<StructureRequest> onOpen;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    void open(StructureIntentKindView action) =>
        onOpen(StructureRequest.entry(action, entry.id));

    return StructureMenu(
      label: l.structureEntryActions,
      buttonKey: const Key('workspace-entry-actions'),
      items: [
        if (entry.recycled && child != null)
          KMenuRow(
            minHeight: KPopover.contextRow,
            label: l.commonRestore,
            leading: const GlyphIcon(Glyph.undo),
            onPressed: () => open(StructureIntentKindView.restore),
          ),
        if (!entry.recycled)
          KMenuRow(
            minHeight: KPopover.contextRow,
            key: const Key('workspace-entry-move'),
            label: compact ? l.structureMoveToGroup : l.structureMoveEllipsis,
            leading: const GlyphIcon(Glyph.move),
            onPressed: () => open(StructureIntentKindView.move),
          ),
        _removeMenuRow(
          l,
          key: const Key('workspace-entry-remove'),
          removeMenu: entry.removeMenu,
          compact: compact,
          onPressed: () => open(StructureIntentKindView.remove),
        ),
      ],
      child: child,
    );
  }
}

class GroupStructureMenu extends StatelessWidget {
  const GroupStructureMenu({
    super.key,
    required this.group,
    required this.name,
    required this.recycled,
    required this.removeMenu,
    required this.onOpen,
    this.onOpenPolicy,
    this.child,
  });

  final String group, name;
  final bool recycled;
  final RemoveMenuKindView removeMenu;
  final ValueChanged<StructureRequest> onOpen;
  final ValueChanged<String>? onOpenPolicy;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    void open(StructureIntentKindView action) =>
        onOpen(StructureRequest.group(action, group));

    return StructureMenu(
      label: l.structureGroupActions,
      buttonKey: const Key('workspace-group-actions'),
      items: [
        if (recycled)
          KMenuRow(
            minHeight: KPopover.contextRow,
            label: l.commonRestore,
            leading: const GlyphIcon(Glyph.undo),
            onPressed: () => open(StructureIntentKindView.restore),
          )
        else ...[
          KMenuRow(
            minHeight: KPopover.contextRow,
            label: compact
                ? l.structureNewSubgroup
                : l.structureNewSubgroupEllipsis,
            leading: const GlyphIcon(Glyph.folderAdd),
            onPressed: () => onOpen(
              StructureRequest(
                StructureIntentView(
                  kind: StructureIntentKindView.createGroup,
                  group: group,
                ),
                nameTitle: l.structureNewSubgroup,
              ),
            ),
          ),
          KMenuRow(
            minHeight: KPopover.contextRow,
            label: compact ? l.structureRename : l.structureRenameEllipsis,
            leading: const GlyphIcon(Glyph.edit),
            onPressed: () => onOpen(
              StructureRequest(
                StructureIntentView(
                  kind: StructureIntentKindView.renameGroup,
                  group: group,
                ),
                nameTitle: l.structureRenameGroup,
                initialName: name,
              ),
            ),
          ),
          KMenuRow(
            minHeight: KPopover.contextRow,
            label: compact ? l.structureMoveToGroup : l.structureMoveEllipsis,
            leading: const GlyphIcon(Glyph.move),
            onPressed: () => open(StructureIntentKindView.move),
          ),
          if (onOpenPolicy case final openPolicy?)
            KMenuRow(
              minHeight: KPopover.contextRow,
              key: const Key('workspace-group-fill-policy'),
              label: l.fillPolicyGroupMenuAction,
              leading: const GlyphIcon(Glyph.settings),
              onPressed: () => openPolicy(group),
            ),
        ],
        _removeMenuRow(
          l,
          removeMenu: removeMenu,
          compact: compact,
          onPressed: () => open(StructureIntentKindView.remove),
        ),
      ],
      child: child,
    );
  }
}
