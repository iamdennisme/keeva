import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../src/rust/api/remote.dart';
import '../../theme/theme.dart';
import '../glyphs.dart';
import 'k_action.dart';
import 'k_context.dart';
import 'k_empty_state.dart';
import 'k_remote_status.dart';

export 'k_remote_inputs.dart';
export 'k_remote_status.dart';

class KRemoteBrowser extends StatefulWidget {
  static const deferredLoadingDelay = Duration(milliseconds: 180);

  const KRemoteBrowser({
    super.key,
    required this.connection,
    this.view,
    this.loading = false,
    this.loadingMessage,
    this.error,
    this.onRetry,
    this.onReauthorize,
    this.pickFolderMode = false,
    this.onCreateHere,
    required this.onFolder,
    required this.onVault,
  });
  final ConnectionSummaryView connection;
  final RemoteBrowseView? view;
  final bool loading;
  final String? loadingMessage;
  final String? error;
  final VoidCallback? onRetry, onReauthorize, onCreateHere;
  final bool pickFolderMode;
  final ValueChanged<String> onFolder;
  final ValueChanged<RemoteEntryView> onVault;

  @override
  State<KRemoteBrowser> createState() => _KRemoteBrowserState();
}

class _KRemoteBrowserState extends State<KRemoteBrowser> {
  Timer? _loadingTimer;
  bool _showDeferredLoading = false;

  bool get _hasActiveView => widget.view?.connectionId == widget.connection.id;

  void _syncLoadingTimer() {
    if (widget.loading && _hasActiveView) {
      if (_loadingTimer == null && !_showDeferredLoading) {
        _loadingTimer = Timer(KRemoteBrowser.deferredLoadingDelay, () {
          _loadingTimer = null;
          if (!mounted || !widget.loading || !_hasActiveView) return;
          setState(() => _showDeferredLoading = true);
        });
      }
      return;
    }
    _loadingTimer?.cancel();
    _loadingTimer = null;
    _showDeferredLoading = false;
  }

  @override
  void initState() {
    super.initState();
    _syncLoadingTimer();
  }

  @override
  void didUpdateWidget(KRemoteBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLoadingTimer();
  }

  @override
  void dispose() {
    _loadingTimer?.cancel();
    super.dispose();
  }

