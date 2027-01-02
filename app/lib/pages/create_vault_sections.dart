import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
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
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        Text(
          l10n.createSaveTo,
          style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
        ),
        SettingsRows(
          radius: ui.liquid ? KRadius.liquidCard : KRadius.row,
          children: [
            _buildDestinationRow(
              ui,
              key: const Key('create-dest-local'),
              leading: const KRemoteMark.folder(),
              title: l10n.commonLocal,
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
              l10n.createAddStorage,
              key: const Key('create-add-storage'),
              glyph: Glyph.plus,
              kind: KButtonKind.neutral,
              layout: KButtonLayout.compact,
              capsule: true,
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
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final remote = remoteDestination;
    final label = remote == null
        ? l10n.commonLocal
        : '${remote.connection.displayName} · ${remote.displayPath}';
    final leading = remote == null
        ? const KRemoteMark.folder(compact: true)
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
                l10n.commonChange,
                key: const Key('create-change-location'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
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

  Widget _optionCard(
    KUi ui, {
    required Key key,
    required String title,
    required bool selected,
    required VoidCallback? onPressed,
    bool showChevron = false,
  }) {
    final c = ui.colors;
    final radius = ui.liquid ? KRadius.liquidField : KRadius.control;
    final fill = ui.liquid
        ? Color.lerp(c.container, c.surface, ui.liquidTone.input)!
        : c.container;
    return DecoratedBox(
      decoration: kCornerDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(
          color: selected ? c.primary : c.outline,
          width: KStroke.border,
        ),
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: KListAction(
          key: key,
          label: title,
          selected: selected,
          selectedFill: Colors.transparent,
          cornerRadius: radius,
          minHeight: ui.metrics.settingsRow,
          onPressed: onPressed,
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: ui.touch ? KSpace.lg : KSpace.md,
            ),
            child: Row(
              spacing: KSpace.sm,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui
                        .style(ui.settingsRowTitle, color: c.onSurface)
                        .copyWith(
                          fontWeight: selected ? KTypeTokens.medium : null,
                        ),
                  ),
                ),
                if (selected)
                  GlyphIcon(Glyph.check, size: KIconSize.sm, color: c.primary)
                else if (showChevron)
                  GlyphIcon(
                    Glyph.chevronRight,
                    size: KIconSize.sm,
                    color: c.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _chosenKeyFileBar(
    AppLocalizations l10n,
    KUi ui, {
    required String fileName,
    required String tooltip,
  }) {
    final c = ui.colors;
    final radius = ui.liquid ? KRadius.liquidField : KRadius.control;
    final fill = ui.liquid
        ? Color.lerp(c.container, c.surface, ui.liquidTone.input)!
        : c.container;
    return DecoratedBox(
      key: const Key('create-chosen-key-file'),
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
              GlyphIcon(
                Glyph.keyFile,
                size: KIconSize.sm,
                color: c.onSurfaceVariant,
              ),
              Expanded(
                child: KTooltip(
                  message: tooltip,
                  child: Text(
                    fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.body, color: c.onSurface),
                  ),
                ),
              ),
              KButton(
                l10n.commonChange,
                key: const Key('create-pick-existing-key-file'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: busy ? null : onPickExistingKeyFile,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final hasFile =
        mode == CreateKeyFileModeView.existing && existingFileName != null;
    final dir = existingFileDirectory;
    final existingTooltip = hasFile
        ? ((dir != null && dir.isNotEmpty)
              ? '$existingFileName · $dir'
              : existingFileName!)
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.sm,
          children: [
            _optionCard(
              ui,
              key: const Key('create-key-mode-none'),
              title: l10n.createKeyModeNone,
              selected: mode == CreateKeyFileModeView.none,
              onPressed: busy
                  ? null
                  : () => onModeChanged(CreateKeyFileModeView.none),
            ),
            _optionCard(
              ui,
              key: const Key('create-key-mode-generate'),
              title: l10n.createKeyModeGenerate,
              selected: mode == CreateKeyFileModeView.generate,
              onPressed: busy
                  ? null
                  : () => onModeChanged(CreateKeyFileModeView.generate),
            ),
            _optionCard(
              ui,
              key: const Key('create-key-mode-existing'),
              title: l10n.createKeyModeExisting,
              selected: hasFile,
              showChevron: !hasFile,
              onPressed: busy ? null : onPickExistingKeyFile,
            ),
          ],
        ),
        if (hasFile)
          _chosenKeyFileBar(
            l10n,
            ui,
            fileName: existingFileName!,
            tooltip: existingTooltip!,
          ),
        if (mode != CreateKeyFileModeView.none)
          KNotice(
            key: const Key('create-key-local-only-notice'),
            tone: KNoticeTone.warning,
            body: l10n.createKeyLocalOnlyNote,
          ),
        if (existingKeyError case final error?)
          KNotice(tone: KNoticeTone.error, body: error),
        if (showPrimaryButton) ...[
          const SizedBox(height: KSpace.xs),
          KButton(
            busy ? l10n.createSubmitting : l10n.createSubmit,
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
