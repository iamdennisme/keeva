import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/fill_policy.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_detail_pane.dart';
import 'draft_save_feedback.dart';

const kDefaultAutoTypeSequenceHint = '{USERNAME}{TAB}{PASSWORD}{ENTER}';
const kStandardAutoTypePlaceholders = <String>[
  '{USERNAME}',
  '{PASSWORD}',
  '{TOTP}',
  '{TAB}',
  '{ENTER}',
  '{CLEARFIELD}',
  '{DELAY 200}',
];

String fillPolicyDisplayName(FillPolicyView policy, AppLocalizations l10n) =>
    switch (policy.id) {
      'builtin:standard' => l10n.fillPolicyBuiltinStandard,
      'builtin:two_step' => l10n.fillPolicyBuiltinTwoStep,
      'builtin:with_totp' => l10n.fillPolicyBuiltinWithTotp,
      'builtin:exact_host' => l10n.fillPolicyBuiltinExactHost,
      'builtin:full_url' => l10n.fillPolicyBuiltinFullUrl,
      'builtin:autotype_disabled' => l10n.fillPolicyBuiltinAutoTypeDisabled,
      _ => policy.name,
    };

String fillPolicyDisplayNameById(
  String policyId,
  List<FillPolicyView> policies,
  AppLocalizations l10n,
) {
  for (final policy in policies) {
    if (policy.id == policyId) return fillPolicyDisplayName(policy, l10n);
  }
  return switch (policyId) {
    'builtin:standard' => l10n.fillPolicyBuiltinStandard,
    'builtin:two_step' => l10n.fillPolicyBuiltinTwoStep,
    'builtin:with_totp' => l10n.fillPolicyBuiltinWithTotp,
    'builtin:exact_host' => l10n.fillPolicyBuiltinExactHost,
    'builtin:full_url' => l10n.fillPolicyBuiltinFullUrl,
    'builtin:autotype_disabled' => l10n.fillPolicyBuiltinAutoTypeDisabled,
    _ => policyId,
  };
}

String urlMatchModeLabel(UrlMatchModeView mode, AppLocalizations l10n) =>
    switch (mode) {
      UrlMatchModeView.domain => l10n.fillPolicyUrlModeDomain,
      UrlMatchModeView.host => l10n.fillPolicyUrlModeHost,
      UrlMatchModeView.url => l10n.fillPolicyUrlModeUrl,
    };

String urlMatchModeHint(UrlMatchModeView mode, AppLocalizations l10n) =>
    switch (mode) {
      UrlMatchModeView.domain => l10n.fillPolicyUrlModeDomainHint,
      UrlMatchModeView.host => l10n.fillPolicyUrlModeHostHint,
      UrlMatchModeView.url => l10n.fillPolicyUrlModeUrlHint,
    };

String urlMatchModeShortHint(UrlMatchModeView mode, AppLocalizations l10n) =>
    switch (mode) {
      UrlMatchModeView.domain => l10n.fillPolicyUrlModeDomainShort,
      UrlMatchModeView.host => l10n.fillPolicyUrlModeHostShort,
      UrlMatchModeView.url => l10n.fillPolicyUrlModeUrlShort,
    };

String? fillPolicyMenuStatus(
  FillPolicyView policy,
  AppLocalizations l10n, {
  required bool showAutoType,
}) {
  switch (policy.id) {
    case 'builtin:standard':
    case 'builtin:exact_host':
    case 'builtin:full_url':
    case 'builtin:autotype_disabled':
      return null;
    case 'builtin:two_step':
      return showAutoType ? l10n.fillPolicyMenuStatusTwoStep : null;
    case 'builtin:with_totp':
      return showAutoType ? l10n.fillPolicyMenuStatusWithTotp : null;
  }
  final mode = urlMatchModeLabel(policy.urlMatchMode, l10n);
  if (showAutoType && !policy.autotypeEnabled) {
    return '$mode · ${l10n.autotypeDraftSummaryDisabled}';
  }
  return mode;
}

List<Widget> buildFillPolicyMenuItems({
  required BuildContext context,
  required List<FillPolicyView> policies,
  required bool showAutoType,
  required String inheritLabel,
  required Key inheritKey,
  required bool inheritSelected,
  required VoidCallback onSelectInherit,
  required String Function(String policyId) policyKeyPrefix,
  required bool Function(FillPolicyView policy) isPolicySelected,
  required ValueChanged<FillPolicyView> onSelectPolicy,
  required Key customKey,
  required bool customSelected,
  required VoidCallback onSelectCustom,
}) {
  final l10n = context.l10n;
  final ui = KUi.of(context);
  final builtins = policies.where((p) => p.builtin).toList(growable: false);
  final customs = policies.where((p) => !p.builtin).toList(growable: false);
  Widget divider() => Padding(
    padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
    child: Divider(
      height: KStroke.border,
      thickness: KStroke.border,
      color: ui.colors.outline,
    ),
  );
  Widget policyRow(FillPolicyView policy) {
    final statusText = fillPolicyMenuStatus(
      policy,
      l10n,
      showAutoType: showAutoType,
    );
    return KMenuRow(
      key: ValueKey(policyKeyPrefix(policy.id)),
      label: fillPolicyDisplayName(policy, l10n),
      status: statusText != null ? Text(statusText) : null,
      selected: isPolicySelected(policy),
      onPressed: () => onSelectPolicy(policy),
    );
  }

  return [
    KMenuRow(
      key: inheritKey,
      label: inheritLabel,
      selected: inheritSelected,
      onPressed: onSelectInherit,
    ),
    if (builtins.isNotEmpty) ...[
      divider(),
      for (final policy in builtins) policyRow(policy),
    ],
    if (customs.isNotEmpty) ...[
      divider(),
      for (final policy in customs) policyRow(policy),
    ],
    divider(),
    KMenuRow(
      key: customKey,
      label: l10n.fillPolicyCustomOption,
      selected: customSelected,
      onPressed: onSelectCustom,
    ),
  ];
}

