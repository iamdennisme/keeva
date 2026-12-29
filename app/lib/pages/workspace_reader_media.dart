import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace.dart';
import '../src/rust/api/workspace_media.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'workspace_media_requests.dart';
import 'workspace_totp.dart';

export 'workspace_attachment_preview.dart' show WorkspaceAttachmentPreview;
export 'workspace_history_panel.dart'
    show WorkspaceHistoryPanel, WorkspaceHistoryPanelState;
export 'workspace_media_requests.dart'
    show ReadAttachmentRequest, ReadHistoryRequest, ReaderMediaRequest;

class WorkspaceReaderMedia extends StatefulWidget {
  const WorkspaceReaderMedia({
    super.key,
    required this.session,
    required this.entry,
    required this.host,
    required this.onOpen,
    this.modifiedDate,
    this.clock,
  });

  final String session;
  final BrowseEntryView entry;
  final EffectHost host;
  final ValueChanged<ReaderMediaRequest> onOpen;
  final DateTime? modifiedDate;
  final DateTime Function()? clock;

  @override
  State<WorkspaceReaderMedia> createState() => _WorkspaceReaderMediaState();
}

class _WorkspaceReaderMediaState extends State<WorkspaceReaderMedia> {
  final _historyFocus = FocusNode();
  List<WorkspaceAttachmentView> _attachments = const [];
  List<WorkspaceHistoryVersionView> _versions = const [];
  OpenErrorView? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant WorkspaceReaderMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.entry.id != widget.entry.id) {
      _load();
    }
  }

  void _load() {
    try {
      final id = widget.entry.id;
      _attachments = workspaceAttachments(session: widget.session, entryId: id);
      _versions = workspaceHistory(session: widget.session, entryId: id);
      _error = null;
    } on OpenErrorView catch (error) {
      _error = error;
    }
  }

  @override
  void dispose() {
    _historyFocus.dispose();
    super.dispose();
  }

  Widget _buildHistoryTrigger(AppLocalizations l, KUi ui, TextStyle metaStyle) {
    final c = ui.colors;
    final count = l.readerHistoryVersionCount(_versions.length);
    return KListAction(
      key: const Key('workspace-history'),
      label: l.readerHistoryCountA11y(count),
      focusNode: _historyFocus,
      cornerRadius: KRadius.pill,
      minHeight: ui.metrics.target,
      onPressed: () => widget.onOpen(
        ReadHistoryRequest(
          widget.entry.id,
          _historyFocus,
          widget.entry.title,
          _versions,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.xs,
          children: [
            GlyphIcon(
              Glyph.versions,
              size: KIconSize.sm,
              color: c.onSurfaceVariant,
            ),
            Text(
              '${l.commonHistoryVersions} · ${_versions.length}',
              style: metaStyle,
            ),
            GlyphIcon(
              Glyph.chevronRight,
              size: KIconSize.sm,
              color: c.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildMetadataFooter(AppLocalizations l, KUi ui) {
    final hasHistory = _error == null && _versions.isNotEmpty;
    final date = widget.modifiedDate;
    if (date == null && !hasHistory) return null;
    final metaStyle = ui
        .style(ui.type.caption, color: ui.colors.onSurfaceVariant)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final modifiedLabel = date == null
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: KSpace.xs),
            child: Text(
              l.readerModifiedDate(date.toIso8601String().split('T').first),
              style: metaStyle,
            ),
          );
    final historyTrigger = hasHistory
        ? _buildHistoryTrigger(l, ui, metaStyle)
        : null;
    final Widget bar;
    if (modifiedLabel != null && historyTrigger != null) {
      bar = Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: KSpace.md,
        runSpacing: KSpace.xs,
        children: [modifiedLabel, historyTrigger],
      );
    } else if (modifiedLabel != null) {
      bar = Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: modifiedLabel,
        ),
      );
    } else {
      bar = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: historyTrigger,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.md),
      child: bar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final footer = _buildMetadataFooter(l, ui);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkspaceRelatedCard(
          key: ValueKey(widget.entry.id),
          session: widget.session,
          entryId: widget.entry.id,
          host: widget.host,
          clock: widget.clock,
          attachments: [
            if (_error == null)
              for (final attachment in _attachments)
                WorkspaceAttachmentRow(
                  key: ValueKey(attachment.id),
                  attachment: attachment,
                  onExport: () => exportWorkspaceAttachment(
                    context,
                    host: widget.host,
                    session: widget.session,
                    entryId: widget.entry.id,
                    attachmentId: attachment.id,
                  ),
                  onPreview: attachment.previewable
                      ? (origin) => widget.onOpen(
                          ReadAttachmentRequest(
                            widget.entry.id,
                            origin,
                            attachment,
                          ),
                        )
                      : null,
                ),
          ],
        ),
        ?footer,
        if (_error case final error?) ...[
          const SizedBox(height: KSpace.md),
          Text(
            errorText(error, l10n: l),
            style: ui.style(ui.type.caption, color: c.error),
          ),
          const SizedBox(height: KSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: KButton(l.commonRetry, onPressed: () => setState(_load)),
          ),
        ],
      ],
    );
  }
}
