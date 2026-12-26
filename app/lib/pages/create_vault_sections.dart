import 'package:material_ui/material_ui.dart';

import '../src/rust/api/remote.dart';
import '../src/rust/api/session_views.dart' show CreateKeyFileModeView;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'remote_sources_controller.dart' show RemoteFolderPick;

class CreateLocationStep extends StatelessWidget {
  const CreateLocationStep({
    super.key,
    required this.connections,
    required this.busy,
    required this.canAddStorage,
    required this.onSelectLocal,
    required this.onSelectConnection,
    required this.onAddStorage,
  });

  final List<ConnectionSummaryView> connections;
  final bool busy;
  final bool canAddStorage;
  final VoidCallback onSelectLocal;
  final ValueChanged<ConnectionSummaryView> onSelectConnection;
  final VoidCallback onAddStorage;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        Text(
          '保存到',
          style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
        ),
        SettingsRows(
          radius: ui.liquid ? KRadius.liquidCard : KRadius.row,
          children: [
            _buildDestinationRow(
              ui,
              key: const Key('create-dest-local'),
              leading: const KRemoteMark.folder(),
              title: '本机',
              onPressed: onSelectLocal,
            ),
            for (final conn in connections)
              _buildDestinationRow(
                ui,
                key: Key('create-dest-${conn.id}'),
                leading: KRemoteMark.provider(conn.kind),
                title: conn.displayName,
                subtitle: conn.subtitle,
                onPressed: () => onSelectConnection(conn),
              ),
          ],
        ),
        if (canAddStorage)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: KButton(
              '添加存储',
              key: const Key('create-add-storage'),
              glyph: Glyph.plus,
              kind: KButtonKind.quiet,
              layout: KButtonLayout.compact,
              onPressed: busy ? null : onAddStorage,
            ),
          ),
      ],
    );
  }

  Widget _buildDestinationRow(
    KUi ui, {
    required Key key,
    required Widget leading,
    required String title,
    String? subtitle,
    required VoidCallback onPressed,
  }) {
    final c = ui.colors;
    return KListAction(
      key: key,
      label: title,
      cornerRadius: 0,
      onPressed: busy ? null : onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Row(
          spacing: KSpace.md,
          children: [
            leading,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.control),
                  ),
                  if (subtitle case final text? when text.isNotEmpty)
                    Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            GlyphIcon(
              Glyph.chevronRight,
              size: KIconSize.sm,
              color: c.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class CreateChosenLocationRow extends StatelessWidget {
  const CreateChosenLocationRow({
    super.key,
    required this.remoteDestination,
    required this.busy,
    required this.onChangeLocation,
  });

  final RemoteFolderPick? remoteDestination;
  final bool busy;
  final VoidCallback onChangeLocation;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final remote = remoteDestination;
    final label = remote == null
        ? '本机'
        : '${remote.connection.displayName} · ${remote.displayPath}';
    final leading = remote == null
        ? GlyphIcon(Glyph.folder, size: KIconSize.sm, color: c.onSurfaceVariant)
        : KRemoteMark.provider(remote.connection.kind, compact: true);
    final radius = ui.liquid ? KRadius.liquidField : KRadius.control;
    final fill = ui.liquid
        ? Color.lerp(c.container, c.surface, ui.liquidTone.input)!
        : c.container;
    return DecoratedBox(
      key: const Key('create-chosen-location'),
      decoration: kCornerDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: c.outline, width: KStroke.border),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: ui.fieldExtent),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            ui.metrics.fieldPadH,
            KSpace.xs,
            KSpace.xs,
            KSpace.xs,
          ),
          child: Row(
            spacing: KSpace.sm,
            children: [
              leading,
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(ui.type.body, color: c.onSurface),
                ),
              ),
              KButton(
                '更改',
                key: const Key('create-change-location'),
                kind: KButtonKind.quiet,
                layout: KButtonLayout.compact,
                onPressed: busy ? null : onChangeLocation,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CreateSecretField extends StatelessWidget {
  const CreateSecretField({
    super.key,
    required this.label,
    required this.fieldKey,
    required this.toggleKey,
    required this.showTooltip,
    required this.hideTooltip,
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.reveal,
    required this.busy,
    required this.onChanged,
    required this.onSubmitted,
    required this.onToggleReveal,
  });

  final String label;
  final Key fieldKey;
  final Key toggleKey;
  final String showTooltip;
  final String hideTooltip;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;
  final bool reveal;
  final bool busy;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onToggleReveal;

  @override
  Widget build(BuildContext context) => KField(
    label: label,
    fieldKey: fieldKey,
    controller: controller,
    focusNode: focusNode,
    error: error,
    reserveValidationSpace: false,
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    sensitive: true,
    obscure: !reveal || busy,
    enabled: !busy,
    trailing: KIconAction(
      key: toggleKey,
      glyph: reveal && !busy ? Glyph.eyeOff : Glyph.eye,
      label: reveal && !busy ? hideTooltip : showTooltip,
      onPressed: busy ? null : onToggleReveal,
    ),
  );
}

class CreateKeyFileStep extends StatelessWidget {
  const CreateKeyFileStep({
    super.key,
    required this.mode,
    required this.pendingKeyFileName,
    required this.existingFileName,
    required this.existingFileDirectory,
    required this.existingKeyError,
    required this.busy,
    required this.canSubmit,
    required this.onModeChanged,
    required this.onPickExistingKeyFile,
    required this.onSubmit,
    this.showPrimaryButton = true,
  });

  final CreateKeyFileModeView mode;
  final String pendingKeyFileName;
  final String? existingFileName;
  final String? existingFileDirectory;
  final String? existingKeyError;
  final bool busy;
  final bool canSubmit;
  final ValueChanged<CreateKeyFileModeView> onModeChanged;
  final VoidCallback onPickExistingKeyFile;
  final VoidCallback onSubmit;
  final bool showPrimaryButton;

  Widget _optionRow(
    KUi ui, {
    required Key key,
    required CreateKeyFileModeView value,
    required String title,
    String? subtitle,
  }) {
    final selected = mode == value;
    final c = ui.colors;
    return KListAction(
      key: key,
      label: title,
      selected: selected,
      selectedFill: c.primaryContainer.withValues(
        alpha: KStateOpacity.checkTint,
      ),
      cornerRadius: 0,
      onPressed: busy ? null : () => onModeChanged(value),
      child: Padding(
        padding: ui.settingsRowPadding,
        child: Row(
          spacing: KSpace.md,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: ui
                        .style(
                          ui.settingsRowTitle,
                          color: selected ? c.primary : c.onSurface,
                        )
                        .copyWith(
                          fontWeight: selected ? KTypeTokens.medium : null,
                        ),
                  ),
                  if (subtitle case final text? when text.isNotEmpty)
                    Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (selected)
              GlyphIcon(Glyph.check, size: KIconSize.sm, color: c.primary),
          ],
        ),
      ),
    );
  }

  Widget _existingRow(KUi ui) {
    final c = ui.colors;
    final selected = mode == CreateKeyFileModeView.existing;
    final hasFile = selected && existingFileName != null;
    final subtitle = hasFile
        ? (existingFileDirectory != null && existingFileDirectory!.isNotEmpty
              ? '$existingFileName · $existingFileDirectory'
              : existingFileName!)
        : null;
    final mainAction = KListAction(
      key: const Key('create-key-mode-existing'),
      label: '选择已有密钥文件',
      selected: hasFile ? false : selected,
      selectedFill: c.primaryContainer.withValues(
        alpha: KStateOpacity.checkTint,
      ),
      cornerRadius: 0,
      onPressed: busy ? null : onPickExistingKeyFile,
      child: Padding(
        padding: hasFile
            ? EdgeInsetsDirectional.fromSTEB(
                ui.settingsRowPadding.horizontal / 2,
                ui.settingsRowPadding.vertical / 2,
                KSpace.xs,
                ui.settingsRowPadding.vertical / 2,
              )
            : ui.settingsRowPadding,
        child: Row(
          spacing: KSpace.md,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '选择已有密钥文件',
                    style: ui
                        .style(
                          ui.settingsRowTitle,
                          color: selected ? c.primary : c.onSurface,
                        )
                        .copyWith(
                          fontWeight: selected ? KTypeTokens.medium : null,
                        ),
                  ),
                  if (subtitle case final text?)
                    Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (!hasFile)
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: c.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    if (!hasFile) return mainAction;
    return ColoredBox(
      color: c.primaryContainer.withValues(alpha: KStateOpacity.checkTint),
      child: Row(
        children: [
          Expanded(child: mainAction),
          KButton(
            '更换',
            key: const Key('create-pick-existing-key-file'),
            kind: KButtonKind.quiet,
            layout: KButtonLayout.compact,
            onPressed: busy ? null : onPickExistingKeyFile,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: KSpace.xs,
              end: KSpace.md,
            ),
            child: GlyphIcon(Glyph.check, size: KIconSize.sm, color: c.primary),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        SettingsRows(
          radius: ui.liquid ? KRadius.liquidCard : KRadius.row,
          children: [
            _optionRow(
              ui,
              key: const Key('create-key-mode-none'),
              value: CreateKeyFileModeView.none,
              title: '不使用密钥文件',
            ),
            _optionRow(
              ui,
              key: const Key('create-key-mode-generate'),
              value: CreateKeyFileModeView.generate,
              title: '新建密钥文件',
              subtitle: '创建时保存 $pendingKeyFileName（仅存本机）',
            ),
            _existingRow(ui),
          ],
        ),
        if (existingKeyError case final error?)
          KNotice(tone: KNoticeTone.error, body: error),
        if (showPrimaryButton) ...[
          const SizedBox(height: KSpace.xs),
          KButton(
            busy ? '正在创建…' : '创建密码库',
            key: const Key('create-submit'),
            kind: KButtonKind.primary,
            layout: KButtonLayout.form,
            busy: busy,
            onPressed: !busy && canSubmit ? onSubmit : null,
          ),
        ],
      ],
    );
  }
}
