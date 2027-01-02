import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/fill_policy.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace_draft.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'draft_editor_controller.dart';
import 'fill_policy_ui.dart';
import 'shared/core_labels.dart';
import 'shared/entry_visuals.dart';
import 'workspace_draft_panels.dart';

class DraftFieldCallbacks {
  const DraftFieldCallbacks({
    required this.onApply,
    required this.onLocalInput,
    required this.nextEditGroup,
    required this.onToggleReveal,
    required this.onRemove,
    this.renameErrorFor,
    this.onGeneratePassword,
  });

  final bool Function(DraftChangeView change) onApply;
  final void Function(Object identity, bool blocked) onLocalInput;
  final BigInt Function() nextEditGroup;
  final ValueChanged<String> onToggleReveal;
  final ValueChanged<String> onRemove;
  final String? Function(String name)? renameErrorFor;
  final VoidCallback? onGeneratePassword;
}

class DraftText extends StatefulWidget {
  const DraftText({
    super.key,
    required this.identity,
    required this.accepted,
    required this.label,
    required this.onInput,
    required this.unaccepted,
    required this.nextEditGroup,
    this.draftId,
    this.focus,
    this.sensitive = false,
    this.obscure = false,
    this.grow = false,
    this.readOnly = false,
    this.invalid = false,
    this.title = false,
    this.showHint = false,
    this.quiet = false,
    this.compact = false,
    this.hintText,
    this.trailing,
  });

  final Object identity;
  final String? draftId, hintText;
  final String accepted, label;
  final bool sensitive, obscure, grow, readOnly, invalid, title, showHint;
  final bool quiet, compact;
  final bool Function(String, BigInt) onInput;
  final void Function(Object, bool) unaccepted;
  final BigInt Function() nextEditGroup;
  final FocusNode? focus;
  final Widget? trailing;

  @override
  State<DraftText> createState() => DraftTextState();
}

class DraftTextState extends State<DraftText> {
  late final _controller = TextEditingController(text: widget.accepted);
  late final _focus = widget.focus ?? FocusNode();
  late String _accepted = widget.accepted;
  late String _submitted = widget.accepted;
  BigInt? _group;
  bool _updating = false;
  bool _rejected = false;
  bool _reportedUnaccepted = false;
  bool _wasSensitive = false;

  @override
  void initState() {
    super.initState();
    _wasSensitive = widget.sensitive;
    _controller.addListener(_changed);
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _group = null;
  }

  void focusInput() {
    _focus.requestFocus();
    Scrollable.ensureVisible(
      context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
  }

  @override
  void didUpdateWidget(DraftText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sensitive) _wasSensitive = true;
    final scopeChanged =
        oldWidget.identity != widget.identity ||
        oldWidget.draftId != widget.draftId;
    if (!scopeChanged && _accepted == widget.accepted) return;
    _submitted = _accepted = widget.accepted;
    _rejected = false;
    if (scopeChanged) {
      _group = null;
      _reportedUnaccepted = false;
    } else if (_reportedUnaccepted) {
      widget.unaccepted(widget.identity, false);
      _reportedUnaccepted = false;
    }
    if (scopeChanged || _controller.text != _accepted) {
      _updating = true;
      _controller.value = TextEditingValue(
        text: _accepted,
        selection: TextSelection.collapsed(offset: _accepted.length),
      );
      _updating = false;
    }
  }

  void _changed() {
    if (_updating) return;
    final value = _controller.value;
    if (!value.composing.isCollapsed) {
      _reportedUnaccepted = true;
      widget.unaccepted(widget.identity, true);
      return;
    }
    if (_submitted != value.text) {
      _submitted = value.text;
      final wasRejected = _rejected;
      _rejected =
          value.text != _accepted &&
          !widget.onInput(value.text, _group ??= widget.nextEditGroup());
      if (!_rejected) _accepted = value.text;
      if (wasRejected != _rejected) setState(() {});
    }
    _reportedUnaccepted = _rejected;
    widget.unaccepted(widget.identity, _rejected);
  }

  @override
  void dispose() {
    if (_reportedUnaccepted) {
      widget.unaccepted(widget.identity, false);
      _reportedUnaccepted = false;
    }
    _focus.removeListener(_focusChanged);
    if (widget.focus == null) _focus.dispose();
    _controller.removeListener(_changed);
    if (widget.sensitive || _wasSensitive) _controller.clear();
    _controller.dispose();
    super.dispose();
  }