String autoTypeTokenLabel(String token, AppLocalizations l10n) =>
    switch (token) {
      '{USERNAME}' => l10n.fillPolicyTokenUsername,
      '{PASSWORD}' => l10n.fillPolicyTokenPassword,
      '{TOTP}' => l10n.fillPolicyTokenTotp,
      '{TAB}' => l10n.fillPolicyTokenTab,
      '{ENTER}' => l10n.fillPolicyTokenEnter,
      '{CLEARFIELD}' => l10n.fillPolicyTokenClearField,
      '{DELAY 200}' => l10n.fillPolicyTokenDelay,
      _ => token,
    };

typedef AutoTypeTokenChipItem = ({
  String keySuffix,
  String token,
  String label,
});

class AutoTypeTokenChips extends StatelessWidget {
  const AutoTypeTokenChips({
    super.key,
    required this.items,
    required this.keyPrefix,
    required this.enabled,
    required this.onInsert,
  });

  factory AutoTypeTokenChips.standard({
    Key? key,
    required AppLocalizations l10n,
    required List<String> tokens,
    required String keyPrefix,
    required bool enabled,
    required ValueChanged<String> onInsert,
  }) => AutoTypeTokenChips(
    key: key,
    keyPrefix: keyPrefix,
    enabled: enabled,
    onInsert: onInsert,
    items: [
      for (final token in tokens)
        (
          keySuffix: token,
          token: token,
          label: autoTypeTokenLabel(token, l10n),
        ),
    ],
  );

  final List<AutoTypeTokenChipItem> items;
  final String keyPrefix;
  final bool enabled;
  final ValueChanged<String> onInsert;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: KSpace.xs,
    runSpacing: KSpace.xs,
    children: [
      for (final item in items)
        _AutoTypeTokenChip(
          key: ValueKey('$keyPrefix-${item.keySuffix}'),
          token: item.token,
          label: item.label,
          onPressed: enabled ? () => onInsert(item.token) : null,
        ),
    ],
  );
}

class _AutoTypeTokenChip extends StatefulWidget {
  const _AutoTypeTokenChip({
    super.key,
    required this.token,
    required this.label,
    required this.onPressed,
  });

  final String token;
  final String label;
  final VoidCallback? onPressed;

  @override
  State<_AutoTypeTokenChip> createState() => _AutoTypeTokenChipState();
}

class _AutoTypeTokenChipState extends State<_AutoTypeTokenChip> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final enabled = widget.onPressed != null;
    final showRing = KFocusVisibility.keyboardOf(context) && _focused;
    final foreground = enabled
        ? ui.colors.onSurface
        : ui.colors.onSurfaceVariant;
    final chip = Semantics(
      button: true,
      enabled: enabled,
      label: widget.label == widget.token
          ? widget.token
          : '${widget.label} (${widget.token})',
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: MouseRegion(
          onEnter: (_) {
            if (!_hovered && enabled) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: enabled
                ? () => setState(() => _pressed = false)
                : null,
            onTap: widget.onPressed,
            child: KActionSurface(
              fill: ui.colors.containerHigh,
              foreground: foreground,
              hovered: _hovered && enabled,
              pressed: _pressed && enabled,
              focusRing: showRing,
              cornerRadius: KRadius.tag,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.sm,
                  vertical: KSpace.xs,
                ),
                child: Text(
                  widget.label,
                  style: ui.style(ui.type.caption, color: foreground),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return KTooltip(
      message: widget.token,
      excludeFromSemantics: true,
      child: chip,
    );
  }
}

List<FillPolicyView> safeReadFillPolicies(String? session) {
  if (session == null) return const [];
  try {
    return fillPolicies(session: session);
  } on Object {
    return const [];
  }
}

class FillPolicyRuleSummary extends StatelessWidget {
  const FillPolicyRuleSummary({
    super.key,
    required this.urlMatchMode,
    required this.autotypeEnabled,
    required this.autotypeSequence,
    required this.showAutoType,
  });

  final UrlMatchModeView urlMatchMode;
  final bool autotypeEnabled;
  final String autotypeSequence;
  final bool showAutoType;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final trimmed = autotypeSequence.trim();
    final seq = trimmed.isEmpty ? kDefaultAutoTypeSequenceHint : trimmed;

    return Wrap(
      spacing: KSpace.sm,
      runSpacing: KSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: c.containerHigh,
            borderRadius: BorderRadius.circular(KRadius.tag),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.sm,
              vertical: 2,
            ),
            child: Text(
              l10n.fillPolicyUrlMatchTag(urlMatchModeLabel(urlMatchMode, l10n)),
              style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
            ),
          ),
        ),
        if (showAutoType)
          if (!autotypeEnabled)
            Text(
              l10n.autotypeDraftSummaryDisabled,
              style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
            )
          else
            Text(
              seq,
              style: ui
                  .monospace(ui.type.caption)
                  .copyWith(color: c.onSurfaceVariant),
            ),
      ],
    );
  }
}

class FillPolicyUrlModePicker extends StatelessWidget {
  const FillPolicyUrlModePicker({
    super.key,
    required this.value,
    required this.allowInherit,
    required this.enabled,
    required this.onChanged,
    this.buttonKey,
  });

