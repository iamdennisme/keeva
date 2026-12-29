import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/api/remote.dart';
import '../../theme/theme.dart';
import '../glyphs.dart';
import 'k_action.dart';
import 'k_context.dart';
import 'k_notice.dart';
import 'k_tooltip.dart';

String sourceKindLabel(VaultSourceKindView kind, {AppLocalizations? l10n}) =>
    switch (kind) {
      VaultSourceKindView.local =>
        (l10n ?? lookupAppLocalizations(const Locale('zh'))).commonLocal,
      VaultSourceKindView.webDav => 'WebDAV',
      VaultSourceKindView.dropbox => 'Dropbox',
      VaultSourceKindView.oneDrive => 'OneDrive',
    };

VaultSourceKindView connectionSourceKind(ConnectionKindView kind) =>
    switch (kind) {
      ConnectionKindView.webDav => VaultSourceKindView.webDav,
      ConnectionKindView.dropbox => VaultSourceKindView.dropbox,
      ConnectionKindView.oneDrive => VaultSourceKindView.oneDrive,
    };

String formatRemoteSourceLabel(ConnectionKindView kind, String displayName) {
  final provider = sourceKindLabel(connectionSourceKind(kind));
  final trimmed = displayName.trim();
  return (trimmed.isEmpty || trimmed == provider)
      ? provider
      : '$trimmed · $provider';
}

bool hasDistinctRemoteDisplayName(ConnectionKindView kind, String displayName) {
  final trimmed = displayName.trim();
  return trimmed.isNotEmpty &&
      trimmed != sourceKindLabel(connectionSourceKind(kind));
}

enum _KRemoteMarkKind { dropbox, onedrive, webdav, folder, vault }

/// 密码库来源的轻量图标（本机、Dropbox、OneDrive、WebDAV 均显示）。
class KRemoteInlineMark extends StatelessWidget {
  const KRemoteInlineMark({super.key, required this.kind, this.tooltip});
  final VaultSourceKindView kind;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final label = (tooltip != null && tooltip!.trim().isNotEmpty)
        ? tooltip!.trim()
        : sourceKindLabel(kind, l10n: l10n);
    final (glyph, ink) = switch (kind) {
      VaultSourceKindView.local => (Glyph.folder, ui.colors.onSurfaceVariant),
      VaultSourceKindView.dropbox => (Glyph.providerDropbox, ui.colors.blue),
      VaultSourceKindView.oneDrive => (Glyph.providerOnedrive, ui.colors.blue),
      VaultSourceKindView.webDav => (Glyph.providerWebdav, ui.colors.teal),
    };
    return Semantics(
      label: label,
      child: KTooltip(
        message: label,
        excludeFromSemantics: true,
        child: GlyphIcon(glyph, size: KIconSize.sm, color: ink),
      ),
    );
  }
}

class KRemoteMark extends StatelessWidget {
  const KRemoteMark.provider(
    ConnectionKindView kind, {
    super.key,
    this.compact = false,
  }) : _kind = kind == ConnectionKindView.dropbox
           ? _KRemoteMarkKind.dropbox
           : kind == ConnectionKindView.oneDrive
           ? _KRemoteMarkKind.onedrive
           : _KRemoteMarkKind.webdav;

  const KRemoteMark.folder({super.key, this.compact = false})
    : _kind = _KRemoteMarkKind.folder;

  const KRemoteMark.vault({super.key})
    : _kind = _KRemoteMarkKind.vault,
      compact = false;

  final _KRemoteMarkKind _kind;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = KUi.of(context).colors;
    final (bg, fg, glyph) = switch (_kind) {
      _KRemoteMarkKind.dropbox => (c.blueC, c.onBlueC, Glyph.providerDropbox),
      _KRemoteMarkKind.onedrive => (c.blueC, c.onBlueC, Glyph.providerOnedrive),
      _KRemoteMarkKind.webdav => (c.tealC, c.onTealC, Glyph.providerWebdav),
      _KRemoteMarkKind.folder => (c.orangeC, c.onOrangeC, Glyph.folder),
      _KRemoteMarkKind.vault => (c.blueC, c.onBlueC, Glyph.vault),
    };
    return Container(
      width: compact ? KIconSize.lg : KIconSize.entrySlot,
      height: compact ? KIconSize.lg : KIconSize.entrySlot,
      alignment: Alignment.center,
      decoration: kCornerDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(
          compact ? KRadius.chip : KRadius.navigationMark,
        ),
      ),
      child: GlyphIcon(
        glyph,
        size: compact ? KIconSize.sm : KIconSize.md,
        color: fg,
      ),
    );
  }
}

class KRemoteGroup extends StatelessWidget {
  const KRemoteGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final cardRadius = ui.liquid ? KRadius.liquidCard : KRadius.row;
    final radius = BorderRadius.circular(cardRadius);
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: ui.colors.surface,
        borderRadius: radius,
      ),
      child: ClipRSuperellipse(
        borderRadius: radius,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: kCornerDecoration(
            borderRadius: radius,
            side: BorderSide(color: ui.colors.outline, width: KStroke.border),
          ),
          child: KGroupedRowScope(
            cardRadius: cardRadius,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: KStroke.border,
                      thickness: KStroke.border,
                      color: ui.colors.outline,
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class KRemoteStatus extends StatelessWidget {
  const KRemoteStatus({
    super.key,
    required this.message,
    this.error = true,
    this.tone,
    this.loading = false,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });
  final String message;
  final bool error;
  final KNoticeTone? tone;
  final bool loading;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final resolvedTone =
        tone ?? (error ? KNoticeTone.error : KNoticeTone.neutral);
    final hasAction = actionLabel != null && onAction != null;
    return KNotice(
      tone: resolvedTone,
      body: message,
      loading: loading,
      liveRegion: true,
      actions: hasAction
          ? [
              KButton(
                actionLabel!,
                key: actionKey,
                kind: KButtonKind.tonal,
                layout: KButtonLayout.compact,
                onPressed: onAction,
              ),
            ]
          : const [],
    );
  }
}
