import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/workspace_save.dart';
import '../src/rust/api/workspace_structure.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'workspace_controller_operations.dart';
import 'workspace_structure_menus.dart';

export 'workspace_structure_menus.dart'
    show
        EntryStructureMenu,
        GroupStructureMenu,
        StructureMenu,
        StructureRequest,
        structureSuccessText;

extension on StructureDestinationChoiceView {
  String labelFor(AppLocalizations l10n) =>
      isRoot ? l10n.commonVaultRoot : name;
}

String _structureIssueText(StructureIssueView error, AppLocalizations l) =>
    switch (error.kind) {
      StructureIssueKindView.access => errorText(error.access, l10n: l),
      StructureIssueKindView.writeRestricted => l.structureIssueWriteRestricted,
      StructureIssueKindView.invalidName => l.structureIssueInvalidName,
      StructureIssueKindView.empty => l.structureIssueEmpty,
      StructureIssueKindView.limit => l.structureIssueLimit,
      StructureIssueKindView.noChanges => l.commonNoChanges,
      StructureIssueKindView.illegalDestination ||
      StructureIssueKindView.chooseDestination =>
        l.structureIssueChooseDestination,
      _ => l.structureIssueExpired,
    };

String structureConfirmationDetail(
  StructurePreviewView preview, {
  StructureObjectKindView? objectKind,
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  final permanent = preview.action != StructureActionView.trash;
  final empty = preview.action == StructureActionView.emptyRecycle;
  final groups = preview.impact?.groups ?? BigInt.zero;
  final entries = preview.impact?.entries ?? BigInt.zero;
  final hasGroups = groups > BigInt.zero;
  final hasEntries = entries > BigInt.zero;
  final target = switch ((hasGroups, hasEntries)) {
    (true, true) => l.structureCountGroupsAndEntries(
      l.structureCountGroups(groups.toInt()),
      l.structureCountEntries(entries.toInt()),
    ),
    (true, false) => l.structureCountGroups(groups.toInt()),
    (false, true) => l.structureCountEntries(entries.toInt()),
    (false, false) => null,
  };
  if (permanent) {
    if (empty) {
      return target == null
          ? l.structureConfirmEmptyAll
          : l.structureConfirmEmptyTarget(target);
    }
    if (objectKind == StructureObjectKindView.entry ||
        (objectKind == null && !hasGroups && entries == BigInt.one)) {
      return l.structureConfirmDeleteEntry;
    }
    if (target == null) {
      return l.structureConfirmDeleteThis;
    }
    return l.structureConfirmDeleteTarget(target);
  }
  if (target == null) {
    return l.structureConfirmTrashSimple;
  }
  return l.structureConfirmTrashTarget(target);
}

class WorkspaceStructureTask extends StatefulWidget {
  const WorkspaceStructureTask({
    super.key,
    required this.request,
    required this.session,
    required this.compact,
    required this.host,
    required this.onClose,
    required this.onSaved,
  });
  final StructureRequest request;
  final String session;
  final bool compact;
  final EffectHost host;
  final VoidCallback onClose;
  final void Function(StructureActionView action, String? restoredTo) onSaved;

  @override
  State<WorkspaceStructureTask> createState() => WorkspaceStructureTaskState();
}

class WorkspaceStructureTaskState extends State<WorkspaceStructureTask> {
  late final _name = TextEditingController(text: widget.request.initialName);
  StructurePreviewView? _preview;
  StructureDestinationPageView? _targets;
  String? _issue;
  String? _submittedDestination;
  bool _saving = false;
  bool _canRetrySave = false;
  bool _submitBlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.request.nameTitle == null) _prepare();
    });
  }

  void _prepare() {
    final request = widget.request;
    final intent = request.intent;
    try {
      final preview = workspacePreviewStructure(
        session: widget.session,
        intent: request.nameTitle == null
            ? intent
            : StructureIntentView(
                kind: intent.kind,
                group: intent.group,
                name: _name.text,
              ),
      );
      setState(() {
        _preview = preview;
        _issue = null;
      });
      if (preview.destination == StructureDestinationKindView.choose) {
        _loadTargets();
      } else if (!preview.needsConfirmation) {
        unawaited(_submit());
      } else {
        KStatusToast.dismiss(context);
      }
    } on StructureIssueView catch (error) {
      setState(() => _issue = _structureIssueText(error, context.l10n));
    }
  }

  void _loadTargets([String? parent]) {
    try {
      final result = workspaceStructureDestinations(
        session: widget.session,
        reference: _preview!.reference,
        parent: parent,
      );
      setState(() {
        _targets = result;
        _issue = null;
        _canRetrySave = false;
      });
    } on StructureIssueView catch (error) {
      setState(() => _issue = _structureIssueText(error, context.l10n));
    }
  }

  Future<void> _submit({String? destination}) async {
    final preview = _preview;
    if (_saving || _submitBlocked || preview == null) return;
    final session = widget.session;
    final selected = _targets?.current;
    final target =
        preview.fixedDestination ??
        (selected?.id == destination ? selected : null);
    setState(() {
      _saving = true;
      _issue = null;
      _canRetrySave = false;
      _submittedDestination = destination;
    });
    try {
      await workspaceCommitStructure(
        session: session,
        reference: preview.reference,
        decision: StructureDecisionView(
          confirmed: preview.needsConfirmation,
          destination: destination,
        ),
      );
      if (!mounted || widget.session != session) return;
      _preview = null;
      widget.onSaved(
        preview.action,
        preview.action == StructureActionView.restore
            ? target?.labelFor(context.l10n)
            : null,
      );
    } on DraftSaveIssueView catch (issue) {
      if (mounted && widget.session == session) {
        final retryable = draftSaveIssueRetryable(issue: issue);
        setState(() {
          _issue = workspaceOperationErrorText(issue, l10n: context.l10n);
          _canRetrySave = retryable;
          _submitBlocked = !retryable;
        });
      }
    } on Object catch (error) {
      if (mounted && widget.session == session) {
        setState(() {
          _issue = workspaceOperationErrorText(error, l10n: context.l10n);
          _canRetrySave = false;
          _submitBlocked = true;
        });
      }
    } finally {
      if (mounted && widget.session == session) setState(() => _saving = false);
    }
  }

  void cancel() {
    if (_saving) return;
    if (_preview case final preview?) {
      _preview = null;
      try {
        workspaceCancelStructurePreview(
          session: widget.session,
          reference: preview.reference,
        );
      } on StructureIssueView {
        // The Core already invalidated this reference.
      }
    }
    widget.onClose();
  }

  @override
  void dispose() {
    if (_preview case final preview?) {
      _preview = null;
      if (!_saving) {
        try {
          workspaceCancelStructurePreview(
            session: widget.session,
            reference: preview.reference,
          );
        } on StructureIssueView {
          // The Core already invalidated this reference.
        }
      }
    }
    _name.dispose();
    super.dispose();
  }

  Widget _cancelButton({bool autofocus = false}) => KButton(
    context.l10n.commonCancel,
    key: const Key('workspace-structure-cancel'),
    autofocus: autofocus,
    capsule: true,
    onPressed: _saving ? null : cancel,
  );

  Widget _footerActions(List<Widget> actions) => Wrap(
    alignment: WrapAlignment.end,
    spacing: KSpace.sm,
    runSpacing: KSpace.sm,
    children: actions,
  );

  Widget _targetPicker(StructurePreviewView preview) {
    final l = context.l10n;
    final targets = _targets!;
    final restore = preview.action == StructureActionView.restore;
    final title = restore
        ? l.structurePickRestoreLocation
        : widget.request.intent.object?.kind == StructureObjectKindView.group
        ? l.structureMoveGroup
        : l.structureMoveEntry;
    final current = targets.current;
    final ui = KUi.of(context);
    final select = KButton(
      _canRetrySave
          ? l.commonRetry
          : restore
          ? l.structureRestoreHere
          : l.structureMoveHere,
      key: const Key('workspace-structure-select'),
      kind: KButtonKind.primary,
      capsule: true,
      busy: _saving,
      onPressed: (_canRetrySave || (current.canSelect && !_submitBlocked))
          ? () => _submit(
              destination: _canRetrySave ? _submittedDestination : current.id,
            )
          : null,
    );
    final blockedReason =
        _issue ?? (!current.canSelect ? l.structureDestinationInvalid : null);
    return KDialogShell(
      title: title,
      compact: widget.compact,
      scrollable: false,
      maxHeight: KReadMedia.historyHeight,
      maxWidth: widget.compact ? double.infinity : KLayout.dialogMax,
      showClose: false,
      showHandle: true,
      onClose: _saving || _submitBlocked ? null : cancel,
      trailing: widget.compact ? _cancelButton(autofocus: true) : null,
      footer: widget.compact
          ? select
          : _footerActions([_cancelButton(autofocus: true), select]),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _targetPickerCurrentRow(ui, targets),
          if (blockedReason case final message?)
            Padding(
              padding: const EdgeInsets.only(top: KSpace.xs),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: ui.style(
                    ui.type.caption,
                    color: _issue != null
                        ? ui.colors.error
                        : ui.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          if (targets.children.isNotEmpty) ...[
            const SizedBox(height: KSpace.xs),
            Flexible(
              child: widget.compact
                  ? SingleChildScrollView(
                      primary: false,
                      child: KSheetGroup(
                        children: [
                          for (final group in targets.children)
                            _WorkspaceGroupPickerRow(
                              key: Key(
                                'workspace-structure-target-${group.id}',
                              ),
                              name: group.name,
                              minHeight: KControlShared.sheetOptionHeight,
                              showChevron: group.hasChildren,
                              onPressed: _saving || _submitBlocked
                                  ? null
                                  : () => _loadTargets(group.id),
                            ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      primary: false,
                      shrinkWrap: targets.children.length <= 12,
                      itemCount: targets.children.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: KSpace.xs),
                      itemBuilder: (context, index) {
                        final group = targets.children[index];
                        return _WorkspaceGroupPickerRow(
                          key: Key('workspace-structure-target-${group.id}'),
                          name: group.name,
                          minHeight: KControlShared.moveGroupRow,
                          showChevron: group.hasChildren,
                          onPressed: _saving || _submitBlocked
                              ? null
                              : () => _loadTargets(group.id),
                        );
                      },
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _targetPickerCurrentRow(
    KUi ui,
    StructureDestinationPageView targets,
  ) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: KControlMetrics.touch.target),
    child: Row(
      spacing: KSpace.sm,
      children: [
        if (!targets.current.isRoot)
          KIconAction(
            key: const Key('workspace-structure-parent'),
            label: context.l10n.structureParentGroup,
            glyph: Glyph.back,
            onPressed: _saving || _submitBlocked
                ? null
                : () => _loadTargets(targets.parent),
          ),
        Expanded(
          child: Text(
            targets.current.labelFor(context.l10n),
            style: ui.style(KTypeTokens.workspaceHeading),
          ),
        ),
      ],
    ),
  );

  Widget _buildNameDialog(String title) {
    final l = context.l10n;
    final create =
        widget.request.intent.kind == StructureIntentKindView.createGroup;
    return KDialogShell(
      title: title,
      maxWidth: KLayout.groupDialogMax,
      bodyPadding: const EdgeInsets.fromLTRB(
        KSpace.lg,
        KSpace.lg,
        KSpace.lg,
        KSpace.xs,
      ),
      showClose: false,
      footer: _footerActions([
        _cancelButton(),
        KButton(
          create ? l.commonCreate : l.commonSave,
          capsule: true,
          kind: KButtonKind.primary,
          onPressed: _name.text.trim().isEmpty ? null : _prepare,
        ),
      ]),
      child: KField(
        label: l.structureGroupName,
        reserveValidationSpace: false,
        fieldKey: const Key('workspace-structure-name'),
        controller: _name,
        autofocus: true,
        error: _issue,
        onChanged: (_) => setState(() => _issue = null),
        onSubmitted: (_) {
          if (_name.text.trim().isNotEmpty) _prepare();
        },
      ),
    );
  }

  Widget _buildConfirmation(StructurePreviewView preview) {
    final l = context.l10n;
    final permanent = preview.action != StructureActionView.trash;
    final empty = preview.action == StructureActionView.emptyRecycle;
    final objectKind = widget.request.intent.object?.kind;
    final trimmedName = preview.name?.trim();
    final hasName = trimmedName != null && trimmedName.isNotEmpty;
    final title = empty
        ? l.structureConfirmEmptyTitle
        : permanent
        ? (hasName
              ? l.structureConfirmDeleteNamedTitle(trimmedName)
              : l.structureConfirmDeleteTitle)
        : (hasName
              ? l.structureConfirmTrashNamedTitle(trimmedName)
              : l.structureConfirmTrashTitle);
    return KConfirmation(
      title: title,
      detail: structureConfirmationDetail(
        preview,
        objectKind: objectKind,
        l10n: l,
      ),
      cancel: l.commonCancel,
      action: empty
          ? l.structureActionEmpty
          : permanent
          ? l.structureActionDelete
          : l.structureActionTrash,
      danger: permanent,
      glyph: Glyph.trash,
      onCancel: cancel,
      onAction: () => _submit(),
    );
  }

  Widget _buildStatusDialog(
    BuildContext context,
    StructurePreviewView? preview,
  ) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final isSavePhase =
        preview != null &&
        preview.destination != StructureDestinationKindView.choose;
    final showRetry =
        _issue != null && preview != null && (!isSavePhase || _canRetrySave);
    final busyTitle = switch (preview?.action) {
      StructureActionView.deletePermanently => l.commonDeleting,
      StructureActionView.emptyRecycle => l.structureBusyEmpty,
      StructureActionView.trash => l.structureBusyTrash,
      StructureActionView.restore => l.structureBusyRestore,
      StructureActionView.move => l.structureBusyMove,
      _ => l.commonSavingEllipsis,
    };
    final idleTitle = preview == null
        ? l.commonPreparingEllipsis
        : preview.destination == StructureDestinationKindView.choose
        ? l.structureBusyLoadingGroups
        : l.commonPreparingEllipsis;
    final busy = _issue == null;
    final statusTitle = _saving
        ? busyTitle
        : busy
        ? idleTitle
        : isSavePhase
        ? l.commonSaveFailed
        : l.commonActionFailed;
    if (busy) {
      return KDialogShell(
        semanticLabel: statusTitle,
        compact: widget.compact,
        maxWidth: widget.compact ? double.infinity : KLayout.groupDialogMax,
        showClose: false,
        bodyPadding: const EdgeInsets.symmetric(
          horizontal: KSpace.xl,
          vertical: KSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: ui.colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: const SizedBox.square(
                dimension: KIconSize.entrySlot,
                child: Center(
                  child: KSpinner(
                    key: Key('workspace-structure-saving-spinner'),
                  ),
                ),
              ),
            ),
            const SizedBox(height: KSpace.md),
            Text(
              statusTitle,
              textAlign: TextAlign.center,
              style: ui.style(KTypeTokens.dialogTitle),
            ),
          ],
        ),
      );
    }
    return KDialogShell(
      title: statusTitle,
      compact: widget.compact,
      showClose: false,
      footer: _footerActions([
        _cancelButton(),
        if (showRetry)
          KButton(
            isSavePhase ? l.commonRetrySave : l.structureRetryLoadGroups,
            kind: KButtonKind.primary,
            onPressed: isSavePhase
                ? () => _submit(destination: _submittedDestination)
                : _loadTargets,
          ),
      ]),
      child: Text(
        _issue!,
        style: ui.style(ui.type.caption, color: ui.colors.error),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    if (widget.request.nameTitle case final title? when preview == null) {
      return _buildNameDialog(title);
    }
    if (preview != null && _targets != null) return _targetPicker(preview);
    if (preview != null &&
        preview.needsConfirmation &&
        !_saving &&
        _issue == null) {
      return _buildConfirmation(preview);
    }
    return _buildStatusDialog(context, preview);
  }
}

class _WorkspaceGroupPickerRow extends StatelessWidget {
  const _WorkspaceGroupPickerRow({
    super.key,
    required this.name,
    this.minHeight,
    required this.showChevron,
    required this.onPressed,
  });

  final String name;
  final double? minHeight;
  final bool showChevron;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => KMenuRow(
    label: name,
    settingsRow: minHeight == null,
    minHeight: minHeight,
    leading: IdentityGlyphIcon(
      IdentityGlyph.folder,
      color: KUi.of(context).colors.onSurfaceVariant,
    ),
    status: showChevron
        ? const RotatedBox(quarterTurns: 3, child: GlyphIcon(Glyph.chevron))
        : null,
    onPressed: onPressed,
  );
}
