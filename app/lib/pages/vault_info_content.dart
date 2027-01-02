import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart' show fileManagerRevealLabel;
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/workspace.dart' show WriteRestrictionView;
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart' show VaultLabel, backupFullPath, backupStatusText;
import 'shared/core_labels.dart';

Widget buildVaultSourceMark(VaultSummary vault, AppLocalizations l10n) {
  final (Key key, String tooltip, Widget mark) = switch (vault.sourceKind) {
    VaultSourceKindView.local => (
      const Key('vault-info-source-local'),
      l10n.commonLocal,
      const KRemoteMark.folder(compact: true),
    ),
    VaultSourceKindView.dropbox => (
      const Key('vault-info-source-dropbox'),
      'Dropbox',
      const KRemoteMark.provider(ConnectionKindView.dropbox, compact: true),
    ),
    VaultSourceKindView.oneDrive => (
      const Key('vault-info-source-onedrive'),
      'OneDrive',
      const KRemoteMark.provider(ConnectionKindView.oneDrive, compact: true),
    ),
    VaultSourceKindView.webDav => (
      const Key('vault-info-source-webdav'),
      (vault.sourceLabel?.trim().isNotEmpty == true)
          ? vault.sourceLabel!.trim()
          : 'WebDAV',
      const KRemoteMark.provider(ConnectionKindView.webDav, compact: true),
    ),
  };
  return KTooltip(
    key: key,
    message: tooltip,
    excludeFromSemantics: true,
    child: mark,
  );
}

String? vaultWebDavSubtitle(VaultSummary vault) {
  if (vault.sourceKind != VaultSourceKindView.webDav) return null;
  final label = vault.sourceLabel?.trim();
  return (label != null && label.isNotEmpty) ? label : null;
}

class VaultInfoBody extends StatelessWidget {
  const VaultInfoBody({
    super.key,
    required this.vault,
    required this.showReveal,
    this.compact = false,
    this.onReveal,
    this.onForget,
    this.onRetryBackup,
    this.forgetKey,
    this.status,
    this.backup,
    this.writeRestriction,
    this.alwaysShowFileName = false,
  });

  final VaultSummary vault;
  final bool compact;
  final bool alwaysShowFileName;
  final bool showReveal;
  final VoidCallback? onReveal;
  final VoidCallback? onForget;
  final VoidCallback? onRetryBackup;
  final Key? forgetKey;
  final String? status;
  final VaultBackupSummaryView? backup;
  final WriteRestrictionView? writeRestriction;

  String _fullPath(AppLocalizations l) {
    final fileName = fallbackFileName(vault.fileName, l10n: l);
    final dir = vault.directory.trim();
    if (dir.isEmpty) return fileName;
    final sep = dir.endsWith('/') ? '' : '/';
    return '$dir$sep$fileName';
  }

  /// Insert zero-width break hints after `/` so long paths wrap at folder
  /// boundaries instead of splitting mid-word or mid-`.kdbx`.
  String _breakablePath(String path) => path.replaceAll('/', '/\u200B');

  Widget _versionChip(AppLocalizations l, KUi ui) {
    final colors = ui.colors;
    final minor = vault.kdbxMinor;
    final versionLabel = minor == null ? l.commonUnknown : 'KDBX 4.$minor';
    return DecoratedBox(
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
              .style(ui.type.caption, color: colors.onSurfaceVariant)
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ),
    );
  }

  Widget _pathBox(AppLocalizations l, KUi ui) {
    final colors = ui.colors;
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: colors.container,
        borderRadius: BorderRadius.circular(KRadius.control),
        side: BorderSide(color: colors.outline, width: KStroke.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.sm),
        child: Text(
          _breakablePath(_fullPath(l)),
          textAlign: TextAlign.start,
          style: ui.style(KTypeTokens.infoValue, color: colors.onSurface),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final colors = ui.colors;
    final muted = ui.style(
      KTypeTokens.infoLabel,
      color: colors.onSurfaceVariant,
    );
    final showFinder = showReveal && vault.canRevealInFileManager;
    final isReadOnly =
        vault.readOnly || writeRestriction == WriteRestrictionView.offlineCache;
    final hasActions = showFinder || onForget != null;

    final actionRows = <Widget>[
      if (showFinder)
        KMenuRow(
          key: const Key('vault-info-reveal'),
          label: fileManagerRevealLabel(Theme.of(context).platform, l10n: l),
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
          label: l.vaultInfoForgetRecent,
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

    final statusNote = writeRestriction == WriteRestrictionView.offlineCache
        ? l.commonOfflineCache
        : status;
    final webDavLabel = vaultWebDavSubtitle(vault);
    final backupRow = switch (backup) {
      final b? => DecoratedBox(
        key: const Key('vault-info-backup'),
        decoration: kCornerDecoration(
          color: colors.container,
          borderRadius: BorderRadius.circular(KRadius.control),
          side: BorderSide(color: colors.outline, width: KStroke.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.xs,
            children: [
              Row(
                spacing: KSpace.xs,
                children: [
                  Expanded(
                    child: Text(
                      '${l.vaultBackupSectionTitle}: ${_breakablePath(backupFullPath(b))}',
                      style: ui.style(ui.type.caption, color: colors.onSurface),
                    ),
                  ),
                ],
              ),
              Row(
                spacing: KSpace.xs,
                children: [
                  Expanded(
                    child: Text(
                      backupStatusText(b, l10n: l),
                      style: ui.style(
                        ui.type.caption,
                        color: b.status == BackupStatusKindView.failed
                            ? colors.error
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (b.status == BackupStatusKindView.failed &&
                      onRetryBackup != null)
                    KButton(
                      l.commonRetry,
                      key: const Key('vault-info-backup-retry'),
                      kind: KButtonKind.neutral,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: onRetryBackup,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      null => null,
    };
    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        _pathBox(l, ui),
        ?backupRow,
        if (statusNote case final reason?) Text(reason, style: muted),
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.xs,
            children: [
              Row(
                spacing: KSpace.sm,
                children: [
                  buildVaultSourceMark(vault, l),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          vault.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui
                              .style(ui.type.control, color: colors.onSurface)
                              .copyWith(fontWeight: KTypeTokens.semibold),
                        ),
                        if (webDavLabel != null)
                          Text(
                            webDavLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.style(
                              ui.type.caption,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (!isReadOnly) _versionChip(l, ui),
                ],
              ),
              if (isReadOnly)
                Wrap(
                  spacing: KSpace.xs,
                  runSpacing: KSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _versionChip(l, ui),
                    KStatusChip(
                      label: l.commonReadOnly,
                      tone: KStatusTone.warning,
                      pill: true,
                    ),
                  ],
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KControlShared.menuPadH,
            0,
            KControlShared.menuPadH,
            KControlShared.menuPadH,
          ),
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
