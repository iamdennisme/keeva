import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_save.dart';
import '../src/rust/api/workspace_transfer.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'draft_save_feedback.dart';
import 'workspace_library_transfer_copy.dart';

sealed class ImportDialogResult {
  const ImportDialogResult();
}

final class ImportDialogSaved extends ImportDialogResult {
  const ImportDialogSaved(this.importedEntries);

  final BigInt importedEntries;
}

final class ImportDialogCancelled extends ImportDialogResult {
  const ImportDialogCancelled();
}

KModalRoute<ImportDialogResult?> buildImportModalRoute({
  required BuildContext context,
  required String session,
  required ImportPreviewView initialPreview,
  required ValueChanged<bool> onCommittingChanged,
}) => KModalRoute<ImportDialogResult?>(
  context: context,
  dismissResult: const ImportDialogCancelled(),
  barrierDismissible: false,
  barrierLabel: context.l10n.transferCloseImport,
  sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
  builder: (_) => WorkspaceImportDialog(
    session: session,
    initialPreview: initialPreview,
    onCommittingChanged: onCommittingChanged,
  ),
);

class WorkspaceImportDialog extends StatefulWidget {
  const WorkspaceImportDialog({
    super.key,
    required this.session,
    required this.initialPreview,
    required this.onCommittingChanged,
  });

  final String session;
  final ImportPreviewView initialPreview;
  final ValueChanged<bool> onCommittingChanged;

  @override
  State<WorkspaceImportDialog> createState() => _WorkspaceImportDialogState();
}

class _WorkspaceImportDialogState extends State<WorkspaceImportDialog> {
  late ImportPreviewView _preview = widget.initialPreview;
  late final TextEditingController _groupNameController;
  bool _anomaliesExpanded = false;
  bool _mutating = false;
  bool _committing = false;
  bool _closed = false;
  int _mutationGen = 0;
  String? _commitError;

  bool get _controlsLocked => _mutating || _committing;

  @override
  void initState() {
    super.initState();
    final initialName = switch (_preview.destination) {
      ImportDestinationView_NewGroup(:final name) when name.trim().isNotEmpty =>
        name,
      _ => _preview.defaultNewGroupName,
    };
    _groupNameController = TextEditingController(text: initialName);
  }