  Widget _contextMenu(BuildContext context, EditableTextState field) {
    final l = context.l10n;
    final history = field.widget.undoController;
    return KInputSurface.contextMenu(
      context,
      field,
      leading: [
        if (history?.value.canUndo == true)
          ContextMenuButtonItem(
            label: l.commonUndo,
            onPressed: () {
              ContextMenuController.removeAny();
              history!.undo();
            },
          ),
        if (history?.value.canRedo == true)
          ContextMenuButtonItem(
            label: l.commonRedo,
            onPressed: () {
              ContextMenuController.removeAny();
              history!.redo();
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => KInputSurface(
    controller: _controller,
    focusNode: _focus,
    sensitive: widget.sensitive,
    obscure: widget.obscure,
    readOnly: widget.readOnly,
    grow: widget.grow,
    quiet: widget.quiet,
    compact: widget.compact,
    inlineTextRole: widget.title ? workspaceTitleRole(KUi.of(context)) : null,
    semanticLabel: widget.label,
    hint: widget.hintText ?? (widget.showHint ? widget.label : null),
    error: _rejected || widget.invalid,
    trailing: widget.trailing,
    contextMenuBuilder: _contextMenu,
  );
}

class DraftFieldRow extends StatelessWidget {
  const DraftFieldRow({
    super.key,
    required this.field,
    required this.identity,
    required this.callbacks,
    this.draftId,
    this.generatorFocus,
    required this.revealed,
    required this.readOnly,
  });

  final DraftOrderedFieldView field;
  final GlobalKey identity;
  final DraftFieldCallbacks callbacks;
  final String? draftId;
  final FocusNode? generatorFocus;
  final bool revealed, readOnly;

  String _fieldLabel(AppLocalizations l10n) => field.templateFieldKind != null
      ? templateFieldLabel(field.templateFieldKind!, l10n: l10n)
      : entryFieldLabel(field.role, field.name, l10n: l10n);

  Widget _buildFieldName(
    AppLocalizations l10n,
    KUi ui,
    String label, {
    bool desktopQuiet = false,
  }) {
    final name = field.name;
    if (field.fixedName) {
      return Text(
        label,
        style: ui.style(ui.type.fieldLabel, color: ui.colors.onSurfaceVariant),
      );
    }
    return DraftText(
      key: ValueKey((identity, 'name')),
      identity: (identity, true),
      draftId: draftId,
      label: l10n.commonFieldName,
      showHint: true,
      quiet: desktopQuiet,
      compact: desktopQuiet,
      accepted: name,
      readOnly: readOnly,
      invalid: callbacks.renameErrorFor?.call(name) != null,
      unaccepted: callbacks.onLocalInput,
      nextEditGroup: callbacks.nextEditGroup,
      onInput: (value, group) => callbacks.onApply(
        DraftChangeView(
          kind: DraftChangeKindView.renameField,
          field: name,
          text: value,
          editGroup: group,
        ),
      ),
    );
  }

  Widget? _buildFieldMenu(AppLocalizations l10n, String label, bool compact) {
    final name = field.name;
    if (compact && !field.fixedName) return null;
    return KMenuAnchor(
      alignEnd: true,
      adaptiveSheet: true,
      sheetTitle: label,
      menuChildren: [
        if (compact)
          KSwitchRow(
            key: Key('draft-protect-$name'),
            leading: const GlyphIcon(Glyph.lock),
            title: l10n.draftProtectField,
            value: field.isProtected,
            onChanged: readOnly
                ? null
                : (value) => callbacks.onApply(
                    DraftChangeView(
                      kind: DraftChangeKindView.setProtection,
                      field: name,
                      flag: value,
                    ),
                  ),
          )
        else
          KMenuRow(
            key: Key('draft-protect-$name'),
            label: field.isProtected
                ? l10n.draftUnprotectField
                : l10n.draftProtectField,
            selected: false,
            leading: GlyphIcon(field.isProtected ? Glyph.eye : Glyph.lock),
            onPressed: readOnly
                ? null
                : () => callbacks.onApply(
                    DraftChangeView(
                      kind: DraftChangeKindView.setProtection,
                      field: name,
                      flag: !field.isProtected,
                    ),
                  ),
          ),
        KMenuRow(
          key: Key('draft-remove-$name'),
          label: l10n.commonRemoveWithName(label),
          destructive: true,
          leading: const GlyphIcon(Glyph.removeItem),
          onPressed: readOnly ? null : () => callbacks.onRemove(name),
        ),
      ],
      builder: (_, menu) => KIconAction(
        key: Key('draft-field-menu-$name'),
        label: l10n.draftFieldMoreActions(label),
        glyph: Glyph.more,
        style: KIconActionStyle.round,
        onPressed: readOnly ? null : menu.open,
      ),
    );
  }

  Widget _buildHeader(
    AppLocalizations l10n,
    KUi ui,
    String label,
    bool compact,
    bool compactCustom,
    Widget fieldName,
  ) {
    final name = field.name;
    return Row(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Row(
            spacing: KSpace.sm,
            children: [
              entryFieldBadge(ui, field.role, protected: field.isProtected),
              Expanded(
                child: compactCustom
                    ? Text(
                        l10n.commonCustomField,
                        style: ui.style(
                          ui.type.fieldLabel,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      )
                    : fieldName,
              ),
            ],
          ),
        ),
        if (!field.fixedName && !compact) const SizedBox(width: KSpace.sm),
        if (_buildFieldMenu(l10n, label, compact) case final menu?)
          menu
        else ...[
          KCompactSwitch(
            key: Key('draft-protect-$name'),
            value: field.isProtected,
            label: l10n.draftProtectField,
            semanticLabel: l10n.draftProtectFieldA11y(label),
            onChanged: readOnly
                ? null
                : (value) => callbacks.onApply(
                    DraftChangeView(
                      kind: DraftChangeKindView.setProtection,
                      field: name,
                      flag: value,
                    ),
                  ),
          ),
          KIconAction(
            key: Key('draft-remove-$name'),
            label: l10n.commonRemoveWithName(label),
            glyph: Glyph.removeItem,
            style: KIconActionStyle.round,
            onPressed: readOnly ? null : () => callbacks.onRemove(name),
          ),
        ],
      ],
    );
  }

  Widget? _buildTrailing(
    AppLocalizations l10n,
    String label,
    bool secret,
    VoidCallback? onGenerate,
  ) {
    if (!secret && onGenerate == null) return null;
    final name = field.name;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (secret)
          KIconAction(
            key: Key('draft-reveal-$name'),
            label: revealed
                ? l10n.commonHideField(label)
                : l10n.commonShowField(label),
            style: KIconActionStyle.round,
            glyph: revealed ? Glyph.eyeOff : Glyph.eye,
            onPressed: readOnly ? null : () => callbacks.onToggleReveal(name),
          ),
        if (onGenerate != null)
          KIconAction(
            key: const Key('draft-generate-password'),
            label: l10n.menuGenerator,
            glyph: Glyph.generateAction,
            style: KIconActionStyle.round,
            focusNode: generatorFocus,
            onPressed: readOnly ? null : onGenerate,
          ),
      ],
    );
  }

  Widget? _buildDesktopRowActions(
    AppLocalizations l10n,
    String label,
    bool secret,
    VoidCallback? onGenerate,
  ) {
    final trailing = _buildTrailing(l10n, label, secret, onGenerate);
    final menu = _buildFieldMenu(l10n, label, false);
    if (trailing == null && menu == null) return null;
    return Row(mainAxisSize: MainAxisSize.min, children: [?trailing, ?menu]);
  }

  Widget _buildInput(
    AppLocalizations l10n,
    String label,
    bool secret,
    VoidCallback? onGenerate, {
    bool quiet = false,
    bool compactInput = false,
    bool includeTrailing = true,
    String? hintText,
  }) {
    final name = field.name;
    return DraftText(
      key: GlobalObjectKey<DraftTextState>(identity),
      identity: (identity, false),
      draftId: draftId,
      label: label,
      accepted: field.value ?? '',
      readOnly: readOnly,
      sensitive: secret,
      obscure: secret && !revealed,
      grow: field.role == FieldRoleView.notes,
      quiet: quiet,
      compact: compactInput,
      hintText: hintText,
      unaccepted: callbacks.onLocalInput,
      nextEditGroup: callbacks.nextEditGroup,
      onInput: (value, group) => callbacks.onApply(
        DraftChangeView(
          kind: DraftChangeKindView.setValue,
          field: name,
          text: value,
          editGroup: group,
        ),
      ),
      trailing: includeTrailing
          ? _buildTrailing(l10n, label, secret, onGenerate)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final label = _fieldLabel(l);
    final secret = field.isSecret;
    final onGenerate = field.role == FieldRoleView.password
        ? callbacks.onGeneratePassword
        : null;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final compactCustom = compact && !field.fixedName;
    final fieldName = _buildFieldName(l, ui, label, desktopQuiet: !compact);
    if (!compact) {
      final multiLine = field.role == FieldRoleView.notes;
      final actions = _buildDesktopRowActions(l, label, secret, onGenerate);
      return Padding(
        // A custom name can change while its input has focus.
        key: field.fixedName ? null : identity,
        padding: EdgeInsets.symmetric(
          vertical: workspaceFieldRowInset(context),
        ),
        child: Row(
          crossAxisAlignment: multiLine
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Padding(
              padding: multiLine
                  ? const EdgeInsets.only(top: KSpace.xs)
                  : EdgeInsets.zero,
              child: entryFieldBadge(
                ui,
                field.role,
                protected: field.isProtected,
              ),
            ),
            const SizedBox(width: KSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.xs,
                children: [
                  if (field.fixedName)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: KSpace.sm,
                      ),
                      child: fieldName,
                    )
                  else
                    fieldName,
                  if (callbacks.renameErrorFor?.call(field.name)
                      case final error?)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: KSpace.sm,
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: ui.style(
                            ui.type.caption,
                            color: ui.colors.error,
                          ),
                        ),
                      ),
                    ),
                  _buildInput(
                    l,
                    label,
                    secret,
                    onGenerate,
                    quiet: true,
                    compactInput: true,
                    includeTrailing: false,
                    hintText: l.draftFieldHint(label),
                  ),
                ],
              ),
            ),
            if (actions != null) ...[
              const SizedBox(width: KSpace.xs),
              Padding(
                padding: multiLine
                    ? const EdgeInsets.only(top: KSpace.xs)
                    : EdgeInsets.zero,
                child: actions,
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      // A custom name can change while its input has focus.
      key: field.fixedName ? null : identity,
      padding: EdgeInsets.symmetric(vertical: workspaceFieldRowInset(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.xs,
        children: [
          _buildHeader(l, ui, label, compact, compactCustom, fieldName),
          if (compactCustom) fieldName,
          if (callbacks.renameErrorFor?.call(field.name) case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: ui.style(ui.type.caption, color: ui.colors.error),
              ),
            ),
          _buildInput(
            l,
            label,
            secret,
            onGenerate,
            quiet: !compact,
            hintText: l.draftFieldHint(label),
          ),
        ],
      ),
    );
  }
}

(String, TemplateFieldKindView) _standardFieldInfo(DraftStandardFieldView f) =>
    switch (f) {
      DraftStandardFieldView.username => (
        'UserName',
        TemplateFieldKindView.username,
      ),
      DraftStandardFieldView.password => (
        'Password',
        TemplateFieldKindView.password,
      ),
      DraftStandardFieldView.url => ('URL', TemplateFieldKindView.url),
      DraftStandardFieldView.notes => ('Notes', TemplateFieldKindView.notes),
    };

class WorkspaceDraftFieldsSection extends StatelessWidget {
  const WorkspaceDraftFieldsSection({
    super.key,
    required this.controller,
    required this.addFieldFocus,
    required this.restoreFocus,
    required this.generatorFocus,
    required this.fieldCallbacks,
    required this.onOpenCustomField,
    required this.onCloseCustomField,
    this.onCustomFieldDirtyChanged,
    required this.onSubmitCustomField,
    required this.onAddStandardField,
    required this.onRestoreField,
  });

