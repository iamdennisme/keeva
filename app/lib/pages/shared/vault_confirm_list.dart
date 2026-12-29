import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/api/access.dart';
import '../../theme/theme.dart';
import '../../ui/ui.dart';
import '../access_feedback.dart';

KVaultBadge vaultSummaryBadge(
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

class VaultConfirmList extends StatelessWidget {
  const VaultConfirmList({
    super.key,
    required this.vaults,
    this.currentVaultId,
    required this.rowKeyPrefix,
    this.heading,
    this.footnote,
  });

  final List<VaultSummary> vaults;
  final String? currentVaultId;
  final String rowKeyPrefix;
  final String? heading;
  final String? footnote;

  Widget _buildRow(KUi ui, AppLocalizations l10n, VaultSummary vault) {
    final c = ui.colors;
    final label = vault.localizedLabel(l10n);
    final fileName = vault.fileName?.trim() ?? '';
    final showFileName = fileName.isNotEmpty && fileName != label;
    return Padding(
      key: Key('$rowKeyPrefix${vault.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.md,
        vertical: KSpace.sm,
      ),
      child: Row(
        spacing: KSpace.sm,
        children: [
          vaultSummaryBadge(c, vault, currentVaultId),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(ui.type.rowTitle),
                ),
                if (showFileName)
                  Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (vault.id == currentVaultId)
            KStatusChip(
              label: l10n.commonCurrent,
              tone: KStatusTone.accent,
              pill: true,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    final borderRadius = BorderRadius.circular(KRadius.row);
    final card = ClipRSuperellipse(
      borderRadius: borderRadius,
      child: DecoratedBox(
        decoration: kCornerDecoration(
          borderRadius: borderRadius,
          color: c.container,
          side: BorderSide(
            color: highContrast ? c.outlineStrong : c.outline,
            width: highContrast ? KStroke.progress : KStroke.border,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxHeight: KLayout.updateNotesMaxHeight,
          ),
          child: SingleChildScrollView(
            primary: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, vault) in vaults.indexed) ...[
                  if (index > 0)
                    Divider(
                      height: KStroke.border,
                      thickness: KStroke.border,
                      color: c.outline,
                      indent: KSpace.md,
                      endIndent: KSpace.md,
                    ),
                  _buildRow(ui, l10n, vault),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (heading == null && footnote == null) return card;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading case final label?)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: KSpace.xs,
              bottom: KSpace.xs,
            ),
            child: Text(
              label,
              style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
            ),
          ),
        card,
        if (footnote case final note?)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: Text(
              note,
              textAlign: TextAlign.center,
              style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
