import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/vault.dart' show UnavailableReasonView;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon, IdentityGlyph;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'shared/core_labels.dart';

/// Computes the trigger label for `VaultPickerMenu`, falling back cleanly when
/// file access recovery needs the filename.
String vaultPickerTriggerLabel(
  VaultSummary? current, {
  required bool needsAccess,
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  if (current == null) return l.vaultPickerChooseVault;
  if (needsAccess) return fallbackFileName(current.fileName, l10n: l);
  final displayName = current.displayName?.trim();
  if (displayName != null && displayName.isNotEmpty) return displayName;
  final file = current.fileName?.trim();
  if (file == null || file.isEmpty) return l.commonUnnamedVault;
  const ext = '.kdbx';
  if (file.toLowerCase().endsWith(ext)) {
    final stem = file.substring(0, file.length - ext.length).trim();
    if (stem.isNotEmpty) return stem;
  }
  return file;
}

double vaultMenuChromeHeight(KUi ui, {bool inSheet = false}) {
  final divider = 2 * KSpace.sm + KStroke.border;
  final action = max(
    inSheet
        ? max(KControlShared.sheetOptionHeight, ui.metrics.menuRow)
        : ui.metrics.menuRow,
    ui.line(ui.type.control).ceilToDouble(),
  );
  return 2 * KControlShared.menuInset + divider + 2 * action;
}

class VaultPickerTrigger extends StatelessWidget {
  const VaultPickerTrigger({
    super.key,
    required this.current,
    required this.focusNode,
    required this.open,
    required this.busy,
    required this.onPressed,
  });

  final VaultSummary? current;
  final FocusNode focusNode;
  final bool open;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final target = current;
    final needsAccess =
        target?.unavailableReason == UnavailableReasonView.permissionDenied;
    final sourceMark = target != null
        ? KRemoteInlineMark(
            key: const Key('target-source'),
            kind: target.sourceKind,
            tooltip: target.sourceLabel,
          )
        : null;
    final trailingBadge = switch ((target, sourceMark)) {
      (final t?, final mark?) when t.readOnly && t.unavailableReason == null =>
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.xs,
          children: [
            KStatusChip(
              key: const Key('target-read-only'),
              label: context.l10n.commonReadOnly,
              tone: KStatusTone.warning,
              pill: true,
            ),
            mark,
          ],
        ),
      (_, final mark?) => mark,
      _ => null,
    };
    final titleMode = target != null;
    final label = vaultPickerTriggerLabel(
      target,
      needsAccess: needsAccess,
      l10n: context.l10n,
    );
    final rawFile = target?.fileName?.trim();
    final hasDisplayName = target?.displayName?.trim().isNotEmpty ?? false;
    final tooltip =
        titleMode &&
            !needsAccess &&
            !hasDisplayName &&
            rawFile != null &&
            rawFile.isNotEmpty &&
            label != rawFile
        ? rawFile
        : null;
    return KSelectionTrigger(
      key: const Key('vault-trigger'),
      labelKey: const Key('selected-vault'),
      focusNode: focusNode,
      open: open,
      style: titleMode
          ? KSelectionTriggerStyle.title
          : KSelectionTriggerStyle.picker,
      leadingGlyph: titleMode ? null : IdentityGlyph.vault,
      label: label,
      tooltip: tooltip,
      wrapLabel: needsAccess,
      trailingBadge: trailingBadge,
      onPressed: busy ? null : onPressed,
    );
  }
}

class VaultPickerMenuContent extends StatelessWidget {
  const VaultPickerMenuContent({
    super.key,
    required this.recent,
    required this.selectedId,
    required this.infoRef,
    required this.actions,
    required this.busy,
    required this.canOpen,
    required this.maxListHeight,
    required this.recentScroll,
    required this.menuHeadingKey,
    required this.itemFocusNode,
    required this.infoFocusNode,
    required this.onSelectVault,
    required this.onOpenFile,
    required this.onCreateVault,
    required this.onInfo,
  });

  final List<VaultSummary> recent;
  final String? selectedId;
  final String? infoRef;
  final List<AccessAction> actions;
  final bool busy;
  final bool canOpen;
  final double maxListHeight;
  final ScrollController recentScroll;
  final Key? menuHeadingKey;
  final FocusNode Function(String key) itemFocusNode;
  final FocusNode Function(String ref) infoFocusNode;
  final ValueChanged<String> onSelectVault;
  final VoidCallback onOpenFile;
  final VoidCallback onCreateVault;
  final void Function(BuildContext anchor, VaultSummary v)? onInfo;

