import 'package:material_ui/material_ui.dart';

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
    this.pickFolderMode = false,
    this.addStorageOnly = false,
    this.unifiedOpenMode = false,
    this.onConfigureDropbox,
    required this.onBrowseConnection,
    required this.onReauthorizeConnection,
    required this.onDeleteConnection,
    required this.onConnectDropbox,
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
  final bool pickFolderMode;
  final bool addStorageOnly;
  final bool unifiedOpenMode;
  final VoidCallback? onConfigureDropbox;
  final ValueChanged<ConnectionSummaryView> onBrowseConnection;
  final ValueChanged<ConnectionSummaryView> onReauthorizeConnection;
  final ValueChanged<ConnectionSummaryView> onDeleteConnection;
  final VoidCallback onConnectDropbox;
  final VoidCallback onAddWebdav;
  final FocusNode Function(String connectionId) moreFocusFor;
  final VoidCallback? onPickLocalFile;
  final VoidCallback? onOpenAddStorage;

  Widget _providerRow(
    KUi ui, {
    required Key key,
    required ConnectionKindView kind,
    required String label,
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
              child: Text(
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
            ),
            if (loading)
              Semantics(
                liveRegion: true,
                label: '正在连接 $label…',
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

  Widget _localFileGroup(KUi ui) => KRemoteGroup(
    children: [
      IgnorePointer(
        ignoring: busy,
        child: KListAction(
          key: const Key('open-local-file'),
          cornerRadius: 0,
          label: '本机文件…',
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
                    '本机文件…',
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

  Widget _connectionMenu(ConnectionSummaryView connection) => KMenuAnchor(
    alignEnd: true,
    adaptiveSheet: true,
    sheetTitle: '存储操作',
    outerWidth: KPopover.contextWidth,
    menuChildren: [
      KMenuRow(
        key: Key('browse-${connection.id}'),
        leading: const GlyphIcon(Glyph.folder),
        label: pickFolderMode ? '浏览文件夹' : '浏览密码库',
        onPressed: busy ? null : () => onBrowseConnection(connection),
      ),
      KMenuRow(
        key: Key('reauth-${connection.id}'),
        leading: const GlyphIcon(Glyph.globe),
        label: '重新授权',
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
        label: '删除存储',
        onPressed: busy ? null : () => onDeleteConnection(connection),
      ),
    ],
    builder: (context, controller) => KIconAction(
      key: Key('more-${connection.id}'),
      focusNode: moreFocusFor(connection.id),
      label: '存储操作 · ${connection.displayName}',
      glyph: Glyph.more,
      showTooltip: false,
      onPressed: busy
          ? null
          : () => controller.isOpen ? controller.close() : controller.open(),
    ),
  );

  Widget _connectionRow(KUi ui, ConnectionSummaryView connection) {
    final rawSubtitle = connection.subtitle?.trim();
    final subtitle = (rawSubtitle != null && rawSubtitle.isNotEmpty)
        ? rawSubtitle
        : hasDistinctRemoteDisplayName(connection.kind, connection.displayName)
        ? sourceKindLabel(connectionSourceKind(connection.kind))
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
                          const KStatusChip(
                            label: '需重新授权',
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
                (busyKind == RemoteBusyKind.reauthorizeDropbox &&
                    busyConnectionId == connection.id)
                ? Semantics(
                    liveRegion: true,
                    label: '正在重新授权 ${connection.displayName}…',
                    child: SizedBox.square(
                      key: Key('reauth-loading-${connection.id}'),
                      dimension: ui.metrics.target,
                      child: const Center(child: KSpinner()),
                    ),
                  )
                : _connectionMenu(connection),
          ),
        ),
      ],
    );
  }

  Widget _dropboxDisabledTip(KUi ui) {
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
            '未配置 Dropbox App Key，请前往「设置 → 高级」配置。',
            key: const Key('add-dropbox-disabled-popover'),
            style: ui.style(ui.type.caption, color: c.onSurface),
          ),
        ),
      ],
      builder: (_, menu) => Semantics(
        button: true,
        label: '查看 Dropbox 未配置提示',
        child: ExcludeSemantics(
          child: GestureDetector(
            key: const Key('add-dropbox-disabled-tip'),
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

  Widget _providerGroup(KUi ui) {
    final dropboxAvailable = dropboxEnabled && !dropboxDisabled;
    final dropboxLoading = busyKind == RemoteBusyKind.connectDropbox;
    return KRemoteGroup(
      children: [
        if (!dropboxAvailable && !dropboxLoading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.sm),
            child: Row(
              spacing: KSpace.md,
              children: [
                Expanded(
                  child: Semantics(
                    enabled: false,
                    label: 'Dropbox（未配置 App Key）',
                    child: Padding(
                      key: const Key('add-dropbox'),
                      padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
                      child: Row(
                        spacing: KSpace.md,
                        children: [
                          Opacity(
                            opacity: KStateOpacity.disabled,
                            child: const KRemoteMark.provider(
                              ConnectionKindView.dropbox,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'Dropbox',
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
                _dropboxDisabledTip(ui),
              ],
            ),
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
        _providerRow(
          ui,
          key: const Key('add-webdav'),
          kind: ConnectionKindView.webDav,
          label: 'WebDAV',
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
            KRemoteStatus(message: remoteErrorText(error!)),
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
                  label: '本机',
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
                            '本机',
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
                '添加存储',
                key: const Key('open-add-storage'),
                glyph: Glyph.plus,
                kind: KButtonKind.quiet,
                layout: KButtonLayout.compact,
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
            _sectionHeading(ui, '云存储'),
            KRemoteGroup(
              children: [
                for (final connection in connections)
                  _connectionRow(ui, connection),
              ],
            ),
            const SizedBox(height: KSpace.md),
          ],
          _sectionHeading(ui, '添加存储'),
          _providerGroup(ui),
        ],
        if (dropboxDisabled) ...[
          const SizedBox(height: KSpace.md),
          KRemoteStatus(
            key: const Key('remote-dropbox-disabled'),
            message: '请先配置 Dropbox App Key',
            actionLabel: onConfigureDropbox == null ? null : '去配置',
            actionKey: const Key('remote-configure-dropbox'),
            onAction: onConfigureDropbox,
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: KSpace.md),
          KRemoteStatus(message: remoteErrorText(error!)),
        ],
      ],
    );
  }
}
