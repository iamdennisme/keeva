import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/api/vault.dart';
import '../../src/rust/api/workspace_save.dart';
import '../../theme/theme.dart';
import '../../ui/glyphs.dart';
import '../../ui/ui.dart';

export 'entry_badge.dart';

EditableText? get focusedEditField {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || !context.mounted) return null;
  return context.findAncestorWidgetOfExactType<EditableText>();
}

String entryFieldLabel(
  FieldRoleView role,
  String name, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (role) {
    FieldRoleView.title => l.fieldTitle,
    FieldRoleView.username => l.fieldUsername,
    FieldRoleView.password => l.fieldPassword,
    FieldRoleView.url => l.fieldUrl,
    FieldRoleView.notes => l.fieldNotes,
    FieldRoleView.custom => name,
  };
}

Widget entryFieldBadge(KUi ui, FieldRoleView role, {bool protected = false}) {
  final c = ui.colors;
  final (glyph, ink, fill) = switch (role) {
    FieldRoleView.password => (IdentityGlyph.lock, c.onRoseC, c.roseC),
    FieldRoleView.username => (IdentityGlyph.identity, c.onBlueC, c.blueC),
    FieldRoleView.url => (IdentityGlyph.globe, c.onTealC, c.tealC),
    FieldRoleView.notes => (IdentityGlyph.note, c.onOrangeC, c.orangeC),
    FieldRoleView.custom when protected => (
      IdentityGlyph.key,
      c.onRoseC,
      c.roseC,
    ),
    FieldRoleView.title ||
    FieldRoleView.custom => (IdentityGlyph.note, c.onNeutralC, c.neutralC),
  };
  return workspaceFieldBadge(ui.context, IdentityGlyphIcon(glyph), fill, ink);
}

Widget workspaceFieldBadge(
  BuildContext context,
  Widget icon,
  Color fill,
  Color ink,
) {
  final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
  final size = compact ? KIconSize.fieldMarkCompact : KIconSize.fieldMark;
  return Container(
    width: size,
    height: size,
    decoration: kCornerDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(compact ? KRadius.chip : KRadius.tag),
    ),
    alignment: Alignment.center,
    child: IconTheme.merge(
      data: IconThemeData(size: KIconSize.md, color: ink),
      child: icon,
    ),
  );
}

/// Reading and editing use the same frame. The painted border takes no space.
class WorkspaceFieldCard extends StatelessWidget {
  const WorkspaceFieldCard({
    super.key,
    required this.rows,
    this.cardKey = const Key('workspace-field-card'),
  });

  final List<Widget> rows;
  final Key cardKey;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: cardKey,
      child: workspaceGlassRows(KUi.of(context), rows),
    );
  }
}

Widget workspaceGlassRows(KUi ui, List<Widget> rows) => KGlassSurface.fieldCard(
  ui,
  compact: MediaQuery.sizeOf(ui.context).width < KBreakpoint.medium,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0)
            Divider(
              height: KStroke.border,
              thickness: KStroke.border,
              color: ui.colors.outline,
            ),
          row,
        ],
      ],
    ),
  ),
);

KTypeRole workspaceTitleRole(KUi ui) => KTypeRole(
  ui.type.title.size,
  ui.type.title.line,
  KTypeTokens.workspaceHeading.weight,
);

double workspaceEntryInset(BuildContext context) =>
    KUi.of(context).metrics.pageInset;

double workspaceFieldRowInset(BuildContext context) =>
    MediaQuery.sizeOf(context).width < KBreakpoint.medium
    ? KSpace.md
    : KSpace.sm;

EdgeInsetsGeometry workspaceEntryPadding(
  BuildContext context,
  KUi ui, {
  required bool hasToolbar,
  bool hasBottomBar = false,
}) {
  final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
  final chrome = KWindowChrome.directionalPaddingOf(context);
  final inset = workspaceEntryInset(context);
  return EdgeInsetsDirectional.fromSTEB(
    inset + (compact ? chrome.start : 0),
    hasToolbar ? KSpace.lg : KWindowChrome.topBarSpacing(context) - chrome.top,
    inset + chrome.end,
    ui.metrics.pageInset + (hasBottomBar ? 0 : chrome.bottom),
  );
}

class WorkspaceEntryToolbar extends StatelessWidget {
  const WorkspaceEntryToolbar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    return SafeArea(
      top: false,
      bottom: false,
      left: false,
      right: false,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          ui.metrics.pageInset + (compact ? chrome.start : 0),
          KWindowChrome.topBarSpacing(context, fallback: KSpace.md),
          ui.metrics.pageInset + chrome.end,
          KSpace.xs,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: ui.actionExtent),
          child: Row(
            spacing: KSpace.sm,
            children: [
              for (final (index, child) in children.indexed)
                index == 0 ? KPageHeader.opticalLeading(child: child) : child,
            ],
          ),
        ),
      ),
    );
  }
}