  final DraftEditorController controller;
  final FocusNode addFieldFocus, restoreFocus, generatorFocus;
  final DraftFieldCallbacks fieldCallbacks;
  final VoidCallback onOpenCustomField, onCloseCustomField;
  final ValueChanged<bool>? onCustomFieldDirtyChanged;
  final String? Function(String name, bool protect) onSubmitCustomField;
  final ValueChanged<DraftStandardFieldView> onAddStandardField;
  final ValueChanged<String> onRestoreField;

  Widget _addFieldButton(AppLocalizations l10n) {
    final draft = controller.draft;
    Widget button(VoidCallback action) => KButton(
      l10n.draftAddField,
      key: const Key('workspace-draft-add-field'),
      focusNode: addFieldFocus,
      kind: KButtonKind.tonal,
      layout: KButtonLayout.compact,
      glyph: Glyph.plus,
      onPressed: controller.isBusy || controller.customField ? null : action,
    );
    final removedNames = {
      for (final f in draft.orderedFields)
        if (f.isRemoved) f.name,
    };
    final addableStandard = [
      for (final f in draft.availableStandardFields)
        if (!removedNames.contains(_standardFieldInfo(f).$1)) f,
    ];
    if (addableStandard.isEmpty) return button(onOpenCustomField);
    return KMenuAnchor(
      childFocusNode: addFieldFocus,
      alignEnd: true,
      adaptiveSheet: true,
      sheetTitle: l10n.draftAddField,
      menuChildren: [
        for (final field in addableStandard)
          (() {
            final (suffix, kind) = _standardFieldInfo(field);
            return KMenuRow(
              key: Key('draft-add-$suffix'),
              label: templateFieldLabel(kind, l10n: l10n),
              leading: const GlyphIcon(Glyph.plus),
              onPressed: () => onAddStandardField(field),
            );
          })(),
        KMenuRow(
          key: const Key('draft-add-custom'),
          label: l10n.commonCustomField,
          leading: const GlyphIcon(Glyph.plus),
          onPressed: onOpenCustomField,
        ),
      ],
      builder: (_, menu) => button(menu.open),
    );
  }

