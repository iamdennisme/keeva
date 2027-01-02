import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace_media.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'draft_save_feedback.dart';
import 'shared/entry_visuals.dart';
import 'workspace_history_detail.dart';
import 'workspace_media_requests.dart';
import 'workspace_text_layout.dart';

class WorkspaceHistoryPanel extends StatefulWidget {
  const WorkspaceHistoryPanel({
    super.key,
    required this.request,
    required this.session,
    required this.host,
    required this.compact,
    required this.onClose,
    required this.canDelete,
    required this.onDeleted,
    this.clock,
  });

  final ReadHistoryRequest request;
  final String session;
  final EffectHost host;
  final bool compact;
  final VoidCallback onClose;
  final bool canDelete;
  final VoidCallback onDeleted;
  final DateTime Function()? clock;

  @override
  State<WorkspaceHistoryPanel> createState() => WorkspaceHistoryPanelState();
}

class WorkspaceHistoryPanelState extends State<WorkspaceHistoryPanel> {
  final _state = PageStorageBucket();
  final _versionFocus = FocusNode();
  WorkspaceTextLayoutCache? _localTextCache;
  int _selected = 0;
  bool _showVersion = false;
  late List<WorkspaceHistoryVersionView> _versions = widget.request.versions;
  WorkspaceHistoryVersionView? _confirmDelete;
  bool _deleting = false;
  OpenErrorView? _reloadIssue;

