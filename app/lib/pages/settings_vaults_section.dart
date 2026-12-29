import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart'
    show Glyph, GlyphIcon, IdentityGlyph, IdentityGlyphIcon;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources.dart';
import 'shared/vault_confirm_list.dart';
import 'vault_backup_dialog.dart';
import 'vault_info_panel.dart';
import 'vault_relocate.dart';

KVaultBadge settingsVaultBadge(
  KColors c,
  VaultSummary vault,
  String? currentId,
) => vaultSummaryBadge(c, vault, currentId);

class SettingsVaultsSection extends StatelessWidget {
  const SettingsVaultsSection({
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

  bool _actionEnabled(AccessIntentKind kind, String id) {
    for (final action in access.actions) {
      if (action.kind == kind && action.id == id) return action.enabled;
    }
    return false;
  }

  Future<void> _showDetail(BuildContext context, VaultSummary vault) async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final route = KModalRoute<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: l10n.settingsVaultCloseDetail,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (dialogContext) => VaultInfoPanel(
        vault: vault,
        backup: backups[vault.id],
        anchor: Rect.zero,
        groupId: dialogContext,
        onRetryBackup: backups[vault.id]?.status == BackupStatusKindView.failed
            ? () {
                Navigator.of(dialogContext).pop();
                unawaited(_backup(context, vault));
              }
            : null,
        showReveal:
            usesDesktopWindows(Theme.of(context).platform) &&
            vault.canRevealInFileManager,
        onReveal: vault.canRevealInFileManager
            ? () {
                Navigator.of(dialogContext).pop();
                unawaited(
                  host.submitAccessIntent(
                    AccessIntent(
                      kind: AccessIntentKind.revealRecent,
                      id: vault.id,
                    ),
                  ),
                );
              }
            : null,
        onClose: () => Navigator.of(dialogContext).pop(),
      ),
    );
    await Navigator.of(context).push(route);
  }

