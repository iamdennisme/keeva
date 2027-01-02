import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../theme/theme.dart';
import '../glyphs.dart';
import 'k_context.dart';
import 'k_surface.dart' show KGlassSurface, KSurfaceGradient;

class KTextHistoryChanged extends Notification {
  const KTextHistoryChanged();
}

/// Publishes the editable sensitive focus of one Flutter engine.
class KSecureInputScope extends StatefulWidget {
  const KSecureInputScope({
    super.key,
    required this.setActive,
    required this.child,
  });

  final Future<void> Function(bool) setActive;
  final Widget child;

  @override
  State<KSecureInputScope> createState() => _KSecureInputScopeState();
}

class _KSecureInputScopeState extends State<KSecureInputScope> {
  final _focusedFields = <_KInputSurfaceState>{};
  bool _requested = false;
  bool _scheduled = false;

  void update(_KInputSurfaceState field, bool active) {
    final changed = active
        ? _focusedFields.add(field)
        : _focusedFields.remove(field);
    if (!changed || _scheduled) return;
    _scheduled = true;
    // Both fields receive focus notifications during a single transfer.
    scheduleMicrotask(() {
      _scheduled = false;
      if (mounted) _publish();
    });
  }

  void _publish() {
    final active = _focusedFields.isNotEmpty;
    if (_requested == active) return;
    _requested = active;
    unawaited(widget.setActive(active));
  }

  @override
  void didUpdateWidget(KSecureInputScope old) {
    super.didUpdateWidget(old);
    if (old.setActive != widget.setActive && _requested) {
      unawaited(old.setActive(false));
      _requested = false;
      _publish();
    }
  }

