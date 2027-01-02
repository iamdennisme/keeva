import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'workspace_navigation_items.dart' show kSidebarIndentCap;

class DraftTagPicker extends StatefulWidget {
  const DraftTagPicker({
    super.key,
    required this.initial,
    required this.available,
    required this.compact,
    required this.onClose,
    required this.onSelect,
  });

  final List<String> initial, available;
  final bool compact;
  final VoidCallback onClose;
  final ({List<String>? tags, String? error}) Function(List<String>) onSelect;

  @override
  State<DraftTagPicker> createState() => _DraftTagPickerState();
}

class _DraftTagPickerState extends State<DraftTagPicker> {
  late var _selected = widget.initial;
  final _tag = TextEditingController();
  final _createFocus = FocusNode();
  final _inputFocus = FocusNode();
  bool _creating = false;
  String? _error;

  void _select(List<String> tags) {
    final result = widget.onSelect(tags);
    setState(() {
      _error = result.error;
      if (result.tags case final accepted?) _selected = accepted;
    });
  }

  void _add() {
    if (_tag.text.trim().isEmpty) return;
    _select([..._selected, _tag.text]);
    if (_error == null) {
      _tag.clear();
      setState(() => _creating = false);
      _createFocus.requestFocus();
    }
  }

  void _cancelCreate() {
    _tag.clear();
    setState(() {
      _creating = false;
      _error = null;
    });
    _createFocus.requestFocus();
  }

  void _done() {
    if (_creating && _tag.text.trim().isNotEmpty) {
      _add();
      if (_error != null) return;
    }
    widget.onClose();
  }

  @override
  void dispose() {
    _createFocus.dispose();
    _inputFocus.dispose();
    _tag.dispose();
    super.dispose();
  }

  void _startCreate() {
    setState(() => _creating = true);
    _inputFocus.requestFocus();
  }

  Widget _buildCreateRow(AppLocalizations l, KUi ui) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        spacing: KSpace.sm,
        children: [
          Expanded(
            child: KInputSurface(
              controller: _tag,
              focusNode: _inputFocus,
              error: _error != null,
              hint: l.draftNewTag,
              semanticLabel: l.draftNewTag,
              onSubmitted: (_) => _add(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              trailing: KIconAction(
                key: const Key('draft-tag-create-cancel'),
                label: l.commonCancel,
                glyph: Glyph.close,
                onPressed: _cancelCreate,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _tag,
            builder: (context, value, _) => KButton(
              l.commonAdd,
              capsule: true,
              kind: KButtonKind.primary,
              onPressed: value.text.trim().isEmpty ? null : _add,
            ),
          ),
        ],
      ),
      if (_error case final message?)
        Padding(
          padding: const EdgeInsets.only(top: KSpace.xs),
          child: Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: ui.style(ui.type.caption, color: ui.colors.error),
            ),
          ),
        ),
    ],
  );

  Widget _buildTagChoice(String tag) => KCheckChoice(
    label: tag,
    key: Key('draft-tag-$tag'),
    cardRow: true,
    trailing: true,
    value: _selected.contains(tag),
    onChanged: (selected) => _select(
      selected
          ? [..._selected, tag]
          : _selected.where((other) => other != tag).toList(),
    ),
  );

  Widget _buildOptionSliver(List<String> options) => widget.compact
      ? SliverToBoxAdapter(
          child: KSheetGroup(
            children: [for (final tag in options) _buildTagChoice(tag)],
          ),
        )
      : SliverList.builder(
          itemCount: options.length * 2 - 1,
          itemBuilder: (context, index) {
            if (index.isOdd) return const SizedBox(height: KSpace.sm);
            return _buildTagChoice(options[index ~/ 2]);
          },
        );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final options = {...widget.available, ..._selected}.toList(growable: false);
    final Widget? trailing = options.isNotEmpty && !_creating
        ? KButton(
            l.draftNewTag,
            key: const Key('draft-tag-create'),
            glyph: Glyph.plus,
            kind: KButtonKind.tonal,
            capsule: true,
            layout: KButtonLayout.compact,
            focusNode: _createFocus,
            onPressed: _startCreate,
          )
        : null;
    final Widget body = options.isEmpty && !_creating
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: KSpace.xl),
            child: KEmptyState(
              icon: IdentityGlyphIcon(
                IdentityGlyph.tag,
                size: KIconSize.lg,
                color: ui.colors.onTealC,
              ),
              iconFill: ui.colors.tealC,
              title: l.draftEmptyTagsHint,
              action: KButton(
                l.draftNewTag,
                key: const Key('draft-tag-create'),
                glyph: Glyph.plus,
                kind: KButtonKind.tonal,
                capsule: true,
                focusNode: _createFocus,
                onPressed: _startCreate,
              ),
            ),
          )
        : CustomScrollView(
            primary: false,
            shrinkWrap: options.length <= 12,
            slivers: [
              if (_creating) ...[
                SliverToBoxAdapter(child: _buildCreateRow(l, ui)),
                if (options.isNotEmpty)
                  const SliverToBoxAdapter(child: SizedBox(height: KSpace.sm)),
              ],
              if (options.isNotEmpty) _buildOptionSliver(options),
            ],
          );
    return KDialogShell(
      title: l.commonTags,
      showClose: true,
      focusClose: true,
      compact: widget.compact,
      scrollable: false,
      maxHeight: KReadMedia.historyHeight,
      bodyPadding: widget.compact
          ? const EdgeInsets.fromLTRB(
              KSpace.lg,
              KSpace.md,
              KSpace.lg,
              KSpace.lg,
            )
          : null,
      onClose: _done,
      trailing: trailing,
      footer: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: KButton(
          l.commonDone,
          key: const Key('draft-tag-done'),
          kind: KButtonKind.primary,
          capsule: true,
          onPressed: _done,
        ),
      ),
      child: body,
    );
  }
}

