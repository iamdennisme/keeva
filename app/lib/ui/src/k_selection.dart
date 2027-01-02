part of 'k_action.dart';

/// 独立勾选项。命中区同时包含标记与文字。
class KCheckChoice extends StatelessWidget {
  const KCheckChoice({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.trailing = false,
    this.cardRow = false,
  });

  final String label;
  final bool value, trailing, cardRow;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final colors = ui.colors;
    final ink = onChanged == null
        ? ui.disabled
        : cardRow
        ? colors.onSurface
        : colors.onSurfaceVariant;
    final mark = _CheckMark(
      value: value,
      enabled: onChanged != null,
      cardRow: cardRow,
    );
    final title = Text(
      label,
      style: ui.style(cardRow ? ui.type.body : ui.type.caption, color: ink),
    );
    final inSheetGroup = cardRow && KSheetGroup.contains(context);
    final grouped = cardRow && !inSheetGroup
        ? KGroupedRowScope.resolve(context)
        : null;
    return Semantics(
      checked: value,
      child: _KPressable(
        semanticLabel: label,
        onPressed: onChanged == null ? null : () => onChanged!(!value),
        builder: (_, hovered, pressed, ring) => _surface(
          ui: ui,
          fill: cardRow && value ? colors.primaryContainer : Colors.transparent,
          cornerRadius: inSheetGroup
              ? 0
              : cardRow
              ? (grouped?.cornerRadius ?? KRadius.row)
              : KRadius.control,
          surfaceInset: inSheetGroup ? null : grouped?.inset,
          foreground: ink,
          hovered: hovered,
          pressed: pressed,
          focusRing: ring,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: cardRow ? KControlShared.checkRow : ui.metrics.target,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: cardRow ? KSpace.md : KSpace.sm,
              ),
              child: ExcludeSemantics(
                child: Row(
                  spacing: KSpace.iconLabel,
                  mainAxisSize: cardRow || trailing
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  children: trailing
                      ? [Expanded(child: title), mark]
                      : [mark, Flexible(child: title)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 纯对勾矢量绘制，避免在彩色容器内复用带外圆的 `Glyph.check` 造成套娃。
class KCheckGlyph extends StatelessWidget {
  const KCheckGlyph({super.key, required this.color, this.size = KIconSize.sm});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _CheckGlyphPainter(color)),
    ),
  );
}

class _CheckGlyphPainter extends CustomPainter {
  const _CheckGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = KIconSize.stroke * size.shortestSide / KIconSize.sm;
    final path = Path()
      ..moveTo(size.width * 0.2, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.74)
      ..lineTo(size.width * 0.8, size.height * 0.28);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckGlyphPainter oldDelegate) =>
      color != oldDelegate.color;
}

class _CheckMark extends StatelessWidget {
  const _CheckMark({
    required this.value,
    this.enabled = true,
    this.cardRow = false,
  });

  final bool value, enabled, cardRow;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    final stroke = enabled
        ? (value ? c.primary : c.onSurfaceVariant)
        : ui.disabled;
    final unselectedBorder = enabled
        ? (cardRow && !highContrast
              ? c.outlineStrong.withValues(
                  alpha: KStateOpacity.emptyMarkOutline,
                )
              : cardRow
              ? c.outlineStrong
              : stroke)
        : ui.disabled;
    final gradient = ui.liquid && value && enabled
        ? KSurfaceGradient(
            KLiquid.checkAngle,
            colors: [
              Color.lerp(stroke, c.highlight, KStateOpacity.checkTop)!,
              stroke,
            ],
          )
        : null;
    final check = value
        ? Center(
            child: KCheckGlyph(size: KIconSize.sm, color: c.onPrimary),
          )
        : null;
    return SizedBox.square(
      dimension: cardRow
          ? KControlShared.previewCheck
          : KControlShared.checkBox,
      child: DecoratedBox(
        decoration: kCornerDecoration(
          color: value
              ? stroke
              : cardRow
              ? (ui.liquid
                    ? c.surface.withValues(alpha: KStateOpacity.choiceFill)
                    : c.surface)
              : ui.liquid
              ? Color.lerp(
                  c.surface,
                  c.primaryContainer,
                  KStateOpacity.checkTint,
                )
              : c.surface,
          gradient: gradient,
          side: ui.liquid && value && enabled
              ? BorderSide.none
              : BorderSide(color: unselectedBorder, width: KStroke.progress),
          borderRadius: BorderRadius.circular(
            ui.liquid ? KRadius.liquidCheck : KRadius.check,
          ),
        ),
        child: check,
      ),
    );
  }
}

class KSegmentedChoice<T extends Object> extends StatelessWidget {
  const KSegmentedChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.optionKeys = const {},
    this.settingsStyle = false,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T>? onSelected;
  final Map<T, Key> optionKeys;
  final bool settingsStyle;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    final glass = ui.liquid && !settingsStyle;
    final face = ui.touch
        ? KControlShared.segmentTouchFace
        : KControlShared.segmentFace;
    final height = max(ui.metrics.target, face);
    final inset = (height - face) / 2;
    final trackRadius = BorderRadius.circular(
      glass ? KRadius.pill : KRadius.navigationMark,
    );
    final trackFill = c.containerHigh;
    final trackSide = glass
        ? BorderSide(color: c.outline, width: KStroke.border)
        : settingsStyle
        ? BorderSide(
            color: highContrast ? c.outlineStrong : c.outline,
            width: KStroke.border,
          )
        : BorderSide.none;
    return Stack(
      children: [
        Positioned.fill(
          top: inset,
          bottom: inset,
          child: DecoratedBox(
            decoration: glass
                ? BoxDecoration(
                    color: trackFill,
                    border: Border.fromBorderSide(trackSide),
                    borderRadius: trackRadius,
                  )
                : kCornerDecoration(
                    color: trackFill,
                    side: trackSide,
                    borderRadius: trackRadius,
                  ),
            child: glass
                ? ClipRRect(
                    borderRadius: trackRadius,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: trackRadius,
                        border: Border(
                          top: BorderSide(color: ui.workspaceSheen),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KControlShared.segmentInset / 2,
          ),
          child: Row(
            children: [
              for (final option in options.entries)
                Expanded(
                  child: _option(
                    ui,
                    option,
                    height: height,
                    highContrast: highContrast,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _option(
    KUi ui,
    MapEntry<T, String> option, {
    required double height,
    required bool highContrast,
  }) {
    final c = ui.colors;
    final checked = option.key == selected;
    final emphasized = settingsStyle && checked;
    final glass = ui.liquid && !settingsStyle;
    final enabled = onSelected != null;
    final hcSelected = highContrast && checked;
    final ink = !enabled
        ? ui.disabled
        : hcSelected
        ? c.onPrimaryContainer
        : emphasized
        ? c.primary
        : glass && checked
        ? c.onPrimaryContainer
        : c.onSurface;
    final style = ui.style(
      ui.type.control,
      color: !enabled
          ? ui.disabled
          : checked
          ? ink
          : c.onSurfaceVariant,
    );
    return Semantics(
      key: optionKeys[option.key],
      checked: checked,
      inMutuallyExclusiveGroup: true,
      child: _KPressable(
        onPressed: onSelected == null ? null : () => onSelected!(option.key),
        builder: (_, hovered, pressed, ring) => Padding(
          padding: EdgeInsets.symmetric(
            horizontal: KStroke.border,
            vertical: max(
              KStroke.border,
              (height - KControlShared.segmentThumb) / 2,
            ),
          ),
          child: _surface(
            ui: ui,
            fill: checked
                ? (hcSelected || glass ? c.primaryContainer : c.surface)
                : Colors.transparent,
            side: hcSelected
                ? BorderSide(
                    color: enabled ? c.primary : ui.disabled,
                    width: KStroke.border,
                  )
                : BorderSide.none,
            cornerRadius: glass ? KRadius.pill : KRadius.liquidCheck,
            foreground: ink,
            hovered: hovered,
            pressed: pressed,
            focusRing: ring,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: KControlShared.segmentThumb,
              ),
              child: Center(
                heightFactor: 1,
                child: Text(
                  option.value,
                  textAlign: TextAlign.center,
                  style: checked
                      ? style.copyWith(fontWeight: KTypeTokens.medium)
                      : style,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 可独立勾选的选项，整块均为命中区。
class KToggleChoice extends StatelessWidget {
  const KToggleChoice({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.pill = false,
    this.compact = false,
    this.showCheck = true,
    this.semanticLabel,
  });

  final String label;
  final String? semanticLabel;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool pill, compact, showCheck;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final ink = value ? c.onPrimaryContainer : c.onSurfaceVariant;
    final glass = ui.liquid && value;
    final contrast = MediaQuery.highContrastOf(context);
    final border = value
        ? contrast
              ? c.primary
              : Color.lerp(
                  ui.liquid ? ui.workspaceRim : c.outline,
                  c.primary,
                  KStateOpacity.selectionRim,
                )!
        : contrast
        ? c.onSurface
        : c.outline.withValues(alpha: KStateOpacity.selectionOutline);
    return Semantics(
      checked: value,
      child: _KPressable(
        semanticLabel: semanticLabel,
        onPressed: () => onChanged(!value),
        builder: (_, hovered, pressed, ring) => Padding(
          padding: EdgeInsets.symmetric(
            vertical: compact
                ? 0
                : max(0, ui.metrics.target - KControlShared.toggleFace) / 2,
          ),
          child: _surface(
            ui: ui,
            fill: value
                ? c.primaryContainer
                : Color.lerp(
                    c.container,
                    c.surface,
                    KStateOpacity.selectionFill,
                  )!,
            cornerRadius: pill ? KRadius.pill : KRadius.row,
            side: BorderSide(color: border),
            sheenColor: glass ? ui.workspaceSheen : null,
            gradient: glass
                ? KSurfaceGradient(
                    KLiquid.actionAngle,
                    colors: [
                      Color.lerp(
                        c.primaryContainer,
                        c.highlight,
                        KStateOpacity.selectionTop,
                      )!,
                      Color.lerp(
                        c.primaryContainer,
                        ui.dark ? c.surface : c.primary,
                        KStateOpacity.selectionBottom,
                      )!,
                    ],
                  )
                : null,
            foreground: ink,
            hovered: hovered,
            pressed: pressed,
            focusRing: ring,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: compact
                    ? KControlShared.circleFace
                    : KControlShared.toggleFace,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? KSpace.sm : KSpace.md,
                ),
                child: Row(
                  spacing: compact ? KSpace.xs : KSpace.sm,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (value && showCheck)
                      GlyphIcon(Glyph.check, size: KIconSize.sm, color: ink),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: ui
                            .style(
                              compact ? ui.type.caption : ui.type.control,
                              color: ink,
                            )
                            .copyWith(
                              fontWeight: compact && !showCheck && value
                                  ? KTypeTokens.medium
                                  : null,
                            ),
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
}

class KSlider extends StatefulWidget {
  const KSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueText,
    required this.onChanged,
    required this.onDragStart,
    required this.onDragEnd,
  });

  final String label;
  final String Function(int) valueText;
  final int value, min, max;
  final ValueChanged<int> onChanged, onDragEnd;
  final VoidCallback onDragStart;

  @override
  State<KSlider> createState() => _KSliderState();
}

class _KSliderState extends State<KSlider> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final keyboard = KFocusVisibility.keyboardOf(context);
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, slider) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: kCornerDecoration(
          borderRadius: BorderRadius.circular(KRadius.control),
          side: keyboard && _focus.hasFocus
              ? BorderSide(color: c.primary, width: KStroke.focus)
              : BorderSide.none,
        ),
        child: slider!,
      ),
      child: SizedBox(
        height: ui.actionExtent,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            showValueIndicator: ShowValueIndicator.never,
            trackHeight: KControlShared.sliderTrack,
            trackShape: _SliderTrack(c.outline),
            thumbShape: _SliderThumb(
              c.surface,
              c.primary,
              shadowColor: c.shadowTint,
              liquid: ui.liquid,
            ),
            overlayShape: SliderComponentShape.noOverlay,
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            label: widget.label,
            focusNode: _focus,
            padding: EdgeInsets.zero,
            value: widget.value.toDouble(),
            min: widget.min.toDouble(),
            max: widget.max.toDouble(),
            divisions: widget.max - widget.min,
            activeColor: c.primary,
            inactiveColor: c.containerHigh,
            semanticFormatterCallback: (value) =>
                widget.valueText(value.round()),
            onChanged: (value) => widget.onChanged(value.round()),
            onChangeStart: (_) {
              _focus.requestFocus();
              widget.onDragStart();
            },
            onChangeEnd: (value) => widget.onDragEnd(value.round()),
          ),
        ),
      ),
    );
  }
}

/// 共用轨道几何来绘制背景与进度，也让 Slider 按同一边界计算输入。
class _SliderTrack extends SliderTrackShape with BaseSliderTrackShape {
  const _SliderTrack(this.outline);

  final Color outline;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final bounds = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final track = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(bounds.height / 2),
    );
    final (start, end) = textDirection == TextDirection.ltr
        ? (bounds.left, thumbCenter.dx)
        : (thumbCenter.dx, bounds.right);
    final canvas = context.canvas;
    canvas.drawRRect(track, Paint()..color = sliderTheme.inactiveTrackColor!);
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawRect(
      Rect.fromLTRB(start, bounds.top, end, bounds.bottom),
      Paint()..color = sliderTheme.activeTrackColor!,
    );
    canvas.restore();
    canvas.drawRRect(
      track.deflate(KStroke.border / 2),
      Paint()
        ..color = outline
        ..strokeWidth = KStroke.border
        ..style = PaintingStyle.stroke,
    );
  }
}

class _SliderThumb extends SliderComponentShape {
  const _SliderThumb(
    this.fill,
    this.outline, {
    required this.shadowColor,
    required this.liquid,
  });

  final bool liquid;

  final Color fill, outline, shadowColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(KControlShared.sliderThumb);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    const radius = KControlShared.sliderThumb / 2;
    if (liquid) {
      final shadow = KShadow.sliderThumb.resolve(
        shadowColor.withValues(alpha: KStateOpacity.sliderThumbShadow),
      );
      context.canvas.drawCircle(
        center + shadow.offset,
        radius,
        shadow.toPaint(),
      );
    }
    context.canvas.drawCircle(center, radius, Paint()..color = outline);
    context.canvas.drawCircle(
      center,
      radius - KStroke.focus,
      Paint()..color = fill,
    );
  }
}
