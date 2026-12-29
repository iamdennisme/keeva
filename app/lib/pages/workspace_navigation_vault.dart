import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/core_labels.dart';
import 'vault_info_panel.dart';
import 'vault_picker_content.dart';

class WorkspaceNavigationVaultIdentity extends StatefulWidget {
  const WorkspaceNavigationVaultIdentity({
    super.key,
    required this.vault,
    required this.rail,
    required this.writeRestriction,
    this.weakRemoteVersion = false,
    required this.onVisibilityChanged,
    this.recent = const [],
    this.accessActions = const [],
    this.onSelectVault,
    this.onOpenVaultSource,
    this.onCreateVault,
  });

  final VaultSummary? vault;
  final bool rail;
  final WriteRestrictionView? writeRestriction;
  final bool weakRemoteVersion;
  final void Function(VoidCallback dismiss, bool visible) onVisibilityChanged;
  final List<VaultSummary> recent;
  final List<AccessAction> accessActions;
  final ValueChanged<String>? onSelectVault;
  final VoidCallback? onOpenVaultSource;
  final VoidCallback? onCreateVault;

  @override
  State<WorkspaceNavigationVaultIdentity> createState() =>
      _WorkspaceNavigationVaultIdentityState();
}

class _WorkspaceNavigationVaultIdentityState
    extends State<WorkspaceNavigationVaultIdentity> {
  final _menu = MenuController();
  final _scroll = ScrollController();
  final _focusNodes = <String, FocusNode>{};

  FocusNode _focusFor(String key) =>
      _focusNodes.putIfAbsent(key, () => FocusNode(debugLabel: key));

  @override
  void dispose() {
    _scroll.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _buildIdentityContent(
    BuildContext context,
    KUi ui, {
    required Widget mark,
    required VaultSummary? target,
    required String label,
    required bool readOnly,
    required bool canSwitch,
  }) {
    final cloudMark = target != null
        ? KRemoteInlineMark(
            key: const Key('workspace-vault-source'),
            kind: target.sourceKind,
            tooltip: target.sourceLabel,
          )
        : null;
    final rowContent = Row(
      spacing: KSpace.xs,
      children: [
        mark,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.xs,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(KTypeTokens.workspaceVaultTitle),
                    ),
                  ),
                  ?cloudMark,
                  if (canSwitch)
                    GlyphIcon(
                      Glyph.chevron,
                      size: KIconSize.sm,
                      color: ui.colors.onSurfaceVariant,
                    ),
                ],
              ),
              if (readOnly)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.xs),
                  child: KStatusChip(
                    label: context.l10n.commonReadOnly,
                    tone: KStatusTone.warning,
                    pill: true,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
      child: rowContent,
    );
  }

  Widget _buildSwitcherTitle(
    BuildContext context,
    KUi ui, {
    required Widget mark,
    required VaultSummary target,
    required String label,
    required bool readOnly,
    required double menuWidth,
  }) {
    final canSwitch = widget.recent.length > 1;
    final content = _buildIdentityContent(
      context,
      ui,
      mark: mark,
      target: target,
      label: label,
      readOnly: readOnly,
      canSwitch: canSwitch,
    );
    if (!canSwitch) return content;
    return KMenuAnchor(
      controller: _menu,
      outerWidth: menuWidth,
      menuChildren: [
        VaultPickerMenuContent(
          recent: widget.recent,
          selectedId: target.id,
          infoRef: null,
          actions: widget.accessActions,
          busy: false,
          canOpen: widget.onOpenVaultSource != null,
          maxListHeight: KPopover.menuMax,
          recentScroll: _scroll,
          menuHeadingKey: null,
          itemFocusNode: _focusFor,
          infoFocusNode: _focusFor,
          onSelectVault: (id) {
            _menu.close();
            if (id != target.id) widget.onSelectVault?.call(id);
          },
          onOpenFile: () {
            _menu.close();
            widget.onOpenVaultSource?.call();
          },
          onCreateVault: () {
            _menu.close();
            widget.onCreateVault?.call();
          },
          onInfo: null,
        ),
      ],
      builder: (context, controller) => KListAction(
        key: const Key('workspace-vault-switcher'),
        cornerRadius: KRadius.row,
        label: context.l10n.navSwitchVaultA11y(label),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final target = widget.vault;
    final label = target == null
        ? l.navVaultFallback
        : fallbackVaultName(target.displayName, target.fileName, l10n: l);
    final readOnly =
        target?.readOnly == true || widget.writeRestriction != null;
    final mark = _VaultBrandMark(
      label: label,
      rail: widget.rail,
      readOnly: readOnly,
    );
    final info = target == null
        ? null
        : _WorkspaceVaultInfo(
            vault: target,
            onVisibilityChanged: widget.onVisibilityChanged,
            rail: widget.rail,
            writeRestriction: widget.writeRestriction,
            status: switch (widget.writeRestriction) {
              WriteRestrictionView.offlineCache => l.commonOfflineCache,
              WriteRestrictionView.safePublicationUnavailable =>
                l.commonSaveUnsupportedLocation,
              WriteRestrictionView.filePermission => null,
              null =>
                widget.weakRemoteVersion
                    ? l.vaultInfoWebdavWeakVersionNotice
                    : null,
            },
          );
    if (widget.rail) return Column(spacing: KSpace.xs, children: [mark, ?info]);
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: KSpace.xs,
        children: [
          Expanded(
            child: target == null
                ? _buildIdentityContent(
                    context,
                    ui,
                    mark: mark,
                    target: null,
                    label: label,
                    readOnly: readOnly,
                    canSwitch: false,
                  )
                : _buildSwitcherTitle(
                    context,
                    ui,
                    mark: mark,
                    target: target,
                    label: label,
                    readOnly: readOnly,
                    menuWidth: constraints.maxWidth,
                  ),
          ),
          ?info,
        ],
      ),
    );
  }
}