  @override
  void didUpdateWidget(covariant WorkspaceHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.request.entryId != widget.request.entryId) {
      _versions = widget.request.versions;
      _selected = 0;
      _showVersion = false;
      _confirmDelete = null;
      _deleting = false;
      _reloadIssue = null;
    }
  }

  bool dismissDelete() {
    if (_confirmDelete == null) return false;
    if (!_deleting) setState(() => _confirmDelete = null);
    return true;
  }

  bool backToVersions() {
    if (dismissDelete()) return true;
    if (!widget.compact || !_showVersion) return false;
    setState(() => _showVersion = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _versionFocus.requestFocus();
    });
    return true;
  }

  void _select(int index) {
    setState(() {
      _selected = index;
      _showVersion = true;
    });
  }

  void _reloadVersions({String? preserveVersionId}) {
    final previousId =
        preserveVersionId ??
        (_selected < _versions.length ? _versions[_selected].id : null);
    final wasShowingVersion = _showVersion;
    try {
      _versions = workspaceHistory(
        session: widget.session,
        entryId: widget.request.entryId,
      );
      _reloadIssue = null;
    } on OpenErrorView catch (error) {
      _versions = const [];
      _reloadIssue = error;
    }
    if (previousId != null && _versions.isNotEmpty) {
      final preservedIndex = _versions.indexWhere((v) => v.id == previousId);
      if (preservedIndex >= 0) {
        _selected = preservedIndex;
        _showVersion = wasShowingVersion;
        return;
      }
      if (preserveVersionId != null && mounted) {
        showToast(context, context.l10n.historyVersionPurgedToast);
      }
    }
    _selected = 0;
    _showVersion = false;
  }

  void reloadAfterSettingsChange() {
    if (_deleting) return;
    final previousId = _selected < _versions.length
        ? _versions[_selected].id
        : null;
    setState(() {
      _reloadVersions(preserveVersionId: previousId);
      if (_confirmDelete != null &&
          !_versions.any((v) => v.id == _confirmDelete!.id)) {
        _confirmDelete = null;
      }
    });
  }

  Future<void> _delete() async {
    final version = _confirmDelete;
    if (version == null || _deleting) return;
    final session = widget.session;
    final entryId = widget.request.entryId;
    setState(() => _deleting = true);
    try {
      await workspaceDeleteHistory(
        session: session,
        entryId: entryId,
        versionId: version.id,
        confirmed: true,
      );
      if (!mounted ||
          widget.session != session ||
          widget.request.entryId != entryId) {
        return;
      }
      setState(() {
        _confirmDelete = null;
        _reloadVersions();
      });
      widget.onDeleted();
      showToast(
        context,
        context.l10n.historyVersionDeletedToast,
        tone: KToastTone.success,
      );
      if (_versions.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _versionFocus.requestFocus();
        });
      }
    } on DraftSaveIssueView catch (error) {
      if (mounted &&
          widget.session == session &&
          widget.request.entryId == entryId) {
        setState(() => _confirmDelete = null);
        if (!draftSaveIssueBlocksSave(issue: error)) {
          showToast(
            context,
            draftSaveIssueText(error, l10n: context.l10n),
            tone: KToastTone.error,
          );
        } else {
          showToast(
            context,
            context.l10n.commonSaveBlockedReload,
            tone: KToastTone.error,
          );
        }
      }
    } on Object {
      if (mounted &&
          widget.session == session &&
          widget.request.entryId == entryId) {
        setState(() => _confirmDelete = null);
        showToast(
          context,
          context.l10n.historyVersionDeleteFailedToast,
          tone: KToastTone.error,
        );
      }
    } finally {
      if (mounted &&
          widget.session == session &&
          widget.request.entryId == entryId) {
        setState(() => _deleting = false);
      }
    }
  }

  @override
  void dispose() {
    _versionFocus.dispose();
    _localTextCache?.clear();
    super.dispose();
  }

  Widget _buildVersionList(
    AppLocalizations l,
    KUi ui,
    List<WorkspaceHistoryVersionView> versions,
  ) => ColoredBox(
    color: ui.liquid && !widget.compact
        ? ui.colors.container.withValues(alpha: KStateOpacity.historyListFill)
        : ui.colors.container,
    child: ListView.builder(
      key: const PageStorageKey('workspace-history-version-list'),
      primary: false,
      padding: const EdgeInsets.all(KSpace.sm),
      itemCount: versions.length,
      itemBuilder: (context, index) =>
          _buildVersionRow(l, ui, versions[index], index),
    ),
  );

  Widget _buildVersionRow(
    AppLocalizations l,
    KUi ui,
    WorkspaceHistoryVersionView version,
    int index,
  ) {
    final selected = index == _selected;
    final title = formatHistoryVersionDate(version, l10n: l);
    final count = version.attachmentCount;
    final subtitle = l.draftAttachmentCount(count.toInt());
    return KListAction(
      key: Key('history-version-$index'),
      focusNode: selected ? _versionFocus : null,
      selected: selected,
      label: count > BigInt.zero
          ? l.historyVersionRowA11y(title, subtitle)
          : title,
      onPressed: () => _select(index),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.sm),
        child: Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: ui
                        .style(
                          ui.type.rowTitle,
                          color: selected
                              ? ui.colors.onPrimaryContainer
                              : ui.colors.onSurface,
                        )
                        .copyWith(
                          fontWeight: selected ? KTypeTokens.medium : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  if (count > BigInt.zero)
                    Text(
                      subtitle,
                      style: ui.style(
                        ui.type.caption,
                        color: selected
                            ? ui.colors.onPrimaryContainer
                            : ui.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (widget.compact)
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: selected
                    ? ui.colors.onPrimaryContainer
                    : ui.colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyHistory(KUi ui) => Center(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: KSpace.sm,
          children: [
            Container(
              width: KIconSize.entrySlotDetailCompact,
              height: KIconSize.entrySlotDetailCompact,
              decoration: kCornerDecoration(
                color: ui.colors.container,
                borderRadius: BorderRadius.circular(KRadius.row),
              ),
              alignment: Alignment.center,
              child: GlyphIcon(
                Glyph.versions,
                size: KIconSize.emptyMarkArt,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
            Text(
              context.l10n.historyEmpty,
              style: ui.style(ui.type.body, color: ui.colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildPanelBody(
    AppLocalizations l,
    KUi ui,
    List<WorkspaceHistoryVersionView> versions,
  ) {
    final compact = widget.compact;
    if (versions.isEmpty) {
      if (_reloadIssue != null) {
        return WorkspaceMessage(
          errorText(_reloadIssue, l10n: l),
          retry: () => setState(_reloadVersions),
        );
      }
      return _buildEmptyHistory(ui);
    }
    final list = _buildVersionList(l, ui, versions);
    final detail = WorkspaceHistoryDetail(
      key: ValueKey(versions[_selected].id),
      session: widget.session,
      entryId: widget.request.entryId,
      version: versions[_selected],
      host: widget.host,
      onBack: compact ? backToVersions : null,
      hideRevealed: _confirmDelete != null,
      clock: widget.clock,
      onDelete: widget.canDelete
          ? () => setState(() => _confirmDelete = versions[_selected])
          : null,
    );
    if (compact) return _showVersion ? detail : list;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: KReadMedia.versionListWidth, child: list),
        VerticalDivider(
          color: ui.liquid ? ui.workspaceRim : ui.colors.outline,
          width: KStroke.border,
          thickness: KStroke.border,
        ),
        Expanded(child: detail),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final textCache =
        WorkspaceTextLayoutScope.maybeOf(context) ??
        (_localTextCache ??= WorkspaceTextLayoutCache());
    final versions = _versions;
    final panel = KDialogShell(
      title: l.commonHistoryVersions,
      leading: workspaceFieldBadge(
        context,
        const GlyphIcon(Glyph.versions),
        ui.colors.blueC,
        ui.colors.onBlueC,
      ),
      subtitle: switch (widget.request.title) {
        final title? => _HistoryEntryTitle(title: title, textCache: textCache),
        null => null,
      },
      maxWidth: KReadMedia.historyWidth,
      maxHeight: KReadMedia.historyHeight,
      scrollable: false,
      expandBody: true,
      bodyPadding: EdgeInsets.zero,
      onClose: widget.onClose,
      closeKey: const Key('workspace-media-close'),
      focusClose: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: KSpace.md),
          Divider(
            height: KStroke.border,
            thickness: KStroke.border,
            color: ui.liquid ? ui.workspaceRim : ui.colors.outline,
          ),
          Flexible(
            child: PageStorage(
              bucket: _state,
              child: _buildPanelBody(l, ui, versions),
            ),
          ),
        ],
      ),
    );
    final confirmation = _confirmDelete;
    if (confirmation == null) return panel;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(child: ExcludeFocus(child: panel)),
        FocusScope(
          child: KConfirmation(
            title: l.historyDeleteConfirmTitle,
            subject: formatHistoryVersionDate(confirmation, l10n: l),
            detail: l.historyDeleteConfirmDetail,
            cancel: _deleting ? null : l.commonCancel,
            action: _deleting ? l.commonDeleting : l.structureActionDelete,
            danger: true,
            onCancel: _deleting ? null : dismissDelete,
            onAction: _deleting ? null : () => unawaited(_delete()),
          ),
        ),
      ],
    );
  }
}

class _HistoryEntryTitle extends StatefulWidget {
  const _HistoryEntryTitle({required this.title, required this.textCache});

  final String title;
  final WorkspaceTextLayoutCache textCache;

  @override
  State<_HistoryEntryTitle> createState() => _HistoryEntryTitleState();
}

class _HistoryEntryTitleState extends State<_HistoryEntryTitle> {
  static const _previewLines = 2;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final ui = KUi.of(context);
      final style = ui.style(
        ui.type.caption,
        color: ui.colors.onSurfaceVariant,
      );
      final truncated = textExceedsMaxLines(
        text: widget.title,
        maxLines: _previewLines,
        maxWidth: box.maxWidth,
        style: style,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        cache: widget.textCache,
      );
      if (!truncated) return Text(widget.title, style: style);
      final action = _expanded
          ? context.l10n.historyCollapseTitle
          : context.l10n.historyExpandTitle;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_expanded)
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: KReadMedia.historyTitleExpandedHeight,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: Text(widget.title, style: style),
              ),
            )
          else
            Text(
              widget.title,
              style: style,
              maxLines: _previewLines,
              overflow: TextOverflow.ellipsis,
            ),
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: KButton(
              action,
              kind: KButtonKind.tonal,
              capsule: true,
              layout: KButtonLayout.compact,
              textRole: ui.type.caption,
              trailingGlyph: Glyph.chevron,
              trailingTurns: _expanded ? 2 : 0,
              onPressed: () => setState(() => _expanded = !_expanded),
            ),
          ),
        ],
      );
    },
  );
}
