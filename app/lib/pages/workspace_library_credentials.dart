import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/vault.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'draft_save_feedback.dart';
import 'shared/core_labels.dart';
import 'shared/settings_feedback.dart';
import 'workspace_library_credentials_views.dart';

enum _CredentialDialogMode { password, keyFile }

class LibraryCredentialsForm extends StatefulWidget {
  const LibraryCredentialsForm({
    super.key,
    this.session,
    required this.compact,
    required this.enabled,
    required this.existingKeyFileName,
    required this.onStateChanged,
    required this.onPickKeyFile,
    required this.onGenerateKeyFile,
    required this.onReleaseKeyFile,
    required this.onSubmit,
    required this.onVerify,
    required this.onSaved,
    required this.verifying,
    this.onValidate,
  });

  final String? session;
  final bool compact, enabled, verifying;
  final String? existingKeyFileName;
  final void Function({required bool busy, required String? issue})
  onStateChanged;
  final VoidCallback onSaved;
  final Future<LibraryKeyFile?> Function() onPickKeyFile, onGenerateKeyFile;
  final Future<void> Function(BigInt reference) onReleaseKeyFile;
  final LibraryCredentialValidator? onValidate;
  final LibraryCredentialSubmitter onSubmit;
  final Future<CredentialSaveResult> Function() onVerify;

  @override
  State<LibraryCredentialsForm> createState() => LibraryCredentialsFormState();
}

class LibraryCredentialsFormState extends State<LibraryCredentialsForm> {
  final _verifyFocus = FocusNode();
  bool _dialogOpen = false;
  bool _saving = false;
  String? _submitIssueMessage;

  bool get isBusy => _dialogOpen || _saving;
  bool get hasUnsubmittedInput => _dialogOpen;

  void _report() {
    widget.onStateChanged(busy: isBusy, issue: _submitIssueMessage);
  }

  Future<void> _openDialog(_CredentialDialogMode mode) async {
    if (!widget.enabled || isBusy || widget.verifying) return;
    final session = widget.session;
    setState(() {
      _dialogOpen = true;
      _submitIssueMessage = null;
    });
    _report();
    bool saved = false;
    bool verify = false;
    String? issueMessage;
    try {
      final result = await Navigator.of(context).push(
        confirmationRoute<({bool saved, bool verify, String? issue})>(
          context,
          cancelled: (saved: false, verify: false, issue: null),
          barrierDismissible: false,
          barrierLabel: mode == _CredentialDialogMode.password
              ? context.l10n.credentialsCloseChangePassword
              : context.l10n.credentialsCloseKeyFile,
          sheetTransition:
              MediaQuery.sizeOf(context).width < KBreakpoint.medium,
          builder: (close) => _LibraryCredentialDialog(
            mode: mode,
            session: session,
            compact: widget.compact,
            existingKeyFileName: widget.existingKeyFileName,
            onPickKeyFile: widget.onPickKeyFile,
            onGenerateKeyFile: widget.onGenerateKeyFile,
            onReleaseKeyFile: widget.onReleaseKeyFile,
            onValidate: widget.onValidate,
            onSubmit: widget.onSubmit,
            onClose: close,
          ),
        ),
      );
      if (result != null) {
        saved = result.saved;
        verify = result.verify;
        issueMessage = result.issue;
      }
    } finally {
      if (mounted && widget.session == session) {
        setState(() {
          _dialogOpen = false;
          _submitIssueMessage = issueMessage;
        });
        _report();
      }
    }
    if (!mounted || widget.session != session) return;
    if (saved && !verify) widget.onSaved();
  }