  final UrlMatchModeView? value;
  final bool allowInherit;
  final bool enabled;
  final ValueChanged<UrlMatchModeView?> onChanged;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = value == null
        ? l10n.fillPolicyUrlModeInherit
        : urlMatchModeLabel(value!, l10n);
    return KMenuAnchor(
      alignEnd: true,
      adaptiveSheet: true,
      sheetTitle: l10n.fillPolicyUrlModeLabel,
      menuChildren: [
        if (allowInherit)
          KMenuRow(
            key: const Key('fill-policy-url-mode-inherit'),
            label: l10n.fillPolicyUrlModeInherit,
            selected: value == null,
            onPressed: () => onChanged(null),
          ),
        for (final mode in UrlMatchModeView.values)
          KMenuRow(
            key: ValueKey('fill-policy-url-mode-${mode.name}'),
            label: urlMatchModeLabel(mode, l10n),
            status: Text(urlMatchModeShortHint(mode, l10n)),
            selected: value == mode,
            onPressed: () => onChanged(mode),
          ),
      ],
      builder: (_, menu) => KButton(
        label,
        key: buttonKey,
        kind: KButtonKind.secondary,
        layout: KButtonLayout.compact,
        capsule: true,
        trailingGlyph: Glyph.chevron,
        onPressed: enabled ? menu.open : null,
      ),
    );
  }
}

String? fillPolicyImpactTarget(
  FillPolicyImpactView impact,
  AppLocalizations l10n,
) {
  final groups = impact.affectedGroups.toInt();
  final entries = impact.affectedEntries.toInt();
  if (groups > 0 && entries > 0) {
    return l10n.fillPolicyTargetGroupsAndEntries(groups, entries);
  }
  if (groups > 0) {
    return l10n.fillPolicyTargetGroupsOnly(groups);
  }
  if (entries > 0) {
    return l10n.fillPolicyTargetEntriesOnly(entries);
  }
  return null;
}

class FillPoliciesSettingsSection extends StatefulWidget {
  const FillPoliciesSettingsSection({
    super.key,
    required this.session,
    required this.writable,
    this.host,
    this.readPolicies,
    this.readImpact,
    this.savePolicy,
    this.deletePolicy,
  });

  final String? session;
  final bool writable;
  final EffectHost? host;
  final List<FillPolicyView> Function(String session)? readPolicies;
  final FillPolicyImpactView Function(String session, String policyId)?
  readImpact;
  final Future<FillPolicyImpactView> Function(
    String session,
    SaveFillPolicyInput input,
  )?
  savePolicy;
  final Future<FillPolicyImpactView> Function(String session, String policyId)?
  deletePolicy;

  @override
  State<FillPoliciesSettingsSection> createState() =>
      _FillPoliciesSettingsSectionState();
}