  bool _enabled(AccessIntentKind kind, String id) {
    for (final action in actions) {
      if (action.kind == kind && action.id == id) return action.enabled;
    }
    return false;
  }

  KVaultBadge _vaultBadge(KColors c, VaultSummary v) {
    if (v.id == selectedId) {
      return KVaultBadge(fill: c.primary, ink: c.onPrimary);
    }
    var h = 0;
    for (final u in v.id.codeUnits) {
      h = (h * 31 + u) % 3;
    }
    final (fill, ink) = switch (h) {
      0 => (c.roseC, c.onRoseC),
      1 => (c.tealC, c.onTealC),
      _ => (c.orangeC, c.onOrangeC),
    };
    return KVaultBadge(fill: fill, ink: ink);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final labelCounts = <String, int>{};
    for (final v in recent) {
      labelCounts[v.label] = (labelCounts[v.label] ?? 0) + 1;
    }
    return Column(
      key: menuHeadingKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxListHeight),
          child: SingleChildScrollView(
            key: const Key('recent-list'),
            primary: false,
            controller: recentScroll,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final v in recent)
                  _buildRecentRow(
                    l,
                    ui,
                    v,
                    duplicateLabel: (labelCounts[v.label] ?? 0) > 1,
                  ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: KSpace.sm),
          child: Divider(height: KStroke.border),
        ),
        KMenuRow(
          key: const Key('open'),
          focusNode: itemFocusNode('open'),
          leading: const SizedBox.square(
            dimension: KControlShared.vaultBadgeLarge,
            child: Center(child: GlyphIcon(Glyph.folder)),
          ),
          label: l.menuOpenVault,
          onPressed: canOpen ? onOpenFile : null,
        ),
        KMenuRow(
          key: const Key('create-menu'),
          focusNode: itemFocusNode('create-menu'),
          leading: const SizedBox.square(
            dimension: KControlShared.vaultBadgeLarge,
            child: Center(child: GlyphIcon(Glyph.plus)),
          ),
          label: l.menuNewVault,
          onPressed: busy ? null : onCreateVault,
        ),
      ],
    );
  }

  Widget _buildRecentRow(
    AppLocalizations l,
    KUi ui,
    VaultSummary v, {
    bool duplicateLabel = false,
  }) {
    final isSelected = v.id == selectedId;
    final dir = v.directory.trim();
    final source = v.sourceLabel?.trim();
    final subtitle = duplicateLabel
        ? (dir.isNotEmpty ? dir : (source?.isNotEmpty == true ? source : null))
        : null;
    final statusChip = v.unavailableReason != null || v.readOnly
        ? KStatusChip(
            key: Key('status-${v.id}'),
            label: v.unavailableReason != null
                ? l.commonUnavailable
                : l.commonReadOnly,
            tone: v.unavailableReason != null
                ? KStatusTone.error
                : KStatusTone.warning,
          )
        : null;
    final sourceMark = KRemoteInlineMark(
      key: Key('source-${v.id}'),
      kind: v.sourceKind,
      tooltip: v.sourceLabel,
    );
    return Padding(
      padding: EdgeInsets.only(top: v == recent.first ? 0 : KSpace.xs),
      child: KMenuRow(
        key: Key('recent-${v.id}'),
        label: v.label,
        subtitle: subtitle,
        muted: v.unavailableReason != null,
        selected: isSelected,
        showSelectedCheck: false,
        minHeight: ui.metrics.target,
        leading: _vaultBadge(ui.colors, v),
        focusNode: itemFocusNode('recent-${v.id}'),
        onPressed: (isSelected || _enabled(AccessIntentKind.selectRecent, v.id))
            ? () => onSelectVault(v.id)
            : null,
        status: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: KSpace.xs,
          children: [?statusChip, sourceMark],
        ),
        trailingActions: [
          if (onInfo case final showInfo?)
            Builder(
              builder: (anchor) => KIconAction(
                key: Key('info-${v.id}'),
                focusNode: infoFocusNode(v.id),
                label: l.vaultPickerInfoA11y(v.label),
                glyph: Glyph.info,
                selected: infoRef == v.id,
                onPressed: () => showInfo(anchor, v),
              ),
            ),
        ],
      ),
    );
  }
}
