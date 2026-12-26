import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/generator.dart';
import '../src/rust/api/ui.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'password_generator_views.dart';

class PasswordGeneratorPanel extends StatefulWidget {
  const PasswordGeneratorPanel({
    super.key,
    required String session,
    required this.host,
    required this.compact,
    required this.onClose,
    this.onUse,
  }) : session = onUse == null ? null : session;

  const PasswordGeneratorPanel.standalone({
    super.key,
    required this.host,
    required this.compact,
    required this.onClose,
  }) : session = null,
       onUse = null;

  final String? session;
  final EffectHost host;
  final bool compact;
  final VoidCallback onClose;
  final ValueChanged<BigInt>? onUse;

  @override
  State<PasswordGeneratorPanel> createState() => _PasswordGeneratorPanelState();
}

enum _Mode { random, phrase }

class _PasswordGeneratorPanelState extends State<PasswordGeneratorPanel> {
  final _excluded = TextEditingController();
  late final GeneratorLimitsView _limits;
  late int _length;
  late int _words;
  late CharacterClassesView _classes;
  late bool _excludeSimilar;
  late GeneratorSeparatorView _separator;

  _Mode _mode = _Mode.random;
  GeneratorCandidateView? _candidate;
  String _status = '';
  bool _invalid = false;
  bool _dragging = false;
  bool _copying = false;
  bool _copied = false;
  Timer? _copiedTimer;

  CharacterClassesView _initialClasses(int bits) {
    try {
      return generatorCharacterClassesFromBits(bits: bits);
    } on GeneratorErrorView {
      return generatorCharacterClassesAll();
    }
  }

  @override
  void initState() {
    super.initState();
    _limits = generatorLimits();
    _length = _limits.defaultLength;
    _words = _limits.defaultWords;
    _classes = _initialClasses(_limits.defaultClasses);
    _excludeSimilar = _limits.defaultExcludeSimilar;
    _separator = _limits.defaultSeparator;
    _generate();
  }

  void _generate() {
    _copiedTimer?.cancel();
    _copied = false;
    _candidate = null;
    try {
      _candidate = switch (_mode) {
        _Mode.random => generatorGenerateRandom(
          session: widget.session,
          length: _length,
          classes: generatorCharacterClassesBits(
            classes: generatorCharacterClassesValidate(classes: _classes),
          ),
          excludeSimilar: _excludeSimilar,
          excluded: _excluded.text,
        ),
        _Mode.phrase => generatorGeneratePhrase(
          session: widget.session,
          words: _words,
          separator: _separator,
        ),
      };
      _invalid = false;
      _status = '';
    } on GeneratorErrorView catch (error) {
      _invalid = true;
      _status = _errorText(error);
    }
  }

  String _errorText(GeneratorErrorView error) {
    final l = context.l10n;
    return switch (error) {
      GeneratorErrorView.invalidExcludedChars => l.generatorExcludedInvalid(
        _limits.maxExcludedChars,
      ),
      GeneratorErrorView.emptyCharacterClass => l.generatorEmptyCharacterClass,
      GeneratorErrorView.invalidOptions => l.generatorInvalidOptions,
      GeneratorErrorView.staleSession =>
        widget.session == null
            ? l.generatorStaleSession
            : l.generatorVaultLocked,
      GeneratorErrorView.candidateExpired => l.generatorCandidateExpired,
      GeneratorErrorView.randomUnavailable => l.generatorRandomUnavailable,
    };
  }

  void _change(VoidCallback change) {
    setState(() {
      change();
      _generate();
    });
  }

  void _toggleClass(CharacterClassView charClass, bool selected) {
    setState(() {
      try {
        _classes = generatorCharacterClassesToggle(
          classes: _classes,
          class_: charClass,
          selected: selected,
        );
        _generate();
      } on GeneratorErrorView catch (error) {
        _copiedTimer?.cancel();
        _copied = false;
        _invalid = true;
        _status = _errorText(error);
      }
    });
  }

  void _setLength(int length) {
    setState(() {
      _length = length;
      if (!_dragging) _generate();
    });
  }

