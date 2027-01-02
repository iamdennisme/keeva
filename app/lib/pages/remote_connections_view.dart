import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources_controller.dart';

class RemoteConnectionsView extends StatelessWidget {
  const RemoteConnectionsView({
    super.key,
    required this.connections,
    required this.busy,
    required this.busyKind,
    required this.busyConnectionId,
    required this.error,
    this.dropboxDisabled = false,
    this.dropboxEnabled = true,
    this.onedriveDisabled = false,
    this.onedriveEnabled = true,
    this.pickFolderMode = false,
    this.addStorageOnly = false,
    this.unifiedOpenMode = false,
    this.onConfigureDropbox,
    this.onConfigureOnedrive,
    required this.onBrowseConnection,
    required this.onReauthorizeConnection,
    required this.onDeleteConnection,
    required this.onConnectDropbox,
    required this.onConnectOnedrive,
    required this.onAddWebdav,
    required this.moreFocusFor,
    this.onPickLocalFile,
    this.onOpenAddStorage,
  });

  final List<ConnectionSummaryView> connections;
  final bool busy;
  final RemoteBusyKind? busyKind;
  final String? busyConnectionId;
  final RemoteErrorView? error;
  final bool dropboxDisabled;
  final bool dropboxEnabled;
  final bool onedriveDisabled;
  final bool onedriveEnabled;
  final bool pickFolderMode;
  final bool addStorageOnly;
  final bool unifiedOpenMode;
  final VoidCallback? onConfigureDropbox;
  final VoidCallback? onConfigureOnedrive;
  final ValueChanged<ConnectionSummaryView> onBrowseConnection;
  final ValueChanged<ConnectionSummaryView> onReauthorizeConnection;
  final ValueChanged<ConnectionSummaryView> onDeleteConnection;
  final VoidCallback onConnectDropbox;
  final VoidCallback onConnectOnedrive;
  final VoidCallback onAddWebdav;
  final FocusNode Function(String connectionId) moreFocusFor;
  final VoidCallback? onPickLocalFile;
  final VoidCallback? onOpenAddStorage;