  Widget _buildBreadcrumbs(KUi ui, RemoteBrowseView? activeView) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    final raw = activeView?.breadcrumbs ?? const <RemoteBreadcrumbView>[];
    final parts = raw.isEmpty
        ? <({Key key, String label, String path})>[
            (
              key: const Key('remote-root'),
              label: l10n.uiRemoteRootFolder,
              path: '/',
            ),
          ]
        : [
            for (var i = 0; i < raw.length; i++)
              (
                key: i == 0
                    ? const Key('remote-root')
                    : Key('remote-breadcrumb-${raw[i].path}'),
                label: i == 0 ? l10n.uiRemoteRootFolder : raw[i].label,
                path: raw[i].path,
              ),
          ];
    final breadcrumbs = <Widget>[];
    final visualDisabled =
        widget.loading && (!_hasActiveView || _showDeferredLoading);
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        breadcrumbs.add(
          GlyphIcon(
            Glyph.chevronRight,
            size: KIconSize.sm,
            color: ui.colors.onSurfaceVariant,
          ),
        );
      }
      final part = parts[i];
      if (i == parts.length - 1) {
        breadcrumbs.add(
          Padding(
            key: part.key,
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.sm,
              vertical: KSpace.xs,
            ),
            child: Text(
              part.label,
              style: ui
                  .style(ui.type.caption, color: ui.colors.onSurface)
                  .copyWith(fontWeight: KTypeTokens.medium),
            ),
          ),
        );
      } else {
        breadcrumbs.add(
          KButton(
            part.label,
            key: part.key,
            kind: KButtonKind.quiet,
            layout: KButtonLayout.compact,
            textRole: ui.type.caption,
            onPressed: visualDisabled
                ? null
                : () {
                    if (!widget.loading) widget.onFolder(part.path);
                  },
          ),
        );
      }
    }
    return Semantics(
      label: l10n.uiRemotePathLabel,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.sm,
          vertical: KSpace.xs,
        ),
        decoration: kCornerDecoration(
          color: ui.colors.container,
          borderRadius: BorderRadius.circular(KRadius.control),
          side: BorderSide(color: ui.colors.outline, width: KStroke.border),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: KSpace.xs,
          runSpacing: KSpace.xs,
          children: breadcrumbs,
        ),
      ),
    );
  }

  Widget _buildDisabledVaultRow(KUi ui, RemoteEntryView entry) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    return Semantics(
      key: Key('remote-entry-${entry.path}'),
      enabled: false,
      label: l10n.uiRemoteFolderOnlyItemA11y(entry.displayName),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Row(
          spacing: KSpace.md,
          children: [
            const KRemoteMark.vault(),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.control, color: ui.disabled),
                  ),
                  Text(
                    l10n.uiRemoteFolderOnly,
                    style: ui.style(ui.type.caption, color: ui.disabled),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryRow(KUi ui, RemoteEntryView entry) {
    if (widget.pickFolderMode && entry.kind == RemoteEntryKindView.vault) {
      return _buildDisabledVaultRow(ui, entry);
    }
    return KListAction(
      key: Key('remote-entry-${entry.path}'),
      cornerRadius: 0,
      label: entry.displayName,
      onPressed: () {
        if (widget.loading) return;
        switch (entry.kind) {
          case RemoteEntryKindView.folder:
            widget.onFolder(entry.path);
          case RemoteEntryKindView.vault:
            widget.onVault(entry);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Row(
          spacing: KSpace.md,
          children: [
            entry.kind == RemoteEntryKindView.folder
                ? const KRemoteMark.folder()
                : const KRemoteMark.vault(),
            Expanded(
              child: Text(
                entry.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.style(ui.type.control),
              ),
            ),
            if (entry.kind == RemoteEntryKindView.folder)
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: ui.colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryList(
    KUi ui,
    List<RemoteEntryView> entries, {
    required bool bounded,
  }) {
    final radius = BorderRadius.circular(
      ui.liquid ? KRadius.liquidCard : KRadius.row,
    );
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
          child: ListView.builder(
            primary: false,
            padding: EdgeInsets.zero,
            shrinkWrap: !bounded,
            physics: bounded ? null : const NeverScrollableScrollPhysics(),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final row = _buildEntryRow(ui, entries[index]);
              if (index == 0) return row;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(
                    height: KStroke.border,
                    thickness: KStroke.border,
                    color: ui.colors.outline,
                  ),
                  row,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildErrorSection() {
    if (widget.error == null) return const [];
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return [
      KRemoteStatus(message: widget.error!),
      if (widget.onReauthorize != null || widget.onRetry != null) ...[
        const SizedBox(height: KSpace.sm),
        Wrap(
          spacing: KSpace.sm,
          runSpacing: KSpace.sm,
          children: [
            if (widget.onReauthorize != null)
              KButton(
                l10n.commonReauthorize,
                key: const Key('reauthorize'),
                kind: KButtonKind.primary,
                onPressed: widget.loading ? null : widget.onReauthorize,
              ),
            if (widget.onRetry != null)
              KButton(
                l10n.commonRetry,
                key: const Key('remote-retry'),
                kind: KButtonKind.tonal,
                onPressed: widget.loading ? null : widget.onRetry,
              ),
          ],
        ),
      ],
      const SizedBox(height: KSpace.md),
    ];
  }

  Widget _buildEmptyState(KUi ui) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    return KEmptyState(
      key: const Key('remote-empty'),
      title: widget.pickFolderMode
          ? l10n.uiRemoteEmptyFolders
          : l10n.uiRemoteEmptyVaults,
      action: (!widget.pickFolderMode && widget.onCreateHere != null)
          ? KButton(
              l10n.uiRemoteCreateHere,
              key: const Key('remote-create-here'),
              kind: KButtonKind.primary,
              glyph: Glyph.plus,
              onPressed: widget.loading ? null : widget.onCreateHere,
            )
          : null,
    );
  }

  Widget _buildEmptyLoading(KUi ui) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return Semantics(
      key: const Key('remote-loading'),
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.sm,
        children: [
          const KSpinner(size: KIconSize.lg),
          Text(
            widget.loadingMessage ?? l10n.uiRemoteLoadingFolder,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayLoading(KUi ui) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return Semantics(
      key: const Key('remote-loading'),
      liveRegion: true,
      child: DecoratedBox(
        decoration: kCornerDecoration(
          color: ui.colors.surface,
          borderRadius: BorderRadius.circular(KRadius.pill),
          side: BorderSide(color: ui.colors.outline, width: KStroke.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.md,
            vertical: KSpace.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.sm,
            children: [
              const KSpinner(size: KIconSize.sm),
              Text(
                widget.loadingMessage ?? l10n.uiRemoteLoadingFolder,
                style: ui.style(ui.type.caption, color: ui.colors.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final activeView = _hasActiveView ? widget.view : null;
    final entries = activeView?.entries ?? const <RemoteEntryView>[];
    final hasError = widget.error != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        final Widget content;
        if (widget.loading && activeView == null) {
          final status = _buildEmptyLoading(ui);
          content = bounded
              ? Center(child: status)
              : Padding(
                  padding: const EdgeInsets.symmetric(vertical: KSpace.xl),
                  child: Center(child: status),
                );
        } else if (activeView != null && !hasError && entries.isEmpty) {
          final empty = _buildEmptyState(ui);
          content = bounded ? Center(child: empty) : empty;
        } else if (activeView != null && entries.isNotEmpty) {
          content = _buildEntryList(ui, entries, bounded: bounded);
        } else {
          content = const SizedBox.shrink();
        }
        final body = activeView != null
            ? Stack(
                fit: bounded ? StackFit.expand : StackFit.loose,
                children: [
                  IgnorePointer(ignoring: widget.loading, child: content),
                  if (widget.loading && _showDeferredLoading)
                    Positioned.fill(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: 1),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : KDurations.press,
                        builder: (_, value, child) =>
                            Opacity(opacity: value, child: child),
                        child: ColoredBox(
                          color: ui.colors.surface.withValues(
                            alpha: KStateOpacity.navigationDivider,
                          ),
                          child: Center(child: _buildOverlayLoading(ui)),
                        ),
                      ),
                    ),
                ],
              )
            : content;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            _buildBreadcrumbs(ui, activeView),
            const SizedBox(height: KSpace.md),
            ..._buildErrorSection(),
            if (bounded) Expanded(child: body) else body,
          ],
        );
      },
    );
  }
}