  Future<void> _copy() async {
    final candidate = _candidate;
    if (candidate == null || _copying || _dragging) return;
    _copiedTimer?.cancel();
    setState(() {
      _copying = true;
      _copied = false;
      _status = '';
    });
    try {
      final outcome = await generatorCopy(
        session: widget.session,
        id: candidate.id,
      );
      if (!mounted || !identical(candidate, _candidate)) return;
      switch (outcome) {
        case ClipboardCopyOutcomeView_Copied():
          setState(() {
            _invalid = false;
            _copied = true;
            _status = '';
          });
          _copiedTimer = Timer(KDurations.copied, () {
            if (mounted) setState(() => _copied = false);
          });
        case ClipboardCopyOutcomeView_Failed():
          setState(() {
            _invalid = true;
            _copied = false;
            _status = context.l10n.generatorCopyFailed;
          });
      }
    } on GeneratorErrorView catch (error) {
      if (mounted && identical(_candidate, candidate)) {
        setState(() {
          _candidate = null;
          _copied = false;
          _status = _errorText(error);
          _invalid = true;
        });
      }
    } on Object {
      if (mounted && identical(_candidate, candidate)) {
        setState(() {
          _copied = false;
          _status = context.l10n.generatorCopyFailed;
          _invalid = true;
        });
      }
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    final candidate = _candidate;
    if (candidate != null) {
      generatorDiscard(session: widget.session, id: candidate.id);
    }
    _candidate = null;
    _excluded.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final use = widget.onUse;
    final candidate = _candidate;
    return KDialogShell(
      key: const Key('password-generator'),
      title: l.menuGenerator,
      compact: widget.compact,
      scrollable: false,
      expandBody: true,
      bodyPadding: EdgeInsets.zero,
      maxWidth: widget.compact ? double.infinity : KGenerator.desktopWidth,
      maxHeight: widget.compact
          ? KGenerator.compactHeight
          : KGenerator.desktopHeight,
      closeKey: const Key('generator-close'),
      closeLabel: l.workspaceCloseGenerator,
      focusClose: true,
      onClose: widget.onClose,
      leading: Container(
        width: KIconSize.entrySlot,
        height: KIconSize.entrySlot,
        alignment: Alignment.center,
        decoration: kCornerDecoration(
          color: ui.colors.tealC,
          borderRadius: BorderRadius.circular(KRadius.control),
        ),
        child: IdentityGlyphIcon(
          IdentityGlyph.passwordGenerate,
          size: KIconSize.md,
          color: ui.colors.onTealC,
        ),
      ),
      footerDivider: use != null,
      footer: use == null
          ? null
          : KButton(
              l.generatorUsePassword,
              key: const Key('generator-use'),
              kind: KButtonKind.primary,
              capsule: true,
              onPressed: candidate == null || _dragging
                  ? null
                  : () => use(candidate.id),
            ),
      child: _body(),
    );
  }

  Future<void> _openExclusionsModal() async {
    StateSetter? refreshModal;
    await Navigator.of(context).push(
      KModalRoute<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: context.l10n.generatorExcludeChars,
        sheetTransition: widget.compact,
        builder: (modalContext) => StatefulBuilder(
          builder: (modalContext, setModalState) {
            refreshModal = setModalState;
            return GeneratorExclusionsDialog(
              compact: widget.compact,
              excludeSimilar: _excludeSimilar,
              excludedController: _excluded,
              error: _invalid && _status.isNotEmpty ? _status : null,
              onExcludeSimilarChanged: (value) {
                _change(() => _excludeSimilar = value);
                refreshModal?.call(() {});
              },
              onExcludedChanged: () {
                setState(_generate);
                refreshModal?.call(() {});
              },
              onClose: () => Navigator.of(modalContext).pop(),
            );
          },
        ),
      ),
    );
    refreshModal = null;
  }

  Widget _body() {
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.lg,
        KSpace.md,
        KSpace.lg,
        KSpace.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSegmentedChoice(
            options: {
              _Mode.random: context.l10n.generatorModeRandom,
              _Mode.phrase: context.l10n.generatorModePhrase,
            },
            selected: _mode,
            onSelected: (mode) {
              if (_mode == mode) return;
              _change(() {
                _dragging = false;
                _mode = mode;
              });
            },
          ),
          const SizedBox(height: KSpace.md),
          GeneratorResultCard(
            candidate: _candidate,
            dragging: _dragging,
            copying: _copying,
            copied: _copied,
            status: _status,
            invalid: _invalid,
            onRegenerate: () => setState(_generate),
            onCopy: _copy,
          ),
        ],
      ),
    );
    final options = _mode == _Mode.random
        ? GeneratorRandomOptions(
            limits: _limits,
            length: _length,
            classes: _classes,
            excludeSimilar: _excludeSimilar,
            excludedText: _excluded.text,
            onLengthChanged: _setLength,
            onDragStart: () => setState(() => _dragging = true),
            onDragEnd: (length) => _change(() {
              _dragging = false;
              _length = length;
            }),
            onToggleClass: _toggleClass,
            onOpenExclusions: _openExclusionsModal,
          )
        : GeneratorPhraseOptions(
            limits: _limits,
            words: _words,
            separator: _separator,
            onWordsChanged: (value) => _change(() => _words = value),
            onSeparatorChanged: (value) => _change(() => _separator = value),
          );
    final divider = Divider(
      height: KStroke.border,
      color: KUi.of(context).colors.outline,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        divider,
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(KSpace.lg),
            child: options,
          ),
        ),
      ],
    );
  }
}
