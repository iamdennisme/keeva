import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/ui.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'shared/entry_visuals.dart';
import 'workspace_reader_reveals.dart';
import 'workspace_text_layout.dart';

/// Shows field values supplied by Rust in Core's canonical order. Both current
/// and historical details share the same expiration and presentation paths.
class ReaderFieldList extends StatefulWidget {
  const ReaderFieldList({
    super.key,
    required this.fields,
    required this.onReveal,
    required this.onCopy,
    this.onWebsite,
    this.safeNote = false,
    this.hideRevealed = false,
    this.includeTitle = false,
    this.heading,
    this.clock,
    this.identity,
  });

  final List<FieldViewDto> fields;
  final Widget? heading;
  final RevealedFieldView Function(String) onReveal;
  final Future<ClipboardCopyOutcomeView> Function(String) onCopy;
  final VoidCallback? onWebsite;
  final bool safeNote, hideRevealed, includeTitle;
  final DateTime Function()? clock;
  final Object? identity;

  @override
  State<ReaderFieldList> createState() => _ReaderFieldListState();
}

class _ReaderFieldListState extends State<ReaderFieldList>
    with WidgetsBindingObserver {
  late final ReaderRevealTracker _tracker;
  WorkspaceTextLayoutCache? _localTextCache;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tracker = ReaderRevealTracker(
      clock: widget.clock,
      onChanged: () {
        if (!mounted) return;
        setState(() {});
        final binding = SchedulerBinding.instance;
        if (!binding.framesEnabled) binding.scheduleForcedFrame();
      },
    );
  }

  @override
  void didUpdateWidget(covariant ReaderFieldList old) {
    super.didUpdateWidget(old);
    if (old.clock != widget.clock) _tracker.clock = widget.clock;
    final identityChanged = old.identity != widget.identity;
    final fieldsChanged =
        widget.identity == null && !listEquals(old.fields, widget.fields);
    if (identityChanged || fieldsChanged) {
      _tracker.clear();
    } else if (widget.hideRevealed &&
        (!old.hideRevealed || _tracker.isNotEmpty)) {
      if (_tracker.clear() && !SchedulerBinding.instance.framesEnabled) {
        SchedulerBinding.instance.scheduleForcedFrame();
      }
    }
  }

  void _toggle(String key) {
    if (widget.hideRevealed && _tracker.revealedValue(key) == null) {
      if (_tracker.purgeExpired()) setState(() {});
      return;
    }
    try {
      _tracker.toggle(key, () {
        final grant = widget.onReveal(key);
        return (value: grant.value, deadlineMs: grant.deadlineMs.toInt());
      }, hideRevealed: widget.hideRevealed);
    } on OpenErrorView catch (error) {
      if (mounted) {
        showToast(
          context,
          errorText(error, l10n: context.l10n),
          tone: KToastTone.error,
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _tracker.handleLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tracker.dispose();
    _localTextCache?.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _tracker.purgeExpired();
    final textCache =
        WorkspaceTextLayoutScope.maybeOf(context) ??
        (_localTextCache ??= WorkspaceTextLayoutCache());
    final visibleFields = widget.fields
        .where(
          (f) =>
              (widget.includeTitle ||
                  f.role != FieldRoleView.title ||
                  f.protected) &&
              (f.protected || (f.value?.isNotEmpty ?? false)),
        )
        .toList();
    if (visibleFields.isEmpty) return const SizedBox.shrink();
    final primaryFields = visibleFields
        .where(
          (f) =>
              f.role != FieldRoleView.custom && f.role != FieldRoleView.notes,
        )
        .toList();
    final customFields = visibleFields
        .where((f) => f.role == FieldRoleView.custom)
        .toList();
    final noteFields = visibleFields
        .where((f) => f.role == FieldRoleView.notes)
        .toList();
    final noteOnly =
        widget.safeNote || (primaryFields.isEmpty && customFields.isEmpty);
    final sections = <Widget>[];
    var assignedPrimaryKey = false;
    Key nextCardKey(Key fallback) {
      if (!assignedPrimaryKey) {
        assignedPrimaryKey = true;
        return const Key('workspace-field-card');
      }
      return fallback;
    }

    if (primaryFields.isNotEmpty) {
      sections.add(
        WorkspaceFieldCard(
          cardKey: nextCardKey(const Key('workspace-field-card')),
          rows: [
            for (final f in primaryFields)
              _field(context, f, noteOnly: noteOnly, textCache: textCache),
          ],
        ),
      );
    }
    if (customFields.isNotEmpty) {
      sections.add(
        WorkspaceFieldCard(
          cardKey: nextCardKey(const Key('workspace-field-card-custom')),
          rows: [
            for (final f in customFields)
              _field(context, f, noteOnly: noteOnly, textCache: textCache),
          ],
        ),
      );
    }
    if (noteFields.isNotEmpty) {
      sections.add(
        WorkspaceFieldCard(
          cardKey: nextCardKey(const Key('workspace-field-card-notes')),
          rows: [
            for (final f in noteFields)
              _field(context, f, noteOnly: noteOnly, textCache: textCache),
          ],
        ),
      );
    }
    final body = sections.length == 1
        ? sections.single
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.md,
            children: sections,
          );
    if (widget.heading case final heading?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.sm,
        children: [heading, body],
      );
    }
    return body;
  }

  Widget _field(
    BuildContext context,
    FieldViewDto f, {
    required bool noteOnly,
    required WorkspaceTextLayoutCache textCache,
  }) {
    final ui = KUi.of(context);
    final label = entryFieldLabel(f.role, f.key, l10n: context.l10n);
    final revealed = f.protected ? _tracker.revealedValue(f.key) : null;
    final labelText = Text(
      label,
      style: ui.style(ui.type.fieldLabel, color: ui.colors.onSurfaceVariant),
    );
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final actions = _buildActions(context, f, label, visible: revealed != null);
    final firstRowHeight =
        ui.line(ui.type.fieldLabel) + KSpace.xs + ui.line(ui.type.body);
    final actionTop = math.max(0.0, (firstRowHeight - ui.metrics.target) / 2);
    return Padding(
      key: Key('field-${f.key}'),
      padding: EdgeInsets.symmetric(vertical: workspaceFieldRowInset(context)),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.xs,
              children: [
                Row(
                  spacing: KSpace.sm,
                  children: [
                    Expanded(child: labelText),
                    if (actions.isNotEmpty)
                      Row(mainAxisSize: MainAxisSize.min, children: actions),
                  ],
                ),
                _buildValueView(
                  context,
                  ui,
                  f,
                  revealed: revealed,
                  noteOnly: noteOnly,
                  textCache: textCache,
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: KSpace.xs,
                    children: [
                      labelText,
                      _buildValueView(
                        context,
                        ui,
                        f,
                        revealed: revealed,
                        noteOnly: noteOnly,
                        textCache: textCache,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.sm),
                Padding(
                  padding: EdgeInsets.only(top: actionTop),
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ],
            ),
    );
  }

  List<Widget> _buildActions(
    BuildContext context,
    FieldViewDto f,
    String label, {
    required bool visible,
  }) => [
    if (f.role == FieldRoleView.url && widget.onWebsite != null)
      KIconAction(
        style: KIconActionStyle.round,
        key: const Key('workspace-open-website'),
        label: f.protected && !visible
            ? context.l10n.readerRevealUrlFirst
            : context.l10n.readerOpenUrl,
        glyph: Glyph.openWebsite,
        preventRepeat: true,
        onPressed: f.protected && !visible ? null : widget.onWebsite,
      ),
    if (f.protected)
      KIconAction(
        style: KIconActionStyle.round,
        key: Key('reveal-${f.key}'),
        glyph: visible ? Glyph.eyeOff : Glyph.eye,
        label: visible
            ? context.l10n.commonHideField(label)
            : context.l10n.commonShowField(label),
        onPressed: () => _toggle(f.key),
      ),
    ReaderCopyAction(
      actionKey: Key('copy-${f.key}'),
      label: context.l10n.commonCopyField(label),
      onCopy: () => widget.onCopy(f.key),
    ),
  ];

  Widget _buildValueView(
    BuildContext context,
    KUi ui,
    FieldViewDto f, {
    required String? revealed,
    required bool noteOnly,
    required WorkspaceTextLayoutCache textCache,
  }) {
    final c = ui.colors;
    final canOpenUrl = f.role == FieldRoleView.url && widget.onWebsite != null;
    if (f.protected && revealed == null) {
      return _PasswordMask(
        lineHeight: ui.line(ui.type.body),
        color: c.onSurface,
      );
    }
    final value = f.protected ? revealed! : (f.value ?? '');
    if (f.role == FieldRoleView.url) {
      final baseStyle = f.protected
          ? ui.monospace(ui.type.body)
          : ui.style(ui.type.body);
      return _ReaderUrlValue(
        url: value,
        style: canOpenUrl ? baseStyle.copyWith(color: c.primary) : baseStyle,
        protected: f.protected,
        onOpen: canOpenUrl ? widget.onWebsite : null,
        textCache: textCache,
      );
    }
    if (f.protected) {
      if (value.isEmpty) {
        return Text(
          '—',
          style: ui.style(ui.type.body, color: c.onSurfaceVariant),
        );
      }
      return Text(value, style: ui.monospace(ui.type.body));
    }
    if (f.role == FieldRoleView.notes) {
      return _ReaderNotes(
        text: value,
        maxHeight: noteOnly
            ? KLayout.readerSafeNoteMaxHeight
            : KLayout.readerNotesMaxHeight,
      );
    }
    return SelectionArea(child: Text(value, style: ui.style(ui.type.body)));
  }
}

/// Copy button with transient check feedback driven by Rust's clipboard outcome.
class ReaderCopyAction extends StatefulWidget {
  const ReaderCopyAction({
    super.key,
    required this.actionKey,
    required this.label,
    required this.onCopy,
  });

  final Key actionKey;
  final String label;
  final Future<ClipboardCopyOutcomeView> Function() onCopy;

  @override
  State<ReaderCopyAction> createState() => _ReaderCopyActionState();
}

class _ReaderCopyActionState extends State<ReaderCopyAction> {
  Timer? _feedback;

  Future<void> _copy() async {
    try {
      final outcome = await widget.onCopy();
      if (!mounted) return;
      _feedback?.cancel();
      setState(() {
        _feedback = switch (outcome) {
          ClipboardCopyOutcomeView_Copied() => Timer(
            KDurations.fieldCopied,
            () {
              if (mounted) setState(() => _feedback = null);
            },
          ),
          ClipboardCopyOutcomeView_Failed() => null,
        };
      });
    } on OpenErrorView catch (error) {
      if (!mounted) return;
      _feedback?.cancel();
      setState(() => _feedback = null);
      showToast(context, errorText(error), tone: KToastTone.error);
    }
  }

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KIconAction(
    key: widget.actionKey,
    label: widget.label,
    glyph: _feedback == null ? Glyph.copy : Glyph.check,
    style: KIconActionStyle.round,
    preventRepeat: true,
    onPressed: _copy,
  );
}

class _ReaderNotes extends StatefulWidget {
  const _ReaderNotes({required this.text, required this.maxHeight});

  final String text;
  final double maxHeight;

  @override
  State<_ReaderNotes> createState() => _ReaderNotesState();
}

class _ReaderNotesState extends State<_ReaderNotes> {
  final _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _ReaderNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        maxHeight: widget.maxHeight,
      ),
      child: Scrollbar(
        controller: _scrollController,
        child: SingleChildScrollView(
          key: const Key('workspace-notes-scroll'),
          controller: _scrollController,
          primary: false,
          child: SelectionArea(
            child: Text(widget.text, style: ui.style(ui.type.body)),
          ),
        ),
      ),
    );
  }
}