const _actionsWidthCacheLimit = 32;
final _actionsWidthCache =
    <(double, double, TextStyle, TextScaler, TextDirection), double>{};

class WorkspaceEntryIdentity extends StatelessWidget {
  const WorkspaceEntryIdentity({
    super.key,
    required this.badge,
    required this.title,
    this.metadata,
    this.issue,
    this.actions,
    this.fixedActionsWidth = true,
    this.contentSpacing = KSpace.md,
  });

  final Widget badge, title;
  final Widget? metadata, issue, actions;
  final bool fixedActionsWidth;
  final double contentSpacing;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Row(
      crossAxisAlignment: metadata == null && issue == null
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      spacing: contentSpacing,
      children: [
        badge,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.xs,
            children: [title, ?issue, ?metadata],
          ),
        ),
        if (actions case final actions?)
          fixedActionsWidth
              ? SizedBox(width: _actionsWidth(ui), child: actions)
              : actions,
      ],
    );
  }

  // Keep the title's wrapping width when read and edit commands are exchanged.
  double _actionsWidth(KUi ui) {
    final style = ui.style(ui.type.control);
    final textScaler = MediaQuery.textScalerOf(ui.context);
    final direction = Directionality.of(ui.context);
    final padH = ui.metrics.buttonPadH;
    final target = ui.metrics.target;
    final key = (padH, target, style, textScaler, direction);
    final cached = _actionsWidthCache.remove(key);
    if (cached != null) {
      _actionsWidthCache[key] = cached;
      return cached;
    }
    final painter = TextPainter(
      textDirection: direction,
      textScaler: textScaler,
      maxLines: 1,
    );
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    var buttonWidth = KControlShared.buttonMinWidth;
    for (final label in [l10n.commonEdit, l10n.commonRestore]) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      final width = painter.width + 2 * padH;
      if (width > buttonWidth) buttonWidth = width;
    }
    painter.dispose();
    final totalWidth = 2 * (target + KSpace.xs) + buttonWidth;
    if (_actionsWidthCache.length >= _actionsWidthCacheLimit) {
      _actionsWidthCache.remove(_actionsWidthCache.keys.first);
    }
    return _actionsWidthCache[key] = totalWidth;
  }
}

class WorkspaceFieldsHeading extends StatelessWidget {
  const WorkspaceFieldsHeading({
    super.key,
    this.title,
    this.trailing,
    this.reserveTrailingHeight = true,
  });

  final String? title;
  final Widget? trailing;
  final bool reserveTrailingHeight;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final row = Row(
      children: [
        Expanded(
          child: Text(
            title ?? l10n.fieldSectionHeading,
            style: ui
                .style(ui.type.control, color: ui.colors.onSurfaceVariant)
                .copyWith(fontWeight: KTypeTokens.medium),
          ),
        ),
        ?trailing,
      ],
    );
    if (!reserveTrailingHeight && trailing == null) return row;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: ui.actionExtent),
      child: row,
    );
  }
}

class WorkspaceMessage extends StatelessWidget {
  const WorkspaceMessage(this.message, {super.key, this.retry});

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return KEmptyState(
      title: message,
      action: retry == null
          ? null
          : KButton(l10n.commonRetry, onPressed: retry),
    );
  }
}

class SaveBlockBanner extends StatelessWidget {
  const SaveBlockBanner({
    super.key,
    required this.kind,
    required this.onReload,
    this.onDiscard,
    this.busy = false,
  });

  final SaveBlockKindView kind;
  final VoidCallback onReload;
  final VoidCallback? onDiscard;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final message = switch ((kind, onDiscard != null)) {
      (SaveBlockKindView.externalModification, true) =>
        l10n.fieldSaveBlockExternalDraft,
      (SaveBlockKindView.conflict, true) => l10n.fieldSaveBlockConflictDraft,
      (SaveBlockKindView.outcomeUncertain, true) =>
        l10n.fieldSaveBlockUncertainDraft,
      (SaveBlockKindView.externalModification, false) =>
        l10n.fieldSaveBlockExternal,
      (SaveBlockKindView.conflict, false) => l10n.fieldSaveBlockConflict,
      (SaveBlockKindView.outcomeUncertain, false) =>
        l10n.fieldSaveBlockUncertain,
    };
    return KNotice(
      key: const Key('workspace-save-block'),
      tone: KNoticeTone.warning,
      body: onDiscard == null ? message : l10n.fieldSaveBlockDraftHint(message),
      actions: [
        KButton(
          onDiscard == null
              ? l10n.fieldSaveBlockReload
              : l10n.fieldSaveBlockLoadLatest,
          kind: KButtonKind.tonal,
          busy: busy,
          onPressed: busy ? null : onReload,
        ),
        if (onDiscard != null)
          KButton(
            l10n.fieldSaveBlockDiscard,
            kind: KButtonKind.danger,
            onPressed: busy ? null : onDiscard,
          ),
      ],
    );
  }
}