  @override
  void dispose() {
    if (_requested) unawaited(widget.setActive(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SecureInputOwner(owner: this, child: widget.child);
}

class _SecureInputOwner extends InheritedWidget {
  const _SecureInputOwner({required this.owner, required super.child});

  final _KSecureInputScopeState owner;

  @override
  bool updateShouldNotify(_SecureInputOwner old) => owner != old.owner;
}

/// 输入框外框：底色、描边、高度与内边距都由这里决定。
/// 里面的文字编辑用无装饰的 TextField，MD3 的标签、提示行和内边距不参与布局。
class KInputSurface extends StatefulWidget {
  const KInputSurface({
    super.key,
    required this.controller,
    this.focusNode,
    this.obscure = false,
    this.sensitive = false,
    this.enabled = true,
    this.autofocus = false,
    this.error = false,
    this.hint,
    this.leading,
    this.trailing,
    this.onChanged,
    this.onSubmitted,
    this.semanticLabel,
    this.keyboardType,
    this.textAlign = TextAlign.start,
    this.grow = false,
    this.pill = false,
    this.compact = false,
    this.quiet = false,
    this.readOnly = false,
    this.inlineTextRole,
    this.contextMenuBuilder,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool obscure, sensitive, enabled, autofocus, error, readOnly;
  final String? hint, semanticLabel;
  final TextInputType? keyboardType;
  final TextAlign textAlign;
  final Widget? leading, trailing;
  final ValueChanged<String>? onChanged, onSubmitted;

  /// 非遮挡字段随内容增高，最少显示一行。
  final bool grow, pill, compact, quiet;

  /// 与显示文字共用行高，不给文字增加边框或内边距。
  final KTypeRole? inlineTextRole;
  final EditableTextContextMenuBuilder? contextMenuBuilder;

  /// 共享文本选择上下文菜单；Android 端使用水平可滚动工具栏避免依赖 MaterialIcons。
  static Widget contextMenu(
    BuildContext context,
    EditableTextState field, {
    List<ContextMenuButtonItem> leading = const [],
  }) {
    final items = [...leading, ...field.contextMenuButtonItems];
    if (Theme.of(context).platform == TargetPlatform.android) {
      return _androidContextMenu(context, field.contextMenuAnchors, items);
    }
    if (leading.isEmpty && SystemContextMenu.isSupportedByField(field)) {
      return SystemContextMenu.editableText(editableTextState: field);
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: items,
    );
  }

  static Widget _androidContextMenu(
    BuildContext context,
    TextSelectionToolbarAnchors anchors,
    List<ContextMenuButtonItem> items,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();
    final ui = KUi.of(context);
    final pad = KSpace.sm;
    final topPad = MediaQuery.paddingOf(context).top + pad;
    final offset = Offset(pad, topPad);
    final radius = BorderRadius.circular(KRadius.pill);
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, topPad, pad, pad),
      child: CustomSingleChildLayout(
        delegate: TextSelectionToolbarLayoutDelegate(
          anchorAbove: anchors.primaryAnchor - offset,
          anchorBelow:
              (anchors.secondaryAnchor ?? anchors.primaryAnchor) - offset,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ui.colors.containerHigh,
            borderRadius: radius,
            border: Border.all(color: ui.colors.outline, width: KStroke.border),
            boxShadow: [KShadow.dialog.resolve(ui.colors.materialShadow)],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      TextSelectionToolbarTextButton(
                        padding: TextSelectionToolbarTextButton.getPadding(
                          i,
                          items.length,
                        ),
                        onPressed: items[i].onPressed,
                        child: Text(
                          AdaptiveTextSelectionToolbar.getButtonLabel(
                            context,
                            items[i],
                          ),
                          style: ui.style(ui.type.control),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<KInputSurface> createState() => _KInputSurfaceState();
}

class _KInputSurfaceState extends State<KInputSurface> {
  final _history = UndoHistoryController();
  _KSecureInputScopeState? _secureInput;
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    _history.addListener(_historyChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owner = context
        .dependOnInheritedWidgetOfExactType<_SecureInputOwner>()
        ?.owner;
    if (_secureInput != owner) {
      _secureInput?.update(this, false);
      _secureInput = owner;
      _updateSecureInput();
    }
  }

  void _updateSecureInput() => _secureInput?.update(
    this,
    widget.sensitive &&
        widget.enabled &&
        !widget.readOnly &&
        _focus.hasPrimaryFocus,
  );

  @override
  void didUpdateWidget(KInputSurface old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _own)?.removeListener(_changed);
      _focus.addListener(_changed);
    }
    _updateSecureInput();
  }

  void _changed() {
    _updateSecureInput();
    setState(() {});
  }

  void _historyChanged() {
    if (_focus.hasFocus) const KTextHistoryChanged().dispatch(context);
  }

  @override
  void dispose() {
    _secureInput?.update(this, false);
    _history.dispose();
    _focus.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final m = ui.metrics;
    final focused = _focus.hasFocus && widget.enabled;
    final hc = MediaQuery.highContrastOf(context);
    final color = widget.error
        ? c.error
        : focused
        ? c.primary
        : widget.enabled
        ? (hc ? c.outlineStrong : c.outline)
        : c.outline;
    final width = focused || widget.error || (hc && widget.enabled)
        ? KStroke.focus
        : KStroke.border;
    final inline = widget.inlineTextRole != null;
    final role = widget.inlineTextRole ?? ui.type.body;
    final body = ui
        .style(role, color: widget.enabled ? c.onSurface : ui.disabled)
        .copyWith(leadingDistribution: TextLeadingDistribution.even);
    final growing = widget.grow && !widget.obscure;
    final capsule = widget.pill && !inline;
    final extent = inline
        ? null
        : widget.compact
        ? (widget.quiet && !capsule
              ? KControlShared.quietField
              : KControlShared.circleFace)
        : ui.fieldExtent;
    final quietIdle = widget.quiet && !focused && !_hovered && !widget.error;
    final quietSurface =
        widget.quiet && !capsule && !inline && !widget.error && !hc;
    final liquidPill = widget.pill && ui.liquid && !inline;
    final radius = BorderRadius.circular(
      capsule
          ? KRadius.pill
          : widget.compact
          ? KRadius.tag
          : ui.liquid
          ? KRadius.liquidField
          : KRadius.control,
    );
    final outlineSide = quietIdle
        ? const BorderSide(color: Colors.transparent, width: KStroke.border)
        : quietSurface && focused
        ? BorderSide(
            color: c.primary.withValues(alpha: KStateOpacity.tonalFill),
            width: KStroke.border,
          )
        : quietSurface && _hovered
        ? const BorderSide(color: Colors.transparent, width: KStroke.border)
        : BorderSide(color: color, width: width);
    final borderExtra = quietIdle ? 0.0 : outlineSide.width - KStroke.border;
    final restingFill = ui.liquid
        ? ui.dark
              ? c.glassInput.withValues(alpha: ui.liquidTone.input)
              : Color.lerp(c.container, c.surface, ui.liquidTone.input)!
        : c.container;
    final focusedFill = ui.liquid && ui.dark
        ? c.glassInput.withValues(alpha: ui.liquidTone.inputFocus)
        : c.surface;
    final searchFill = c.glassSurface.withValues(
      alpha: ui.liquidTone.searchFill,
    );
    final fillColor = liquidPill && widget.enabled && !quietIdle
        ? null
        : quietIdle
        ? Colors.transparent
        : quietSurface && focused
        ? (ui.dark
              ? c.glassInput.withValues(alpha: ui.liquidTone.inputFocus)
              : Color.lerp(
                  c.surface,
                  c.primaryContainer,
                  KStateOpacity.checkTint,
                )!)
        : quietSurface && _hovered
        ? c.hover
        : focused
        ? focusedFill
        : inline
        ? (ui.liquid
              ? c.glassSurface.withValues(alpha: ui.liquidTone.searchFill)
              : c.container)
        : widget.enabled
        ? restingFill
        : c.containerHigh;
    final fillGradient = liquidPill && widget.enabled
        ? KSurfaceGradient(
            KLiquid.searchAngle,
            colors: [
              Color.alphaBlend(ui.workspaceSheen, searchFill),
              searchFill,
            ],
            stops: const [0, KLiquid.searchSheenStop],
          )
        : null;
    final inlinePadH = widget.quiet ? KSpace.sm - KStroke.border : KSpace.md;
    final padH = (widget.quiet && !capsule)
        ? KSpace.sm - KStroke.border
        : m.fieldPadH;
    final padV = growing
        ? (widget.compact ? KSpace.xs : m.fieldPadV) - borderExtra
        : 0.0;
    final field = Container(
      key: const Key('k-input-surface'),
      height: growing || inline ? null : extent,
      constraints: growing
          ? BoxConstraints(minHeight: extent ?? ui.line(role))
          : inline
          ? BoxConstraints(minHeight: ui.line(role))
          : null,
      decoration: capsule
          ? BoxDecoration(
              gradient: fillGradient,
              color: fillColor,
              borderRadius: radius,
              border: Border.fromBorderSide(outlineSide),
            )
          : kCornerDecoration(
              gradient: fillGradient,
              color: fillColor,
              borderRadius: radius,
              side: outlineSide,
            ),
      // 描边加粗时内边距减掉多出的宽度，文字位置不跳。
      padding: inline
          ? EdgeInsets.symmetric(
              horizontal: inlinePadH - borderExtra,
              vertical: KSpace.xs - borderExtra,
            )
          : EdgeInsetsDirectional.only(
              start: padH - borderExtra,
              top: padV,
              end: (widget.trailing != null ? KSpace.xs : padH) - borderExtra,
              bottom: padV,
            ),
      child: Row(
        crossAxisAlignment: growing
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          if (widget.leading != null) ...[
            widget.leading!,
            const SizedBox(width: KSpace.sm),
          ],
          Expanded(
            child: Stack(
              alignment: growing
                  ? AlignmentDirectional.topStart
                  : AlignmentDirectional.centerStart,
              children: [
                if (widget.hint != null)
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: widget.controller,
                    builder: (context, v, _) => v.text.isEmpty
                        ? ExcludeSemantics(
                            child: SizedBox(
                              width: double.infinity,
                              child: Text(
                                widget.hint!,
                                textAlign: widget.textAlign,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: body.copyWith(color: c.onSurfaceVariant),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                Semantics(
                  label: widget.semanticLabel,
                  hint: widget.hint,
                  textField: true,
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focus,
                    undoController: _history,
                    obscureText: widget.obscure,
                    readOnly: widget.readOnly,
                    minLines: growing ? 1 : null,
                    maxLines: growing ? null : 1,
                    enabled: widget.enabled,
                    autofocus: widget.autofocus,
                    onChanged: widget.onChanged,
                    onSubmitted: widget.onSubmitted,
                    keyboardType: widget.keyboardType,
                    textAlign: widget.textAlign,
                    style: body,
                    cursorColor: c.primary,
                    textAlignVertical: growing
                        ? TextAlignVertical.top
                        : TextAlignVertical.center,
                    autocorrect: false,
                    enableSuggestions: !widget.obscure && !widget.sensitive,
                    enableIMEPersonalizedLearning: false,
                    contextMenuBuilder:
                        widget.contextMenuBuilder ?? _defaultContextMenu,
                    // 不用 InputDecorator：它在 macOS 系统字体下按基线把文字区下推约 4，光标偏下。
                    decoration: null,
                  ),
                ),
              ],
            ),
          ),
          ?widget.trailing,
        ],
      ),
    );
    final blurPill =
        liquidPill && !widget.quiet && !KGlassSurface.isNestedBlur(context);
    final surface = widget.pill && !inline
        ? ClipRRect(
            borderRadius: radius,
            child: blurPill
                ? BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: KLiquid.searchBlur,
                      sigmaY: KLiquid.searchBlur,
                    ),
                    child: field,
                  )
                : field,
          )
        : field;
    final hoveredSurface = widget.quiet
        ? MouseRegion(
            onEnter: (_) {
              if (!_hovered) setState(() => _hovered = true);
            },
            onExit: (_) {
              if (_hovered) setState(() => _hovered = false);
            },
            child: surface,
          )
        : surface;

    final focusShadow = !hc && focused
        ? [
            KShadow.fieldFocus.resolve(
              color.withValues(alpha: KStateOpacity.fieldFocusShadow),
            ),
          ]
        : null;
    return DecoratedBox(
      decoration: capsule
          ? BoxDecoration(borderRadius: radius, boxShadow: focusShadow)
          : kCornerDecoration(borderRadius: radius, shadows: focusShadow),
      child: hoveredSurface,
    );
  }

  static Widget _defaultContextMenu(
    BuildContext context,
    EditableTextState field,
  ) => KInputSurface.contextMenu(context, field);
}

/// 带标签和校验行的字段。默认预留校验行，避免短错误移动下方控件。
class KField extends StatelessWidget {
  const KField({
    super.key,
    required this.label,
    required this.controller,
    this.focusNode,
    this.error,
    this.hint,
    this.obscure = false,
    this.sensitive = false,
    this.enabled = true,
    this.autofocus = false,
    this.keyboardType,
    this.trailing,
    this.besideInput,
    this.reserveValidationSpace = true,
    this.labelGap = KSpace.labelField,
    this.onChanged,
    this.onSubmitted,
    this.fieldKey,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? error, hint;
  final bool obscure, sensitive, enabled, autofocus;
  final TextInputType? keyboardType;
  final Widget? trailing;

  /// 输入框外的同行操作，与输入框垂直居中。
  final Widget? besideInput;
  final bool reserveValidationSpace;
  final double labelGap;
  final ValueChanged<String>? onChanged, onSubmitted;

  /// 给内部输入框的 key（测试和集成测试按它找到输入框）。
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final caption = ui.type.caption;
    final input = KInputSurface(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      obscure: obscure,
      sensitive: sensitive,
      enabled: enabled,
      autofocus: autofocus,
      keyboardType: keyboardType,
      error: error != null,
      hint: hint,
      trailing: trailing,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      semanticLabel: label,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label.isNotEmpty) ...[
          ExcludeSemantics(
            child: Text(
              label,
              style: ui.style(
                ui.type.fieldLabel,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(height: labelGap),
        ],
        if (besideInput case final action?)
          Row(
            spacing: KSpace.sm,
            children: [
              Expanded(child: input),
              action,
            ],
          )
        else
          input,
        if (reserveValidationSpace || error != null) ...[
          const SizedBox(height: KSpace.xs),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: ui.line(caption)),
            child: error == null
                ? null
                : Semantics(
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: KSpace.xs,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: KStroke.border),
                          child: GlyphIcon(
                            Glyph.error,
                            size: KIconSize.sm,
                            color: c.error,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            error!,
                            style: ui.style(caption, color: c.error),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}