class _ReaderUrlValue extends StatelessWidget {
  const _ReaderUrlValue({
    required this.url,
    required this.style,
    required this.protected,
    required this.onOpen,
    required this.textCache,
  });

  static const _tooltipMaxGraphemes = 240;

  final String url;
  final TextStyle style;
  final bool protected;
  final VoidCallback? onOpen;
  final WorkspaceTextLayoutCache textCache;

  static String _singleLineText(String raw) =>
      (raw.contains('\n') || raw.contains('\r'))
      ? raw.replaceAll(RegExp(r'[\r\n]+'), ' ').trim()
      : raw;

  static String _tooltipPreview(String value) {
    final chars = value.characters;
    if (chars.length <= _tooltipMaxGraphemes) return value;
    return '${chars.take(_tooltipMaxGraphemes)}…';
  }

  @override
  Widget build(BuildContext context) {
    final display = _singleLineText(url);
    final touchWrap =
        KUi.of(context).touch &&
        MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final lineCap = touchWrap ? 3 : 1;
    return LayoutBuilder(
      builder: (context, box) {
        final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
        final truncated =
            box.maxWidth.isFinite &&
            textExceedsMaxLines(
              text: display,
              maxLines: lineCap,
              maxWidth: box.maxWidth,
              style: effectiveStyle,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.maybeLocaleOf(context),
              cache: textCache,
            );
        if (onOpen case final open?) {
          final openLabel = context.l10n.readerOpenUrl;
          return KInlineLink(
            key: const Key('workspace-open-website-link'),
            text: display,
            maxLines: lineCap,
            softWrap: touchWrap,
            overflow: TextOverflow.ellipsis,
            tooltip: truncated ? _tooltipPreview(display) : openLabel,
            semanticLabel: openLabel,
            style: style,
            onPressed: open,
          );
        }
        final text = Text(
          display,
          maxLines: lineCap,
          softWrap: touchWrap,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        final content = protected ? text : SelectionArea(child: text);
        if (!truncated) return content;
        return KTooltip(
          message: _tooltipPreview(display),
          excludeFromSemantics: true,
          child: content,
        );
      },
    );
  }
}

/// 垂直居中的密码掩码圆点，避免中文字体下 `•` 基线偏低。
class _PasswordMask extends StatelessWidget {
  const _PasswordMask({required this.lineHeight, required this.color});

  static const _dotCount = 8;

  final double lineHeight;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final dots = List.generate(
      _dotCount,
      (_) => DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: KIconSize.passwordDot),
      ),
    );
    return Semantics(
      label: context.l10n.readerHiddenValueA11y,
      child: ExcludeSemantics(
        child: SizedBox(
          key: const Key('password-mask'),
          height: lineHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.xs,
            children: dots,
          ),
        ),
      ),
    );
  }
}