  @override
  void dispose() {
    if (_committing) {
      _committing = false;
      final onCommittingChanged = widget.onCommittingChanged;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        onCommittingChanged(false);
      });
    }
    _groupNameController.dispose();
    super.dispose();
  }

  String _effectiveGroupName() {
    final trimmed = _groupNameController.text.trim();
    return trimmed.isEmpty ? _preview.defaultNewGroupName : trimmed;
  }

  void _cancelAndClose() {
    if (_closed || _committing) return;
    _mutationGen++;
    tryCancelWorkspaceImport(widget.session);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _closed = true;
    Navigator.of(context).pop(const ImportDialogCancelled());
  }

  Future<void> _runPreviewMutation(
    Future<ImportPreviewView> Function() action,
  ) async {
    if (_controlsLocked || _closed) return;
    final gen = ++_mutationGen;
    setState(() => _mutating = true);
    try {
      final next = await action();
      if (!mounted || _closed || gen != _mutationGen) return;
      setState(() {
        _preview = next;
        if (_preview.anomalies.isEmpty) {
          _anomaliesExpanded = false;
        }
      });
    } on TransferApiErrorView catch (error) {
      if (!mounted || _closed || gen != _mutationGen) return;
      setState(
        () => _commitError = transferApiErrorText(error, l10n: context.l10n),
      );
    } on Object {
      return;
    } finally {
      if (gen == _mutationGen) {
        _mutating = false;
        if (mounted && !_closed) setState(() {});
      }
    }
  }

  void _onSetSlotTarget(int slotId, TargetSlotView target) {
    if (_preview.slots.any((s) => s.slotId == slotId && s.target == target)) {
      return;
    }
    _runPreviewMutation(
      () => workspaceImportSetSlotTarget(
        session: widget.session,
        slotId: slotId,
        target: target,
      ),
    );
  }

  void _onResetMappings() => _runPreviewMutation(
    () => workspaceImportResetMappings(session: widget.session),
  );

  void _onToggleCsvHeader(bool hasHeader) => _runPreviewMutation(
    () => workspaceImportSetCsvHasHeader(
      session: widget.session,
      hasHeader: hasHeader,
    ),
  );

  void _onChangeDestination(bool isNewGroup) {
    final currentlyNew = _preview.destination is ImportDestinationView_NewGroup;
    if (isNewGroup == currentlyNew) return;
    final destination = isNewGroup
        ? ImportDestinationView.newGroup(name: _effectiveGroupName())
        : const ImportDestinationView.existingHierarchy();
    _runPreviewMutation(
      () => workspaceImportSetOptions(
        session: widget.session,
        destination: destination,
        skipExactDuplicates: _preview.skipExactDuplicates,
      ),
    );
  }

  void _onSubmitGroupName() {
    if (_preview.destination is! ImportDestinationView_NewGroup) return;
    _runPreviewMutation(
      () => workspaceImportSetOptions(
        session: widget.session,
        destination: ImportDestinationView.newGroup(
          name: _effectiveGroupName(),
        ),
        skipExactDuplicates: _preview.skipExactDuplicates,
      ),
    );
  }

  void _onToggleSkipDuplicates(bool skip) {
    final destination = _preview.destination is ImportDestinationView_NewGroup
        ? ImportDestinationView.newGroup(name: _effectiveGroupName())
        : const ImportDestinationView.existingHierarchy();
    _runPreviewMutation(
      () => workspaceImportSetOptions(
        session: widget.session,
        destination: destination,
        skipExactDuplicates: skip,
      ),
    );
  }

  Future<void> _onCommitImport() async {
    if (_controlsLocked ||
        _closed ||
        _preview.noFieldsSelected ||
        _preview.importableEntries <= BigInt.zero) {
      return;
    }
    final isNewGroup = _preview.destination is ImportDestinationView_NewGroup;
    setState(() {
      _committing = true;
      _commitError = null;
    });
    widget.onCommittingChanged(true);
    try {
      final outcome = await workspaceCommitImport(
        session: widget.session,
        groupNameOverride: isNewGroup ? _groupNameController.text : null,
      );
      if (!mounted || _closed) return;
      switch (outcome) {
        case ImportCommitOutcomeView_Saved(:final importedEntries):
          if (ModalRoute.of(context)?.isCurrent == true) {
            _closed = true;
            Navigator.of(context).pop(ImportDialogSaved(importedEntries));
          }
        case ImportCommitOutcomeView_Failed(:final issue):
          setState(
            () => _commitError = draftSaveIssueText(issue, l10n: context.l10n),
          );
      }
    } on TransferApiErrorView catch (error) {
      if (!mounted || _closed) return;
      setState(
        () => _commitError = transferApiErrorText(error, l10n: context.l10n),
      );
    } on Object {
      if (!mounted || _closed) return;
      setState(
        () => _commitError = draftSaveIssueText(
          DraftSaveIssueView.writeFailed,
          l10n: context.l10n,
        ),
      );
    } finally {
      if (_committing) {
        _committing = false;
        widget.onCommittingChanged(false);
        if (mounted && !_closed) setState(() {});
      }
    }
  }

  Widget _buildSlotRow(AppLocalizations l10n, KUi ui, ImportSlotView slot) {
    final muted =
        slot.unimportable != null || slot.target == TargetSlotView.ignore;
    final labelStyle = ui.style(
      KTypeTokens.settingsCardTitle,
      color: muted ? ui.colors.onSurfaceVariant : ui.colors.onSurface,
    );
    final sample = slotSampleText(slot, l10n: l10n);
    final sampleStyle = ui.style(
      KTypeTokens.infoLabel,
      color: ui.colors.onSurfaceVariant,
    );
    final Widget trailing;
    if (slot.unimportable != null) {
      trailing = Text(l10n.transferCannotImport, style: sampleStyle);
    } else {
      final targets = slot.allowedTargets.isEmpty
          ? <TargetSlotView>[slot.target]
          : slot.allowedTargets;
      final options = <TargetSlotView, String>{
        if (!targets.contains(slot.target))
          slot.target: targetSlotLabel(slot.target, l10n: l10n),
        for (final t in targets) t: targetSlotLabel(t, l10n: l10n),
      };
      trailing = KOptionMenu<TargetSlotView>(
        value: slot.target,
        options: options,
        maxHeight: KLayout.historyEmptyHeight,
        alignEnd: true,
        sheetTitle: slot.label,
        optionKey: (t) => Key('transfer-slot-${slot.slotId}-opt-${t.name}'),
        onChanged: (t) => _onSetSlotTarget(slot.slotId, t),
        builder: (context, menu, focus) => KSelectionTrigger(
          key: Key('transfer-slot-trigger-${slot.slotId}'),
          label: targetSlotLabel(slot.target, l10n: l10n),
          muted: slot.target == TargetSlotView.ignore,
          open: menu.isOpen,
          focusNode: focus,
          style: KSelectionTriggerStyle.compactField,
          pill: true,
          onPressed: _controlsLocked
              ? null
              : () => menu.isOpen ? menu.close() : menu.open(),
        ),
      );
    }

    final displayLabel = importSlotLabel(
      slot,
      isCsv: _preview.isCsv,
      l10n: l10n,
    );
    return ConstrainedBox(
      key: Key('transfer-slot-row-${slot.slotId}'),
      constraints: const BoxConstraints(minHeight: KLayout.historyRowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.xs,
        ),
        child: Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: sample == null
                  ? Text(
                      displayLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final half = (constraints.maxWidth - KSpace.sm) / 2;
                        final labelCap = half < KReadMedia.versionListWidth
                            ? (half > 0 ? half : 0.0)
                            : KReadMedia.versionListWidth;
                        return Row(
                          spacing: KSpace.sm,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: labelCap),
                              child: Text(
                                displayLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: labelStyle,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                sample,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: sampleStyle,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _buildInlineLinkAction(
    KUi ui, {
    required Key key,
    required String label,
    required VoidCallback? onPressed,
  }) => KButton(
    label,
    key: key,
    kind: KButtonKind.tonal,
    layout: KButtonLayout.compact,
    capsule: true,
    textRole: KTypeTokens.infoLabel,
    onPressed: onPressed,
  );

  Widget _buildSlotRowsCard(
    AppLocalizations l10n,
    KUi ui, {
    required double maxHeight,
  }) {
    final dividerInset = ui.touch ? KSpace.lg : KSpace.md;
    return SettingsRows(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) => true,
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, slot) in _preview.slots.indexed) ...[
                    if (index != 0)
                      Divider(
                        height: KStroke.border,
                        color: ui.colors.outline,
                        indent: dividerInset,
                        endIndent: dividerInset,
                      ),
                    _buildSlotRow(l10n, ui, slot),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFieldsBlock(
    AppLocalizations l10n,
    KUi ui, {
    required bool flexibleList,
    required double slotListMaxHeight,
  }) {
    final unimportableParts = <String>[
      for (final slot in _preview.slots)
        if (slot.unimportable != null)
          if (slotSampleText(slot, l10n: l10n) case final reason?)
            '${importSlotLabel(slot, isCsv: _preview.isCsv, l10n: l10n)}: $reason',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (unimportableParts.isNotEmpty) ...[
          KNotice(
            key: const Key('transfer-import-unimportable-notice'),
            tone: KNoticeTone.warning,
            body: unimportableParts.join(' · '),
          ),
          const SizedBox(height: KSpace.sm),
        ],
        Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: Text(
                l10n.transferFieldsSection,
                style: ui.style(
                  KTypeTokens.settingsSection,
                  color: ui.colors.onSurfaceVariant,
                ),
              ),
            ),
            if (_preview.mappingModified)
              _buildInlineLinkAction(
                ui,
                key: const Key('transfer-import-reset'),
                label: l10n.transferReset,
                onPressed: _controlsLocked ? null : _onResetMappings,
              ),
            if (_preview.isCsv)
              KCompactSwitch(
                key: const Key('transfer-import-csv-header'),
                label: l10n.transferCsvHeaderRow,
                value: _preview.csvHasHeader,
                onChanged: _controlsLocked ? null : _onToggleCsvHeader,
              ),
          ],
        ),
        const SizedBox(height: KSpace.xs),
        if (flexibleList)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: slotListMaxHeight),
              child: LayoutBuilder(
                builder: (context, box) => _buildSlotRowsCard(
                  l10n,
                  ui,
                  maxHeight: box.maxHeight.isFinite
                      ? box.maxHeight
                      : slotListMaxHeight,
                ),
              ),
            ),
          )
        else
          _buildSlotRowsCard(l10n, ui, maxHeight: slotListMaxHeight),
        if (_preview.anomalies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(
              top: KSpace.sm,
              left: KSpace.xs,
              right: KSpace.xs,
              bottom: KSpace.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.settingsGroupPadV,
              children: [
                Row(
                  spacing: KSpace.xs,
                  children: [
                    GlyphIcon(
                      Glyph.error,
                      size: KIconSize.sm,
                      color: ui.colors.orange,
                    ),
                    Flexible(
                      child: Text(
                        l10n.transferAnomaliesCount(_preview.anomalies.length),
                        style: ui.style(
                          KTypeTokens.infoLabel,
                          color: ui.colors.orange,
                        ),
                      ),
                    ),
                    _buildInlineLinkAction(
                      ui,
                      key: const Key('transfer-anomalies-toggle'),
                      label: _anomaliesExpanded
                          ? l10n.commonHide
                          : l10n.commonView,
                      onPressed: () => setState(
                        () => _anomaliesExpanded = !_anomaliesExpanded,
                      ),
                    ),
                  ],
                ),
                if (_anomaliesExpanded)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxHeight: KGenerator.candidateMaxHeight,
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: KSpace.settingsGroupPadV,
                        children: [
                          for (final anomaly in _preview.anomalies)
                            Text(
                              anomaly.formatted,
                              style: ui.style(
                                KTypeTokens.infoLabel,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSkipDuplicatesRow(AppLocalizations l10n, KUi ui) {
    if (_preview.duplicateCount <= BigInt.zero) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: KLayout.historyRowHeight),
        child: KSwitchRow(
          key: const Key('transfer-skip-duplicates'),
          fill: Colors.transparent,
          compact: true,
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.md,
            vertical: KSpace.xs,
          ),
          title: l10n.transferSkipDuplicates,
          value: _preview.skipExactDuplicates,
          onChanged: _controlsLocked ? null : _onToggleSkipDuplicates,
        ),
      );
    }
    final titleColor = _controlsLocked ? ui.disabled : ui.colors.onSurface;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KLayout.historyRowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.xs,
        ),
        child: Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _controlsLocked
                    ? null
                    : () => _onToggleSkipDuplicates(
                        !_preview.skipExactDuplicates,
                      ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ExcludeSemantics(
                    child: Text(
                      l10n.transferSkipDuplicates,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(ui.settingsRowTitle, color: titleColor),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              child: KCompactSwitch(
                key: const Key('transfer-skip-duplicates'),
                label: l10n.transferDuplicateCount(
                  '${_preview.duplicateCount}',
                ),
                semanticLabel: l10n.transferSkipDuplicates,
                value: _preview.skipExactDuplicates,
                onChanged: _controlsLocked ? null : _onToggleSkipDuplicates,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionsBlock(AppLocalizations l10n, KUi ui) {
    final isNewGroup = _preview.destination is ImportDestinationView_NewGroup;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.transferOptionsSection,
          style: ui.style(
            KTypeTokens.settingsSection,
            color: ui.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: KSpace.xs),
        SettingsRows(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: KLayout.historyRowHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.md,
                  vertical: KSpace.xs,
                ),
                child: Row(
                  spacing: KSpace.sm,
                  children: [
                    Expanded(
                      child: Text(
                        l10n.transferImportTo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.settingsRowTitle),
                      ),
                    ),
                    KOptionMenu<bool>(
                      value: isNewGroup,
                      options: {
                        true: l10n.transferDestNewGroup,
                        false: l10n.transferDestExistingHierarchy,
                      },
                      optionKey: (isNew) => Key(
                        isNew
                            ? 'transfer-dest-newGroup'
                            : 'transfer-dest-existingHierarchy',
                      ),
                      alignEnd: true,
                      sheetTitle: l10n.transferImportTo,
                      onChanged: _onChangeDestination,
                      builder: (context, menu, focus) => KSelectionTrigger(
                        key: const Key('transfer-dest-trigger'),
                        label: isNewGroup
                            ? l10n.transferDestNewGroup
                            : l10n.transferDestExistingHierarchy,
                        open: menu.isOpen,
                        focusNode: focus,
                        style: KSelectionTriggerStyle.compactField,
                        pill: true,
                        onPressed: _controlsLocked
                            ? null
                            : () => menu.isOpen ? menu.close() : menu.open(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (isNewGroup)
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: KLayout.historyRowHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.md,
                    vertical: KSpace.xs,
                  ),
                  child: Row(
                    spacing: KSpace.sm,
                    children: [
                      Text(
                        l10n.transferGroupName,
                        style: ui.style(ui.settingsRowTitle),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: KLayout.settingsNameInputMax,
                            ),
                            child: KInputSurface(
                              key: const Key('transfer-group-name-input'),
                              controller: _groupNameController,
                              semanticLabel: l10n.transferGroupName,
                              enabled: !_controlsLocked,
                              pill: true,
                              compact: true,
                              quiet: true,
                              hint: _preview.defaultNewGroupName,
                              textAlign: TextAlign.end,
                              onSubmitted: (_) => _onSubmitGroupName(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            _buildSkipDuplicatesRow(l10n, ui),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final shortViewport =
        availableHeight <
        KWindow.settingsMinHeight + KLayout.historyRowHeight * textScale;
    final slotListMaxHeight = compact
        ? KPopover.infoWidth
        : KLayout.historyEmptyHeight;
    final canCommit =
        !_mutating &&
        !_committing &&
        !_preview.noFieldsSelected &&
        _preview.importableEntries > BigInt.zero;
    return PopScope(
      canPop: !_committing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_closed) {
          _closed = true;
          tryCancelWorkspaceImport(widget.session);
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_committing) _cancelAndClose();
          },
        },
        child: KDialogShell(
          key: const Key('transfer-import-dialog'),
          closeKey: const Key('transfer-import-close'),
          closeLabel: l10n.commonCancel,
          title: l10n.transferImportDialogTitle,
          subtitle: KFileNameText(
            _preview.fileName,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
          compact: compact,
          showClose: !compact,
          maxWidth: KLayout.toastMax,
          scrollable: shortViewport,
          footerDivider: true,
          onClose: _committing ? null : _cancelAndClose,
          bodyPadding: const EdgeInsets.fromLTRB(
            KSpace.lg,
            KSpace.sm,
            KSpace.lg,
            KSpace.md,
          ),
          footer: Row(
            spacing: KSpace.sm,
            children: [
              Expanded(
                child: Text(
                  importFooterSummaryText(_preview, l10n: l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(
                    KTypeTokens.infoLabel,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.sm,
                children: [
                  KButton(
                    l10n.commonCancel,
                    key: const Key('transfer-import-cancel'),
                    kind: KButtonKind.neutral,
                    capsule: true,
                    onPressed: _committing ? null : _cancelAndClose,
                  ),
                  KButton(
                    l10n.commonImport,
                    key: const Key('transfer-import-submit'),
                    kind: KButtonKind.primary,
                    capsule: true,
                    busy: _committing,
                    onPressed: canCommit ? _onCommitImport : null,
                  ),
                ],
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pinOptions =
                  !shortViewport &&
                  constraints.hasBoundedHeight &&
                  constraints.maxHeight >= KLayout.groupDialogMax;
              if (!pinOptions) {
                final column = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: KSpace.sm,
                  children: [
                    if (_commitError case final errorText?)
                      KNotice(
                        key: const Key('transfer-import-error-notice'),
                        tone: KNoticeTone.error,
                        body: errorText,
                      ),
                    _buildFieldsBlock(
                      l10n,
                      ui,
                      flexibleList: false,
                      slotListMaxHeight: slotListMaxHeight,
                    ),
                    _buildOptionsBlock(l10n, ui),
                  ],
                );
                if (shortViewport) return column;
                return SingleChildScrollView(primary: false, child: column);
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.sm,
                children: [
                  if (_commitError case final errorText?)
                    KNotice(
                      key: const Key('transfer-import-error-notice'),
                      tone: KNoticeTone.error,
                      body: errorText,
                    ),
                  Flexible(
                    child: _buildFieldsBlock(
                      l10n,
                      ui,
                      flexibleList: true,
                      slotListMaxHeight: slotListMaxHeight,
                    ),
                  ),
                  _buildOptionsBlock(l10n, ui),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