  Future<void> _verifyPending() async {
    if (!widget.enabled || isBusy || !widget.verifying) return;
    final l = context.l10n;
    final session = widget.session;
    setState(() {
      _saving = true;
      _submitIssueMessage = null;
    });
    _report();
    CredentialSaveResult result;
    String? fallbackMessage;
    try {
      result = await widget.onVerify();
    } on DraftSaveIssueView catch (issue) {
      result = (issue: issue, verify: false);
    } on Exception {
      fallbackMessage = l.credentialsSaveStatusUnknown;
      result = (issue: null, verify: true);
    }
    if (!mounted || widget.session != session) return;
    final issueMessage =
        fallbackMessage ??
        (result.issue != null
            ? draftSaveIssueText(result.issue!, l10n: context.l10n)
            : null);
    setState(() {
      _saving = false;
      _submitIssueMessage = issueMessage;
    });
    _report();
    if (result.issue == null && fallbackMessage == null && !result.verify) {
      widget.onSaved();
    }
  }

  @override
  void dispose() {
    _verifyFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final existing = widget.existingKeyFileName;
    final canOpen = widget.enabled && !isBusy && !widget.verifying;
    if (widget.verifying) {
      return LibraryCredentialSubmitButton(
        compact: widget.compact,
        verifying: true,
        saving: _saving,
        focusNode: _verifyFocus,
        onPressed: widget.enabled && !isBusy ? _verifyPending : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: l.credentialsSectionTitle,
          child: SettingsRows(
            children: [
              SettingsActionRow(
                title: l.unlockMasterPassword,
                subtitle: l.commonAlreadySet,
                compact: widget.compact,
                actions: [
                  KButton(
                    l.credentialsChangeEllipsis,
                    key: const Key('library-credentials-change-password'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: canOpen
                        ? () => unawaited(
                            _openDialog(_CredentialDialogMode.password),
                          )
                        : null,
                  ),
                ],
              ),
              SettingsActionRow(
                title: l.commonKeyFile,
                subtitle: existing != null
                    ? fallbackFileName(existing, l10n: l)
                    : l.commonNotSet,
                compact: widget.compact,
                actions: [
                  KButton(
                    l.credentialsSetupEllipsis,
                    key: const Key('library-credentials-change-key-file'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: canOpen
                        ? () => unawaited(
                            _openDialog(_CredentialDialogMode.keyFile),
                          )
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(
            top: KSpace.xs,
            left: KSpace.md,
            right: KSpace.md,
          ),
          child: Text(
            l.credentialsInvalidationHint,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _LibraryCredentialDialog extends StatefulWidget {
  const _LibraryCredentialDialog({
    required this.mode,
    required this.session,
    required this.compact,
    required this.existingKeyFileName,
    required this.onPickKeyFile,
    required this.onGenerateKeyFile,
    required this.onReleaseKeyFile,
    required this.onSubmit,
    required this.onClose,
    this.onValidate,
  });

  final _CredentialDialogMode mode;
  final String? session;
  final bool compact;
  final String? existingKeyFileName;
  final Future<LibraryKeyFile?> Function() onPickKeyFile, onGenerateKeyFile;
  final Future<void> Function(BigInt reference) onReleaseKeyFile;
  final LibraryCredentialValidator? onValidate;
  final LibraryCredentialSubmitter onSubmit;
  final ValueChanged<({bool saved, bool verify, String? issue})> onClose;

  @override
  State<_LibraryCredentialDialog> createState() =>
      _LibraryCredentialDialogState();
}

class _LibraryCredentialDialogState extends State<_LibraryCredentialDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirmation = TextEditingController();
  final _currentFocus = FocusNode();
  final _newFocus = FocusNode();
  final _confirmationFocus = FocusNode();
  final _keyFileFocus = FocusNode();
  var _policy = LibraryKeyFilePolicy.keep;
  LibraryKeyFile? _picked;
  DraftSaveIssueView? _preflightIssue;
  CredentialErrorFieldView? _preflightField;
  DraftSaveIssueView? _submitIssueKind;
  String? _submitIssueMessage;
  bool _touchedCurrent = false;
  bool _touchedConfirmation = false;
  final _visible = <TextEditingController>{};
  int _score = 0;
  final _confirmationDialog = KConfirmationController();
  bool _confirming = false;
  bool _picking = false;
  bool _saving = false;

  bool get _isPasswordMode => widget.mode == _CredentialDialogMode.password;
  bool get _isBusy => _picking || _saving || _confirming;
  bool get _generatingKeyFile => _policy == LibraryKeyFilePolicy.generate;
  bool get _needsKeyFile =>
      _policy == LibraryKeyFilePolicy.replace || _generatingKeyFile;

  bool get _hasChange => _isPasswordMode
      ? _new.text.isNotEmpty || _confirmation.text.isNotEmpty
      : _policy != LibraryKeyFilePolicy.keep;

  bool get _canSubmit =>
      !_isBusy &&
      _hasChange &&
      (!_needsKeyFile || _picked != null) &&
      _preflightIssue == null;

  String? get _currentError {
    if (_submitIssueKind == DraftSaveIssueView.currentCredentialRejected) {
      return draftSaveIssueText(DraftSaveIssueView.currentCredentialRejected);
    }
    if (_preflightIssue == DraftSaveIssueView.currentCredentialRequired &&
        (_touchedCurrent || _hasChange)) {
      return draftSaveIssueText(DraftSaveIssueView.currentCredentialRequired);
    }
    if (_preflightIssue == DraftSaveIssueView.credentialTooLong &&
        _preflightField == CredentialErrorFieldView.current) {
      return draftSaveIssueText(DraftSaveIssueView.credentialTooLong);
    }
    return null;
  }

  String? get _newError {
    if (_preflightIssue == DraftSaveIssueView.credentialTooLong &&
        _preflightField == CredentialErrorFieldView.new_) {
      return draftSaveIssueText(DraftSaveIssueView.credentialTooLong);
    }
    return null;
  }

  String? get _confirmationError {
    if (_preflightIssue == DraftSaveIssueView.credentialConfirmationMismatch &&
        (_touchedConfirmation || _confirmation.text.isNotEmpty)) {
      return draftSaveIssueText(
        DraftSaveIssueView.credentialConfirmationMismatch,
      );
    }
    if (_preflightIssue == DraftSaveIssueView.credentialTooLong &&
        _preflightField == CredentialErrorFieldView.confirmation) {
      return draftSaveIssueText(DraftSaveIssueView.credentialTooLong);
    }
    return null;
  }

  DraftSaveIssueView? _evaluatePreflight() {
    if (_isBusy) {
      _preflightField = null;
      return null;
    }
    final detail = widget.onValidate?.call(
      currentPassword: _current.text,
      newPassword: _isPasswordMode ? _new.text : '',
      confirmation: _isPasswordMode ? _confirmation.text : '',
      keyFilePolicy: _isPasswordMode ? LibraryKeyFilePolicy.keep : _policy,
      pickedReference: _isPasswordMode ? null : _picked?.reference,
    );
    _preflightField = detail?.field;
    return detail?.issue;
  }

  @override
  void initState() {
    super.initState();
    _preflightIssue = _evaluatePreflight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _currentFocus.canRequestFocus) {
        _currentFocus.requestFocus();
      }
    });
  }

  void _toggleVisible(TextEditingController controller) {
    setState(() {
      if (!_visible.remove(controller)) _visible.add(controller);
    });
  }

  void _onFieldChanged(TextEditingController controller, String value) {
    setState(() {
      if (controller == _current) {
        _touchedCurrent = true;
      } else if (controller == _confirmation) {
        _touchedConfirmation = true;
      }
      _submitIssueKind = null;
      _submitIssueMessage = null;
      if (controller == _new) {
        _score = value.isEmpty ? 0 : passwordStrength(password: value).score;
      }
      _preflightIssue = _evaluatePreflight();
    });
  }

  void _release(LibraryKeyFile? file) {
    if (file != null) unawaited(widget.onReleaseKeyFile(file.reference));
  }

  void _changePolicy(LibraryKeyFilePolicy policy) {
    if (_isBusy) return;
    if (policy == LibraryKeyFilePolicy.keep ||
        policy == LibraryKeyFilePolicy.remove) {
      if (policy == _policy) return;
      final previous = _picked;
      setState(() {
        _policy = policy;
        _picked = null;
        _submitIssueKind = null;
        _submitIssueMessage = null;
        _preflightIssue = _evaluatePreflight();
      });
      _release(previous);
      return;
    }
    final previousPolicy = _policy;
    final previousPicked = _picked;
    setState(() {
      _policy = policy;
      _submitIssueKind = null;
      _submitIssueMessage = null;
      _preflightIssue = _evaluatePreflight();
    });
    unawaited(
      _pickKeyFile(
        revertPolicyOnCancel: previousPolicy,
        previousPickedOnCancel: previousPicked,
      ),
    );
  }

  Future<void> _pickKeyFile({
    LibraryKeyFilePolicy? revertPolicyOnCancel,
    LibraryKeyFile? previousPickedOnCancel,
  }) async {
    if (_isBusy) return;
    final generate = _generatingKeyFile;
    final l = context.l10n;
    final generationUncertain = l.credentialsKeyFileGenerationUncertain;
    setState(() {
      _visible.clear();
      _picking = true;
      _submitIssueKind = null;
      _submitIssueMessage = null;
    });
    final pick = generate ? widget.onGenerateKeyFile : widget.onPickKeyFile;
    final release = widget.onReleaseKeyFile;
    try {
      final file = await pick();
      if (!mounted) {
        if (file != null) await release(file.reference);
        return;
      }
      if (file != null) {
        final previous = previousPickedOnCancel ?? _picked;
        setState(() {
          _picked = file;
          _submitIssueKind = null;
          _submitIssueMessage = null;
        });
        if (previous != null && previous.reference != file.reference) {
          _release(previous);
        }
      } else if (revertPolicyOnCancel != null) {
        setState(() {
          _policy = revertPolicyOnCancel;
          _picked = previousPickedOnCancel;
        });
      }
    } on DraftSaveIssueView catch (issue) {
      if (mounted) {
        setState(() {
          if (revertPolicyOnCancel != null) {
            _policy = revertPolicyOnCancel;
            _picked = previousPickedOnCancel;
          }
          _submitIssueKind = issue;
          _submitIssueMessage = switch (issue) {
            DraftSaveIssueView.outcomeUncertain when generate =>
              generationUncertain,
            _ => draftSaveIssueText(issue, l10n: l),
          };
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          if (revertPolicyOnCancel != null) {
            _policy = revertPolicyOnCancel;
            _picked = previousPickedOnCancel;
          }
          _submitIssueKind = null;
          _submitIssueMessage = generate
              ? generationUncertain
              : l.credentialsKeyFileReadFailed;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _picking = false;
          _preflightIssue = _evaluatePreflight();
        });
      }
    }
  }

  Future<void> _requestSubmit() async {
    final issue = _evaluatePreflight();
    if (issue != null) {
      setState(() => _preflightIssue = issue);
      return;
    }
    if (!_canSubmit) return;
    setState(() {
      _visible.clear();
      _confirming = true;
    });
    final l = context.l10n;
    final confirmCopy = libraryCredentialConfirmCopy(
      changingPassword: _isPasswordMode && _new.text.isNotEmpty,
      keyFilePolicy: _isPasswordMode ? LibraryKeyFilePolicy.keep : _policy,
      hasExistingKeyFile: widget.existingKeyFileName != null,
      l10n: l,
    );
    bool confirmed = false;
    try {
      confirmed = await _confirmationDialog.ask(
        context,
        title: confirmCopy.title,
        detail: confirmCopy.detail,
        action: l.credentialsConfirmUpdate,
      );
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
    if (!mounted || !confirmed || !_canSubmit) return;
    await _submit();
  }

  Future<void> _submit() async {
    setState(() {
      _visible.clear();
      _saving = true;
    });
    final l = context.l10n;
    final picked = _isPasswordMode ? null : _picked;
    final release = widget.onReleaseKeyFile;
    CredentialSaveResult result;
    DraftSaveIssueView? caughtIssue;
    String? fallbackMessage;
    try {
      result = await widget.onSubmit(
        currentPassword: _current.text,
        newPassword: _isPasswordMode ? _new.text : '',
        confirmation: _isPasswordMode ? _confirmation.text : '',
        keyFilePolicy: _isPasswordMode ? LibraryKeyFilePolicy.keep : _policy,
        pickedReference: picked?.reference,
      );
    } on DraftSaveIssueView catch (issue) {
      caughtIssue = issue;
      result = (issue: issue, verify: false);
    } on Exception {
      fallbackMessage = l.credentialsSaveStatusUnknown;
      result = (issue: null, verify: true);
    }
    final issueKind = result.issue ?? caughtIssue;
    final hasError = issueKind != null || fallbackMessage != null;
    if (!mounted) {
      if (picked != null && hasError && !result.verify) {
        await release(picked.reference);
      }
      return;
    }
    final issueMessage =
        fallbackMessage ??
        (issueKind != null
            ? draftSaveIssueText(issueKind, l10n: context.l10n)
            : null);
    if (result.verify || !hasError) {
      _picked = null;
      widget.onClose((
        saved: !hasError,
        verify: result.verify,
        issue: issueMessage,
      ));
      return;
    }
    setState(() {
      _saving = false;
      _submitIssueKind = issueKind;
      _submitIssueMessage = issueMessage;
      _preflightIssue = _evaluatePreflight();
    });
    if (issueKind == DraftSaveIssueView.currentCredentialRejected) {
      _currentFocus.requestFocus();
    }
  }

  void _cancel() {
    if (_isBusy) return;
    widget.onClose((saved: false, verify: false, issue: null));
  }

  @override
  void dispose() {
    _confirmationDialog.dispose();
    if (!_saving) _release(_picked);
    _current.clear();
    _new.clear();
    _confirmation.clear();
    _current.dispose();
    _new.dispose();
    _confirmation.dispose();
    _currentFocus.dispose();
    _newFocus.dispose();
    _confirmationFocus.dispose();
    _keyFileFocus.dispose();
    super.dispose();
  }

  Widget _buildKeyPolicyRadios(AppLocalizations l, KUi ui) {
    final c = ui.colors;
    final hasExisting = widget.existingKeyFileName != null;
    final options = <(LibraryKeyFilePolicy, String)>[
      (LibraryKeyFilePolicy.keep, l.commonKeepUnchanged),
      (
        LibraryKeyFilePolicy.replace,
        hasExisting
            ? l.credentialsPolicyReplaceExisting
            : l.credentialsPolicyChooseExisting,
      ),
      (LibraryKeyFilePolicy.generate, l.credentialsPolicyGenerateNew),
      if (hasExisting) (LibraryKeyFilePolicy.remove, l.commonRemove),
    ];
    return SettingsRows(
      children: [
        for (final (value, label) in options)
          KListAction(
            key: Key('library-credentials-policy-${value.name}'),
            label: label,
            selected: _policy == value,
            onPressed: _isBusy ? null : () => _changePolicy(value),
            child: Padding(
              padding: ui.settingsRowPadding,
              child: Row(
                spacing: KSpace.md,
                children: [
                  SizedBox.square(
                    dimension: KControlShared.checkBox,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _policy == value ? c.primary : c.outlineStrong,
                          width: _policy == value
                              ? KControlShared.sliderTrack
                              : KStroke.border,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(label, style: ui.style(ui.settingsRowTitle)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final existing = widget.existingKeyFileName;
    final inlineError =
        _submitIssueKind != DraftSaveIssueView.currentCredentialRejected
        ? _submitIssueMessage
        : null;
    return PopScope<({bool saved, bool verify, String? issue})>(
      canPop: !_isBusy,
      child: KDialogShell(
        key: Key(
          _isPasswordMode
              ? 'library-password-dialog'
              : 'library-key-file-dialog',
        ),
        title: _isPasswordMode
            ? l.credentialsChangePasswordTitle
            : l.credentialsSetupKeyFileTitle,
        compact: compact,
        maxWidth: KLayout.dialogMax,
        headerDivider: true,
        footerDivider: true,
        closeKey: const Key('library-credentials-cancel'),
        closeLabel: l.commonCancel,
        onClose: _isBusy ? null : _cancel,
        footer: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: KSpace.sm,
          children: [
            KButton(
              l.commonCancel,
              kind: KButtonKind.neutral,
              capsule: true,
              onPressed: _isBusy ? null : _cancel,
            ),
            KButton(
              l.credentialsSaveChanges,
              key: const Key('library-credentials-save'),
              kind: KButtonKind.primary,
              capsule: true,
              busy: _saving,
              onPressed: _canSubmit ? () => unawaited(_requestSubmit()) : null,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.md,
          children: [
            LibraryCredentialPasswordField(
              label: l.commonCurrentMasterPassword,
              fieldKey: 'library-current-password',
              controller: _current,
              focusNode: _currentFocus,
              editable: !_isBusy,
              visible: !_isBusy && _visible.contains(_current),
              error: _currentError,
              onToggleVisibility: () => _toggleVisible(_current),
              onChanged: (v) => _onFieldChanged(_current, v),
              onSubmitted: (_) {
                if (_isPasswordMode) _newFocus.requestFocus();
              },
            ),
            if (_isPasswordMode) ...[
              LibraryCredentialPasswordField(
                label: l.commonNewMasterPassword,
                fieldKey: 'library-new-password',
                controller: _new,
                focusNode: _newFocus,
                editable: !_isBusy,
                visible: !_isBusy && _visible.contains(_new),
                error: _newError,
                onToggleVisibility: () => _toggleVisible(_new),
                onChanged: (v) => _onFieldChanged(_new, v),
                onSubmitted: (_) => _confirmationFocus.requestFocus(),
                supporting: KStrengthMeter(
                  empty: _new.text.isEmpty,
                  score: _score,
                ),
              ),
              LibraryCredentialPasswordField(
                label: l.credentialsConfirmNewPassword,
                fieldKey: 'library-confirm-password',
                controller: _confirmation,
                focusNode: _confirmationFocus,
                editable: !_isBusy,
                visible: !_isBusy && _visible.contains(_confirmation),
                error: _confirmationError,
                onToggleVisibility: () => _toggleVisible(_confirmation),
                onChanged: (v) => _onFieldChanged(_confirmation, v),
                onSubmitted: (_) {
                  if (_canSubmit) unawaited(_requestSubmit());
                },
              ),
            ] else ...[
              Column(
                key: const Key('library-credentials-key-policy'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: KSpace.xs,
                children: [
                  Text(
                    l.commonKeyFile,
                    style: ui.style(
                      ui.type.fieldLabel,
                      color: ui.colors.onSurfaceVariant,
                    ),
                  ),
                  _buildKeyPolicyRadios(l, ui),
                ],
              ),
              if (LibraryCredentialKeyFileField.showsContent(
                _policy,
                existing,
                _picked,
              ))
                LibraryCredentialKeyFileField(
                  policy: _policy,
                  editable: !_isBusy,
                  picked: _picked,
                  existingKeyFileName: existing,
                  focusNode: _keyFileFocus,
                  onPickKeyFile: _pickKeyFile,
                ),
            ],
            if (inlineError != null)
              KNotice(
                tone: KNoticeTone.error,
                body: inlineError,
                liveRegion: true,
              ),
          ],
        ),
      ),
    );
  }
}
