import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session_views.dart' show CreateKeyFileModeView;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'remote_sources_controller.dart' show RemoteFolderPick;

class _CreateRadioCircle extends StatelessWidget {
  const _CreateRadioCircle({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = KUi.of(context).colors;
    return SizedBox.square(
      dimension: KControlShared.checkBox,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? c.primary : c.outlineStrong,
            width: selected ? KControlShared.sliderTrack : KStroke.border,
          ),
        ),
      ),
    );
  }
}

class _CreateOptionCard extends StatelessWidget {
  const _CreateOptionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    final cardRadius = BorderRadius.circular(
      ui.liquid ? KRadius.liquidCard : KRadius.row,
    );
    return DecoratedBox(
      decoration: kCornerDecoration(color: c.surface, borderRadius: cardRadius),
      child: ClipRSuperellipse(
        borderRadius: cardRadius,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: kCornerDecoration(
            borderRadius: cardRadius,
            side: BorderSide(
              color: highContrast ? c.outlineStrong : c.outline,
              width: highContrast ? KStroke.progress : KStroke.border,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  Divider(
                    height: KStroke.border,
                    thickness: KStroke.border,
                    color: c.outline,
                  ),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class CreateLocationStep extends StatelessWidget {
  const CreateLocationStep({
    super.key,
    required this.connections,
    required this.remoteDestination,
    required this.localDirectory,
    required this.localError,
    required this.checkingLocal,
    required this.busy,
    required this.canAddStorage,
    required this.canContinue,
    required this.onSelectLocal,
    required this.onPickLocalDirectory,
    required this.onSelectConnection,
    required this.onAddStorage,
    required this.onNext,
    this.showPrimaryButton = true,
  });

  final List<ConnectionSummaryView> connections;
  final RemoteFolderPick? remoteDestination;
  final String localDirectory;
  final String? localError;
  final bool checkingLocal;
  final bool busy;
  final bool canAddStorage;
  final bool canContinue;
  final VoidCallback onSelectLocal;
  final VoidCallback onPickLocalDirectory;
  final ValueChanged<ConnectionSummaryView> onSelectConnection;
  final VoidCallback onAddStorage;
  final VoidCallback onNext;
  final bool showPrimaryButton;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final isLocalSelected = remoteDestination == null;
    final localSubtitle =
        localError ??
        (localDirectory.isEmpty ? l10n.createNoFolderSelected : localDirectory);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        Text(
          l10n.createSaveTo,
          style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
        ),
        _CreateOptionCard(
          children: [
            KListAction(
              key: const Key('create-dest-local'),
              label: l10n.commonLocal,
              selected: isLocalSelected,
              selectedFill: c.container,
              cornerRadius: 0,
              onPressed: busy ? null : onSelectLocal,
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final stackButton =
                      bounds.maxWidth < KPopover.infoWidth ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.5;
                  final button = KButton(
                    l10n.createChooseFolder,
                    key: const Key('create-pick-local-dir'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: busy ? null : onPickLocalDirectory,
                  );
                  final headerRow = Row(
                    spacing: KSpace.md,
                    children: [
                      _CreateRadioCircle(selected: isLocalSelected),
                      const KRemoteMark.folder(),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.commonLocal,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.style(ui.type.control),
                            ),
                            Text(
                              checkingLocal
                                  ? l10n.createCheckingFolder
                                  : localSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.style(
                                ui.type.caption,
                                color: localError != null
                                    ? c.error
                                    : c.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!stackButton) button,
                    ],
                  );
                  return Padding(
                    padding: const EdgeInsets.all(KSpace.sm),
                    child: stackButton
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: KSpace.sm,
                            children: [
                              headerRow,
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: button,
                              ),
                            ],
                          )
                        : headerRow,
                  );
                },
              ),
            ),
            for (final conn in connections) _buildCloudRow(ui, conn),
          ],
        ),
        if (canAddStorage)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: KButton(
              l10n.createAddStorage,
              key: const Key('create-add-storage'),
              glyph: Glyph.plus,
              kind: KButtonKind.quiet,
              layout: KButtonLayout.compact,
              onPressed: busy ? null : onAddStorage,
            ),
          ),
        if (showPrimaryButton) ...[
          const SizedBox(height: KSpace.xs),
          KButton(
            l10n.commonNext,
            key: const Key('create-step1-next'),
            kind: KButtonKind.primary,
            layout: KButtonLayout.form,
            onPressed: !busy && canContinue ? onNext : null,
          ),
        ],
      ],
    );
  }

  Widget _buildCloudRow(KUi ui, ConnectionSummaryView conn) {
    final c = ui.colors;
    final selected = remoteDestination?.connection.id == conn.id;
    final subtitle = selected ? remoteDestination!.displayPath : conn.subtitle;
    return KListAction(
      key: Key('create-dest-${conn.id}'),
      label: conn.displayName,
      selected: selected,
      selectedFill: c.container,
      cornerRadius: 0,
      onPressed: busy ? null : () => onSelectConnection(conn),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.sm),
        child: Row(
          spacing: KSpace.md,
          children: [
            _CreateRadioCircle(selected: selected),
            KRemoteMark.provider(conn.kind),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    conn.displayName,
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
    required this.localDirectory,
    required this.busy,
    required this.onChangeLocation,
  });

  final RemoteFolderPick? remoteDestination;
  final String? localDirectory;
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
        ? (localDirectory == null || localDirectory!.isEmpty
              ? l10n.commonLocal
              : l10n.createLocalWithPath(localDirectory!))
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
                l10n.commonChange,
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
    required this.keyFileDirectory,
    required this.keyFileDirError,
    required this.sameDirAsVault,
    required this.existingFileName,
    required this.existingFileDirectory,
    required this.existingKeyError,
    required this.busy,
    required this.canSubmit,
    required this.onModeChanged,
    required this.onPickKeyFileDirectory,
    required this.onPickExistingKeyFile,
    required this.onSubmit,
    this.showPrimaryButton = true,
  });

  final CreateKeyFileModeView mode;
  final String pendingKeyFileName;
  final String keyFileDirectory;
  final String? keyFileDirError;
  final bool sameDirAsVault;
  final String? existingFileName;
  final String? existingFileDirectory;
  final String? existingKeyError;
  final bool busy;
  final bool canSubmit;
  final ValueChanged<CreateKeyFileModeView> onModeChanged;
  final VoidCallback onPickKeyFileDirectory;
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
      selectedFill: c.container,
      cornerRadius: 0,
      onPressed: busy ? null : () => onModeChanged(value),
      child: Padding(
        padding: ui.settingsRowPadding,
        child: Row(
          spacing: KSpace.md,
          children: [
            _CreateRadioCircle(selected: selected),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: selected
                        ? ui
                              .style(ui.settingsRowTitle)
                              .copyWith(fontWeight: KTypeTokens.medium)
                        : ui.style(ui.settingsRowTitle),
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
          ],
        ),
      ),
    );
  }

  Widget _buildDetailBox(KUi ui) {
    if (mode == CreateKeyFileModeView.none) {
      return const SizedBox(
        key: Key('create-key-file-detail-box'),
        height: kKeyFileDetailHeight,
      );
    }
    final l10n =
        AppLocalizations.of(ui.context) ??
        lookupAppLocalizations(const Locale('en'));
    final c = ui.colors;
    final cardRadius = BorderRadius.circular(
      ui.liquid ? KRadius.liquidCard : KRadius.row,
    );
    final Widget content = switch (mode) {
      CreateKeyFileModeView.none => const SizedBox.shrink(),
      CreateKeyFileModeView.generate => Row(
        spacing: KSpace.sm,
        children: [
          GlyphIcon(
            Glyph.folder,
            size: KIconSize.sm,
            color: keyFileDirectory.isNotEmpty
                ? c.onSurface
                : c.onSurfaceVariant,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.xs,
              children: [
                Text(
                  keyFileDirectory.isEmpty
                      ? l10n.createNoFolder
                      : keyFileDirectory,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(
                    ui.type.caption,
                    color: keyFileDirectory.isNotEmpty
                        ? c.onSurface
                        : c.onSurfaceVariant,
                  ),
                ),
                if (keyFileDirError != null)
                  Text(
                    keyFileDirError!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.caption, color: c.error),
                  )
                else if (sameDirAsVault)
                  Text(
                    l10n.createSameDirHint,
                    key: const Key('create-key-file-same-dir-hint'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.caption, color: c.orange),
                  ),
              ],
            ),
          ),
          KButton(
            l10n.createChooseFolder,
            key: const Key('create-pick-key-file-dir'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: busy ? null : onPickKeyFileDirectory,
          ),
        ],
      ),
      CreateKeyFileModeView.existing => Row(
        spacing: KSpace.sm,
        children: [
          GlyphIcon(
            Glyph.keyFile,
            size: KIconSize.sm,
            color: existingFileName != null ? c.onSurface : c.onSurfaceVariant,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.xs,
              children: [
                Text(
                  existingFileName ?? l10n.createNoKeyFileSelected,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: existingFileName != null
                      ? ui
                            .style(ui.type.caption, color: c.onSurface)
                            .copyWith(fontWeight: KTypeTokens.medium)
                      : ui.style(ui.type.caption, color: c.onSurfaceVariant),
                ),
                if (existingKeyError != null)
                  Text(
                    existingKeyError!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.caption, color: c.error),
                  )
                else if (existingFileDirectory != null &&
                    existingFileDirectory!.isNotEmpty)
                  Text(
                    existingFileDirectory!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          KButton(
            l10n.createChooseFile,
            key: const Key('create-pick-existing-key-file'),
            kind: KButtonKind.neutral,
            layout: KButtonLayout.compact,
            capsule: true,
            onPressed: busy ? null : onPickExistingKeyFile,
          ),
        ],
      ),
    };
    return SizedBox(
      key: const Key('create-key-file-detail-box'),
      height: kKeyFileDetailHeight,
      child: DecoratedBox(
        decoration: kCornerDecoration(
          color: c.container,
          borderRadius: cardRadius,
          side: BorderSide(color: c.outline, width: KStroke.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          child: content,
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        _CreateOptionCard(
          children: [
            _optionRow(
              ui,
              key: const Key('create-key-mode-none'),
              value: CreateKeyFileModeView.none,
              title: l10n.createKeyModeNone,
            ),
            _optionRow(
              ui,
              key: const Key('create-key-mode-generate'),
              value: CreateKeyFileModeView.generate,
              title: l10n.createKeyModeGenerate,
              subtitle: l10n.createKeyModeGenerateSubtitle(pendingKeyFileName),
            ),
            _optionRow(
              ui,
              key: const Key('create-key-mode-existing'),
              value: CreateKeyFileModeView.existing,
              title: l10n.createKeyModeExisting,
            ),
          ],
        ),
        _buildDetailBox(ui),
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
