import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart'
    show Glyph, GlyphIcon, IdentityGlyph, IdentityGlyphIcon;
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
    this.backups = const {},
    required this.busy,
    required this.onRefresh,
  });

  final EffectHost host;
  final AccessView access;
  final List<ConnectionSummaryView> connections;
  final Map<String, VaultBackupSummaryView> backups;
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
      case ConnectionKindView.oneDrive:
        final provider = connection.kind == ConnectionKindView.oneDrive
            ? OAuthProviderKindView.oneDrive
            : OAuthProviderKindView.dropbox;
        try {
          final outcome = await reauthorizeOauthConnection(
            provider: provider,
            connectionId: connection.id,
            fromBrowser: false,
            browseFolder: '/',
          );
          if (!context.mounted) return;
          if (outcome.error case final submitError?) {
            final l10n =
                AppLocalizations.of(context) ??
                lookupAppLocalizations(const Locale('en'));
            final message = switch (submitError) {
              RemoteSubmitErrorView_Remote(:final error) => remoteErrorText(
                error,
                l10n: l10n,
              ),
              RemoteSubmitErrorView_OAuthDisabled(:final provider) =>
                provider == OAuthProviderKindView.oneDrive
                    ? l10n.remoteOnedriveClientIdRequired
                    : l10n.remoteDropboxAppKeyRequired,
              RemoteSubmitErrorView_AccessIssue() =>
                l10n.settingsStorageReauthFailed,
            };
            showToast(context, message, tone: KToastTone.error);
          }
        } on RemoteErrorView catch (error) {
          if (!context.mounted) return;
          final l10n =
              AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en'));
          showToast(
            context,
            remoteErrorText(error, l10n: l10n),
            tone: KToastTone.error,
          );
        } catch (_) {
          if (!context.mounted) return;
          final l10n =
              AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en'));
          showToast(
            context,
            l10n.settingsStorageReauthFailed,
            tone: KToastTone.error,
          );
        } finally {
          if (context.mounted) {
            onRefresh();
          }
        }
    }
  }

  Future<void> _delete(
    BuildContext context,
    ConnectionSummaryView connection,
  ) async {
    final affected = access.recent
        .where((v) => v.connectionId == connection.id)
        .toList();
    final affectedBackupVaults = access.recent
        .where(
          (v) =>
              v.connectionId != connection.id &&
              backups[v.id]?.connectionId == connection.id,
        )
        .toList();
    final deleted = await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (close) => RemoteDeleteConfirmationDialog(
          connection: connection,
          affectedVaults: affected,
          affectedBackupVaults: affectedBackupVaults,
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
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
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
                          label: l10n.remoteAuthExpiredChip,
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
                  label: l10n.commonReauthorize,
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
                  label: l10n.commonRemove,
                  onPressed: busy
                      ? null
                      : () => unawaited(_delete(context, connection)),
                ),
              ],
              builder: (context, controller) => KIconAction(
                key: Key('settings-storage-more-${connection.id}'),
                label: l10n.remoteStorageActionFor(connection.displayName),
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
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('en'));
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.lg,
          vertical: KSpace.xxl,
        ),
        child: KEmptyState(
          key: const Key('settings-storage-empty'),
          icon: IdentityGlyphIcon(
            IdentityGlyph.globe,
            size: KIconSize.lg,
            color: ui.colors.onTealC,
          ),
          iconFill: ui.colors.tealC,
          title: l10n.settingsSummaryStorageCount(0),
          subtitle: l10n.settingsStorageEmptySubtitle,
          action: KButton(
            l10n.createAddStorage,
            key: const Key('settings-storage-empty-add'),
            glyph: Glyph.plus,
            kind: KButtonKind.primary,
            onPressed: busy
                ? null
                : () => unawaited(() async {
                    await showRemoteSources(
                      context,
                      host: host,
                      addStorageOnly: true,
                    );
                    if (context.mounted) onRefresh();
                  }()),
          ),
        ),
      );
    }
    return SettingsRows(
      children: [for (final conn in connections) _buildRow(context, ui, conn)],
    );
  }
}
