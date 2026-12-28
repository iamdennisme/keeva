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

  Widget _buildOptionSliver(List<String> options) => SliverList.builder(
    itemCount: options.length * 2 - 1,
    itemBuilder: (context, index) {
      if (index.isOdd) return const SizedBox(height: KSpace.xs);
      final tag = options[index ~/ 2];
      return KCheckChoice(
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
    },
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final options = {...widget.available, ..._selected}.toList(growable: false);
    final Widget? trailing = options.isNotEmpty && !_creating
        ? KIconAction(
            key: const Key('draft-tag-create'),
            label: l.draftNewTag,
            glyph: Glyph.plus,
            style: KIconActionStyle.frostedClose,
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
      onClose: _done,
      trailing: trailing,
      child: body,
    );
  }
}

class DraftGroupPicker extends StatefulWidget {
  const DraftGroupPicker({
    super.key,
    required this.session,
    required this.groupId,
    required this.compact,
    required this.onClose,
    required this.onSelect,
  });

  final String session;
  final String groupId;
  final bool compact;
  final VoidCallback onClose;
  final void Function(String id, String name) onSelect;

  @override
  State<DraftGroupPicker> createState() => _DraftGroupPickerState();
}

class _DraftGroupPickerState extends State<DraftGroupPicker> {
  List<DraftGroupView>? _groups;
  OpenErrorView? _error;
  late String _selectedId = widget.groupId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    try {
      _groups = workspaceDraftGroups(session: widget.session);
      _error = null;
    } on OpenErrorView catch (error) {
      _groups = null;
      _error = error;
    }
  }

  String _labelFor(AppLocalizations l, DraftGroupView group) {
    final trimmed = group.name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return group.isRoot ? l.commonVaultRoot : l.commonUnnamedGroup;
  }

  DraftGroupView? get _selectedGroup {
    final groups = _groups;
    if (groups == null) return null;
    for (final group in groups) {
      if (group.id == _selectedId) return group;
    }
    return null;
  }

  Widget _buildFooter(AppLocalizations l, KButton select) => Wrap(
    alignment: WrapAlignment.end,
    spacing: KSpace.sm,
    runSpacing: KSpace.sm,
    children: [
      KButton(l.commonCancel, capsule: true, onPressed: widget.onClose),
      select,
    ],
  );

  Widget _buildGroupRow(
    AppLocalizations l,
    KUi ui,
    DraftGroupView group, {
    required bool compact,
  }) {
    final selected = group.id == _selectedId;
    final label = _labelFor(l, group);
    final indent = group.depth.clamp(0, kSidebarIndentCap) * KSpace.md;
    if (compact) {
      final c = ui.colors;
      return KListAction(
        key: Key('draft-group-${group.id}'),
        label: label,
        selected: selected,
        cornerRadius: 0,
        minHeight: KControlShared.sheetOptionHeight,
        onPressed: () => widget.onSelect(group.id, label),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            KSpace.md + indent,
            KSpace.sm,
            KSpace.md,
            KSpace.sm,
          ),
          child: Row(
            spacing: KSpace.sm,
            children: [
              IdentityGlyphIcon(
                IdentityGlyph.folder,
                size: ui.metrics.buttonIcon,
                color: selected ? c.onPrimaryContainer : c.primary,
              ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.style(
                    ui.type.control,
                    color: selected ? c.onPrimaryContainer : c.onSurface,
                  ),
                ),
              ),
              if (selected)
                SizedBox.square(
                  dimension: KControlShared.previewCheck,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.primary,
                    ),
                    child: Center(
                      child: KCheckGlyph(
                        size: KIconSize.sm,
                        color: c.onPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: KMenuRow(
        key: Key('draft-group-${group.id}'),
        label: label,
        selected: selected,
        settingsRow: true,
        leading: IdentityGlyphIcon(
          IdentityGlyph.folder,
          color: selected ? ui.colors.onPrimaryContainer : ui.colors.primary,
        ),
        onPressed: () => setState(() => _selectedId = group.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final groups = _groups;
    final selected = _selectedGroup;
    final select = KButton(
      l.draftSelectGroup,
      capsule: true,
      kind: KButtonKind.primary,
      onPressed: selected == null
          ? null
          : () => widget.onSelect(selected.id, _labelFor(l, selected)),
    );
    return KDialogShell(
      title: l.draftGroupSectionTitle,
      showClose: !widget.compact,
      focusClose: !widget.compact,
      compact: widget.compact,
      scrollable: groups == null || widget.compact,
      maxHeight: KReadMedia.historyHeight,
      onClose: widget.onClose,
      bodyPadding: widget.compact
          ? const EdgeInsets.fromLTRB(
              KSpace.lg,
              KSpace.md,
              KSpace.lg,
              KSpace.lg,
            )
          : null,
      footer: widget.compact ? null : _buildFooter(l, select),
      child: groups == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.xs,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error == null
                        ? l.draftLoadGroupsFailed
                        : errorText(_error!, l10n: l),
                    style: ui.style(ui.type.caption, color: ui.colors.error),
                  ),
                ),
                KButton(l.commonRetry, onPressed: () => setState(_load)),
              ],
            )
          : widget.compact
          ? KSheetGroup(
              children: [
                for (final group in groups)
                  _buildGroupRow(l, ui, group, compact: true),
              ],
            )
          : ListView.separated(
              padding: EdgeInsets.zero,
              primary: false,
              shrinkWrap: groups.length <= 12,
              itemCount: groups.length,
              separatorBuilder: (_, _) => const SizedBox(height: KSpace.xs),
              itemBuilder: (context, index) =>
                  _buildGroupRow(l, ui, groups[index], compact: false),
            ),
    );
  }
}