  Widget _buildRow(DraftOrderedFieldView field) => field.isRemoved
      ? DraftRemovedFieldRow(
          field: field,
          busy: controller.isBusy,
          restoreFocus: controller.lastRemovedField == field.name
              ? restoreFocus
              : null,
          onRestore: () => onRestoreField(field.name),
        )
      : DraftFieldRow(
          key: Key('draft-field-${field.name}'),
          field: field,
          identity: controller.identityForField(field.name),
          draftId: controller.draft.draftId,
          callbacks: fieldCallbacks,
          generatorFocus: field.role == FieldRoleView.password
              ? generatorFocus
              : null,
          revealed: controller.visibleField == field.name,
          readOnly: controller.isBusy,
        );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final rows = [
      for (final field in controller.draft.orderedFields)
        if (field.role != FieldRoleView.title) _buildRow(field),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        WorkspaceFieldsHeading(trailing: _addFieldButton(l)),
        if (rows.isNotEmpty)
          WorkspaceFieldCard(rows: rows)
        else if (!controller.customField)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.md),
              child: Text(
                l.draftEmptyFieldsHint,
                style: ui.style(
                  ui.type.caption,
                  color: ui.colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (controller.customField)
          DraftCustomField(
            key: const Key('workspace-draft-custom-field'),
            onCancel: onCloseCustomField,
            onSubmit: onSubmitCustomField,
            onDirtyChanged: onCustomFieldDirtyChanged,
          ),
      ],
    );
  }
}

const _defaultAutoTypeSequenceHint = kDefaultAutoTypeSequenceHint;
const _autoTypePlaceholders = kStandardAutoTypePlaceholders;

class WorkspaceDraftAutoTypeSection extends StatefulWidget {
  const WorkspaceDraftAutoTypeSection({
    super.key,
    required this.draftId,
    required this.autotype,
    required this.readOnly,
    required this.onChanged,
    this.policies = const [],
    this.inherited,
    this.customFieldNames = const [],
    this.showAutoTypeControls = true,
    this.onSaveAsPolicy,
  });

  final String draftId;
  final DraftAutoTypeView autotype;
  final bool readOnly;
  final ValueChanged<DraftAutoTypeView> onChanged;
  final List<FillPolicyView> policies;
  final InheritedFillPolicyView? inherited;
  final List<String> customFieldNames;
  final bool showAutoTypeControls;
  final Future<void> Function()? onSaveAsPolicy;

  @override
  State<WorkspaceDraftAutoTypeSection> createState() =>
      _WorkspaceDraftAutoTypeSectionState();
}

enum _DraftPolicyMode { inherit, policy, custom }

