import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart' show fileManagerRevealLabel;
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/workspace.dart' show WriteRestrictionView;
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart' show VaultLabel;
import 'shared/core_labels.dart';

class VaultInfoBody extends StatelessWidget {
  const VaultInfoBody({
    super.key,
    required this.vault,
    required this.showReveal,
    this.compact = false,
    this.onReveal,
    this.onForget,
    this.forgetKey,
    this.status,
    this.writeRestriction,
    this.alwaysShowFileName = false,
  });

  final VaultSummary vault;
  final bool compact;
  final bool alwaysShowFileName;
  final bool showReveal;
  final VoidCallback? onReveal;
  final VoidCallback? onForget;
  final Key? forgetKey;
  final String? status;
  final WriteRestrictionView? writeRestriction;

  String _fullPath() {
    final fileName = fallbackFileName(vault.fileName);
    final dir = vault.directory.trim();
    if (dir.isEmpty) return fileName;
    final sep = dir.endsWith('/') ? '' : '/';
    return '$dir$sep$fileName';
  }

  /// Insert zero-width break hints after `/` so long paths wrap at folder
  /// boundaries instead of splitting mid-word or mid-`.kdbx`.
  String _breakablePath(String path) => path.replaceAll('/', '/\u200B');

  Widget _sourceRow(KUi ui, TextStyle muted, TextStyle valueStyle) {
    final colors = ui.colors;
    final (
      Glyph glyph,
      Color iconColor,
      String label,
    ) = switch (vault.sourceKind) {
      VaultSourceKindView.local => (
        Glyph.folder,
        colors.onSurfaceVariant,
        '本机',
      ),
      VaultSourceKindView.dropbox => (
        Glyph.providerDropbox,
        colors.blue,
        'Dropbox',
      ),
      VaultSourceKindView.webDav => (
        Glyph.providerWebdav,
        colors.teal,
        (vault.sourceLabel?.trim().isNotEmpty == true)
            ? vault.sourceLabel!.trim()
            : 'WebDAV',
      ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: KSpace.md,
      children: [
        Text('来源', style: muted),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.xs,
            children: [
              GlyphIcon(glyph, size: KIconSize.sm, color: iconColor),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: valueStyle,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fileCard(KUi ui, TextStyle muted) {
    final colors = ui.colors;
    final minor = vault.kdbxMinor;
    final versionLabel = minor == null ? '未知' : '4.$minor';
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(KRadius.control),
        side: BorderSide(color: colors.outline, width: KStroke.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.xs,
          children: [
            Row(
              children: [
                Text('文件', style: muted),
                const Spacer(),
                DecoratedBox(
                  key: minor == null
                      ? const Key('vault-info-version-unknown')
                      : const Key('vault-info-version'),
                  decoration: kCornerDecoration(
                    color: colors.containerHigh,
                    borderRadius: BorderRadius.circular(KRadius.tag),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KControlShared.chipPadH,
                      vertical: KControlShared.chipPadV,
                    ),
                    child: Text(
                      versionLabel,
                      style: ui
                          .style(
                            ui.type.caption,
                            color: colors.onSurfaceVariant,
                          )
                          .copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              _breakablePath(_fullPath()),
              style: ui.style(KTypeTokens.infoValue, color: colors.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final colors = ui.colors;
    final muted = ui.style(
      KTypeTokens.infoLabel,
      color: colors.onSurfaceVariant,
    );
    final valueStyle = ui.style(KTypeTokens.infoValue);
    final showFinder = showReveal && vault.canRevealInFileManager;
    final isReadOnly =
        vault.readOnly || writeRestriction == WriteRestrictionView.offlineCache;
    final hasActions = showFinder || onForget != null;

    final actionRows = <Widget>[
      if (showFinder)
        KMenuRow(
          key: const Key('vault-info-reveal'),
          label: fileManagerRevealLabel(Theme.of(context).platform),
          leading: GlyphIcon(
            Glyph.folder,
            size: ui.metrics.buttonIcon,
            color: colors.primary,
          ),
          closeOnPressed: false,
          onPressed: onReveal,
        ),
      if (onForget case final forget?)
        KMenuRow(
          key: forgetKey,
          label: '从最近打开中移除',
          destructive: true,
          leading: GlyphIcon(
            Glyph.removeItem,
            size: ui.metrics.buttonIcon,
            color: colors.error,
          ),
          closeOnPressed: false,
          onPressed: forget,
        ),
    ];

    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        _sourceRow(ui, muted, valueStyle),
        _fileCard(ui, muted),
        if (writeRestriction == WriteRestrictionView.offlineCache)
          Text('离线缓存 · 只读', style: muted)
        else if (status case final reason?)
          Text(reason, style: muted),
      ],
    );

    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.sm,
        children: [
          KSheetGroup(
            children: [
              Padding(padding: const EdgeInsets.all(KSpace.md), child: details),
            ],
          ),
          if (hasActions) KSheetGroup(children: actionRows),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KControlShared.menuPadH,
            KSpace.xs,
            KControlShared.menuPadH,
            KSpace.sm,
          ),
          child: Row(
            spacing: KSpace.sm,
            children: [
              KVaultBadge(
                fill: colors.primaryContainer,
                ink: colors.onPrimaryContainer,
                compact: true,
              ),
              Expanded(
                child: Text(
                  vault.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui
                      .style(ui.type.control, color: colors.onSurface)
                      .copyWith(fontWeight: KTypeTokens.semibold),
                ),
              ),
              if (isReadOnly)
                const KStatusChip(
                  label: '只读',
                  tone: KStatusTone.warning,
                  pill: true,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KControlShared.menuPadH,
          ),
          child: Divider(
            height: KStroke.border,
            thickness: KStroke.border,
            color: colors.outline,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(KControlShared.menuPadH),
          child: details,
        ),
        if (hasActions) ...[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KControlShared.menuPadH,
            ),
            child: Divider(
              height: KStroke.border,
              thickness: KStroke.border,
              color: colors.outline,
            ),
          ),
          const SizedBox(height: KSpace.xs),
          ...actionRows,
        ],
      ],
    );
  }
}
