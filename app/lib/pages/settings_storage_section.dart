import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources.dart';
import 'remote_sources_views.dart';

class SettingsStorageSection extends StatelessWidget {
  const SettingsStorageSection({
    super.key,
    required this.host,
    required this.access,
    required this.connections,
    required this.busy,
    required this.onRefresh,
  });

  final EffectHost host;
  final AccessView access;
  final List<ConnectionSummaryView> connections;
  final bool busy;
  final VoidCallback onRefresh;

  Future<void> _reauthorize(
    BuildContext context,
    ConnectionSummaryView connection,
  ) async {
    switch (connection.kind) {
      case ConnectionKindView.webDav:
        await showRemoteSources(
          context,
          host: host,
          reauthorizeConnectionId: connection.id,
        );
        onRefresh();
      case ConnectionKindView.dropbox:
        final outcome = await reauthorizeDropboxConnection(
          connectionId: connection.id,
          fromBrowser: false,
          browseFolder: '/',
        );
        if (!context.mounted) return;
        if (outcome.error case final submitError?) {
          final message = switch (submitError) {
            RemoteSubmitErrorView_Remote(:final error) => remoteErrorText(
              error,
            ),
            RemoteSubmitErrorView_DropboxDisabled() => '请先配置 Dropbox App Key',
            RemoteSubmitErrorView_AccessIssue() => '重新授权失败，请稍后重试',
          };
          showToast(context, message, tone: KToastTone.error);
        }
        onRefresh();
    }
  }

  Future<void> _delete(
    BuildContext context,
    ConnectionSummaryView connection,
  ) async {
    final affected = access.recent
        .where((v) => v.connectionId == connection.id)
        .toList();
    final deleted = await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (close) => RemoteDeleteConfirmationDialog(
          connection: connection,
          affectedVaults: affected,
          currentVaultId: access.target?.id,
          onDelete: (id) async {
            try {
              final outcome = await deleteConnection(connectionId: id);
              return switch (outcome) {
                DeleteConnectionOutcomeView_Deleted() => (
                  deleted: true,
                  error: null,
                ),
                DeleteConnectionOutcomeView_Failed(:final error) => (
                  deleted: false,
                  error: error,
                ),
              };
            } on RemoteErrorView catch (error) {
              return (deleted: false, error: error);
            } on Object {
              return (deleted: false, error: RemoteErrorView.storage);
            }
          },
          onClose: close,
        ),
      ),
    );
    if (deleted == true) onRefresh();
  }

  Widget _buildRow(
    BuildContext context,
    KUi ui,
    ConnectionSummaryView connection,
  ) {
    final subtitle = connection.subtitle?.trim();
    return ConstrainedBox(
      key: Key('settings-storage-row-${connection.id}'),
      constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
      child: Padding(
        padding: ui.settingsRowPadding,
        child: Row(
          spacing: KSpace.md,
          children: [
            KRemoteMark.provider(connection.kind),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    spacing: KSpace.sm,
                    children: [
                      Flexible(
                        child: Text(
                          connection.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(ui.settingsRowTitle),
                        ),
                      ),
                      if (connection.authExpired)
                        KStatusChip(
                          key: Key('settings-storage-expired-${connection.id}'),
                          label: '需重新授权',
                          tone: KStatusTone.error,
                          pill: true,
                        ),
                    ],
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            KMenuAnchor(
              alignEnd: true,
              adaptiveSheet: true,
              sheetTitle: connection.displayName,
              outerWidth: KPopover.contextWidth,
              menuChildren: [
                KMenuRow(
                  key: Key('settings-storage-reauth-${connection.id}'),
                  leading: const GlyphIcon(Glyph.globe),
                  label: '重新授权',
                  onPressed: busy
                      ? null
                      : () => unawaited(_reauthorize(context, connection)),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: KSpace.xs),
                  child: Divider(height: KStroke.border),
                ),
                KMenuRow(
                  key: Key('settings-storage-delete-${connection.id}'),
                  destructive: true,
                  leading: const GlyphIcon(Glyph.trash),
                  label: '删除',
                  onPressed: busy
                      ? null
                      : () => unawaited(_delete(context, connection)),
                ),
              ],
              builder: (context, controller) => KIconAction(
                key: Key('settings-storage-more-${connection.id}'),
                label: '存储操作 · ${connection.displayName}',
                glyph: Glyph.more,
                showTooltip: false,
                onPressed: busy
                    ? null
                    : () => controller.isOpen
                          ? controller.close()
                          : controller.open(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    if (connections.isEmpty) {
      return SettingsRows(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
            child: Padding(
              padding: ui.settingsRowPadding,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '暂无云存储',
                  key: const Key('settings-storage-empty'),
                  style: ui.style(
                    ui.type.body,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    return SettingsRows(
      children: [for (final conn in connections) _buildRow(context, ui, conn)],
    );
  }
}
