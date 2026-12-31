import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/autofill.dart';
import '../src/rust/api/passkey.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'autofill_picker_views.dart';
import 'credential_save.dart';
import 'draft_save_feedback.dart';
import 'passkey_flow_views.dart';

class AutofillFlowPage extends StatefulWidget {
  const AutofillFlowPage({
    super.key,
    required this.host,
    required this.bridge,
    required this.request,
    this.clock,
    this.passkeyQueryAssertFn,
    this.passkeyPrepareCreateFn,
    this.passkeyConfirmCreateFn,
    this.passkeyCancelCreateFn,
    this.credentialSaveViewFn,
    this.canSaveCredentialFn,
    this.confirmCredentialSaveFn,
    this.cancelCredentialSaveFn,
    this.dismissCredentialSaveFn,
    this.retryCredentialSaveReadbackFn,
  });

  final EffectHost host;
  final AndroidFillBridge bridge;
  final PendingSystemFillRequest request;
  final BigInt Function()? clock;
  final FutureOr<PasskeyAssertQueryResultView> Function(
    PasskeyRequestContextView request,
    BigInt nowMs,
  )?
  passkeyQueryAssertFn;
  final FutureOr<PasskeyCreatePreviewView> Function(
    PasskeyRequestContextView request,
    BigInt nowMs,
  )?
  passkeyPrepareCreateFn;
  final Future<PasskeyCreateOutcomeView> Function(
    PasskeyCreateConfirmInput confirm,
    BigInt nowMs,
  )?
  passkeyConfirmCreateFn;
  final void Function(String sessionId)? passkeyCancelCreateFn;
  final CredentialSaveView? Function(String? saveId)? credentialSaveViewFn;
  final bool Function(CredentialSaveConfirmInput input)? canSaveCredentialFn;
  final Future<CredentialSaveOutcomeView> Function(
    CredentialSaveConfirmInput input,
  )?
  confirmCredentialSaveFn;
  final void Function(String saveId)? cancelCredentialSaveFn;
  final void Function(String saveId)? dismissCredentialSaveFn;
  final Future<CredentialSaveOutcomeView> Function(
    String session,
    String saveId,
  )?
  retryCredentialSaveReadbackFn;

  @override
  State<AutofillFlowPage> createState() => _AutofillFlowPageState();
}

