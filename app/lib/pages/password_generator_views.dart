import 'package:material_ui/material_ui.dart';

import '../src/rust/api/generator.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';

class GeneratorResultCard extends StatelessWidget {
  const GeneratorResultCard({
    super.key,
    required this.candidate,
    required this.dragging,
    required this.copying,
    required this.status,
    required this.invalid,
    required this.onRegenerate,
    required this.onCopy,
  });

  final GeneratorCandidateView? candidate;
  final bool dragging;
  final bool copying;
  final String status;
  final bool invalid;
  final VoidCallback onRegenerate;
  final VoidCallback onCopy;

  TextSpan _buildCandidateSpan(KUi ui, KColors c, String value) {
    final base = ui.monospace(ui.type.body);
    final spans = <InlineSpan>[];
    for (final rune in value.runes) {
      final ch = String.fromCharCode(rune);
      final code = rune;
      final Color? color = (code >= 48 && code <= 57)
          ? c.primary
          : ((code >= 65 && code <= 90) ||
                (code >= 97 && code <= 122) ||
                code == 32)
          ? null
          : c.orange;
      spans.add(
        TextSpan(
          text: ch,
          style: color == null ? null : TextStyle(color: color),
        ),
      );
    }
    return TextSpan(style: base, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final text = candidate?.value ?? '—';
    final output = SizedBox(
      height: KGenerator.candidateMinHeight,
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.xs,
          vertical: KSpace.xs,
        ),
        child: candidate == null
            ? Text(
                text,
                textDirection: TextDirection.ltr,
                style: ui.monospace(ui.type.body),
              )
            : Text.rich(
                _buildCandidateSpan(ui, c, text),
                textDirection: TextDirection.ltr,
              ),
      ),
    );
    final canCopy = candidate != null && !dragging && !copying;
    final radius = BorderRadius.circular(KRadius.control);
    return ClipRSuperellipse(
      borderRadius: radius,
      child: Container(
        decoration: kCornerDecoration(
          color: ui.liquid
              ? c.surface.withValues(alpha: ui.liquidTone.workspaceCard)
              : c.containerHigh,
          borderRadius: radius,
          side: BorderSide(color: ui.liquid ? ui.workspaceRim : c.outline),
        ),
        foregroundDecoration: ui.liquid
            ? BoxDecoration(
                borderRadius: radius,
                border: Border(top: BorderSide(color: ui.workspaceSheen)),
              )
            : null,
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.xs,
          children: [
            _headerRow(ui, canCopy),
            if (canCopy)
              KListAction(
                key: const Key('generator-candidate'),
                label: '复制候选密码',
                onPressed: onCopy,
                child: output,
              )
            else
              output,
            if (status.isNotEmpty)
              Semantics(
                liveRegion: true,
                child: Text(
                  status,
                  style: ui.style(
                    ui.type.caption,
                    color: invalid ? c.error : c.primary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerRow(KUi ui, bool canCopy) {
    final c = ui.colors;
    return Row(
      spacing: KSpace.xs,
      children: [
        Expanded(
          child: Text(
            '候选密码',
            style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
          ),
        ),
        KIconAction(
          key: const Key('generator-regenerate'),
          label: '重新生成',
          glyph: Glyph.generateAction,
          style: KIconActionStyle.generatorResult,
          onPressed: onRegenerate,
        ),
        KIconAction(
          key: const Key('generator-copy'),
          label: '复制候选密码',
          glyph: Glyph.copy,
          style: KIconActionStyle.generatorResult,
          onPressed: canCopy ? onCopy : null,
        ),
      ],
    );
  }
}

class GeneratorRandomOptions extends StatelessWidget {
  const GeneratorRandomOptions({
    super.key,
    required this.limits,
    required this.length,
    required this.classes,
    required this.showExclusions,
    required this.excludeSimilar,
    required this.excludedController,
    this.compactLayout = false,
    required this.onLengthChanged,
    required this.onDragStart,
    required this.onDragEnd,
    required this.onToggleClass,
    required this.onToggleExclusions,
    required this.onExcludeSimilarChanged,
    required this.onExcludedChanged,
  });

  static const _characterTypes = {
    CharacterClassView.uppercase: '大写字母',
    CharacterClassView.lowercase: '小写字母',
    CharacterClassView.digits: '数字',
    CharacterClassView.symbols: '符号',
  };

  static const _shortCharacterTypes = {
    CharacterClassView.uppercase: 'A-Z 大写',
    CharacterClassView.lowercase: 'a-z 小写',
    CharacterClassView.digits: '0-9 数字',
    CharacterClassView.symbols: '!@# 符号',
  };

  final GeneratorLimitsView limits;
  final int length;
  final CharacterClassesView classes;
  final bool showExclusions;
  final bool excludeSimilar;
  final bool compactLayout;
  final TextEditingController excludedController;
  final ValueChanged<int> onLengthChanged;
  final VoidCallback onDragStart;
  final ValueChanged<int> onDragEnd;
  final void Function(CharacterClassView charClass, bool selected)
  onToggleClass;
  final VoidCallback onToggleExclusions;
  final ValueChanged<bool> onExcludeSimilarChanged;
  final VoidCallback onExcludedChanged;

  static String _lengthLabel(int length) => '$length 个字符';

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final choices = _characterTypes.entries.toList();
    final shortChoices = _shortCharacterTypes.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        _lengthSection(ui),
        if (!compactLayout)
          LayoutBuilder(
            builder: (_, box) {
              final fourColumns = box.maxWidth >= KGenerator.desktopWidth - 80;
              if (fourColumns) {
                return Row(
                  spacing: KSpace.xs,
                  children: [
                    for (final choice in shortChoices)
                      Expanded(
                        child: KToggleChoice(
                          label: choice.value,
                          pill: true,
                          compact: true,
                          showCheck: false,
                          value: generatorCharacterClassesContains(
                            classes: classes,
                            class_: choice.key,
                          ),
                          onChanged: (selected) =>
                              onToggleClass(choice.key, selected),
                        ),
                      ),
                  ],
                );
              }
              return Column(
                spacing: KSpace.sm,
                children: [
                  for (var i = 0; i < choices.length; i += 2)
                    Row(
                      spacing: KSpace.sm,
                      children: [
                        for (final choice in choices.skip(i).take(2))
                          Expanded(
                            child: KToggleChoice(
                              label: choice.value,
                              pill: true,
                              value: generatorCharacterClassesContains(
                                classes: classes,
                                class_: choice.key,
                              ),
                              onChanged: (selected) =>
                                  onToggleClass(choice.key, selected),
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          )
        else
          for (var i = 0; i < choices.length; i += 2)
            Row(
              spacing: KSpace.sm,
              children: [
                for (final choice in choices.skip(i).take(2))
                  Expanded(
                    child: KToggleChoice(
                      label: choice.value,
                      pill: true,
                      value: generatorCharacterClassesContains(
                        classes: classes,
                        class_: choice.key,
                      ),
                      onChanged: (selected) =>
                          onToggleClass(choice.key, selected),
                    ),
                  ),
              ],
            ),
        _exclusionsSection(ui, c),
      ],
    );
  }

  Widget _lengthSection(KUi ui) {
    final c = ui.colors;
    return Column(
      children: [
        Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: Text(
                '密码长度',
                style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
              ),
            ),
            Text(
              _lengthLabel(length),
              style: ui
                  .style(ui.type.fieldLabel, color: c.primary)
                  .copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontWeight: KTypeTokens.semibold,
                  ),
            ),
          ],
        ),
        KSlider(
          key: const Key('generator-length'),
          label: '密码长度',
          value: length,
          min: limits.minLength,
          max: limits.maxLength,
          valueText: _lengthLabel,
          onChanged: onLengthChanged,
          onDragStart: onDragStart,
          onDragEnd: onDragEnd,
        ),
      ],
    );
  }

  Widget _exclusionsSection(KUi ui, KColors c) => DecoratedBox(
    decoration: kCornerDecoration(
      color: ui.liquid
          ? c.surface.withValues(alpha: ui.liquidTone.settingsCard)
          : c.surface,
      borderRadius: BorderRadius.circular(KRadius.row),
      side: BorderSide(color: c.outline, width: KStroke.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: showExclusions,
          child: KListAction(
            key: const Key('generator-character-exclusions'),
            label: '字符排除',
            onPressed: onToggleExclusions,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.md,
                vertical: KSpace.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '字符排除',
                      style: ui.style(
                        ui.type.control,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                  RotatedBox(
                    quarterTurns: showExclusions ? 2 : 0,
                    child: GlyphIcon(
                      Glyph.chevron,
                      size: KIconSize.md,
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showExclusions) ...[
          Divider(height: KStroke.border, color: c.outline),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.md,
              vertical: KSpace.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.sm,
              children: _exclusionFields(ui, c),
            ),
          ),
        ],
      ],
    ),
  );

  List<Widget> _exclusionFields(KUi ui, KColors c) => [
    KSwitchRow(
      key: const Key('generator-exclude-similar'),
      compact: true,
      fill: Colors.transparent,
      title: '排除易混淆字符',
      subtitle: 'I、l、O、o、0、1',
      value: excludeSimilar,
      onChanged: onExcludeSimilarChanged,
    ),
    Row(
      spacing: KSpace.md,
      children: [
        Text(
          '排除指定字符',
          style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
        ),
        Expanded(
          child: KInputSurface(
            key: const Key('generator-excluded'),
            controller: excludedController,
            semanticLabel: '排除指定字符',
            pill: true,
            compact: true,
            textAlign: TextAlign.end,
            hint: '例如 @#%',
            onChanged: (_) => onExcludedChanged(),
          ),
        ),
      ],
    ),
  ];
}

class GeneratorPhraseOptions extends StatelessWidget {
  const GeneratorPhraseOptions({
    super.key,
    required this.limits,
    required this.words,
    required this.separator,
    required this.onWordsChanged,
    required this.onSeparatorChanged,
  });

  static const _separators = {
    GeneratorSeparatorView.hyphen: '连字符 -',
    GeneratorSeparatorView.dot: '圆点 .',
    GeneratorSeparatorView.space: '空格',
  };

  final GeneratorLimitsView limits;
  final int words;
  final GeneratorSeparatorView separator;
  final ValueChanged<int> onWordsChanged;
  final ValueChanged<GeneratorSeparatorView> onSeparatorChanged;

  static String _wordLabel(int words) => '$words 个单词';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: KSpace.md,
    children: [
      KSelectRow(
        key: const Key('generator-words'),
        compact: true,
        fill: Colors.transparent,
        title: '单词数量',
        value: words,
        options: {
          for (var value = limits.minWords; value <= limits.maxWords; value++)
            value: _wordLabel(value),
        },
        onChanged: onWordsChanged,
      ),
      KSelectRow(
        key: const Key('generator-separator'),
        compact: true,
        fill: Colors.transparent,
        title: '分隔符',
        value: separator,
        options: _separators,
        onChanged: onSeparatorChanged,
      ),
    ],
  );
}