  Widget _providerRow(
    KUi ui, {
    required Key key,
    required ConnectionKindView kind,
    required String label,
    String? subtitle,
    required VoidCallback onPressed,
    bool loading = false,
    Key? loadingKey,
    bool enabled = true,
  }) => IgnorePointer(
    ignoring: busy || !enabled,
    child: KListAction(
      key: key,
      cornerRadius: 0,
      label: label,
      onPressed: () {
        if (!busy && enabled) onPressed();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Row(
          spacing: KSpace.md,
          children: [
            KRemoteMark.provider(kind),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: ui
                        .style(
                          ui.type.control,
                          color: enabled || loading
                              ? ui.colors.onSurface
                              : ui.disabled,
                        )
                        .copyWith(fontWeight: KTypeTokens.medium),
                  ),
                  if (subtitle case final sub? when sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: enabled
                            ? ui.colors.onSurfaceVariant
                            : ui.disabled,
                      ),
                    ),
                ],
              ),
            ),
            if (loading)
              Semantics(
                liveRegion: true,
                label:
                    (AppLocalizations.of(ui.context) ??
                            lookupAppLocalizations(const Locale('en')))
                        .remoteConnectingLabel(label),
                child: KSpinner(key: loadingKey),
              )
            else
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: enabled ? ui.colors.onSurfaceVariant : ui.disabled,
              ),
          ],
        ),
      ),
    ),
  );

  Widget _localFileGroup(KUi ui) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    return KRemoteGroup(
      children: [
        IgnorePointer(
          ignoring: busy,
          child: KListAction(
            key: const Key('open-local-file'),
            cornerRadius: 0,
            label: l10n.commonLocalFileEllipsis,
            onPressed: () {
              if (!busy) onPickLocalFile!();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.md,
                vertical: KSpace.sm,
              ),
              child: Row(
                spacing: KSpace.md,
                children: [
                  SizedBox.square(
                    dimension: KIconSize.entrySlot,
                    child: DecoratedBox(
                      decoration: kCornerDecoration(
                        color: ui.colors.containerHigh,
                        borderRadius: BorderRadius.circular(
                          KRadius.navigationMark,
                        ),
                      ),
                      child: Center(
                        child: IconTheme(
                          data: IconThemeData(
                            size: KIconSize.md,
                            color: busy
                                ? ui.disabled
                                : ui.colors.onSurfaceVariant,
                          ),
                          child: const GlyphIcon(Glyph.folder),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      l10n.commonLocalFileEllipsis,
                      style: ui
                          .style(
                            ui.type.control,
                            color: busy ? ui.disabled : ui.colors.onSurface,
                          )
                          .copyWith(fontWeight: KTypeTokens.medium),
                    ),
                  ),
                  GlyphIcon(
                    Glyph.chevronRight,
                    size: KIconSize.sm,
                    color: busy ? ui.disabled : ui.colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _connectionMenu(
    AppLocalizations l10n,
    ConnectionSummaryView connection,
  ) => KMenuAnchor(
    alignEnd: true,
    adaptiveSheet: true,
    sheetTitle: l10n.remoteStorageActions,
    outerWidth: KPopover.contextWidth,
    menuChildren: [
      KMenuRow(
        key: Key('browse-${connection.id}'),
        leading: const GlyphIcon(Glyph.folder),
        label: pickFolderMode
            ? l10n.remoteBrowseFolders
            : l10n.remoteBrowseVaults,
        onPressed: busy ? null : () => onBrowseConnection(connection),
      ),
      KMenuRow(
        key: Key('reauth-${connection.id}'),
        leading: const GlyphIcon(Glyph.globe),
        label: l10n.commonReauthorize,
        onPressed: busy ? null : () => onReauthorizeConnection(connection),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: KSpace.xs),
        child: Divider(height: KStroke.border),
      ),
      KMenuRow(
        key: Key('delete-${connection.id}'),
        destructive: true,
        leading: const GlyphIcon(Glyph.trash),
        label: l10n.remoteDeleteStorage,
        onPressed: busy ? null : () => onDeleteConnection(connection),
      ),
    ],
    builder: (context, controller) => KIconAction(
      key: Key('more-${connection.id}'),
      focusNode: moreFocusFor(connection.id),
      label: l10n.remoteStorageActionFor(connection.displayName),
      glyph: Glyph.more,
      showTooltip: false,
      onPressed: busy
          ? null
          : () => controller.isOpen ? controller.close() : controller.open(),
    ),
  );

  Widget _connectionRow(KUi ui, ConnectionSummaryView connection) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    final rawSubtitle = connection.subtitle?.trim();
    final subtitle = (rawSubtitle != null && rawSubtitle.isNotEmpty)
        ? rawSubtitle
        : hasDistinctRemoteDisplayName(connection.kind, connection.displayName)
        ? sourceKindLabel(connectionSourceKind(connection.kind), l10n: l10n)
        : null;
    final rowAction = IgnorePointer(
      ignoring: busy,
      child: KListAction(
        key: Key('connection-${connection.id}'),
        cornerRadius: 0,
        label: connection.displayName,
        onPressed: () {
          if (!busy) onBrowseConnection(connection);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.md,
            vertical: KSpace.sm,
          ),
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
                            style: ui
                                .style(
                                  ui.type.control,
                                  color: busy
                                      ? ui.disabled
                                      : ui.colors.onSurface,
                                )
                                .copyWith(fontWeight: KTypeTokens.medium),
                          ),
                        ),
                        if (connection.authExpired)
                          KStatusChip(
                            label: l10n.remoteAuthExpiredChip,
                            tone: KStatusTone.error,
                            pill: true,
                          ),
                      ],
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(
                          ui.type.caption,
                          color: busy
                              ? ui.disabled
                              : ui.colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: busy ? ui.disabled : ui.colors.onSurfaceVariant,
              ),
              if (!unifiedOpenMode) SizedBox(width: ui.metrics.target),
            ],
          ),
        ),
      ),
    );
    if (unifiedOpenMode) return rowAction;
    return Stack(
      children: [
        rowAction,
        PositionedDirectional(
          end: KSpace.xs,
          top: 0,
          bottom: 0,
          child: Center(
            child:
                ((busyKind == RemoteBusyKind.reauthorizeDropbox ||
                        busyKind == RemoteBusyKind.reauthorizeOnedrive) &&
                    busyConnectionId == connection.id)
                ? Semantics(
                    liveRegion: true,
                    label: l10n.remoteReauthLabel(connection.displayName),
                    child: SizedBox.square(
                      key: Key('reauth-loading-${connection.id}'),
                      dimension: ui.metrics.target,
                      child: const Center(child: KSpinner()),
                    ),
                  )
                : _connectionMenu(l10n, connection),
          ),
        ),
      ],
    );
  }

  Widget _oauthDisabledTip(
    KUi ui, {
    required Key tipKey,
    required Key popoverKey,
    required String tipText,
    required String tipLabel,
  }) {
    final c = ui.colors;
    return KMenuAnchor(
      alignEnd: true,
      outerWidth: KPopover.infoWidth,
      menuChildren: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.sm,
            vertical: KSpace.xs,
          ),
          child: Text(
            tipText,
            key: popoverKey,
            style: ui.style(ui.type.caption, color: c.onSurface),
          ),
        ),
      ],
      builder: (_, menu) => Semantics(
        button: true,
        label: tipLabel,
        child: ExcludeSemantics(
          child: GestureDetector(
            key: tipKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: const Padding(
              padding: EdgeInsets.all(KSpace.xs),
              child: KStatusChip(
                label: '!',
                tone: KStatusTone.warning,
                pill: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _disabledOauthRow(
    KUi ui, {
    required Key rowKey,
    required ConnectionKindView kind,
    required String label,
    required String semanticsLabel,
    required Key tipKey,
    required Key popoverKey,
    required String tipText,
    required String tipLabel,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
    child: Row(
      spacing: KSpace.md,
      children: [
        Expanded(
          child: Semantics(
            enabled: false,
            label: semanticsLabel,
            child: Padding(
              key: rowKey,
              padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
              child: Row(
                spacing: KSpace.md,
                children: [
                  Opacity(
                    opacity: KStateOpacity.disabled,
                    child: KRemoteMark.provider(kind),
                  ),
                  Expanded(
                    child: Text(
                      label,
                      style: ui
                          .style(ui.type.control, color: ui.disabled)
                          .copyWith(fontWeight: KTypeTokens.medium),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _oauthDisabledTip(
          ui,
          tipKey: tipKey,
          popoverKey: popoverKey,
          tipText: tipText,
          tipLabel: tipLabel,
        ),
      ],
    ),
  );

  Widget _providerGroup(KUi ui) {
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    final dropboxAvailable = dropboxEnabled && !dropboxDisabled;
    final dropboxLoading = busyKind == RemoteBusyKind.connectDropbox;
    final onedriveAvailable = onedriveEnabled && !onedriveDisabled;
    final onedriveLoading = busyKind == RemoteBusyKind.connectOnedrive;
    return KRemoteGroup(
      children: [
        if (!dropboxAvailable && !dropboxLoading)
          _disabledOauthRow(
            ui,
            rowKey: const Key('add-dropbox'),
            kind: ConnectionKindView.dropbox,
            label: 'Dropbox',
            semanticsLabel: l10n.remoteDropboxUnconfigured,
            tipKey: const Key('add-dropbox-disabled-tip'),
            popoverKey: const Key('add-dropbox-disabled-popover'),
            tipText: l10n.remoteDropboxDisabledTip,
            tipLabel: l10n.remoteDropboxDisabledTipLabel,
          )
        else
          _providerRow(
            ui,
            key: const Key('add-dropbox'),
            kind: ConnectionKindView.dropbox,
            label: 'Dropbox',
            onPressed: onConnectDropbox,
            loading: dropboxLoading,
            loadingKey: const Key('add-dropbox-loading'),
            enabled: !busy || dropboxLoading,
          ),
        if (!onedriveAvailable && !onedriveLoading)
          _disabledOauthRow(
            ui,
            rowKey: const Key('add-onedrive'),
            kind: ConnectionKindView.oneDrive,
            label: 'OneDrive',
            semanticsLabel: l10n.remoteOnedriveUnconfigured,
            tipKey: const Key('add-onedrive-disabled-tip'),
            popoverKey: const Key('add-onedrive-disabled-popover'),
            tipText: l10n.remoteOnedriveDisabledTip,
            tipLabel: l10n.remoteOnedriveDisabledTipLabel,
          )
        else
          _providerRow(
            ui,
            key: const Key('add-onedrive'),
            kind: ConnectionKindView.oneDrive,
            label: 'OneDrive',
            onPressed: onConnectOnedrive,
            loading: onedriveLoading,
            loadingKey: const Key('add-onedrive-loading'),
            enabled: !busy || onedriveLoading,
          ),
        _providerRow(
          ui,
          key: const Key('add-webdav'),
          kind: ConnectionKindView.webDav,
          label: 'WebDAV',
          subtitle: 'Nextcloud / NAS',
          onPressed: onAddWebdav,
          enabled: !busy,
        ),
      ],
    );
  }

  Widget _sectionHeading(KUi ui, String text) => Padding(
    padding: const EdgeInsets.only(bottom: KSpace.xs),
    child: Text(
      text,
      style: ui
          .style(ui.type.caption, color: ui.colors.onSurfaceVariant)
          .copyWith(fontWeight: KTypeTokens.medium),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    if (addStorageOnly) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _providerGroup(ui),
          if (error != null) ...[
            const SizedBox(height: KSpace.md),
            KRemoteStatus(
              message: remoteErrorText(
                error!,
                l10n:
                    AppLocalizations.of(ui.context) ??
                    lookupAppLocalizations(const Locale('en')),
              ),
            ),
          ],
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unifiedOpenMode && onPickLocalFile != null) ...[
          KRemoteGroup(
            children: [
              IgnorePointer(
                ignoring: busy,
                child: KListAction(
                  key: const Key('open-local-file'),
                  cornerRadius: 0,
                  label:
                      (AppLocalizations.of(ui.context) ??
                              lookupAppLocalizations(const Locale('en')))
                          .commonLocal,
                  onPressed: () {
                    if (!busy) onPickLocalFile!();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.md,
                      vertical: KSpace.sm,
                    ),
                    child: Row(
                      spacing: KSpace.md,
                      children: [
                        const KRemoteMark.folder(),
                        Expanded(
                          child: Text(
                            (AppLocalizations.of(ui.context) ??
                                    lookupAppLocalizations(const Locale('en')))
                                .commonLocal,
                            style: ui
                                .style(
                                  ui.type.control,
                                  color: busy
                                      ? ui.disabled
                                      : ui.colors.onSurface,
                                )
                                .copyWith(fontWeight: KTypeTokens.medium),
                          ),
                        ),
                        GlyphIcon(
                          Glyph.chevronRight,
                          size: KIconSize.sm,
                          color: busy
                              ? ui.disabled
                              : ui.colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              for (final connection in connections)
                _connectionRow(ui, connection),
            ],
          ),
          if (onOpenAddStorage != null) ...[
            const SizedBox(height: KSpace.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: KButton(
                (AppLocalizations.of(ui.context) ??
                        lookupAppLocalizations(const Locale('en')))
                    .createAddStorage,
                key: const Key('open-add-storage'),
                glyph: Glyph.plus,
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: busy ? null : onOpenAddStorage,
              ),
            ),
          ],
        ] else ...[
          if (onPickLocalFile != null) ...[
            _localFileGroup(ui),
            const SizedBox(height: KSpace.md),
          ],
          if (connections.isNotEmpty) ...[
            _sectionHeading(
              ui,
              (AppLocalizations.of(ui.context) ??
                      lookupAppLocalizations(const Locale('en')))
                  .remoteCloudStorage,
            ),
            KRemoteGroup(
              children: [
                for (final connection in connections)
                  _connectionRow(ui, connection),
              ],
            ),
            const SizedBox(height: KSpace.md),
          ],
          _sectionHeading(
            ui,
            (AppLocalizations.of(ui.context) ??
                    lookupAppLocalizations(const Locale('en')))
                .createAddStorage,
          ),
          _providerGroup(ui),
        ],
        if (dropboxDisabled) ...[
          const SizedBox(height: KSpace.md),
          KRemoteStatus(
            key: const Key('remote-dropbox-disabled'),
            message:
                (AppLocalizations.of(ui.context) ??
                        lookupAppLocalizations(const Locale('en')))
                    .remoteDropboxAppKeyRequired,
            actionLabel: onConfigureDropbox == null
                ? null
                : (AppLocalizations.of(ui.context) ??
                          lookupAppLocalizations(const Locale('en')))
                      .remoteConfigure,
            actionKey: const Key('remote-configure-dropbox'),
            onAction: onConfigureDropbox,
          ),
        ],
        if (onedriveDisabled) ...[
          const SizedBox(height: KSpace.md),
          KRemoteStatus(
            key: const Key('remote-onedrive-disabled'),
            message:
                (AppLocalizations.of(ui.context) ??
                        lookupAppLocalizations(const Locale('en')))
                    .remoteOnedriveClientIdRequired,
            actionLabel: onConfigureOnedrive == null
                ? null
                : (AppLocalizations.of(ui.context) ??
                          lookupAppLocalizations(const Locale('en')))
                      .remoteConfigure,
            actionKey: const Key('remote-configure-onedrive'),
            onAction: onConfigureOnedrive,
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: KSpace.md),
          KRemoteStatus(
            message: remoteErrorText(
              error!,
              l10n:
                  AppLocalizations.of(ui.context) ??
                  lookupAppLocalizations(const Locale('en')),
            ),
          ),
        ],
      ],
    );
  }
}
