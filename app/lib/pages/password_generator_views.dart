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
    this.copied = false,
    required this.status,
    required this.invalid,
    required this.onRegenerate,
    required this.onCopy,
  });

  final GeneratorCandidateView? candidate;
  final bool dragging;
  final bool copying;
  final bool copied;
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
        padding: const EdgeInsets.symmetric(vertical: KSpace.xs),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: KGenerator.candidateMinHeight - KSpace.sm,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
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
        ),
      ),
    );
    final canCopy = candidate != null && !dragging && !copying;
    final radius = BorderRadius.circular(
      ui.liquid ? KRadius.liquidCard : KRadius.control,
    );
    return ClipRSuperellipse(
      borderRadius: radius,
      child: Container(
        decoration: kCornerDecoration(
          color: c.container,
          borderRadius: radius,
          side: BorderSide(color: c.outline, width: KStroke.border),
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
          child: Row(
            spacing: KSpace.sm,
            children: [
              Text(
                '候选密码',
                style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
              ),
              if (copied)
                Semantics(
                  liveRegion: true,
                  child: const KStatusChip(
                    label: '已复制',
                    tone: KStatusTone.success,
                    pill: true,
                  ),
                ),
            ],
          ),
        ),
        KIconAction(
          key: const Key('generator-regenerate'),
          label: '重新生成',
          glyph: Glyph.refresh,
          style: KIconActionStyle.generatorResult,
          onPressed: onRegenerate,
        ),
        KIconAction(
          key: const Key('generator-copy'),
          label: '复制候选密码',
          glyph: copied ? Glyph.check : Glyph.copy,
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
    required this.excludeSimilar,
    required this.excludedText,
    required this.onLengthChanged,
    required this.onDragStart,
    required this.onDragEnd,
    required this.onToggleClass,
    required this.onOpenExclusions,
  });

  static const _pillLabels = {
    CharacterClassView.uppercase: 'A-Z',
    CharacterClassView.lowercase: 'a-z',
    CharacterClassView.digits: '0-9',
    CharacterClassView.symbols: '!@#',
  };

  static const _semanticLabels = {
    CharacterClassView.uppercase: '大写字母',
    CharacterClassView.lowercase: '小写字母',
    CharacterClassView.digits: '数字',
    CharacterClassView.symbols: '符号',
  };

  final GeneratorLimitsView limits;
  final int length;
  final CharacterClassesView classes;
  final bool excludeSimilar;
  final String excludedText;
  final ValueChanged<int> onLengthChanged;
  final VoidCallback onDragStart;
  final ValueChanged<int> onDragEnd;
  final void Function(CharacterClassView charClass, bool selected)
  onToggleClass;
  final VoidCallback onOpenExclusions;

  static String _lengthLabel(int length) => '$length 个字符';

  (String label, bool active) _exclusionsSummary() {
    final customCount = excludedText.trim().runes.length;
    if (excludeSimilar && customCount > 0) return ('易混淆 + $customCount', true);
    if (excludeSimilar) return ('易混淆', true);
    if (customCount > 0) return ('$customCount 字符', true);
    return ('未设置', false);
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        _lengthSection(ui),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.sm,
          children: [
            _classesHeader(ui, c),
            Row(
              spacing: KSpace.xs,
              children: [
                for (final choice in _pillLabels.entries)
                  Expanded(
                    child: KToggleChoice(
                      label: choice.value,
                      semanticLabel: _semanticLabels[choice.key],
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
            ),
          ],
        ),
      ],
    );
  }

  Widget _classesHeader(KUi ui, KColors c) {
    final (summary, active) = _exclusionsSummary();
    return Row(
      spacing: KSpace.sm,
      children: [
        Expanded(
          child: Text(
            '包含字符',
            style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: c.container,
            borderRadius: BorderRadius.circular(KRadius.pill),
            border: Border.all(color: c.outline, width: KStroke.border),
          ),
          child: KListAction(
            key: const Key('generator-character-exclusions'),
            label: '排除字符，$summary',
            cornerRadius: KRadius.pill,
            minHeight: KControlShared.circleFace,
            onPressed: onOpenExclusions,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: KSpace.md,
                end: KSpace.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.xs,
                children: [
                  Text(
                    '排除字符',
                    style: ui.style(ui.type.caption, color: c.onSurface),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: active ? c.primaryContainer : c.containerHigh,
                      borderRadius: BorderRadius.circular(KRadius.pill),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KControlShared.chipPadH,
                        vertical: KControlShared.chipPadV,
                      ),
                      child: Text(
                        summary,
                        style: ui.style(
                          ui.type.caption,
                          color: active
                              ? c.onPrimaryContainer
                              : c.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  GlyphIcon(
                    Glyph.chevronRight,
                    size: KIconSize.sm,
                    color: c.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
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
}

class GeneratorExclusionsDialog extends StatelessWidget {
  const GeneratorExclusionsDialog({
    super.key,
    required this.compact,
    required this.excludeSimilar,
    required this.excludedController,
    this.error,
    required this.onExcludeSimilarChanged,
    required this.onExcludedChanged,
    required this.onClose,
  });

  final bool compact;
  final bool excludeSimilar;
  final TextEditingController excludedController;
  final String? error;
  final ValueChanged<bool> onExcludeSimilarChanged;
  final VoidCallback onExcludedChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return KDialogShell(
      key: const Key('generator-exclusions-dialog'),
      title: '排除字符',
      compact: compact,
      maxWidth: KGenerator.desktopWidth,
      onClose: onClose,
      footer: KButton(
        '完成',
        key: const Key('generator-exclusions-done'),
        kind: KButtonKind.primary,
        capsule: true,
        onPressed: onClose,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.md,
        children: [
          KSheetGroup(
            children: [
              KSwitchRow(
                key: const Key('generator-exclude-similar'),
                title: '排除易混淆字符',
                subtitle: 'I、l、O、o、0、1',
                value: excludeSimilar,
                onChanged: onExcludeSimilarChanged,
              ),
            ],
          ),
          KField(
            fieldKey: const Key('generator-excluded'),
            label: '排除指定字符',
            hint: '例如 @#%',
            controller: excludedController,
            reserveValidationSpace: false,
            error: error,
            onChanged: (_) => onExcludedChanged(),
          ),
        ],
      ),
    );
  }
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
  Widget build(BuildContext context) => KSheetGroup(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.xs,
        ),
        child: KSelectRow(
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
      ),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.xs,
        ),
        child: KSelectRow(
          key: const Key('generator-separator'),
          compact: true,
          fill: Colors.transparent,
          title: '分隔符',
          value: separator,
          options: _separators,
          onChanged: onSeparatorChanged,
        ),
      ),
    ],
  );
}