class _AutofillFlowPageState extends State<AutofillFlowPage>
    with WidgetsBindingObserver {
  final _confirmation = KConfirmationController();
  final _passkeyCreateKey = GlobalKey<PasskeyCreateFlowViewState>();
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'autofill-search');

  late AccessView _access;
  late final StreamSubscription<void> _accessChanges;
  late final StreamSubscription<void> _autofillChanges;
  Timer? _searchDebounce;
  String? _targetLabel;
  List<SystemAutofillCandidateView> _candidates = const [];
  bool _showAppSearch = false;
  bool _pendingDispatched = false;
  bool _busy = false;
  bool _saving = false;
  int _requestGeneration = 0;
  int _queryGeneration = 0;
  PasskeyAssertQueryResultView_Candidates? _passkeyAssert;
  PasskeyCreatePreviewView? _passkeyCreate;
  String? _passkeyError;
  CredentialSaveView? _credentialSave;
  bool _credentialSaveLoaded = false;

  bool get _isPasskeyAssertMode =>
      widget.request.mode == 'passkey_assert' ||
      widget.request.mode == 'passkey_auth';
  bool get _isPasskeyCreateMode => widget.request.mode == 'passkey_create';
  bool get _isCredentialSaveMode =>
      widget.request.mode == 'credential_save' ||
      widget.request.mode == 'credential_save_credman';

  PasskeyRequestContextView _passkeyContext() => PasskeyRequestContextView(
    requestJson: widget.request.requestJson ?? '',
    clientDataHashB64: widget.request.clientDataHashB64,
    appId: widget.request.appId,
    rawVerifiedOrigin: widget.request.rawCallingOrigin,
    apkCertSha256B64: widget.request.apkCertSha256B64,
  );

  bool _isActiveGeneration(int generation) =>
      mounted && generation == _requestGeneration;

  BigInt? _nowMs() => widget.clock?.call();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _access = accessView();
    _targetLabel =
        widget.request.targetLabel ??
        widget.request.webDomain ??
        widget.request.appId;
    _accessChanges = widget.host.accessChanges.listen((_) => _onHostChanged());
    _autofillChanges = widget.host.autofillChanges.listen(
      (_) => _onHostChanged(),
    );
    if (_access.phase == AccessPhase.unlocked) {
      final generation = _requestGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isActiveGeneration(generation)) unawaited(_onUnlocked(generation));
      });
    }
  }

  @override
  void didUpdateWidget(AutofillFlowPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.request, widget.request)) {
      _requestGeneration++;
      _queryGeneration++;
      _confirmation.dismiss();
      _searchDebounce?.cancel();
      _search.clear();
      _candidates = const [];
      _showAppSearch = false;
      _pendingDispatched = false;
      _busy = false;
      _saving = false;
      _passkeyAssert = null;
      _passkeyCreate = null;
      _passkeyError = null;
      _credentialSave = null;
      _credentialSaveLoaded = false;
      _targetLabel =
          widget.request.targetLabel ??
          widget.request.webDomain ??
          widget.request.appId;
      _access = accessView();
      if (_access.phase == AccessPhase.locked) {
        armAutoQuickUnlockForAutofill();
      }
      if (_access.phase == AccessPhase.unlocked) {
        final generation = _requestGeneration;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_isActiveGeneration(generation)) {
            unawaited(_onUnlocked(generation));
          }
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visibility = switch (state) {
      AppLifecycleState.resumed => WindowVisibilityView.foreground,
      AppLifecycleState.inactive => WindowVisibilityView.inactive,
      AppLifecycleState.hidden ||
      AppLifecycleState.paused => WindowVisibilityView.hidden,
      AppLifecycleState.detached => WindowVisibilityView.detached,
    };
    reportWindowVisibility(
      visibility: visibility,
      pageUnobstructed: _isUnlockPageUnobstructed(),
    );
  }

  bool _isUnlockPageUnobstructed() =>
      mounted &&
      _access.phase != AccessPhase.unlocked &&
      ModalRoute.of(context)?.isCurrent == true;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _requestGeneration++;
    _queryGeneration++;
    _searchDebounce?.cancel();
    unawaited(_accessChanges.cancel());
    unawaited(_autofillChanges.cancel());
    _confirmation.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onHostChanged() {
    if (!mounted) return;
    final next = accessView();
    final becameUnlocked =
        _access.phase != AccessPhase.unlocked &&
        next.phase == AccessPhase.unlocked;
    final locked = next.phase != AccessPhase.unlocked;
    if (locked) {
      _requestGeneration++;
      _queryGeneration++;
      _confirmation.dismiss();
      _searchDebounce?.cancel();
    }
    setState(() {
      _access = next;
      if (locked) {
        _candidates = const [];
        _showAppSearch = false;
        _pendingDispatched = false;
        _busy = false;
        _saving = false;
        _passkeyAssert = null;
        _passkeyCreate = null;
        _passkeyError = null;
        _credentialSave = null;
        _credentialSaveLoaded = false;
      }
    });
    if (becameUnlocked) {
      unawaited(_onUnlocked(_requestGeneration));
    }
  }

  CredentialSaveView? _readCredentialSave() {
    final reader =
        widget.credentialSaveViewFn ??
        (saveId) => CredentialSavePresenter.defaultRead(saveId: saveId);
    return reader(widget.request.saveId);
  }

  Future<void> _loadCredentialSave(int generation) async {
    if (!_isActiveGeneration(generation)) return;
    final view = _readCredentialSave();
    if (!_isActiveGeneration(generation)) return;
    if (view == null) {
      setState(() => _credentialSaveLoaded = true);
      await widget.bridge.cancelFill();
      return;
    }
    setState(() {
      _credentialSave = view;
      _credentialSaveLoaded = true;
    });
  }

  Future<void> _completeCredentialSave(String saveId) async {
    final generation = _requestGeneration;
    if (!_isActiveGeneration(generation)) return;
    final completion = await widget.bridge.completeCredentialSave(
      saveId: saveId,
    );
    if (!_isActiveGeneration(generation)) return;
    if (!completion.isDone) {
      await widget.bridge.cancelFill();
    }
  }

  Future<void> _onUnlocked(int generation) async {
    if (!_isActiveGeneration(generation)) return;
    if (_isCredentialSaveMode) {
      await _loadCredentialSave(generation);
      return;
    }
    if (_isPasskeyCreateMode) {
      await _preparePasskeyCreate(generation);
      return;
    }
    if (_isPasskeyAssertMode) {
      final pendingToken = widget.request.pendingEntryToken;
      if (!_pendingDispatched &&
          pendingToken != null &&
          pendingToken.isNotEmpty) {
        _pendingDispatched = true;
        await _completePasskeyAssert(
          pendingToken,
          generation: generation,
          confirmed: false,
        );
        return;
      }
      await _queryPasskeyAssert(generation);
      return;
    }
    final pendingToken = widget.request.pendingEntryToken;
    if (!_pendingDispatched &&
        pendingToken != null &&
        pendingToken.isNotEmpty) {
      _pendingDispatched = true;
      await _releaseCandidateToken(pendingToken, generation: generation);
      return;
    }
    await _runQuery(generation);
  }

  Future<void> _queryPasskeyAssert(int generation) async {
    if (!_isActiveGeneration(generation)) return;
    final queryFn = widget.passkeyQueryAssertFn;
    final result = queryFn != null
        ? await queryFn(
            _passkeyContext(),
            _nowMs() ?? BigInt.from(DateTime.now().millisecondsSinceEpoch),
          )
        : await passkeyQueryAssert(request: _passkeyContext(), nowMs: _nowMs());
    if (!_isActiveGeneration(generation)) return;
    switch (result) {
      case PasskeyAssertQueryResultView_Locked():
        setState(() {
          _access = accessView();
          _passkeyAssert = null;
          _passkeyError = null;
          _pendingDispatched = false;
          _busy = false;
        });
      case PasskeyAssertQueryResultView_Error(:final error):
        setState(() {
          _passkeyAssert = null;
          _passkeyError = passkeySessionErrorText(error);
        });
      case PasskeyAssertQueryResultView_Candidates():
        setState(() {
          _passkeyAssert = result;
          _passkeyError = null;
        });
    }
  }

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  Future<void> _selectPasskeyCandidate(PasskeyAssertCandidateView item) async {
    if (_busy) return;
    final generation = _requestGeneration;
    final confirmed = item.requiresConfirmation;
    if (confirmed) {
      final accepted = await _confirmation.ask(
        context,
        title: _l10n.autofillPasskeyTitle,
        subject: item.username.isNotEmpty ? item.username : item.entryTitle,
        detail: item.rpId,
        action: _l10n.commonLogin,
      );
      if (!_isActiveGeneration(generation) || !accepted) return;
    }
    await _completePasskeyAssert(
      item.token,
      generation: generation,
      title: item.entryTitle,
      username: item.username,
      confirmed: confirmed,
    );
  }

  Future<void> _completePasskeyAssert(
    String entryToken, {
    required int generation,
    String? title,
    String? username,
    bool confirmed = false,
  }) async {
    if (_busy || !_isActiveGeneration(generation)) return;
    setState(() => _busy = true);
    final completion = await widget.bridge.completePasskeyAssert(
      entryToken: entryToken,
      title: title,
      username: username,
      confirmed: confirmed,
    );
    if (!mounted || !_isActiveGeneration(generation)) return;
    switch (completion.status) {
      case SystemFillStatus.done:
        setState(() => _busy = false);
      case SystemFillStatus.needsConfirmation:
        setState(() => _busy = false);
        final accepted = await _confirmation.ask(
          context,
          title: _l10n.autofillPasskeyTitle,
          subject: completion.entryTitle ?? title ?? '',
          detail: completion.targetLabel ?? _displayTarget(),
          action: _l10n.commonLogin,
        );
        if (!_isActiveGeneration(generation)) return;
        if (accepted) {
          await _completePasskeyAssert(
            entryToken,
            generation: generation,
            title: title,
            username: username,
            confirmed: true,
          );
        } else {
          _queryPasskeyAssert(generation);
        }
      case SystemFillStatus.locked:
        setState(() {
          _busy = false;
          _access = accessView();
          _passkeyAssert = null;
          _pendingDispatched = false;
        });
      case SystemFillStatus.expired:
      case SystemFillStatus.invalidToken:
        setState(() => _busy = false);
        showToast(context, _l10n.autofillPasskeyExpired, tone: KToastTone.info);
        _queryPasskeyAssert(generation);
      case SystemFillStatus.unavailable:
      case SystemFillStatus.failed:
        setState(() {
          _busy = false;
          _passkeyError = _l10n.autofillPasskeyAssertFailed;
        });
    }
  }

  Future<void> _preparePasskeyCreate(int generation) async {
    if (!_isActiveGeneration(generation)) return;
    final prepareFn = widget.passkeyPrepareCreateFn;
    try {
      final preview = prepareFn != null
          ? await prepareFn(
              _passkeyContext(),
              _nowMs() ?? BigInt.from(DateTime.now().millisecondsSinceEpoch),
            )
          : await passkeyPrepareCreate(
              request: _passkeyContext(),
              nowMs: _nowMs(),
            );
      if (!_isActiveGeneration(generation)) return;
      setState(() {
        _passkeyCreate = preview;
        _passkeyError = null;
      });
    } on PasskeySessionErrorView catch (error) {
      if (!_isActiveGeneration(generation)) return;
      setState(() {
        _passkeyCreate = null;
        _passkeyError = passkeySessionErrorText(error, l10n: _l10n);
      });
    } on Object {
      if (!_isActiveGeneration(generation)) return;
      setState(() {
        _passkeyCreate = null;
        _passkeyError = _l10n.autofillPasskeyPrepareFailed;
      });
    }
  }

  Future<void> _submitPasskeyCreate(
    PasskeyCreateTargetInput target, {
    required bool overwriteConfirmed,
  }) async {
    final preview = _passkeyCreate;
    if (_busy || preview == null || !preview.canSave) return;
    final generation = _requestGeneration;
    setState(() {
      _busy = true;
      _saving = true;
      _passkeyError = null;
    });
    final confirmFn = widget.passkeyConfirmCreateFn;
    try {
      final input = PasskeyCreateConfirmInput(
        sessionId: preview.sessionId,
        target: target,
        overwriteConfirmed: overwriteConfirmed,
      );
      final outcome = confirmFn != null
          ? await confirmFn(
              input,
              _nowMs() ?? BigInt.from(DateTime.now().millisecondsSinceEpoch),
            )
          : await passkeyConfirmCreate(confirm: input, nowMs: _nowMs());
      if (!_isActiveGeneration(generation)) return;
      switch (outcome) {
        case PasskeyCreateOutcomeView_Created(:final sessionId)
            when sessionId == preview.sessionId:
          final completion = await widget.bridge.completePasskeyCreate(
            sessionId: sessionId,
          );
          if (!_isActiveGeneration(generation)) return;
          if (!completion.isDone) {
            setState(() {
              _busy = false;
              _saving = false;
              _passkeyError = _l10n.autofillPasskeySavedNoCallback;
            });
            return;
          }
          setState(() {
            _busy = false;
            _saving = false;
          });
        case PasskeyCreateOutcomeView_Failed(:final issue):
          setState(() {
            _busy = false;
            _saving = false;
            _passkeyError = draftSaveIssueText(issue);
          });
        case PasskeyCreateOutcomeView_Created() ||
            PasskeyCreateOutcomeView_Unchanged():
          setState(() {
            _busy = false;
            _saving = false;
            _passkeyError = _l10n.autofillPasskeySaveFailedNoCallback;
          });
      }
    } on PasskeySessionErrorView catch (error) {
      if (!_isActiveGeneration(generation)) return;
      setState(() {
        _busy = false;
        _saving = false;
        _passkeyError = passkeySessionErrorText(error, l10n: _l10n);
      });
    } on Object {
      if (!_isActiveGeneration(generation)) return;
      setState(() {
        _busy = false;
        _saving = false;
        _passkeyError = _l10n.autofillPasskeySaveFailed;
      });
    }
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _queryGeneration++;
    final generation = _requestGeneration;
    setState(() {});
    if (_search.text.trim().isEmpty) {
      _runQuery(generation);
      return;
    }
    _searchDebounce = Timer(KDurations.searchDebounce, () {
      if (!_isActiveGeneration(generation)) return;
      _runQuery(generation);
    });
  }

  Future<void> _runQuery([int? expectedGeneration]) async {
    final generation = expectedGeneration ?? _requestGeneration;
    if (!_isActiveGeneration(generation)) return;
    final queryGen = ++_queryGeneration;
    final result = await systemAutofillQuery(
      query: widget.request.toQuery(search: _search.text),
      nowMs: _nowMs(),
    );
    if (!_isActiveGeneration(generation) || queryGen != _queryGeneration) {
      return;
    }
    switch (result) {
      case SystemAutofillQueryResultView_Locked():
        _requestGeneration++;
        _queryGeneration++;
        _confirmation.dismiss();
        _searchDebounce?.cancel();
        setState(() {
          _access = accessView();
          _candidates = const [];
          _showAppSearch = false;
          _pendingDispatched = false;
          _busy = false;
        });
      case SystemAutofillQueryResultView_Candidates(
        :final targetLabel,
        :final showAppSearch,
        :final items,
      ):
        setState(() {
          _targetLabel = targetLabel.isNotEmpty
              ? targetLabel
              : (_targetLabel ?? '');
          _showAppSearch = showAppSearch;
          _candidates = items;
        });
    }
  }

  Future<({bool accepted, bool rememberApp})> _askFillConfirmation({
    required String subject,
    required String target,
    required String? rememberAppId,
  }) async {
    final trimmedAppId = rememberAppId?.trim() ?? '';
    var rememberApp = false;
    final accepted = await _confirmation.ask(
      context,
      title: _l10n.autofillConfirmTitle,
      subject: subject,
      detail: _l10n.autofillConfirmDetail(target),
      content: trimmedAppId.isEmpty
          ? null
          : StatefulBuilder(
              builder: (context, setModalState) {
                final ui = KUi.of(context);
                return KSwitchRow(
                  key: const Key('autofill-remember-app'),
                  fill: ui.colors.container,
                  compact: true,
                  title: _l10n.autofillRememberAppTitle,
                  subtitle: _l10n.autofillRememberAppSubtitle(trimmedAppId),
                  value: rememberApp,
                  onChanged: (value) =>
                      setModalState(() => rememberApp = value),
                );
              },
            ),
      action: _l10n.autofillConfirmAction,
    );
    return (accepted: accepted, rememberApp: accepted && rememberApp);
  }

  Future<void> _selectCandidate(SystemAutofillCandidateView item) async {
    if (_busy) return;
    final generation = _requestGeneration;
    if (widget.request.mode == 'credential_auth') {
      final confirmed = item.requiresConfirmation;
      var rememberApp = false;
      if (confirmed) {
        final decision = await _askFillConfirmation(
          subject: autofillCandidatePrimaryLabel(item, l10n: _l10n),
          target: _displayTarget(),
          rememberAppId: item.rememberAppId,
        );
        if (!_isActiveGeneration(generation) || !decision.accepted) return;
        rememberApp = decision.rememberApp;
      }
      await _releaseCandidateToken(
        item.entryToken,
        generation: generation,
        title: item.title,
        username: item.username,
        confirmed: confirmed,
        rememberApp: rememberApp,
      );
      return;
    }
    await _releaseCandidateToken(item.entryToken, generation: generation);
  }

  Future<void> _releaseCandidateToken(
    String entryToken, {
    required int generation,
    String? title,
    String? username,
    bool confirmed = false,
    bool rememberApp = false,
  }) async {
    if (_busy || !_isActiveGeneration(generation)) return;
    setState(() => _busy = true);
    final completion = await widget.bridge.completeFill(
      entryToken: entryToken,
      title: title,
      username: username,
      confirmed: confirmed,
      rememberApp: rememberApp,
    );
    if (!_isActiveGeneration(generation)) return;
    await _handleCompletion(
      completion,
      entryToken: entryToken,
      generation: generation,
      title: title,
      username: username,
    );
  }

  Future<void> _handleCompletion(
    SystemFillCompletion completion, {
    required String entryToken,
    required int generation,
    String? title,
    String? username,
  }) async {
    switch (completion.status) {
      case SystemFillStatus.done:
        if (_isActiveGeneration(generation)) setState(() => _busy = false);
      case SystemFillStatus.needsConfirmation:
        setState(() => _busy = false);
        final decision = await _askFillConfirmation(
          subject: completion.entryTitle ?? title ?? '',
          target: completion.targetLabel ?? _displayTarget(),
          rememberAppId: completion.rememberAppId,
        );
        if (!_isActiveGeneration(generation)) return;
        if (decision.accepted) {
          await _releaseCandidateToken(
            entryToken,
            generation: generation,
            title: title,
            username: username,
            confirmed: true,
            rememberApp: decision.rememberApp,
          );
        } else {
          _runQuery(generation);
        }
      case SystemFillStatus.locked:
        _requestGeneration++;
        _queryGeneration++;
        _confirmation.dismiss();
        _searchDebounce?.cancel();
        setState(() {
          _busy = false;
          _access = accessView();
          _candidates = const [];
          _showAppSearch = false;
          _pendingDispatched = false;
        });
      case SystemFillStatus.expired:
      case SystemFillStatus.invalidToken:
        setState(() => _busy = false);
        showToast(context, _l10n.autofillMatchExpired, tone: KToastTone.info);
        _runQuery(generation);
      case SystemFillStatus.unavailable:
        setState(() => _busy = false);
        showToast(context, _l10n.autofillMissingFields, tone: KToastTone.error);
      case SystemFillStatus.failed:
        setState(() => _busy = false);
        showToast(context, _l10n.autofillFillFailed, tone: KToastTone.error);
    }
  }

  void _handleEscapeOrBack() {
    if (_saving) return;
    if (_passkeyCreateKey.currentState?.dismissPendingOverlay() == true) return;
    unawaited(_cancel());
  }

  Future<void> _cancel() {
    if (_saving) return Future.value();
    reportAutoQuickUnlockInput();
    if (_isCredentialSaveMode) {
      final saveId = _credentialSave?.saveId ?? widget.request.saveId;
      if (saveId != null && saveId.isNotEmpty) {
        final cancelFn =
            widget.cancelCredentialSaveFn ??
            (id) => cancelCredentialSave(saveId: id);
        cancelFn(saveId);
      }
    }
    final sessionId = _passkeyCreate?.sessionId;
    if (sessionId != null) {
      final cancelFn =
          widget.passkeyCancelCreateFn ??
          (id) => passkeyCancelCreate(sessionId: id);
      cancelFn(sessionId);
    }
    return widget.bridge.cancelFill();
  }

  String _displayTarget() {
    final label = _targetLabel?.trim() ?? '';
    if (label.isNotEmpty) return label;
    return widget.request.webDomain ??
        widget.request.appId ??
        _l10n.autofillCurrentApp;
  }

  Widget _buildUnlockedBody() {
    if (_isCredentialSaveMode) {
      final view = _credentialSave;
      if (view == null) {
        if (!_credentialSaveLoaded) {
          return const Center(child: KSpinner());
        }
        return const SizedBox.shrink();
      }
      return CredentialSaveContent(
        key: ValueKey('credential-save-${view.saveId}'),
        initial: view,
        host: widget.host,
        asPage: true,
        dismissOnComplete: false,
        readSave: _readCredentialSave,
        canSave: widget.canSaveCredentialFn,
        confirmSave: widget.confirmCredentialSaveFn,
        cancelSave: widget.cancelCredentialSaveFn,
        dismissSave: widget.dismissCredentialSaveFn,
        retryReadback: widget.retryCredentialSaveReadbackFn,
        onCompleted: (_) => unawaited(_completeCredentialSave(view.saveId)),
        onClose: () => unawaited(widget.bridge.cancelFill()),
      );
    }
    if (_isPasskeyCreateMode) {
      final preview = _passkeyCreate;
      if (preview == null) {
        return PasskeyCreatePendingView(
          rpId: widget.request.rpId ?? '',
          originLabel: widget.request.rawCallingOrigin ?? '',
          originVerifiedByBrowser: false,
          appId: widget.request.appId,
          errorText: _passkeyError,
          onCancel: _cancel,
          onRetry: () {
            setState(() => _passkeyError = null);
            _preparePasskeyCreate(_requestGeneration);
          },
        );
      }
      return PasskeyCreateFlowView(
        key: _passkeyCreateKey,
        preview: preview,
        busy: _busy,
        saving: _saving,
        errorText: _passkeyError,
        onCancel: _cancel,
        onConfirmExisting: (candidate, overwrite) => unawaited(
          _submitPasskeyCreate(
            PasskeyCreateTargetInput.existing(entryId: candidate.entryId),
            overwriteConfirmed: overwrite,
          ),
        ),
        onConfirmNewLogin: (title, username, url) => unawaited(
          _submitPasskeyCreate(
            PasskeyCreateTargetInput.newLogin(
              title: title,
              username: username,
              url: url,
            ),
            overwriteConfirmed: false,
          ),
        ),
      );
    }
    if (_isPasskeyAssertMode) {
      final result = _passkeyAssert;
      return PasskeyAssertFlowView(
        rpId: result?.rpId ?? widget.request.rpId ?? '',
        originLabel:
            result?.originLabel ?? widget.request.rawCallingOrigin ?? '',
        originVerifiedByBrowser: result?.originVerifiedByBrowser ?? false,
        appId: result?.appId ?? widget.request.appId,
        items: result?.items ?? const [],
        busy: _busy,
        errorText: _passkeyError,
        onCancel: _cancel,
        onSelect: (item) => unawaited(_selectPasskeyCandidate(item)),
      );
    }
    return AutofillCandidatePickerView(
      target: _displayTarget(),
      showAppSearch: _showAppSearch,
      searchController: _search,
      searchFocusNode: _searchFocus,
      candidates: _candidates,
      busy: _busy,
      onCancel: _cancel,
      onSearchChanged: _onSearchChanged,
      onSearchSubmitted: () {
        _searchDebounce?.cancel();
        _runQuery(_requestGeneration);
        _searchFocus.unfocus();
      },
      onSearchClear: () {
        _searchDebounce?.cancel();
        _search.clear();
        _runQuery(_requestGeneration);
        _searchFocus.requestFocus();
      },
      onSelectCandidate: _selectCandidate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final unlocked = _access.phase == AccessPhase.unlocked;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _handleEscapeOrBack();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _handleEscapeOrBack,
        },
        child: KWindowChrome.systemOverlay(
          brightness: Theme.of(context).brightness,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: ui.colors.surface,
            body: KAmbientCanvas.settings(
              child: unlocked
                  ? _buildUnlockedBody()
                  : AutofillUnlockView(
                      access: _access,
                      onTryAutoQuickUnlock: (presentation) =>
                          tryAutoQuickUnlock(presentation: presentation),
                      onAutoQuickUnlockInput: reportAutoQuickUnlockInput,
                      isAutoQuickUnlockUnobstructed: _isUnlockPageUnobstructed,
                      onIntent: widget.host.submitAccessIntent,
                      onCancel: _cancel,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
