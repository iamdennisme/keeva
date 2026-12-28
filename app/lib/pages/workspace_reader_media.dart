import 'dart:math' as math;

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
import 'shared/entry_visuals.dart';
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
    this.clock,
  });

  final String session;
  final BrowseEntryView entry;
  final EffectHost host;
  final ValueChanged<ReaderMediaRequest> onOpen;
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

  Widget _buildHistoryTrigger(AppLocalizations l, KUi ui, String count) {
    final c = ui.colors;
    final historyRow = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: math.max(ui.metrics.target, KLayout.historyRowHeight),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          spacing: KSpace.lg,
          children: [
            workspaceFieldBadge(
              context,
              const GlyphIcon(Glyph.versions),
              c.neutralC,
              c.onNeutralC,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: KSpace.xs,
                children: [
                  Text(
                    l.commonHistoryVersions,
                    style: ui.style(
                      ui.type.fieldLabel,
                      color: c.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    count,
                    style: ui.style(
                      ui.type.body,
                      color: _versions.isEmpty
                          ? c.onSurfaceVariant
                          : c.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            if (_versions.isNotEmpty)
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.md,
                color: c.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    return KListAction(
      key: const Key('workspace-history'),
      label: l.readerHistoryCountA11y(count),
      focusNode: _historyFocus,
      onPressed: () => widget.onOpen(
        ReadHistoryRequest(
          widget.entry.id,
          _historyFocus,
          widget.entry.title,
          _versions,
        ),
      ),
      child: historyRow,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final count = l.readerHistoryVersionCount(_versions.length);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkspaceRelatedCard(
            key: ValueKey(widget.entry.id),
            session: widget.session,
            entryId: widget.entry.id,
            host: widget.host,
            clock: widget.clock,
            historyRow: (_error == null && _versions.isNotEmpty)
                ? _buildHistoryTrigger(l, ui, count)
                : null,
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
          if (_error case final error?) ...[
            const SizedBox(height: KSpace.sm),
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
      ),
    );
  }
}