class _WorkspaceDraftAutoTypeSectionState
    extends State<WorkspaceDraftAutoTypeSection> {
  late final TextEditingController _sequenceController = TextEditingController(
    text: widget.autotype.defaultSequence,
  );
  final List<({TextEditingController window, TextEditingController sequence})>
  _assocControllers = [];
  late bool _editingCustom = _isCustomOverride(widget.autotype);
  late bool _expanded = _isCustomized(widget.autotype);

  static bool _isCustomOverride(DraftAutoTypeView autotype) =>
      autotype.policyId == null &&
      (autotype.urlMatchMode != null ||
          !autotype.enabled ||
          autotype.defaultSequence.trim().isNotEmpty);

  static bool _isCustomized(DraftAutoTypeView autotype) =>
      autotype.policyId != null ||
      autotype.urlMatchMode != null ||
      !autotype.enabled ||
      autotype.defaultSequence.trim().isNotEmpty ||
      autotype.associations.isNotEmpty;

  _DraftPolicyMode get _mode {
    if (widget.autotype.policyId != null) return _DraftPolicyMode.policy;
    if (_editingCustom || _isCustomOverride(widget.autotype)) {
      return _DraftPolicyMode.custom;
    }
    return _DraftPolicyMode.inherit;
  }

  @override
  void initState() {
    super.initState();
    _syncAssociationControllers();
  }

  @override
  void didUpdateWidget(WorkspaceDraftAutoTypeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scopeChanged = oldWidget.draftId != widget.draftId;
    if (scopeChanged) {
      _editingCustom = _isCustomOverride(widget.autotype);
      _expanded = _isCustomized(widget.autotype);
    } else if (widget.autotype.policyId != null) {
      _editingCustom = false;
    }
    if (scopeChanged ||
        _sequenceController.text != widget.autotype.defaultSequence) {
      _setControllerText(_sequenceController, widget.autotype.defaultSequence);
    }
    _syncAssociationControllers(reset: scopeChanged);
  }

  void _setControllerText(TextEditingController controller, String next) {
    if (controller.text == next) return;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _syncAssociationControllers({bool reset = false}) {
    final associations = widget.autotype.associations;
    if (reset) {
      for (final pair in _assocControllers) {
        pair.window.dispose();
        pair.sequence.dispose();
      }
      _assocControllers.clear();
    }
    while (_assocControllers.length > associations.length) {
      final pair = _assocControllers.removeLast();
      pair.window.dispose();
      pair.sequence.dispose();
    }
    for (var i = 0; i < associations.length; i++) {
      final assoc = associations[i];
      if (i >= _assocControllers.length) {
        _assocControllers.add((
          window: TextEditingController(text: assoc.window),
          sequence: TextEditingController(text: assoc.sequence),
        ));
      } else {
        _setControllerText(_assocControllers[i].window, assoc.window);
        _setControllerText(_assocControllers[i].sequence, assoc.sequence);
      }
    }
  }

  @override
  void dispose() {
    _sequenceController.dispose();
    for (final pair in _assocControllers) {
      pair.window.dispose();
      pair.sequence.dispose();
    }
    super.dispose();
  }

  void _emit({
    bool? enabled,
    String? defaultSequence,
    List<DraftAutoTypeAssociationView>? associations,
    String? policyId,
    bool clearPolicyId = false,
    UrlMatchModeView? urlMatchMode,
    bool clearUrlMatchMode = false,
  }) {
    widget.onChanged(
      DraftAutoTypeView(
        enabled: enabled ?? widget.autotype.enabled,
        defaultSequence: defaultSequence ?? widget.autotype.defaultSequence,
        associations: associations ?? widget.autotype.associations,
        policyId: clearPolicyId ? null : (policyId ?? widget.autotype.policyId),
        urlMatchMode: clearUrlMatchMode
            ? null
            : (urlMatchMode ?? widget.autotype.urlMatchMode),
      ),
    );
  }

  void _selectInherit() {
    setState(() => _editingCustom = false);
    _emit(
      enabled: true,
      defaultSequence: '',
      clearPolicyId: true,
      clearUrlMatchMode: true,
    );
  }

  void _selectPolicy(FillPolicyView policy) {
    setState(() => _editingCustom = false);
    _emit(
      enabled: policy.autotypeEnabled,
      defaultSequence: policy.autotypeSequence,
      policyId: policy.id,
      urlMatchMode: policy.urlMatchMode,
    );
  }

  void _selectCustom() {
    setState(() => _editingCustom = true);
    if (widget.autotype.policyId != null) {
      _emit(clearPolicyId: true);
    }
  }

  void _insertPlaceholder(String token) {
    if (widget.readOnly) return;
    final value = _sequenceController.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, token);
    final nextOffset = start + token.length;
    _sequenceController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _emit(defaultSequence: nextText, clearPolicyId: true);
  }

  void _addAssociation() {
    if (widget.readOnly) return;
    final next = [
      ...widget.autotype.associations,
      const DraftAutoTypeAssociationView(window: '', sequence: ''),
    ];
    _emit(associations: next);
  }

  void _updateAssociation(int index, {String? window, String? sequence}) {
    final current = widget.autotype.associations;
    if (index < 0 || index >= current.length) return;
    final next = [
      for (var i = 0; i < current.length; i++)
        i == index
            ? DraftAutoTypeAssociationView(
                window: window ?? current[i].window,
                sequence: sequence ?? current[i].sequence,
              )
            : current[i],
    ];
    _emit(associations: next);
  }

  void _removeAssociation(int index) {
    if (widget.readOnly) return;
    final current = widget.autotype.associations;
    if (index < 0 || index >= current.length) return;
    final next = [
      for (var i = 0; i < current.length; i++)
        if (i != index) current[i],
    ];
    _emit(associations: next);
  }

  FillPolicyView? get _selectedPolicy {
    final id = widget.autotype.policyId;
    if (id == null) return null;
    for (final policy in widget.policies) {
      if (policy.id == id) return policy;
    }
    return null;
  }

  Widget _buildPreviewRule(AppLocalizations l, KUi ui) {
    final autotype = widget.autotype;
    final inherited = widget.inherited;
    final selected = _selectedPolicy;
    final mode = _mode;
    final effectiveUrlMode = selected != null
        ? selected.urlMatchMode
        : mode == _DraftPolicyMode.inherit
        ? (inherited?.effectiveUrlMatchMode ?? UrlMatchModeView.domain)
        : (autotype.urlMatchMode ??
              inherited?.effectiveUrlMatchMode ??
              UrlMatchModeView.domain);
    final ancestorDisabled = inherited?.disabledByGroupName != null;
    final effectiveAutoTypeEnabled = selected != null
        ? (!ancestorDisabled && selected.autotypeEnabled)
        : mode == _DraftPolicyMode.inherit
        ? (inherited?.effectiveAutotypeEnabled ?? true)
        : (!ancestorDisabled && autotype.enabled);
    final effectiveSequence = selected != null
        ? selected.autotypeSequence
        : mode == _DraftPolicyMode.inherit
        ? (inherited?.effectiveSequence ?? _defaultAutoTypeSequenceHint)
        : (autotype.defaultSequence.trim().isNotEmpty
              ? autotype.defaultSequence.trim()
              : (inherited?.effectiveSequence ?? _defaultAutoTypeSequenceHint));
    return FillPolicyRuleSummary(
      urlMatchMode: effectiveUrlMode,
      autotypeEnabled: effectiveAutoTypeEnabled,
      autotypeSequence: effectiveSequence,
      showAutoType: widget.showAutoTypeControls,
    );
  }

  Widget? _buildCollapsedSubtitle(AppLocalizations l, KUi ui) {
    final inherited = widget.inherited;
    final mode = _mode;
    if (mode == _DraftPolicyMode.inherit && inherited != null) {
      if (inherited.sourcePolicyId case final id?) {
        final name = fillPolicyDisplayNameById(id, widget.policies, l);
        final label = inherited.sourceGroupName != null
            ? '${l.fillPolicyInheritFromGroupLabel(inherited.sourceGroupName!)} · $name'
            : name;
        return Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        );
      }
    }
    return _buildPreviewRule(l, ui);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final autotype = widget.autotype;
    final associations = autotype.associations;
    final mode = _mode;
    final disabledBy = widget.inherited?.disabledByGroupName;
    final showPolicyPicker =
        widget.policies.isNotEmpty || widget.inherited != null;
    final selectionLabel = switch (mode) {
      _DraftPolicyMode.inherit => l.fillPolicyInheritGroup,
      _DraftPolicyMode.policy => fillPolicyDisplayNameById(
        autotype.policyId ?? '',
        widget.policies,
        l,
      ),
      _DraftPolicyMode.custom => l.fillPolicyCustomOption,
    };
    final headerTitle = showPolicyPicker
        ? l.fillPolicyGroupAssignmentLabel
        : selectionLabel;
    final customFieldChips = widget.customFieldNames
        .where((name) => name.trim().isNotEmpty)
        .toList(growable: false);
    final policyPicker = showPolicyPicker
        ? KMenuAnchor(
            alignEnd: true,
            adaptiveSheet: true,
            sheetTitle: l.fillPolicyGroupAssignmentLabel,
            menuChildren: buildFillPolicyMenuItems(
              context: context,
              policies: widget.policies,
              showAutoType: widget.showAutoTypeControls,
              inheritLabel: l.fillPolicyInheritGroup,
              inheritKey: const Key('draft-fill-policy-inherit'),
              inheritSelected: mode == _DraftPolicyMode.inherit,
              onSelectInherit: _selectInherit,
              policyKeyPrefix: (id) => 'draft-fill-policy-$id',
              isPolicySelected: (policy) =>
                  mode == _DraftPolicyMode.policy &&
                  autotype.policyId == policy.id,
              onSelectPolicy: _selectPolicy,
              customKey: const Key('draft-fill-policy-custom'),
              customSelected: mode == _DraftPolicyMode.custom,
              onSelectCustom: _selectCustom,
            ),
            builder: (_, menu) => KButton(
              selectionLabel,
              key: const Key('draft-fill-policy-picker'),
              kind: KButtonKind.secondary,
              layout: KButtonLayout.compact,
              capsule: true,
              trailingGlyph: Glyph.chevron,
              onPressed: widget.readOnly ? null : menu.open,
            ),
          )
        : null;

    final rows = <Widget>[
      _AutoTypeDisclosureHeader(
        toggleKey: const Key('draft-autotype-toggle'),
        title: headerTitle,
        subtitle: _expanded ? null : _buildCollapsedSubtitle(l, ui),
        trailing: policyPicker,
        expanded: _expanded,
        onToggle: () => setState(() => _expanded = !_expanded),
      ),
      if (_expanded) ...[
        if (widget.showAutoTypeControls && disabledBy != null)
          Padding(
            padding: EdgeInsets.symmetric(
              vertical: workspaceFieldRowInset(context),
            ),
            child: KNotice(
              key: const Key('draft-autotype-ancestor-disabled-notice'),
              tone: KNoticeTone.warning,
              body: l.fillPolicyAncestorDisabledNotice(disabledBy),
            ),
          ),
        if (mode != _DraftPolicyMode.custom)
          Padding(
            padding: EdgeInsets.symmetric(
              vertical: workspaceFieldRowInset(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.xs,
              children: [
                Text(
                  l.fillPolicyPolicyPreviewLabel,
                  style: ui.style(
                    ui.type.fieldLabel,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
                KeyedSubtree(
                  key: const Key('draft-fill-policy-preview'),
                  child: _buildPreviewRule(l, ui),
                ),
              ],
            ),
          ),
        if (mode == _DraftPolicyMode.custom || !showPolicyPicker) ...[
          Padding(
            padding: EdgeInsets.symmetric(
              vertical: workspaceFieldRowInset(context),
            ),
            child: Row(
              spacing: KSpace.sm,
              children: [
                Expanded(
                  child: Text(
                    l.fillPolicyUrlModeLabel,
                    style: ui.style(ui.type.rowTitle),
                  ),
                ),
                FillPolicyUrlModePicker(
                  buttonKey: const Key('draft-fill-policy-url-mode'),
                  value: autotype.urlMatchMode,
                  allowInherit: true,
                  enabled: !widget.readOnly,
                  onChanged: (next) => _emit(
                    urlMatchMode: next,
                    clearUrlMatchMode: next == null,
                    clearPolicyId: true,
                  ),
                ),
              ],
            ),
          ),
          if (widget.showAutoTypeControls) ...[
            KSwitchRow(
              key: const Key('draft-autotype-enabled'),
              fill: Colors.transparent,
              compact: true,
              padding: EdgeInsets.symmetric(
                vertical: workspaceFieldRowInset(context),
              ),
              title: l.autotypeDraftEnableTitle,
              value: autotype.enabled,
              onChanged: widget.readOnly
                  ? null
                  : (value) => _emit(enabled: value, clearPolicyId: true),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: workspaceFieldRowInset(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.sm,
                children: [
                  Text(
                    l.autotypeDraftSequenceLabel,
                    style: ui.style(
                      ui.type.fieldLabel,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                  KInputSurface(
                    key: const Key('draft-autotype-sequence'),
                    controller: _sequenceController,
                    enabled: !widget.readOnly,
                    hint: _defaultAutoTypeSequenceHint,
                    semanticLabel: l.autotypeDraftSequenceLabel,
                    trailing:
                        _sequenceController.text.isNotEmpty && !widget.readOnly
                        ? KIconAction(
                            key: const Key('draft-autotype-clear-sequence'),
                            glyph: Glyph.close,
                            style: KIconActionStyle.compact,
                            label: l.autotypeClearSequenceAction,
                            onPressed: () {
                              _sequenceController.clear();
                              _emit(defaultSequence: '', clearPolicyId: true);
                            },
                          )
                        : null,
                    onChanged: (value) =>
                        _emit(defaultSequence: value, clearPolicyId: true),
                  ),
                  AutoTypeTokenChips.standard(
                    l10n: l,
                    tokens: _autoTypePlaceholders,
                    keyPrefix: 'draft-autotype-chip',
                    enabled: !widget.readOnly,
                    onInsert: _insertPlaceholder,
                  ),
                  if (customFieldChips.isNotEmpty) ...[
                    Text(
                      l.fillPolicyCustomFieldChipsLabel,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                    AutoTypeTokenChips(
                      keyPrefix: 'draft-autotype-chip',
                      enabled: !widget.readOnly,
                      onInsert: _insertPlaceholder,
                      items: [
                        for (final fieldName in customFieldChips)
                          (
                            keySuffix: 'S:$fieldName',
                            token: '{S:$fieldName}',
                            label: '{S:$fieldName}',
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (mode == _DraftPolicyMode.custom &&
              widget.onSaveAsPolicy != null &&
              !widget.readOnly)
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: workspaceFieldRowInset(context),
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: KButton(
                  l.fillPolicySaveAsPolicyAction,
                  key: const Key('draft-fill-policy-save-as'),
                  kind: KButtonKind.secondary,
                  layout: KButtonLayout.compact,
                  capsule: true,
                  glyph: Glyph.plus,
                  onPressed: () => unawaited(widget.onSaveAsPolicy!()),
                ),
              ),
            ),
        ],
        if (widget.showAutoTypeControls)
          Padding(
            padding: EdgeInsets.symmetric(
              vertical: workspaceFieldRowInset(context),
            ),
            child: associations.isEmpty
                ? Row(
                    spacing: KSpace.sm,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              l.autotypeDraftAssociationsTitle,
                              style: ui.style(
                                ui.type.fieldLabel,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              l.autotypeDraftNoAssociations,
                              key: const Key('draft-autotype-no-associations'),
                              style: ui.style(
                                ui.type.caption,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      KButton(
                        l.autotypeDraftAddAssociation,
                        key: const Key('draft-autotype-add-association'),
                        kind: KButtonKind.secondary,
                        layout: KButtonLayout.compact,
                        capsule: true,
                        onPressed: widget.readOnly ? null : _addAssociation,
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: KSpace.sm,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.autotypeDraftAssociationsTitle,
                              style: ui.style(
                                ui.type.fieldLabel,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          KButton(
                            l.autotypeDraftAddAssociation,
                            key: const Key('draft-autotype-add-association'),
                            kind: KButtonKind.secondary,
                            layout: KButtonLayout.compact,
                            capsule: true,
                            onPressed: widget.readOnly ? null : _addAssociation,
                          ),
                        ],
                      ),
                      Row(
                        spacing: KSpace.sm,
                        children: [
                          Expanded(
                            child: Text(
                              l.autotypeDraftWindowLabel,
                              style: ui.style(
                                ui.type.caption,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              l.autotypeDraftOverrideSequenceLabel,
                              style: ui.style(
                                ui.type.caption,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          SizedBox(width: ui.metrics.target),
                        ],
                      ),
                      for (var i = 0; i < associations.length; i++)
                        Row(
                          key: ValueKey('draft-autotype-assoc-row-$i'),
                          crossAxisAlignment: CrossAxisAlignment.center,
                          spacing: KSpace.sm,
                          children: [
                            Expanded(
                              child: KInputSurface(
                                key: ValueKey('draft-autotype-assoc-window-$i'),
                                controller: _assocControllers[i].window,
                                enabled: !widget.readOnly,
                                compact: true,
                                hint: l.autotypeDraftWindowHint,
                                semanticLabel: l.autotypeDraftWindowLabel,
                                onChanged: (value) =>
                                    _updateAssociation(i, window: value),
                              ),
                            ),
                            Expanded(
                              child: KInputSurface(
                                key: ValueKey(
                                  'draft-autotype-assoc-sequence-$i',
                                ),
                                controller: _assocControllers[i].sequence,
                                enabled: !widget.readOnly,
                                compact: true,
                                hint: l.autotypeDraftUseDefaultSequence,
                                semanticLabel:
                                    l.autotypeDraftOverrideSequenceLabel,
                                onChanged: (value) =>
                                    _updateAssociation(i, sequence: value),
                              ),
                            ),
                            KIconAction(
                              key: ValueKey('draft-autotype-assoc-remove-$i'),
                              glyph: Glyph.removeItem,
                              style: KIconActionStyle.round,
                              label: l.autotypeDraftRemoveAssociationA11y,
                              onPressed: widget.readOnly
                                  ? null
                                  : () => _removeAssociation(i),
                            ),
                          ],
                        ),
                    ],
                  ),
          ),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        WorkspaceFieldsHeading(
          title: l.fillPolicySingleTitle,
          reserveTrailingHeight: false,
        ),
        KeyedSubtree(
          key: const Key('workspace-draft-autotype'),
          child: workspaceGlassRows(ui, rows),
        ),
      ],
    );
  }
}

class _AutoTypeDisclosureHeader extends StatefulWidget {
  const _AutoTypeDisclosureHeader({
    this.toggleKey,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.expanded,
    required this.onToggle,
  });

  final Key? toggleKey;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<_AutoTypeDisclosureHeader> createState() =>
      _AutoTypeDisclosureHeaderState();
}

class _AutoTypeDisclosureHeaderState extends State<_AutoTypeDisclosureHeader> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final showRing = KFocusVisibility.keyboardOf(context) && _focused;
    final togglePart = Expanded(
      child: Semantics(
        button: true,
        expanded: widget.expanded,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onFocusChange: (focused) {
            if (_focused != focused) setState(() => _focused = focused);
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onToggle();
                return null;
              },
            ),
          },
          child: MouseRegion(
            onEnter: (_) {
              if (!_hovered) setState(() => _hovered = true);
            },
            onExit: (_) {
              if (_hovered) setState(() => _hovered = false);
            },
            child: GestureDetector(
              key: widget.toggleKey,
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _pressed = true),
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              onTap: widget.onToggle,
              child: KActionSurface(
                fill: Colors.transparent,
                foreground: ui.colors.onSurface,
                hovered: _hovered,
                pressed: _pressed,
                focusRing: showRing,
                cornerRadius: KRadius.row,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.xs,
                    vertical: KSpace.xs,
                  ),
                  child: Row(
                    spacing: KSpace.lg,
                    children: [
                      workspaceFieldBadge(
                        context,
                        const GlyphIcon(Glyph.settings),
                        ui.colors.blueC,
                        ui.colors.onBlueC,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          spacing: KSpace.xs,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.style(ui.type.rowTitle),
                            ),
                            if (widget.trailing == null) ?widget.subtitle,
                          ],
                        ),
                      ),
                      if (widget.trailing == null)
                        GlyphIcon(
                          widget.expanded ? Glyph.chevron : Glyph.chevronRight,
                          size: ui.metrics.buttonIcon,
                          color: ui.colors.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.trailing == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
        child: Row(children: [togglePart]),
      );
    }
    final headerRow = Row(
      spacing: KSpace.sm,
      children: [
        togglePart,
        widget.trailing!,
        KIconAction(
          glyph: widget.expanded ? Glyph.chevron : Glyph.chevronRight,
          style: KIconActionStyle.compact,
          label: widget.expanded
              ? context.l10n.navCollapseItemA11y(widget.title)
              : context.l10n.navExpandItemA11y(widget.title),
          onPressed: widget.onToggle,
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
      child: widget.subtitle == null
          ? headerRow
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: KSpace.xs,
              children: [
                headerRow,
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: KSpace.xs),
                  child: widget.subtitle!,
                ),
              ],
            ),
    );
  }
}