class _FillPoliciesSettingsSectionState
    extends State<FillPoliciesSettingsSection> {
  List<FillPolicyView> _policies = const [];
  StreamSubscription<void>? _workspaceChanges;
  bool _showBuiltins = false;

  @override
  void initState() {
    super.initState();
    _reload();
    _workspaceChanges = widget.host?.workspaceChanges.listen((_) {
      if (mounted) _reload();
    });
  }

  @override
  void didUpdateWidget(FillPoliciesSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host != widget.host) {
      unawaited(_workspaceChanges?.cancel());
      _workspaceChanges = widget.host?.workspaceChanges.listen((_) {
        if (mounted) _reload();
      });
    }
    if (oldWidget.session != widget.session ||
        oldWidget.writable != widget.writable) {
      _reload();
    }
  }

  @override
  void dispose() {
    unawaited(_workspaceChanges?.cancel());
    super.dispose();
  }

  void _reload() {
    final session = widget.session;
    if (session == null) {
      setState(() => _policies = const []);
      return;
    }
    final reader =
        widget.readPolicies ?? ((String s) => fillPolicies(session: s));
    try {
      setState(() => _policies = reader(session));
    } on Object {
      setState(() => _policies = const []);
    }
  }

  FillPolicyImpactView _readImpact(String session, String policyId) {
    final reader =
        widget.readImpact ??
        ((String s, String id) => fillPolicyImpact(session: s, policyId: id));
    return reader(session, policyId);
  }

  Future<FillPolicyImpactView> _save(
    String session,
    SaveFillPolicyInput input,
  ) {
    final saver =
        widget.savePolicy ??
        ((String s, SaveFillPolicyInput i) =>
            saveFillPolicy(session: s, input: i));
    return saver(session, input);
  }

  Future<FillPolicyImpactView> _delete(String session, String policyId) {
    final deleter =
        widget.deletePolicy ??
        ((String s, String id) => deleteFillPolicy(session: s, policyId: id));
    return deleter(session, policyId);
  }

  Future<void> _openEditor(FillPolicyView? existing) async {
    final session = widget.session;
    if (session == null || !widget.writable) return;
    final impact = existing != null ? _readImpact(session, existing.id) : null;
    final showAutoType = usesDesktopWindows(Theme.of(context).platform);
    final saved = await showFillPolicyEditorDialog(
      context,
      existing: existing,
      impact: impact,
      showAutoTypeControls: showAutoType,
      onSubmit: (input) => _save(session, input),
    );
    if (saved == true && mounted) {
      _reload();
      KStatusToast.show(context, context.l10n.fillPolicySavedToast);
    }
  }

  Future<void> _confirmDelete(FillPolicyView policy) async {
    final session = widget.session;
    if (session == null || !widget.writable) return;
    final impact = _readImpact(session, policy.id);
    final deleted = await showDeleteFillPolicyDialog(
      context,
      policy: policy,
      impact: impact,
      onConfirm: () => _delete(session, policy.id),
    );
    if (deleted == true && mounted) {
      _reload();
      KStatusToast.show(context, context.l10n.fillPolicyDeletedToast);
    }
  }

  Widget _buildBuiltinPolicyRow(
    BuildContext context,
    FillPolicyView policy,
    AppLocalizations l10n,
    KUi ui, {
    required bool showAutoType,
  }) => ConstrainedBox(
    key: ValueKey('fill-policy-row-${policy.id}'),
    constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
    child: Padding(
      padding: ui.settingsRowPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.xs,
        children: [
          Text(
            fillPolicyDisplayName(policy, l10n),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.style(ui.settingsRowTitle),
          ),
          FillPolicyRuleSummary(
            urlMatchMode: policy.urlMatchMode,
            autotypeEnabled: policy.autotypeEnabled,
            autotypeSequence: policy.autotypeSequence,
            showAutoType: showAutoType,
          ),
        ],
      ),
    ),
  );

  Widget _buildCustomPolicyRow(
    BuildContext context,
    FillPolicyView policy,
    AppLocalizations l10n,
    KUi ui, {
    required bool showAutoType,
  }) => Row(
    key: ValueKey('fill-policy-row-${policy.id}'),
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Expanded(
        child: KListAction(
          key: ValueKey('fill-policy-edit-${policy.id}'),
          label: fillPolicyDisplayName(policy, l10n),
          cornerRadius: 0,
          minHeight: ui.metrics.settingsRow,
          onPressed: widget.writable
              ? () => unawaited(_openEditor(policy))
              : null,
          child: Padding(
            padding: ui.settingsRowPadding,
            child: Row(
              spacing: KSpace.sm,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: KSpace.xs,
                    children: [
                      Text(
                        fillPolicyDisplayName(policy, l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.settingsRowTitle),
                      ),
                      FillPolicyRuleSummary(
                        urlMatchMode: policy.urlMatchMode,
                        autotypeEnabled: policy.autotypeEnabled,
                        autotypeSequence: policy.autotypeSequence,
                        showAutoType: showAutoType,
                      ),
                    ],
                  ),
                ),
                if (widget.writable)
                  GlyphIcon(
                    Glyph.chevronRight,
                    size: ui.metrics.buttonIcon,
                    color: ui.colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
      ),
      if (widget.writable)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: KSpace.md),
          child: KIconAction(
            key: ValueKey('fill-policy-delete-${policy.id}'),
            glyph: Glyph.trash,
            style: KIconActionStyle.round,
            label: l10n.fillPolicyDeleteAction,
            onPressed: () => unawaited(_confirmDelete(policy)),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final session = widget.session;
    final showAutoType = usesDesktopWindows(Theme.of(context).platform);

    if (session == null) {
      return SettingsSection(
        key: const Key('fill-policies-settings-section'),
        title: l10n.fillPolicySectionTitle,
        child: SettingsRows(
          children: [SettingsNote(l10n.fillPolicyLockedNote)],
        ),
      );
    }

    final builtins = _policies.where((p) => p.builtin).toList(growable: false);
    final customs = _policies.where((p) => !p.builtin).toList(growable: false);
    final addButton = KButton(
      l10n.fillPolicyAddAction,
      key: const Key('fill-policy-add-button'),
      kind: KButtonKind.tonal,
      layout: KButtonLayout.compact,
      capsule: true,
      onPressed: widget.writable ? () => unawaited(_openEditor(null)) : null,
    );

    return KeyedSubtree(
      key: const Key('fill-policies-settings-section'),
      child: SettingsSection(
        title: l10n.fillPolicySectionTitle,
        child: SettingsRows(
          children: [
            if (!widget.writable) SettingsNote(l10n.fillPolicyReadOnlyNote),
            SettingsActionRow(
              title: l10n.fillPolicyCustomGroupTitle,
              subtitle: customs.isEmpty ? l10n.fillPolicyEmptyCustom : null,
              actions: [addButton],
            ),
            for (final policy in customs)
              _buildCustomPolicyRow(
                context,
                policy,
                l10n,
                ui,
                showAutoType: showAutoType,
              ),
            if (builtins.isNotEmpty) ...[
              KListAction(
                key: const Key('fill-policies-builtin-toggle'),
                label:
                    '${l10n.fillPolicyBuiltinGroupTitle}, ${l10n.fillPolicyBuiltinCount(builtins.length)}',
                cornerRadius: 0,
                minHeight: ui.metrics.settingsRow,
                onPressed: () => setState(() => _showBuiltins = !_showBuiltins),
                child: Padding(
                  padding: ui.settingsRowPadding,
                  child: Row(
                    spacing: KSpace.sm,
                    children: [
                      Expanded(
                        child: Text(
                          l10n.fillPolicyBuiltinGroupTitle,
                          style: ui.style(ui.settingsRowTitle),
                        ),
                      ),
                      Text(
                        l10n.fillPolicyBuiltinCount(builtins.length),
                        style: ui.style(
                          ui.type.caption,
                          color: ui.colors.onSurfaceVariant,
                        ),
                      ),
                      GlyphIcon(
                        _showBuiltins ? Glyph.chevron : Glyph.chevronRight,
                        size: ui.metrics.buttonIcon,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showBuiltins)
                for (final policy in builtins)
                  _buildBuiltinPolicyRow(
                    context,
                    policy,
                    l10n,
                    ui,
                    showAutoType: showAutoType,
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<bool?> showFillPolicyEditorDialog(
  BuildContext context, {
  FillPolicyView? existing,
  FillPolicyView? template,
  FillPolicyImpactView? impact,
  required bool showAutoTypeControls,
  required Future<FillPolicyImpactView> Function(SaveFillPolicyInput input)
  onSubmit,
}) {
  final l10n = context.l10n;
  final initialName = existing?.name ?? '';
  final seed = existing ?? template;
  return Navigator.of(context).push(
    confirmationRoute<bool>(
      context,
      cancelled: false,
      barrierDismissible: true,
      barrierLabel: l10n.commonCancel,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (_) => _FillPolicyEditorDialog(
        existing: existing,
        initialName: initialName,
        initialUrlMode: seed?.urlMatchMode ?? UrlMatchModeView.domain,
        initialAutoTypeEnabled: seed?.autotypeEnabled ?? true,
        initialSequence: seed?.autotypeSequence ?? '',
        impact: impact,
        showAutoTypeControls: showAutoTypeControls,
        onSubmit: onSubmit,
      ),
    ),
  );
}

class _FillPolicyEditorDialog extends StatefulWidget {
  const _FillPolicyEditorDialog({
    required this.existing,
    required this.initialName,
    required this.initialUrlMode,
    required this.initialAutoTypeEnabled,
    required this.initialSequence,
    required this.impact,
    required this.showAutoTypeControls,
    required this.onSubmit,
  });

  final FillPolicyView? existing;
  final String initialName;
  final UrlMatchModeView initialUrlMode;
  final bool initialAutoTypeEnabled;
  final String initialSequence;
  final FillPolicyImpactView? impact;
  final bool showAutoTypeControls;
  final Future<FillPolicyImpactView> Function(SaveFillPolicyInput input)
  onSubmit;

  @override
  State<_FillPolicyEditorDialog> createState() =>
      _FillPolicyEditorDialogState();
}

class _FillPolicyEditorDialogState extends State<_FillPolicyEditorDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  late final TextEditingController _sequence = TextEditingController(
    text: widget.initialSequence,
  );
  late bool _autotypeEnabled = widget.initialAutoTypeEnabled;
  late UrlMatchModeView _urlMode = widget.initialUrlMode;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(_onInputChanged);
    _sequence.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.removeListener(_onInputChanged);
    _sequence.removeListener(_onInputChanged);
    _name.dispose();
    _sequence.dispose();
    super.dispose();
  }

  bool get _canSubmit {
    if (_saving) return false;
    final trimmedName = _name.text.trim();
    if (trimmedName.isEmpty) return false;
    final existing = widget.existing;
    if (existing == null) return true;
    return trimmedName != existing.name.trim() ||
        _urlMode != existing.urlMatchMode ||
        _autotypeEnabled != existing.autotypeEnabled ||
        _sequence.text.trim() != existing.autotypeSequence.trim();
  }

  void _insertToken(String token) {
    final value = _sequence.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, token);
    _sequence.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        SaveFillPolicyInput(
          id: widget.existing?.id,
          name: _name.text,
          autotypeEnabled: _autotypeEnabled,
          autotypeSequence: _sequence.text,
          urlMatchMode: _urlMode,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on DraftSaveIssueView catch (issue) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = draftSaveIssueText(issue, l10n: context.l10n);
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = context.l10n.draftSaveIssueWriteFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final impact = widget.impact;
    final impactTarget = widget.existing != null && impact != null
        ? fillPolicyImpactTarget(impact, l10n)
        : null;

    return PopScope<bool>(
      canPop: !_saving,
      child: KDialogShell(
        key: const Key('fill-policy-editor-dialog'),
        title: widget.existing == null
            ? l10n.fillPolicyCreateTitle
            : l10n.fillPolicyEditTitle,
        compact: compact,
        showClose: false,
        maxWidth: KLayout.dialogMax,
        onClose: _saving ? null : () => Navigator.of(context).pop(false),
        footer: Padding(
          padding: const EdgeInsets.only(top: KSpace.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: KSpace.sm,
            children: [
              KButton(
                l10n.commonCancel,
                key: const Key('fill-policy-editor-cancel'),
                kind: KButtonKind.secondary,
                capsule: true,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
              KButton(
                l10n.commonSave,
                key: const Key('fill-policy-editor-save'),
                kind: KButtonKind.primary,
                capsule: true,
                busy: _saving,
                onPressed: _canSubmit ? () => unawaited(_submit()) : null,
              ),
            ],
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.md,
            children: [
              if (impactTarget != null)
                KNotice(
                  key: const Key('fill-policy-impact-notice'),
                  tone: KNoticeTone.warning,
                  body: l10n.fillPolicyImpactNotice(impactTarget),
                ),
              if (_error case final err?)
                KNotice(
                  key: const Key('fill-policy-editor-error'),
                  tone: KNoticeTone.error,
                  body: err,
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.xs,
                children: [
                  Text(
                    l10n.fillPolicyNameLabel,
                    style: ui.style(
                      ui.type.fieldLabel,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                  KInputSurface(
                    key: const Key('fill-policy-name-input'),
                    controller: _name,
                    enabled: !_saving,
                    hint: l10n.fillPolicyNameHint,
                    semanticLabel: l10n.fillPolicyNameLabel,
                  ),
                ],
              ),
              KSheetGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.md,
                      vertical: KSpace.sm,
                    ),
                    child: Row(
                      spacing: KSpace.sm,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                l10n.fillPolicyUrlModeLabel,
                                style: ui.style(ui.type.rowTitle),
                              ),
                              Text(
                                urlMatchModeHint(_urlMode, l10n),
                                style: ui.style(
                                  ui.type.caption,
                                  color: ui.colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FillPolicyUrlModePicker(
                          buttonKey: const Key('fill-policy-url-mode-button'),
                          value: _urlMode,
                          allowInherit: false,
                          enabled: !_saving,
                          onChanged: (mode) {
                            if (mode != null) setState(() => _urlMode = mode);
                          },
                        ),
                      ],
                    ),
                  ),
                  if (widget.showAutoTypeControls) ...[
                    KSwitchRow(
                      key: const Key('fill-policy-autotype-enabled'),
                      fill: Colors.transparent,
                      compact: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.md,
                        vertical: KSpace.sm,
                      ),
                      title: l10n.fillPolicyAutoTypeToggle,
                      value: _autotypeEnabled,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _autotypeEnabled = v),
                    ),
                    if (_autotypeEnabled)
                      Padding(
                        padding: const EdgeInsets.all(KSpace.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: KSpace.sm,
                          children: [
                            Text(
                              l10n.fillPolicySequenceLabel,
                              style: ui.style(
                                ui.type.fieldLabel,
                                color: ui.colors.onSurfaceVariant,
                              ),
                            ),
                            KInputSurface(
                              key: const Key('fill-policy-sequence-input'),
                              controller: _sequence,
                              enabled: !_saving,
                              hint: kDefaultAutoTypeSequenceHint,
                              semanticLabel: l10n.fillPolicySequenceLabel,
                              trailing: _sequence.text.isNotEmpty && !_saving
                                  ? KIconAction(
                                      key: const Key(
                                        'fill-policy-sequence-clear',
                                      ),
                                      glyph: Glyph.close,
                                      style: KIconActionStyle.compact,
                                      label: l10n.autotypeClearSequenceAction,
                                      onPressed: () => _sequence.clear(),
                                    )
                                  : null,
                            ),
                            AutoTypeTokenChips.standard(
                              l10n: l10n,
                              tokens: kStandardAutoTypePlaceholders,
                              keyPrefix: 'fill-policy-chip',
                              enabled: !_saving,
                              onInsert: _insertToken,
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool?> showDeleteFillPolicyDialog(
  BuildContext context, {
  required FillPolicyView policy,
  required FillPolicyImpactView impact,
  required Future<FillPolicyImpactView> Function() onConfirm,
}) => Navigator.of(context).push(
  confirmationRoute<bool>(
    context,
    cancelled: false,
    barrierDismissible: true,
    barrierLabel: context.l10n.commonCancel,
    sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
    builder: (_) => _DeleteFillPolicyDialog(
      policy: policy,
      impact: impact,
      onConfirm: onConfirm,
    ),
  ),
);

class _DeleteFillPolicyDialog extends StatefulWidget {
  const _DeleteFillPolicyDialog({
    required this.policy,
    required this.impact,
    required this.onConfirm,
  });

  final FillPolicyView policy;
  final FillPolicyImpactView impact;
  final Future<FillPolicyImpactView> Function() onConfirm;

  @override
  State<_DeleteFillPolicyDialog> createState() =>
      _DeleteFillPolicyDialogState();
}

class _DeleteFillPolicyDialogState extends State<_DeleteFillPolicyDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.of(context).pop(true);
    } on DraftSaveIssueView catch (issue) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = draftSaveIssueText(issue, l10n: context.l10n);
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.l10n.draftSaveIssueWriteFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final target = fillPolicyImpactTarget(widget.impact, l10n);
    return PopScope<bool>(
      canPop: !_busy,
      child: KConfirmation(
        key: const Key('fill-policy-delete-dialog'),
        title: l10n.fillPolicyDeleteNamedTitle(
          fillPolicyDisplayName(widget.policy, l10n),
        ),
        detail: target != null
            ? l10n.fillPolicyDeleteBodyBound(target)
            : l10n.fillPolicyDeleteBodyUnused,
        action: l10n.fillPolicyDeleteAction,
        actionKey: const Key('fill-policy-delete-confirm'),
        danger: true,
        busy: _busy,
        error: _error,
        onCancel: () => Navigator.of(context).pop(false),
        onAction: () => unawaited(_confirm()),
      ),
    );
  }
}

Future<bool?> showGroupFillPolicyDialog(
  BuildContext context, {
  required String session,
  required String groupId,
  required bool showAutoTypeControls,
  GroupFillPolicyView? initialView,
  List<FillPolicyView>? initialPolicies,
  Future<FillPolicyImpactView> Function(
    PolicyAssignmentView assignment,
    bool resetOverridden,
  )?
  onSave,
}) {
  final view =
      initialView ?? groupFillPolicy(session: session, groupId: groupId);
  final policies = initialPolicies ?? safeReadFillPolicies(session);
  return Navigator.of(context).push(
    confirmationRoute<bool>(
      context,
      cancelled: false,
      barrierDismissible: true,
      barrierLabel: context.l10n.commonCancel,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (_) => GroupFillPolicyDialog(
        view: view,
        policies: policies,
        showAutoTypeControls: showAutoTypeControls,
        onSave:
            onSave ??
            (assignment, resetOverridden) => setGroupFillPolicy(
              session: session,
              groupId: groupId,
              assignment: assignment,
              resetOverriddenEntries: resetOverridden,
            ),
      ),
    ),
  );
}

class GroupFillPolicyDialog extends StatefulWidget {
  const GroupFillPolicyDialog({
    super.key,
    required this.view,
    required this.policies,
    required this.showAutoTypeControls,
    required this.onSave,
  });

  final GroupFillPolicyView view;
  final List<FillPolicyView> policies;
  final bool showAutoTypeControls;
  final Future<FillPolicyImpactView> Function(
    PolicyAssignmentView assignment,
    bool resetOverridden,
  )
  onSave;

  @override
  State<GroupFillPolicyDialog> createState() => _GroupFillPolicyDialogState();
}

enum _GroupSelectionMode { inherit, policy, custom }

class _GroupFillPolicyDialogState extends State<GroupFillPolicyDialog> {
  late _GroupSelectionMode _mode;
  String? _policyId;
  bool? _autotypeEnabled;
  late final TextEditingController _sequence;
  UrlMatchModeView? _urlMode;
  bool _resetOverridden = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    switch (widget.view.assignment) {
      case PolicyAssignmentView_Inherit():
        _mode = _GroupSelectionMode.inherit;
        _sequence = TextEditingController();
      case PolicyAssignmentView_Policy(:final policyId):
        _mode = _GroupSelectionMode.policy;
        _policyId = policyId;
        _sequence = TextEditingController();
      case PolicyAssignmentView_Custom(
        :final autotypeEnabled,
        :final autotypeSequence,
        :final urlMatchMode,
      ):
        _mode = _GroupSelectionMode.custom;
        _autotypeEnabled = autotypeEnabled;
        _urlMode = urlMatchMode;
        _sequence = TextEditingController(text: autotypeSequence ?? '');
    }
    _sequence.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sequence.removeListener(_onInputChanged);
    _sequence.dispose();
    super.dispose();
  }

  FillPolicyView? get _selectedPolicy {
    final id = _policyId;
    if (id == null) return null;
    for (final policy in widget.policies) {
      if (policy.id == id) return policy;
    }
    return null;
  }

  bool get _isDirty {
    if (_resetOverridden) return true;
    return switch (widget.view.assignment) {
      PolicyAssignmentView_Inherit() => _mode != _GroupSelectionMode.inherit,
      PolicyAssignmentView_Policy(:final policyId) =>
        _mode != _GroupSelectionMode.policy || _policyId != policyId,
      PolicyAssignmentView_Custom(
        :final autotypeEnabled,
        :final autotypeSequence,
        :final urlMatchMode,
      ) =>
        _mode != _GroupSelectionMode.custom ||
            _autotypeEnabled != autotypeEnabled ||
            _urlMode != urlMatchMode ||
            _sequence.text.trim() != (autotypeSequence ?? '').trim(),
    };
  }

  bool get _hasParentPolicy => widget.view.inherited.sourceGroupName != null;

  String _inheritLabel(AppLocalizations l10n) => _hasParentPolicy
      ? l10n.fillPolicyInheritParent
      : l10n.fillPolicyFollowDefault;

  String _selectionLabel(AppLocalizations l10n) => switch (_mode) {
    _GroupSelectionMode.inherit => _inheritLabel(l10n),
    _GroupSelectionMode.policy => fillPolicyDisplayNameById(
      _policyId ?? '',
      widget.policies,
      l10n,
    ),
    _GroupSelectionMode.custom => l10n.fillPolicyCustomOption,
  };

  void _insertToken(String token) {
    final value = _sequence.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final nextText = text.replaceRange(start, end, token);
    _sequence.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  PolicyAssignmentView _buildAssignment() => switch (_mode) {
    _GroupSelectionMode.inherit => const PolicyAssignmentView.inherit(),
    _GroupSelectionMode.policy => PolicyAssignmentView.policy(
      policyId: _policyId!,
    ),
    _GroupSelectionMode.custom => PolicyAssignmentView.custom(
      autotypeEnabled: _autotypeEnabled,
      autotypeSequence: _sequence.text.trim().isEmpty ? null : _sequence.text,
      urlMatchMode: _urlMode,
    ),
  };

  Future<void> _save() async {
    if (_saving || !_isDirty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_buildAssignment(), _resetOverridden);
      if (mounted) Navigator.of(context).pop(true);
    } on DraftSaveIssueView catch (issue) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = draftSaveIssueText(issue, l10n: context.l10n);
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = context.l10n.draftSaveIssueWriteFailed;
        });
      }
    }
  }

  Widget? _buildPreviewRow(AppLocalizations l10n, KUi ui) {
    if (_mode == _GroupSelectionMode.inherit) {
      final inherited = widget.view.inherited;
      final label = inherited.sourceGroupName != null
          ? l10n.fillPolicyInheritFromGroupLabel(inherited.sourceGroupName!)
          : l10n.fillPolicyPolicyPreviewLabel;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.xs,
          children: [
            Text(
              label,
              style: ui.style(
                ui.type.fieldLabel,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
            FillPolicyRuleSummary(
              urlMatchMode: inherited.effectiveUrlMatchMode,
              autotypeEnabled: inherited.effectiveAutotypeEnabled,
              autotypeSequence: inherited.effectiveSequence,
              showAutoType: widget.showAutoTypeControls,
            ),
          ],
        ),
      );
    }
    if (_mode == _GroupSelectionMode.policy) {
      final policy = _selectedPolicy;
      if (policy == null) return null;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.xs,
          children: [
            Text(
              l10n.fillPolicyPolicyPreviewLabel,
              style: ui.style(
                ui.type.fieldLabel,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
            FillPolicyRuleSummary(
              urlMatchMode: policy.urlMatchMode,
              autotypeEnabled: policy.autotypeEnabled,
              autotypeSequence: policy.autotypeSequence,
              showAutoType: widget.showAutoTypeControls,
            ),
          ],
        ),
      );
    }
    return null;
  }

  Widget? _buildScopeSection(
    AppLocalizations l10n,
    KUi ui, {
    required int inheriting,
    required int overridden,
  }) {
    if (inheriting == 0 && overridden == 0) return null;
    if (overridden > 0) {
      final scopeText = inheriting > 0
          ? l10n.fillPolicyGroupScopeNote(inheriting, overridden)
          : l10n.fillPolicyGroupScopeOverriddenOnly(overridden);
      return KSheetGroup(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.sm,
            ),
            child: Text(
              scopeText,
              style: ui.style(
                ui.type.caption,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
          ),
          KSwitchRow(
            key: const Key('group-fill-policy-reset-overridden'),
            fill: Colors.transparent,
            compact: true,
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.sm,
            ),
            title: l10n.fillPolicyResetOverriddenTitle(overridden),
            value: _resetOverridden,
            onChanged: _saving
                ? null
                : (v) => setState(() => _resetOverridden = v),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.xs),
      child: Text(
        l10n.fillPolicyGroupScopeInheritingOnly(inheriting),
        style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final overridden = widget.view.overriddenEntries.toInt();
    final inheriting = widget.view.inheritingEntries.toInt();
    final previewRow = _buildPreviewRow(l10n, ui);
    final scopeSection = _buildScopeSection(
      l10n,
      ui,
      inheriting: inheriting,
      overridden: overridden,
    );

    return PopScope<bool>(
      canPop: !_saving,
      child: KDialogShell(
        key: const Key('group-fill-policy-dialog'),
        title: l10n.fillPolicyGroupDialogTitle,
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.xs,
            children: [
              GlyphIcon(
                Glyph.folder,
                size: KIconSize.sm,
                color: ui.colors.onSurfaceVariant,
              ),
              Flexible(
                child: Text(
                  widget.view.groupName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(
                    ui.type.caption,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        compact: compact,
        showClose: false,
        maxWidth: KLayout.dialogMax,
        onClose: _saving ? null : () => Navigator.of(context).pop(false),
        footer: Padding(
          padding: const EdgeInsets.only(top: KSpace.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: KSpace.sm,
            children: [
              KButton(
                l10n.commonCancel,
                key: const Key('group-fill-policy-cancel'),
                kind: KButtonKind.secondary,
                capsule: true,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
              KButton(
                l10n.commonSave,
                key: const Key('group-fill-policy-save'),
                kind: KButtonKind.primary,
                capsule: true,
                busy: _saving,
                onPressed: _saving || !_isDirty
                    ? null
                    : () => unawaited(_save()),
              ),
            ],
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.md,
            children: [
              if (_error case final err?)
                KNotice(tone: KNoticeTone.error, body: err),
              KSheetGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.md,
                      vertical: KSpace.sm,
                    ),
                    child: Row(
                      spacing: KSpace.sm,
                      children: [
                        Expanded(
                          child: Text(
                            l10n.fillPolicyGroupAssignmentLabel,
                            style: ui.style(ui.type.rowTitle),
                          ),
                        ),
                        KMenuAnchor(
                          alignEnd: true,
                          adaptiveSheet: true,
                          sheetTitle: l10n.fillPolicyGroupAssignmentLabel,
                          menuChildren: buildFillPolicyMenuItems(
                            context: context,
                            policies: widget.policies,
                            showAutoType: widget.showAutoTypeControls,
                            inheritLabel: _inheritLabel(l10n),
                            inheritKey: const Key(
                              'group-fill-policy-option-inherit',
                            ),
                            inheritSelected:
                                _mode == _GroupSelectionMode.inherit,
                            onSelectInherit: () => setState(
                              () => _mode = _GroupSelectionMode.inherit,
                            ),
                            policyKeyPrefix: (id) =>
                                'group-fill-policy-option-$id',
                            isPolicySelected: (policy) =>
                                _mode == _GroupSelectionMode.policy &&
                                _policyId == policy.id,
                            onSelectPolicy: (policy) => setState(() {
                              _mode = _GroupSelectionMode.policy;
                              _policyId = policy.id;
                            }),
                            customKey: const Key(
                              'group-fill-policy-option-custom',
                            ),
                            customSelected: _mode == _GroupSelectionMode.custom,
                            onSelectCustom: () => setState(
                              () => _mode = _GroupSelectionMode.custom,
                            ),
                          ),
                          builder: (_, menu) => KButton(
                            _selectionLabel(l10n),
                            key: const Key('group-fill-policy-picker'),
                            kind: KButtonKind.secondary,
                            layout: KButtonLayout.compact,
                            capsule: true,
                            trailingGlyph: Glyph.chevron,
                            onPressed: _saving ? null : menu.open,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ?previewRow,
                  if (_mode == _GroupSelectionMode.custom) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.md,
                        vertical: KSpace.sm,
                      ),
                      child: Row(
                        spacing: KSpace.sm,
                        children: [
                          Expanded(
                            child: Text(
                              l10n.fillPolicyUrlModeLabel,
                              style: ui.style(ui.type.rowTitle),
                            ),
                          ),
                          FillPolicyUrlModePicker(
                            buttonKey: const Key('group-fill-policy-url-mode'),
                            value: _urlMode,
                            allowInherit: true,
                            enabled: !_saving,
                            onChanged: (mode) =>
                                setState(() => _urlMode = mode),
                          ),
                        ],
                      ),
                    ),
                    if (widget.showAutoTypeControls) ...[
                      KSwitchRow(
                        key: const Key('group-fill-policy-autotype-enabled'),
                        fill: Colors.transparent,
                        compact: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: KSpace.md,
                          vertical: KSpace.sm,
                        ),
                        title: l10n.fillPolicyAutoTypeToggle,
                        value: _autotypeEnabled ?? true,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _autotypeEnabled = v),
                      ),
                      if (_autotypeEnabled ?? true)
                        Padding(
                          padding: const EdgeInsets.all(KSpace.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: KSpace.sm,
                            children: [
                              Text(
                                l10n.fillPolicySequenceLabel,
                                style: ui.style(
                                  ui.type.fieldLabel,
                                  color: ui.colors.onSurfaceVariant,
                                ),
                              ),
                              KInputSurface(
                                key: const Key(
                                  'group-fill-policy-sequence-input',
                                ),
                                controller: _sequence,
                                enabled: !_saving,
                                hint: kDefaultAutoTypeSequenceHint,
                                semanticLabel: l10n.fillPolicySequenceLabel,
                                trailing: _sequence.text.isNotEmpty && !_saving
                                    ? KIconAction(
                                        key: const Key(
                                          'group-fill-policy-sequence-clear',
                                        ),
                                        glyph: Glyph.close,
                                        style: KIconActionStyle.compact,
                                        label: l10n.autotypeClearSequenceAction,
                                        onPressed: () => _sequence.clear(),
                                      )
                                    : null,
                              ),
                              AutoTypeTokenChips.standard(
                                l10n: l10n,
                                tokens: kStandardAutoTypePlaceholders,
                                keyPrefix: 'group-fill-policy-chip',
                                enabled: !_saving,
                                onInsert: _insertToken,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ],
              ),
              ?scopeSection,
            ],
          ),
        ),
      ),
    );
  }
}
