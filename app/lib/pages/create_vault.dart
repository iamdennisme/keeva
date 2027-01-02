import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/session.dart'
    show
        CreateVaultOutcomeView,
        createVaultValidated,
        pickCreateKeyFile,
        releaseCreateKeyFile;
import '../src/rust/api/session_views.dart';
import '../src/rust/api/vault.dart' show passwordStrength;
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'create_vault_sections.dart';
import 'remote_sources.dart';

typedef CreateVaultValidatedRunner = Future<CreateVaultOutcomeView> Function({
  required String name,
  required String master,
  required String confirmation,
  required CreateKeyFileModeView keyFileMode,
  required CreateDestinationView destination,
});

enum _CreateStep { location, info, keyFile }

class CreateVaultForm extends StatefulWidget {
  const CreateVaultForm({
    super.key,
    required this.onCancel,
    this.host,
    this.onSubmit,
    this.createVault,
    this.busy = false,
    this.error,
    this.errorCode,
    this.errorSeq = 0,
    this.remoteConnections = const [],
    this.initialDestination,
    this.onPickRemoteFolder,
    this.onPickExistingKeyFile,
    this.onReleaseExistingKeyFile,
  });

  final EffectHost? host;
  final Future<void> Function(Future<CreateVaultOutcomeView> Function() submit)?
  onSubmit;
  final CreateVaultValidatedRunner? createVault;
  final VoidCallback onCancel;
  final bool busy;
  final String? error;
  final OpenErrorView? errorCode;
  final int errorSeq;
  final List<ConnectionSummaryView> remoteConnections;
  final RemoteFolderPick? initialDestination;
  final Future<RemoteFolderPick?> Function(
    ConnectionSummaryView? initialConnection,
  )?
  onPickRemoteFolder;
  final Future<CreateKeyFilePickOutcomeView> Function()? onPickExistingKeyFile;
  final VoidCallback? onReleaseExistingKeyFile;

  @override
  State<CreateVaultForm> createState() => _CreateVaultFormState();
}

class _CreateVaultFormState extends State<CreateVaultForm> {
  final _name = TextEditingController();
  final _master = TextEditingController();
  final _confirm = TextEditingController();
  final _nameFocus = FocusNode();
  final _masterFocus = FocusNode();
  final _confirmFocus = FocusNode();
  final _cancelConfirm = KConfirmationController();

  late _CreateStep _step;
  late List<ConnectionSummaryView> _connections;
  RemoteFolderPick? _remoteDestination;

  CreateKeyFileModeView _keyFileMode = CreateKeyFileModeView.none;
  String? _existingKeyFileName;
  String? _existingKeyFileDir;
  String? _existingKeyError;
  bool _pickingKeyFile = false;

  int _score = 0;
  bool _revealMaster = false;
  bool _revealConfirm = false;
  bool _submitting = false;
  bool _nameTouched = false;
  bool _masterTouched = false;
  CreateValidationErrorView? _validationError;
  String? _duplicateNameError;
  int _lastErrorSeq = 0;
  String? _lastErrorMessage;

  bool get _isBusy => widget.busy || _submitting || _pickingKeyFile;

