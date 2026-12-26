import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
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
            _headerRow(context.l10n, ui, canCopy),
            if (canCopy)
              KListAction(
                key: const Key('generator-candidate'),
                label: context.l10n.generatorCopyCandidate,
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

  Widget _headerRow(AppLocalizations l, KUi ui, bool canCopy) {
    final c = ui.colors;
    return Row(
      spacing: KSpace.xs,
      children: [
        Expanded(
          child: Row(
            spacing: KSpace.sm,
            children: [
              Text(
                l.generatorCandidateTitle,
                style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
              ),
              if (copied)
                Semantics(
                  liveRegion: true,
                  child: KStatusChip(
                    label: l.commonCopied,
                    tone: KStatusTone.success,
                    pill: true,
                  ),
                ),
            ],
          ),
        ),
        KIconAction(
          key: const Key('generator-regenerate'),
          label: l.generatorRegenerate,
          glyph: Glyph.refresh,
          style: KIconActionStyle.generatorResult,
          onPressed: onRegenerate,
        ),
        KIconAction(
          key: const Key('generator-copy'),
          label: l.generatorCopyCandidate,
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

  String _semanticLabel(AppLocalizations l, CharacterClassView kind) =>
      switch (kind) {
        CharacterClassView.uppercase => l.generatorClassUppercase,
        CharacterClassView.lowercase => l.generatorClassLowercase,
        CharacterClassView.digits => l.generatorClassDigits,
        CharacterClassView.symbols => l.generatorClassSymbols,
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

  (String label, bool active) _exclusionsSummary(AppLocalizations l) {
    final customCount = excludedText.trim().runes.length;
    if (excludeSimilar && customCount > 0) {
      return (l.generatorExcludeSimilarPlusCount(customCount), true);
    }
    if (excludeSimilar) return (l.generatorExcludeSimilarShort, true);
    if (customCount > 0) {
      return (l.generatorExcludeCustomCount(customCount), true);
    }
    return (l.commonNotSet, false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        _lengthSection(l, ui),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.sm,
          children: [
            _classesHeader(l, ui, c),
            Row(
              spacing: KSpace.xs,
              children: [
                for (final choice in _pillLabels.entries)
                  Expanded(
                    child: KToggleChoice(
                      label: choice.value,
                      semanticLabel: _semanticLabel(l, choice.key),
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

  Widget _classesHeader(AppLocalizations l, KUi ui, KColors c) {
    final (summary, active) = _exclusionsSummary(l);
    return Row(
      spacing: KSpace.sm,
      children: [
        Expanded(
          child: Text(
            l.generatorIncludeChars,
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
            label: l.generatorExcludeCharsA11y(summary),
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
                    l.generatorExcludeChars,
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

  Widget _lengthSection(AppLocalizations l, KUi ui) {
    final c = ui.colors;
    return Column(
      children: [
        Row(
          spacing: KSpace.sm,
          children: [
            Expanded(
              child: Text(
                l.generatorPasswordLength,
                style: ui.style(ui.type.fieldLabel, color: c.onSurfaceVariant),
              ),
            ),
            Text(
              l.generatorLengthCount(length),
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
          label: l.generatorPasswordLength,
          value: length,
          min: limits.minLength,
          max: limits.maxLength,
          valueText: l.generatorLengthCount,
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
    final l = context.l10n;
    return KDialogShell(
      key: const Key('generator-exclusions-dialog'),
      title: l.generatorExcludeChars,
      compact: compact,
      maxWidth: KGenerator.desktopWidth,
      onClose: onClose,
      footer: KButton(
        l.commonDone,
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
                title: l.generatorExcludeSimilarTitle,
                subtitle: 'I、l、O、o、0、1',
                value: excludeSimilar,
                onChanged: onExcludeSimilarChanged,
              ),
            ],
          ),
          KField(
            fieldKey: const Key('generator-excluded'),
            label: l.generatorExcludeCustomLabel,
            hint: l.generatorExcludeCustomHint,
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

  final GeneratorLimitsView limits;
  final int words;
  final GeneratorSeparatorView separator;
  final ValueChanged<int> onWordsChanged;
  final ValueChanged<GeneratorSeparatorView> onSeparatorChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final separators = {
      GeneratorSeparatorView.hyphen: l.generatorSeparatorHyphen,
      GeneratorSeparatorView.dot: l.generatorSeparatorDot,
      GeneratorSeparatorView.space: l.generatorSeparatorSpace,
    };
    return KSheetGroup(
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
            title: l.generatorWordsTitle,
            value: words,
            options: {
              for (
                var value = limits.minWords;
                value <= limits.maxWords;
                value++
              )
                value: l.generatorWordCount(value),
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
            title: l.generatorSeparatorTitle,
            value: separator,
            options: separators,
            onChanged: onSeparatorChanged,
          ),
        ),
      ],
    );
  }
}
