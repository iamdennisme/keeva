import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources.dart';
import 'vault_info_panel.dart';
import 'vault_relocate.dart';

KVaultBadge settingsVaultBadge(
  KColors c,
  VaultSummary vault,
  String? currentId,
) {
  if (vault.id == currentId) {
    return KVaultBadge(fill: c.primary, ink: c.onPrimary, compact: true);
  }
  var h = 0;
  for (final u in vault.id.codeUnits) {
    h = (h * 31 + u) % 3;
  }
  final (fill, ink) = switch (h) {
    0 => (c.roseC, c.onRoseC),
    1 => (c.tealC, c.onTealC),
    _ => (c.orangeC, c.onOrangeC),
  };
  return KVaultBadge(fill: fill, ink: ink, compact: true);
}

class SettingsVaultsSection extends StatelessWidget {
  const SettingsVaultsSection({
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

  bool _actionEnabled(AccessIntentKind kind, String id) {
    for (final action in access.actions) {
      if (action.kind == kind && action.id == id) return action.enabled;
    }
    return false;
  }

  Future<void> _showDetail(BuildContext context, VaultSummary vault) async {
    final route = KModalRoute<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭密码库详情',
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (dialogContext) => VaultInfoPanel(
        vault: vault,
        anchor: Rect.zero,
        groupId: dialogContext,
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
    final confirmed = await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (choose) => KConfirmation(
          key: Key('settings-vault-remove-confirm-${vault.id}'),
          title: '移除密码库？',
          subject: vault.label,
          detail: vault.sourceKind == VaultSourceKindView.local
              ? '仅从列表移除，不删除本机文件。'
              : '仅从列表移除，不影响云端文件。',
          cancel: '取消',
          action: '移除',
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

  String? _cloudTooltip(VaultSummary vault) {
    final label = vault.sourceLabel?.trim();
    if (label != null && label.isNotEmpty) return label;
    return sourceKindLabel(vault.sourceKind);
  }

  List<Widget> _buildMenuItems(
    BuildContext context,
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
          label: '重新定位',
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
          label: '重新授权',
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
              ? '重新授权'
              : '重试',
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
            label: '打开',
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
          label: '移动',
          onPressed: busy ? null : () => unawaited(_relocate(context, vault)),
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
            label: '显示文件',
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
        label: '详情',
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
        label: '移除',
        onPressed: busy
            ? null
            : () => unawaited(_confirmRemove(context, vault)),
      ),
    );
    return items;
  }

  Widget _buildRow(BuildContext context, KUi ui, VaultSummary vault) {
    final currentId = access.target?.id;
    final isCurrent = vault.id == currentId;
    final (chipLabel, chipTone) = vault.unavailableReason != null
        ? ('不可用', KStatusTone.error)
        : isCurrent
        ? ('当前', KStatusTone.accent)
        : vault.readOnly
        ? ('只读', KStatusTone.warning)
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
                      vault.label,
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
                ],
              ),
            ),
            if (vault.sourceKind != VaultSourceKindView.local)
              KRemoteInlineMark(
                key: Key('settings-vault-source-${vault.id}'),
                kind: vault.sourceKind,
                tooltip: _cloudTooltip(vault),
              ),
            KMenuAnchor(
              alignEnd: true,
              adaptiveSheet: true,
              sheetTitle: vault.label,
              outerWidth: KPopover.contextWidth,
              menuChildren: _buildMenuItems(context, vault, isCurrent),
              builder: (context, controller) => KIconAction(
                key: Key('settings-vault-more-${vault.id}'),
                label: '密码库操作 · ${vault.label}',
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
      return SettingsRows(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
            child: Padding(
              padding: ui.settingsRowPadding,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '暂无密码库',
                  key: const Key('settings-vaults-empty'),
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
      children: [for (final vault in recent) _buildRow(context, ui, vault)],
    );
  }
}