  @override
  void initState() {
    super.initState();
    _connections = List<ConnectionSummaryView>.from(widget.remoteConnections);
    _remoteDestination = widget.initialDestination;
    _step = _remoteDestination != null
        ? _CreateStep.info
        : _CreateStep.location;
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && mounted && !_nameTouched) {
        setState(() => _nameTouched = true);
      }
    });
    _masterFocus.addListener(() {
      if (!_masterFocus.hasFocus && mounted && !_masterTouched) {
        setState(() => _masterTouched = true);
      }
    });
    if (widget.error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleIncomingError();
      });
    }
  }

  void _handleIncomingError() {
    final err = widget.error;
    if (err == null) return;
    if (widget.errorSeq == _lastErrorSeq && err == _lastErrorMessage) return;
    _lastErrorSeq = widget.errorSeq;
    _lastErrorMessage = err;
    if (widget.errorCode == OpenErrorView.alreadyExists) {
      setState(() {
        _duplicateNameError = _l10n.createVaultAlreadyExists;
        _step = _CreateStep.info;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nameFocus.requestFocus();
      });
      return;
    }
    KStatusToast.show(context, err, tone: KToastTone.error);
  }

  @override
  void didUpdateWidget(CreateVaultForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remoteConnections != widget.remoteConnections) {
      _connections = List<ConnectionSummaryView>.from(widget.remoteConnections);
    }
    if (oldWidget.errorSeq != widget.errorSeq ||
        oldWidget.error != widget.error) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleIncomingError();
      });
    }
  }

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  String _pendingKeyFileName() {
    final trimmed = _name.text.trim();
    return trimmed.isEmpty ? _l10n.createDefaultKeyFileName : '$trimmed.keyx';
  }

  void _releaseExistingKey() {
    if (_existingKeyFileName == null) return;
    _existingKeyFileName = null;
    _existingKeyFileDir = null;
    _existingKeyError = null;
    final release = widget.onReleaseExistingKeyFile ?? releaseCreateKeyFile;
    release();
  }

  Future<void> _pickExistingKeyFile() async {
    if (_isBusy) return;
    setState(() {
      _pickingKeyFile = true;
      _existingKeyError = null;
    });
    try {
      final pick = widget.onPickExistingKeyFile ?? pickCreateKeyFile;
      final outcome = await pick();
      if (!mounted) return;
      switch (outcome) {
        case CreateKeyFilePickOutcomeView_Picked(
          :final displayName,
          :final directory,
        ):
          setState(() {
            _keyFileMode = CreateKeyFileModeView.existing;
            _existingKeyFileName = displayName;
            _existingKeyFileDir = directory;
            _existingKeyError = null;
          });
        case CreateKeyFilePickOutcomeView_Cancelled():
          break;
        case CreateKeyFilePickOutcomeView_Failed(:final error):
          setState(() => _existingKeyError = errorText(error, l10n: _l10n));
      }
    } on Object {
      if (mounted) {
        setState(() => _existingKeyError = _l10n.createExistingKeyReadError);
      }
    } finally {
      if (mounted) setState(() => _pickingKeyFile = false);
    }
  }

  void _onKeyFileModeChanged(CreateKeyFileModeView mode) {
    if (_isBusy) return;
    if (mode == CreateKeyFileModeView.existing) {
      unawaited(_pickExistingKeyFile());
      return;
    }
    if (mode == _keyFileMode) return;
    if (_keyFileMode == CreateKeyFileModeView.existing) {
      _releaseExistingKey();
    }
    setState(() {
      _keyFileMode = mode;
      _existingKeyError = null;
    });
  }

  Future<void> _chooseRemoteConnection(ConnectionSummaryView conn) async {
    if (_isBusy) return;
    RemoteFolderPick? picked;
    if (widget.onPickRemoteFolder case final picker?) {
      picked = await picker(conn);
    } else {
      picked = RemoteFolderPick(connection: conn, folderPath: '/');
    }
    if (!mounted || picked == null) return;
    setState(() {
      _remoteDestination = picked;
      _duplicateNameError = null;
      _step = _CreateStep.info;
    });
  }

  Future<void> _addStorage() async {
    final host = widget.host;
    if (host == null) return;
    await showRemoteSources(context, host: host, addStorageOnly: true);
    if (!mounted) return;
    try {
      final next = listConnections();
      setState(() => _connections = next);
    } on Object {
      // Keep current list on transient lookup failure.
    }
  }

  String? get _nameError {
    if (_duplicateNameError != null) return _duplicateNameError;
    if (_validationError == CreateValidationErrorView.emptyName) {
      return _l10n.createNameRequired;
    }
    if (_nameTouched && _name.text.trim().isEmpty) {
      return _l10n.createNameRequired;
    }
    return null;
  }

  String? get _masterError {
    if (_validationError == CreateValidationErrorView.emptyPassword) {
      return _l10n.accessErrorEmptyPassword;
    }
    if (_validationError == CreateValidationErrorView.passwordTooLong) {
      return errorText(OpenErrorView.passwordTooLong, l10n: _l10n);
    }
    if (_masterTouched && _master.text.isEmpty) {
      return _l10n.accessErrorEmptyPassword;
    }
    return null;
  }

  String? get _confirmError {
    if (_validationError ==
        CreateValidationErrorView.passwordConfirmationMismatch) {
      return _l10n.createPasswordMismatch;
    }
    if (_confirm.text.isNotEmpty && _confirm.text != _master.text) {
      return _l10n.createPasswordMismatch;
    }
    return null;
  }

  bool get _hasValidInfo =>
      _name.text.trim().isNotEmpty &&
      _master.text.isNotEmpty &&
      _confirm.text == _master.text;

  bool get _hasValidKeyFile => switch (_keyFileMode) {
    CreateKeyFileModeView.none => true,
    CreateKeyFileModeView.generate => true,
    CreateKeyFileModeView.existing => _existingKeyFileName != null,
  };

  bool get _canSubmit => _hasValidInfo && _hasValidKeyFile;

  void _focusForValidationError(CreateValidationErrorView error) {
    setState(() => _step = _CreateStep.info);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (error) {
        case CreateValidationErrorView.emptyName:
          _nameFocus.requestFocus();
        case CreateValidationErrorView.emptyPassword:
        case CreateValidationErrorView.passwordTooLong:
          _masterFocus.requestFocus();
        case CreateValidationErrorView.passwordConfirmationMismatch:
          _confirmFocus.requestFocus();
      }
    });
  }

  void _updateStrength(String value) {
    setState(() {
      _score = value.isEmpty ? 0 : passwordStrength(password: value).score;
      if (_validationError == CreateValidationErrorView.emptyPassword ||
          _validationError == CreateValidationErrorView.passwordTooLong ||
          _validationError ==
              CreateValidationErrorView.passwordConfirmationMismatch) {
        _validationError = null;
      }
    });
  }

  Future<void> _submit() async {
    if (_isBusy || !_canSubmit) return;
    setState(() {
      _revealMaster = false;
      _revealConfirm = false;
      _validationError = null;
      _duplicateNameError = null;
      _submitting = true;
    });
    KStatusToast.dismiss(context);
    final remote = _remoteDestination;
    final destination = remote == null
        ? const CreateDestinationView.local()
        : CreateDestinationView.remote(
            connectionId: remote.connection.id,
            folderPath: remote.folderPath,
          );
    final runner = widget.createVault ?? createVaultValidated;
    Future<CreateVaultOutcomeView> runValidated() => runner(
      name: _name.text,
      master: _master.text,
      confirmation: _confirm.text,
      keyFileMode: _keyFileMode,
      destination: destination,
    );
    try {
      if (widget.onSubmit case final onSubmit?) {
        await onSubmit(runValidated);
      } else {
        await runValidated();
      }
    } on CreateValidationErrorView catch (error) {
      if (!mounted) return;
      setState(() => _validationError = error);
      _focusForValidationError(error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _clearPasswords() {
    _master.clear();
    _confirm.clear();
  }

  bool get _hasDraftInput =>
      _name.text.isNotEmpty ||
      _master.text.isNotEmpty ||
      _confirm.text.isNotEmpty ||
      _keyFileMode != CreateKeyFileModeView.none;

  void _handleBack() {
    if (_isBusy) return;
    switch (_step) {
      case _CreateStep.location:
        unawaited(_cancel());
      case _CreateStep.info:
        setState(() => _step = _CreateStep.location);
      case _CreateStep.keyFile:
        setState(() => _step = _CreateStep.info);
    }
  }

  Future<void> _cancel() async {
    if (_isBusy) return;
    if (_hasDraftInput) {
      final confirmed = await _cancelConfirm.ask(
        context,
        title: _l10n.createAbandonTitle,
        detail: _l10n.createAbandonDetail,
        cancel: _l10n.createAbandonCancel,
        action: _l10n.commonDiscard,
        danger: true,
      );
      if (!mounted || !confirmed) return;
    }
    _releaseExistingKey();
    _clearPasswords();
    setState(() {
      _keyFileMode = CreateKeyFileModeView.none;
      _validationError = null;
    });
    widget.onCancel();
  }

  String get _pageTitle => _step == _CreateStep.keyFile
      ? _l10n.createStepKeyFileTitle
      : _l10n.createTitle;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    return KWindowChrome.systemOverlay(
      brightness: Theme.of(context).brightness,
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _handleBack();
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _handleBack,
          },
          child: FocusScope(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                KWindowChrome.titlebarDragBand(context),
                KAccessStage(
                  centerVertically: !compact,
                  topBar: compact ? _buildCompactTopBar() : null,
                  child: _buildContent(compact: compact),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeyFileInfoButton({required bool compact}) {
    final ui = KUi.of(context);
    return KMenuAnchor(
      alignEnd: true,
      outerWidth: KPopover.infoWidth,
      menuChildren: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KSpace.sm,
            vertical: KSpace.xs,
          ),
          child: Text(
            _l10n.createKeyLocalOnlyNote,
            key: const Key('create-key-local-only-popover'),
            style: ui.style(ui.type.caption, color: ui.colors.onSurface),
          ),
        ),
      ],
      builder: (_, menu) => KIconAction(
        key: const Key('create-key-local-only-tip'),
        glyph: Glyph.info,
        label: _l10n.createKeyLocalOnlyNote,
        showTooltip: false,
        style: compact
            ? KIconActionStyle.liquidToolbar
            : KIconActionStyle.frostedClose,
        onPressed: _isBusy
            ? null
            : () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }

  Widget _buildCompactTopBar() => KPageHeader(
    compact: true,
    title: _pageTitle,
    leading: KIconAction(
      key: const Key('create-cancel'),
      label: _l10n.commonBack,
      glyph: Glyph.back,
      style: KIconActionStyle.liquidToolbar,
      onPressed: _isBusy ? null : _handleBack,
    ),
    trailing: _step == _CreateStep.keyFile
        ? _buildKeyFileInfoButton(compact: true)
        : null,
  );

  Widget _buildDesktopHeader() => Row(
    spacing: KSpace.sm,
    children: [
      KIconAction(
        key: const Key('create-back'),
        label: _l10n.commonBack,
        glyph: Glyph.back,
        style: KIconActionStyle.frostedClose,
        onPressed: _isBusy ? null : _handleBack,
      ),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            _pageTitle,
            textAlign: TextAlign.center,
            style: KUi.of(context).style(KTypeTokens.pageTitle),
          ),
        ),
      ),
      if (_step == _CreateStep.keyFile)
        _buildKeyFileInfoButton(compact: false)
      else
        SizedBox(width: KUi.of(context).metrics.target),
    ],
  );

  Widget? _buildPrimaryCta() => switch (_step) {
    _CreateStep.location => null,
    _CreateStep.info => KButton(
      _l10n.commonNext,
      key: const Key('create-step2-next'),
      kind: KButtonKind.primary,
      layout: KButtonLayout.form,
      onPressed: !_isBusy && _hasValidInfo
          ? () => setState(() => _step = _CreateStep.keyFile)
          : null,
    ),
    _CreateStep.keyFile => KButton(
      _isBusy ? _l10n.createSubmitting : _l10n.createSubmit,
      key: const Key('create-submit'),
      kind: KButtonKind.primary,
      layout: KButtonLayout.form,
      busy: _isBusy,
      onPressed: !_isBusy && _canSubmit ? () => unawaited(_submit()) : null,
    ),
  };

  int get _stepNumber => switch (_step) {
    _CreateStep.location => 1,
    _CreateStep.info => 2,
    _CreateStep.keyFile => 3,
  };

  Widget _buildStepIndicator(BuildContext context) => Align(
    alignment: Alignment.center,
    child: KStatusChip(
      key: const Key('create-step-indicator'),
      label: '$_stepNumber / 3',
      tone: KStatusTone.neutral,
      pill: true,
    ),
  );

  Widget _buildContent({required bool compact}) {
    final stepBody = switch (_step) {
      _CreateStep.location => CreateLocationStep(
        connections: _connections,
        busy: _isBusy,
        canAddStorage: widget.host != null,
        onSelectLocal: () {
          if (_isBusy) return;
          setState(() {
            _remoteDestination = null;
            _duplicateNameError = null;
            _step = _CreateStep.info;
          });
        },
        onSelectConnection: (conn) => unawaited(_chooseRemoteConnection(conn)),
        onAddStorage: () => unawaited(_addStorage()),
      ),
      _CreateStep.info => _buildInfoStep(showPrimaryButton: compact),
      _CreateStep.keyFile => CreateKeyFileStep(
        mode: _keyFileMode,
        pendingKeyFileName: _pendingKeyFileName(),
        existingFileName: _existingKeyFileName,
        existingFileDirectory: _existingKeyFileDir,
        existingKeyError: _existingKeyError,
        busy: _isBusy,
        canSubmit: _canSubmit,
        showPrimaryButton: compact,
        onModeChanged: _onKeyFileModeChanged,
        onPickExistingKeyFile: () => unawaited(_pickExistingKeyFile()),
        onSubmit: () => unawaited(_submit()),
      ),
    };
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildStepIndicator(context),
          const SizedBox(height: KSpace.md),
          stepBody,
        ],
      );
    }
    final cta = _buildPrimaryCta();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDesktopHeader(),
        const SizedBox(height: KSpace.sm),
        _buildStepIndicator(context),
        const SizedBox(height: KSpace.lg),
        stepBody,
        if (cta != null) ...[const SizedBox(height: KSpace.xl), cta],
      ],
    );
  }

  Widget _buildInfoStep({required bool showPrimaryButton}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CreateChosenLocationRow(
        remoteDestination: _remoteDestination,
        busy: _isBusy,
        onChangeLocation: () => setState(() => _step = _CreateStep.location),
      ),
      const SizedBox(height: KSpace.fieldGap),
      KField(
        label: _l10n.remoteWebdavName,
        fieldKey: const Key('create-name'),
        controller: _name,
        focusNode: _nameFocus,
        error: _nameError,
        reserveValidationSpace: false,
        onChanged: (_) => setState(() {
          _duplicateNameError = null;
          if (_validationError == CreateValidationErrorView.emptyName) {
            _validationError = null;
          }
        }),
        onSubmitted: (_) => _masterFocus.requestFocus(),
        autofocus: !KUi.of(context).touch,
        enabled: !_isBusy,
      ),
      const SizedBox(height: KSpace.fieldGap),
      CreateSecretField(
        label: _l10n.unlockMasterPassword,
        fieldKey: const Key('create-password'),
        toggleKey: const Key('toggle-create-password-visibility'),
        showTooltip: _l10n.unlockShowMasterPassword,
        hideTooltip: _l10n.unlockHideMasterPassword,
        controller: _master,
        focusNode: _masterFocus,
        error: _masterError,
        reveal: _revealMaster,
        busy: _isBusy,
        onChanged: _updateStrength,
        onSubmitted: (_) => _confirmFocus.requestFocus(),
        onToggleReveal: () => setState(() => _revealMaster = !_revealMaster),
      ),
      const SizedBox(height: KSpace.sm),
      KStrengthMeter(empty: _master.text.isEmpty, score: _score),
      const SizedBox(height: KSpace.fieldGap),
      CreateSecretField(
        label: _l10n.createConfirmPassword,
        fieldKey: const Key('create-confirm'),
        toggleKey: const Key('toggle-create-confirm-visibility'),
        showTooltip: _l10n.createShowConfirmPassword,
        hideTooltip: _l10n.createHideConfirmPassword,
        controller: _confirm,
        focusNode: _confirmFocus,
        error: _confirmError,
        reveal: _revealConfirm,
        busy: _isBusy,
        onChanged: (_) => setState(() {
          if (_validationError ==
              CreateValidationErrorView.passwordConfirmationMismatch) {
            _validationError = null;
          }
        }),
        onSubmitted: (_) {
          if (_hasValidInfo && !_isBusy) {
            setState(() => _step = _CreateStep.keyFile);
          }
        },
        onToggleReveal: () => setState(() => _revealConfirm = !_revealConfirm),
      ),
      if (showPrimaryButton) ...[
        const SizedBox(height: KSpace.lg),
        KButton(
          _l10n.commonNext,
          key: const Key('create-step2-next'),
          kind: KButtonKind.primary,
          layout: KButtonLayout.form,
          onPressed: !_isBusy && _hasValidInfo
              ? () => setState(() => _step = _CreateStep.keyFile)
              : null,
        ),
      ],
    ],
  );

  @override
  void dispose() {
    _releaseExistingKey();
    _cancelConfirm.dispose();
    _clearPasswords();
    _nameFocus.dispose();
    _masterFocus.dispose();
    _confirmFocus.dispose();
    _name.dispose();
    _master.dispose();
    _confirm.dispose();
    super.dispose();
  }
}