  Future<void> _confirmRemove(BuildContext context, VaultSummary vault) async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final confirmed = await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (choose) => KConfirmation(
          key: Key('settings-vault-remove-confirm-${vault.id}'),
          glyph: Glyph.trash,
          title: l10n.settingsVaultRemoveTitle,
          content: VaultConfirmList(
            vaults: [vault],
            currentVaultId: access.target?.id,
            rowKeyPrefix: 'remove-vault-item-',
            footnote: vault.sourceKind == VaultSourceKindView.local
                ? l10n.settingsVaultRemoveLocalDetail
                : l10n.settingsVaultRemoveRemoteDetail,
          ),
          cancel: l10n.commonCancel,
          action: l10n.commonRemove,
          danger: true,
          onCancel: () => choose(false),
          onAction: () => choose(true),
        ),
      ),
    );
    if (confirmed != true) return;
    await host.submitAccessIntent(
      AccessIntent(kind: AccessIntentKind.forgetRecent, id: vault.id),
    );
    onRefresh();
  }

  Future<void> _reauthorize(BuildContext context, VaultSummary vault) async {
    if (vault.sourceKind == VaultSourceKindView.webDav &&
        vault.connectionId != null) {
      await showRemoteSources(
        context,
        host: host,
        reauthorizeConnectionId: vault.connectionId,
      );
      onRefresh();
      return;
    }
    await host.submitAccessIntent(
      AccessIntent(kind: AccessIntentKind.reauthorize, id: vault.id),
    );
    onRefresh();
  }

  Future<void> _relocate(BuildContext context, VaultSummary vault) async {
    final moved = await showRelocateVaultDialog(
      context,
      host: host,
      vault: vault,
      connections: connections,
    );
    if (moved) onRefresh();
  }

  Future<void> _backup(BuildContext context, VaultSummary vault) async {
    final changed = await showVaultBackupDialog(
      context,
      host: host,
      vault: vault,
      connections: connections,
      initialBackup: backups[vault.id],
    );
    if (changed) onRefresh();
  }

  String? _cloudTooltip(AppLocalizations l10n, VaultSummary vault) {
    final label = vault.sourceLabel?.trim();
    if (label != null && label.isNotEmpty) return label;
    return sourceKindLabel(vault.sourceKind, l10n: l10n);
  }

  List<Widget> _buildMenuItems(
    BuildContext context,
    AppLocalizations l10n,
    VaultSummary vault,
    bool isCurrent,
  ) {
    final reason = vault.unavailableReason;
    final items = <Widget>[];
    if (reason == UnavailableReasonView.notFound) {
      items.add(
        KMenuRow(
          key: Key('settings-vault-relocate-${vault.id}'),
          leading: const GlyphIcon(Glyph.folder),
          label: l10n.commonRelocate,
          onPressed: busy
              ? null
              : () => unawaited(
                  host
                      .submitAccessIntent(
                        AccessIntent(
                          kind: AccessIntentKind.relocate,
                          id: vault.id,
                        ),
                      )
                      .then((_) => onRefresh()),
                ),
        ),
      );
    } else if (reason == UnavailableReasonView.authExpired) {
      items.add(
        KMenuRow(
          key: Key('settings-vault-reauth-${vault.id}'),
          leading: const GlyphIcon(Glyph.globe),
          label: l10n.commonReauthorize,
          onPressed: busy
              ? null
              : () => unawaited(_reauthorize(context, vault)),
        ),
      );
    } else if (reason != null) {
      items.add(
        KMenuRow(
          key: Key('settings-vault-recover-${vault.id}'),
          leading: GlyphIcon(
            reason == UnavailableReasonView.permissionDenied
                ? Glyph.folder
                : Glyph.refresh,
          ),
          label: reason == UnavailableReasonView.permissionDenied
              ? l10n.commonReauthorize
              : l10n.commonRetry,
          onPressed: busy
              ? null
              : () => unawaited(
                  reason == UnavailableReasonView.permissionDenied
                      ? _reauthorize(context, vault)
                      : host
                            .submitAccessIntent(
                              AccessIntent(
                                kind: AccessIntentKind.retry,
                                id: vault.id,
                              ),
                            )
                            .then((_) => onRefresh()),
                ),
        ),
      );
    } else {
      if (!isCurrent) {
        items.add(
          KMenuRow(
            key: Key('settings-vault-open-${vault.id}'),
            leading: const GlyphIcon(Glyph.vault),
            label: l10n.commonOpen,
            onPressed: busy
                ? null
                : () => unawaited(
                    host
                        .submitAccessIntent(
                          AccessIntent(
                            kind: AccessIntentKind.selectRecent,
                            id: vault.id,
                          ),
                        )
                        .then((_) => onRefresh()),
                  ),
          ),
        );
      }
      items.add(
        KMenuRow(
          key: Key('settings-vault-move-${vault.id}'),
          leading: const GlyphIcon(Glyph.move),
          label: l10n.commonMove,
          onPressed: busy ? null : () => unawaited(_relocate(context, vault)),
        ),
      );
      items.add(
        KMenuRow(
          key: Key('settings-vault-backup-${vault.id}'),
          leading: const GlyphIcon(Glyph.versions),
          label: l10n.vaultBackupMenuAction,
          onPressed: busy ? null : () => unawaited(_backup(context, vault)),
        ),
      );
      if (usesDesktopWindows(Theme.of(context).platform) &&
          vault.sourceKind == VaultSourceKindView.local &&
          vault.canRevealInFileManager &&
          _actionEnabled(AccessIntentKind.revealRecent, vault.id)) {
        items.add(
          KMenuRow(
            key: Key('settings-vault-reveal-${vault.id}'),
            leading: const GlyphIcon(Glyph.folder),
            label: l10n.commonRevealFile,
            onPressed: busy
                ? null
                : () => unawaited(
                    host.submitAccessIntent(
                      AccessIntent(
                        kind: AccessIntentKind.revealRecent,
                        id: vault.id,
                      ),
                    ),
                  ),
          ),
        );
      }
    }
    items.add(
      KMenuRow(
        key: Key('settings-vault-detail-${vault.id}'),
        leading: const GlyphIcon(Glyph.info),
        label: l10n.commonDetails,
        onPressed: busy ? null : () => unawaited(_showDetail(context, vault)),
      ),
    );
    items.add(
      const Padding(
        padding: EdgeInsets.symmetric(vertical: KSpace.xs),
        child: Divider(height: KStroke.border),
      ),
    );
    items.add(
      KMenuRow(
        key: Key('settings-vault-remove-${vault.id}'),
        destructive: true,
        leading: const GlyphIcon(Glyph.trash),
        label: l10n.commonRemove,
        onPressed: busy
            ? null
            : () => unawaited(_confirmRemove(context, vault)),
      ),
    );
    return items;
  }

  Widget _buildRow(BuildContext context, KUi ui, VaultSummary vault) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final currentId = access.target?.id;
    final isCurrent = vault.id == currentId;
    final (chipLabel, chipTone) = vault.unavailableReason != null
        ? (l10n.commonUnavailable, KStatusTone.error)
        : isCurrent
        ? (l10n.commonCurrent, KStatusTone.accent)
        : vault.readOnly
        ? (l10n.commonReadOnly, KStatusTone.warning)
        : (null, null);
    return ConstrainedBox(
      key: Key('settings-vault-row-${vault.id}'),
      constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
      child: Padding(
        padding: ui.settingsRowPadding,
        child: Row(
          spacing: KSpace.md,
          children: [
            settingsVaultBadge(ui.colors, vault, currentId),
            Expanded(
              child: Row(
                spacing: KSpace.sm,
                children: [
                  Flexible(
                    child: Text(
                      vault.localizedLabel(l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(ui.settingsRowTitle),
                    ),
                  ),
                  if (chipLabel != null && chipTone != null)
                    KStatusChip(
                      key: Key('settings-vault-status-${vault.id}'),
                      label: chipLabel,
                      tone: chipTone,
                      pill: true,
                    ),
                  if (backups[vault.id]?.status == BackupStatusKindView.failed)
                    KStatusChip(
                      key: Key('settings-vault-backup-failed-${vault.id}'),
                      label: l10n.vaultBackupStatusFailed,
                      tone: KStatusTone.error,
                      pill: true,
                    ),
                ],
              ),
            ),
            KRemoteInlineMark(
              key: Key('settings-vault-source-${vault.id}'),
              kind: vault.sourceKind,
              tooltip: vault.sourceKind == VaultSourceKindView.local
                  ? l10n.commonLocal
                  : _cloudTooltip(l10n, vault),
            ),
            KMenuAnchor(
              alignEnd: true,
              adaptiveSheet: true,
              sheetTitle: vault.localizedLabel(l10n),
              outerWidth: KPopover.contextWidth,
              menuChildren: _buildMenuItems(context, l10n, vault, isCurrent),
              builder: (context, controller) => KIconAction(
                key: Key('settings-vault-more-${vault.id}'),
                label: l10n.settingsVaultActionFor(vault.localizedLabel(l10n)),
                glyph: Glyph.more,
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
    final recent = access.recent;
    if (recent.isEmpty) {
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('en'));
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.lg,
          vertical: KSpace.xxl,
        ),
        child: KEmptyState(
          key: const Key('settings-vaults-empty'),
          icon: IdentityGlyphIcon(
            IdentityGlyph.vault,
            size: KIconSize.lg,
            color: ui.colors.onBlueC,
          ),
          iconFill: ui.colors.blueC,
          title: l10n.settingsSummaryVaultCount(0),
          subtitle: l10n.settingsVaultsEmptySubtitle,
        ),
      );
    }
    return SettingsRows(
      children: [for (final vault in recent) _buildRow(context, ui, vault)],
    );
  }
}