class DraftGroupMenu extends StatefulWidget {
  const DraftGroupMenu({
    super.key,
    required this.session,
    required this.groupId,
    required this.currentGroupLabel,
    required this.focusNode,
    required this.enabled,
    required this.onSelect,
  });

  final String session;
  final String groupId;
  final String currentGroupLabel;
  final FocusNode focusNode;
  final bool enabled;
  final void Function(String id, String name) onSelect;

  @override
  State<DraftGroupMenu> createState() => _DraftGroupMenuState();
}

class _DraftGroupMenuState extends State<DraftGroupMenu> {
  List<DraftGroupView> _groups = const [];

  @override
  void initState() {
    super.initState();
    _refreshGroups();
  }

  @override
  void didUpdateWidget(covariant DraftGroupMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) _refreshGroups();
  }

  bool _refreshGroups({bool showErrors = false}) {
    try {
      final groups = workspaceDraftGroups(session: widget.session);
      if (mounted && showErrors) {
        setState(() => _groups = groups);
      } else {
        _groups = groups;
      }
      return true;
    } on OpenErrorView catch (error) {
      if (showErrors && mounted) {
        showToast(
          context,
          errorText(error, l10n: context.l10n),
          tone: KToastTone.error,
        );
      }
      return false;
    }
  }

  String _labelFor(AppLocalizations l, DraftGroupView group) {
    final trimmed = group.name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return group.isRoot ? l.commonVaultRoot : l.commonUnnamedGroup;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final options = <String, String>{};
    final byId = <String, DraftGroupView>{};
    for (final group in _groups) {
      options[group.id] = _labelFor(l, group);
      byId[group.id] = group;
    }
    return KOptionMenu<String>(
      focusNode: widget.focusNode,
      value: widget.groupId,
      options: options,
      openOnArrow: widget.enabled,
      maxHeight: KReadMedia.historyHeight,
      sheetTitle: l.draftGroupSectionTitle,
      optionKey: (id) => Key('draft-group-$id'),
      optionIndent: (id) =>
          (byId[id]?.depth.clamp(0, kSidebarIndentCap) ?? 0) * KSpace.md,
      optionLeading: (id) {
        final group = byId[id];
        final selected = id == widget.groupId;
        final color = selected
            ? ui.colors.onPrimaryContainer
            : ui.colors.onSurfaceVariant;
        return IdentityGlyphIcon(
          group?.isRoot == true ? IdentityGlyph.vault : IdentityGlyph.folder,
          color: color,
        );
      },
      onChanged: (id) {
        if (widget.enabled) {
          widget.onSelect(id, options[id] ?? widget.currentGroupLabel);
        }
      },
      builder: (context, menu, fieldFocus) => KSelectionTrigger(
        key: const Key('workspace-draft-group'),
        style: KSelectionTriggerStyle.inline,
        inlineGlyph: Glyph.folder,
        focusNode: fieldFocus,
        open: menu.isOpen,
        label: widget.currentGroupLabel,
        semanticLabel: l.draftGroupA11y(widget.currentGroupLabel),
        onPressed: !widget.enabled
            ? null
            : () {
                if (menu.isOpen) {
                  menu.close();
                  return;
                }
                if (_refreshGroups(showErrors: true)) {
                  menu.open();
                }
              },
      ),
    );
  }
}
