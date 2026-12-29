part of 'k_action.dart';

/// 行内可点击链接文本：悬停/按下/键盘焦点时显示下划线，复用 `_KPressable` 的语义与防连点。
class KInlineLink extends StatelessWidget {
  const KInlineLink({
    super.key,
    required this.text,
    required this.onPressed,
    this.style,
    this.tooltip,
    this.semanticLabel,
    this.focusNode,
    this.maxLines,
    this.softWrap,
    this.overflow,
  });

  final String text;
  final VoidCallback onPressed;
  final TextStyle? style;
  final String? tooltip;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final int? maxLines;
  final bool? softWrap;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final baseStyle = style ?? ui.style(ui.type.body, color: ui.colors.primary);
    final pressable = _KPressable(
      link: true,
      preventRepeat: true,
      focusNode: focusNode,
      semanticLabel: semanticLabel ?? text,
      onPressed: onPressed,
      builder: (_, hovered, pressed, ring) {
        final effectiveStyle = baseStyle.copyWith(
          decoration: (hovered || pressed || ring)
              ? TextDecoration.underline
              : TextDecoration.none,
          decorationColor: baseStyle.color ?? ui.colors.primary,
        );
        final label = Text(
          text,
          maxLines: maxLines,
          softWrap: softWrap,
          overflow: overflow,
          style: effectiveStyle,
        );
        if (!ring) return label;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KRadius.check),
            border: Border.all(color: ui.colors.primary, width: KStroke.focus),
          ),
          child: label,
        );
      },
    );
    if (tooltip == null) return pressable;
    return KTooltip(
      message: tooltip!,
      excludeFromSemantics: true,
      child: pressable,
    );
  }
}