class _VaultBrandMark extends StatelessWidget {
  const _VaultBrandMark({
    required this.label,
    required this.rail,
    required this.readOnly,
  });

  final String label;
  final bool rail;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final c = KUi.of(context).colors;
    return Padding(
      padding: EdgeInsets.all(rail ? KSpace.xs : 0),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(KRadius.chip),
            child: Image.asset(
              'assets/branding/keeva-mark.png',
              width: rail ? KIconSize.entrySlot : KIconSize.navSlot,
              height: rail ? KIconSize.entrySlot : KIconSize.navSlot,
              semanticLabel: rail
                  ? (readOnly
                        ? context.l10n.navVaultReadOnlyA11y(label)
                        : label)
                  : null,
            ),
          ),
          if (rail && readOnly)
            PositionedDirectional(
              end: -KSpace.xs,
              bottom: -KSpace.xs,
              child: KTooltip(
                message: context.l10n.commonReadOnly,
                excludeFromSemantics: true,
                child: DecoratedBox(
                  decoration: kCornerDecoration(
                    color: c.orangeC,
                    borderRadius: BorderRadius.circular(KRadius.chip),
                    side: BorderSide(color: c.container),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(KSpace.xs / 2),
                    child: IdentityGlyphIcon(
                      IdentityGlyph.lock,
                      key: const Key('workspace-vault-read-only'),
                      size: KIconSize.sm,
                      color: c.onOrangeC,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WorkspaceVaultInfo extends StatefulWidget {
  const _WorkspaceVaultInfo({
    required this.vault,
    required this.rail,
    required this.status,
    required this.writeRestriction,
    required this.onVisibilityChanged,
  });

  final VaultSummary vault;
  final bool rail;
  final String? status;
  final WriteRestrictionView? writeRestriction;
  final void Function(VoidCallback dismiss, bool visible) onVisibilityChanged;

  @override
  State<_WorkspaceVaultInfo> createState() => _WorkspaceVaultInfoState();
}

class _WorkspaceVaultInfoState extends State<_WorkspaceVaultInfo> {
  final _portal = OverlayPortalController();
  final _focus = FocusNode();
  PopupRoute<void>? _route;
  bool _disposed = false;

  bool get _showing => _portal.isShowing || _route != null;

  void _dismiss() {
    if (_portal.isShowing) {
      if (mounted && !_disposed) setState(_portal.hide);
      widget.onVisibilityChanged(_dismiss, false);
    }
    final route = _route;
    if (route != null) {
      _route = null;
      widget.onVisibilityChanged(_dismiss, false);
      scheduleSafeRouteRemoval(route);
    }
  }

  void _close() {
    _dismiss();
    if (mounted && !_disposed) _focus.requestFocus();
  }

  VaultBackupSummaryView? _backupFor(String vaultId) {
    try {
      for (final item in listVaultBackups()) {
        if (item.vaultId == vaultId) return item;
      }
    } on Object {
      // Ignore in mocked tests without backup runtime wiring.
    }
    return null;
  }

  Future<void> _openCompactDialog() async {
    if (_route != null || !mounted || _disposed) return;
    final navigator = Navigator.of(context);
    final route = KModalRoute<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.l10n.navCloseVaultInfo,
      scrimTapRegionGroupId: _portal,
      sheetTransition: true,
      builder: (dialogContext) {
        final backup = _backupFor(widget.vault.id);
        return VaultInfoPanel(
          vault: widget.vault,
          backup: backup,
          onRetryBackup: backup?.status == BackupStatusKindView.failed
              ? () {
                  Navigator.of(dialogContext).pop();
                  unawaited(runVaultBackupNow(vaultId: widget.vault.id));
                }
              : null,
          anchor: Rect.zero,
          beside: widget.rail ? KLayout.rail : null,
          alignLeft: KSpace.sm,
          groupId: _portal,
          status: widget.status,
          writeRestriction: widget.writeRestriction,
          alwaysShowFileName: widget.rail,
          onClose: () => Navigator.of(dialogContext).pop(),
          showReveal: false,
        );
      },
    );
    setState(() => _route = route);
    widget.onVisibilityChanged(_dismiss, true);
    try {
      await navigator.push(route);
    } finally {
      if (_route == route) {
        if (mounted && !_disposed) {
          setState(() => _route = null);
        } else {
          _route = null;
        }
        widget.onVisibilityChanged(_dismiss, false);
        if (mounted && !_disposed) _focus.requestFocus();
      }
    }
  }

  void _toggle() {
    if (_showing) {
      _close();
      return;
    }
    if (MediaQuery.sizeOf(context).width < KBreakpoint.medium) {
      unawaited(_openCompactDialog());
      return;
    }
    setState(_portal.show);
    widget.onVisibilityChanged(_dismiss, true);
  }

  @override
  void dispose() {
    _disposed = true;
    final route = _route;
    if (route != null) {
      _route = null;
      scheduleSafeRouteRemoval(route);
    }
    widget.onVisibilityChanged(_dismiss, false);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, info) {
        final anchor = MatrixUtils.transformRect(
          info.childPaintTransform,
          Offset.zero & info.childSize,
        );
        final backup = _backupFor(widget.vault.id);
        return VaultInfoPanel(
          vault: widget.vault,
          backup: backup,
          onRetryBackup: backup?.status == BackupStatusKindView.failed
              ? () {
                  _close();
                  unawaited(runVaultBackupNow(vaultId: widget.vault.id));
                }
              : null,
          anchor: anchor,
          beside: widget.rail ? KLayout.rail : KLayout.sidebar,
          alignLeft: KSpace.sm,
          maxWidth: widget.rail ? null : KLayout.sidebar - KSpace.lg,
          groupId: _portal,
          status: widget.status,
          writeRestriction: widget.writeRestriction,
          alwaysShowFileName: widget.rail,
          onClose: _close,
          showReveal: false,
        );
      },
      child: TapRegion(
        groupId: _portal,
        child: KIconAction(
          key: const Key('workspace-library-info'),
          glyph: Glyph.info,
          label: context.l10n.navVaultInfo,
          focusNode: _focus,
          selected: _showing,
          onPressed: _toggle,
        ),
      ),
    );
  }
}
