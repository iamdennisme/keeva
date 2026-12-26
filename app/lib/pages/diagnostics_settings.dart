import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/diagnostics.dart';
import '../src/rust/api/session_views.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';

class DiagnosticsSettings extends StatefulWidget {
  const DiagnosticsSettings({
    super.key,
    required this.host,
    required this.onBusyChanged,
  });

  final EffectHost host;
  final ValueChanged<bool> onBusyChanged;

  @override
  State<DiagnosticsSettings> createState() => _DiagnosticsSettingsState();
}

class _DiagnosticsSettingsState extends State<DiagnosticsSettings> {
  DiagnosticStatusView _status = const DiagnosticStatusView(
    enabled: false,
    clearing: false,
    exportInProgress: false,
    canExport: false,
    canClear: false,
  );
  late final StreamSubscription<void> _changes;
  late final AppLifecycleListener _lifecycle;
  bool _exporting = false;
  bool _toggling = false;
  bool _showToggleBusy = false;
  bool _clearing = false;
  bool _reportedBusy = false;
  Timer? _toggleBusyTimer;
  int _diagGeneration = 0;
  final _clearFocus = FocusNode();
  final _recordingFocus = FocusNode();
  final _confirmation = KConfirmationController();

  bool get _busy => _exporting || _toggling || _clearing;
  bool get _visualBusy => _exporting || _clearing || _showToggleBusy;

  @override
  void initState() {
    super.initState();
    _changes = widget.host.diagnosticsChanges.listen(
      (_) => unawaited(_refresh()),
    );
    _lifecycle = AppLifecycleListener(
      onShow: () => unawaited(_refresh()),
      onResume: () => unawaited(_refresh()),
    );
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _toggleBusyTimer?.cancel();
    _toggleBusyTimer = null;
    if (_reportedBusy) {
      _reportedBusy = false;
      final onBusyChanged = widget.onBusyChanged;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        onBusyChanged(false);
      });
    }
    _clearFocus.dispose();
    _recordingFocus.dispose();
    _confirmation.dispose();
    _changes.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _syncBusy() {
    final busy = _busy;
    if (busy == _reportedBusy) return;
    _reportedBusy = busy;
    widget.onBusyChanged(busy);
  }

  Future<void> _refresh() async {
    final generation = ++_diagGeneration;
    try {
      final status = await diagnosticStatus();
      if (mounted && generation == _diagGeneration) {
        setState(() => _status = status);
      }
    } on Object {
      // Ignore transient status lookup failures during teardown.
    }
  }

  AppLocalizations get _l10n =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('en'));

  void _showResult(String message, {required bool isError}) {
    if (!mounted) return;
    KStatusToast.show(
      context,
      message,
      tone: isError ? KToastTone.error : KToastTone.success,
    );
  }

  Future<void> _toggle(bool enabled) async {
    if (_busy) return;
    _toggling = true;
    _syncBusy();
    _toggleBusyTimer?.cancel();
    _toggleBusyTimer = Timer(KDurations.feedback, () {
      _toggleBusyTimer = null;
      if (mounted && _toggling && !_showToggleBusy) {
        setState(() => _showToggleBusy = true);
      }
    });
    var persisted = false;
    try {
      persisted = await setDiagnosticLoggingEnabled(enabled: enabled);
      final statusGen = ++_diagGeneration;
      final status = await diagnosticStatus();
      if (!mounted) return;
      if (statusGen == _diagGeneration) {
        setState(() => _status = status);
      }
      if (!persisted) {
        _showResult(_l10n.diagnosticsToggleFailed, isError: true);
      }
    } on Object {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(_l10n.diagnosticsToggleFailed, isError: true);
    } finally {
      _toggleBusyTimer?.cancel();
      _toggleBusyTimer = null;
      _toggling = false;
      final wasShowing = _showToggleBusy;
      _showToggleBusy = false;
      _syncBusy();
      if (mounted && wasShowing) setState(() {});
    }
  }

  String _exportError(DiagnosticExportErrorView error) => switch (error) {
    DiagnosticExportErrorView_NoLogs() => _l10n.diagnosticsNoLogs,
    DiagnosticExportErrorView_Busy() => _l10n.diagnosticsBusy,
    DiagnosticExportErrorView_Unavailable() => _l10n.diagnosticsUnavailable,
    DiagnosticExportErrorView_File(field0: FileErrorView.alreadyExists) =>
      _l10n.accessErrorAlreadyExists,
    DiagnosticExportErrorView_File(field0: FileErrorView.permissionDenied) =>
      _l10n.diagnosticsPermissionDenied,
    _ => _l10n.diagnosticsExportFailed,
  };

  Future<void> _export() async {
    if (_busy || !_status.canExport) return;
    setState(() {
      _exporting = true;
    });
    _syncBusy();
    try {
      await exportDiagnosticLogs();
      if (!mounted) return;
      final statusGen = ++_diagGeneration;
      final status = await diagnosticStatus();
      if (!mounted) return;
      if (statusGen == _diagGeneration) {
        setState(() => _status = status);
      }
      if (status.exportInProgress) return;
      final (feedback, isError) = switch (status.lastExport) {
        DiagnosticExportOutcomeView_Succeeded() => (
          _l10n.diagnosticsExported,
          false,
        ),
        DiagnosticExportOutcomeView_Cancelled() => (null, false),
        DiagnosticExportOutcomeView_OutcomeUncertain() ||
        null => (_l10n.diagnosticsExportUncertain, true),
        DiagnosticExportOutcomeView_Failed(:final field0) => (
          _exportError(field0),
          true,
        ),
      };
      if (feedback != null) {
        _showResult(feedback, isError: isError);
      }
    } on DiagnosticExportErrorView catch (error) {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(_exportError(error), isError: true);
    } on Object {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(_l10n.diagnosticsExportFailed, isError: true);
    } finally {
      _exporting = false;
      _syncBusy();
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _clear() async {
    if (_busy || !_status.canClear) return;
    final confirmed = await _confirmation.ask(
      context,
      title: _l10n.diagnosticsClearTitle,
      detail: _status.enabled
          ? _l10n.diagnosticsClearDetailRecording
          : _l10n.diagnosticsClearDetail,
      action: _l10n.diagnosticsClearAction,
      danger: true,
    );
    if (!mounted) return;
    restoreSettingsFocus(context, [_clearFocus, _recordingFocus]);
    if (!confirmed) return;
    setState(() {
      _clearing = true;
    });
    _syncBusy();
    try {
      await clearDiagnosticLogs();
      final statusGen = ++_diagGeneration;
      final status = await diagnosticStatus();
      if (!mounted) return;
      if (statusGen == _diagGeneration) {
        setState(() => _status = status);
      }
      _showResult(_l10n.diagnosticsCleared, isError: false);
    } on DiagnosticClearErrorView catch (error) {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(
        error == DiagnosticClearErrorView.busy
            ? _l10n.diagnosticsBusy
            : _l10n.diagnosticsClearPartial,
        isError: true,
      );
    } on Object {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(_l10n.diagnosticsClearPartial, isError: true);
    } finally {
      _clearing = false;
      _syncBusy();
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canExport = !_visualBusy && _status.canExport;
    final canClear = !_visualBusy && _status.canClear;
    final retainedTitle = _status.clearing || _clearing
        ? _l10n.diagnosticsClearing
        : switch (_status.hasLogs) {
            true => _l10n.settingsSummaryDiagnosticsHasLogs,
            false => _l10n.diagnosticsNoLogsStatus,
            null => _l10n.diagnosticsStatusFailed,
          };
    final externalBusy = _status.exportInProgress || _status.clearing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: _l10n.diagnosticsTitle,
          footer: _l10n.diagnosticsFooter,
          child: SettingsRows(
            children: [
              KSwitchRow(
                key: const Key('diagnostics-enabled'),
                focusNode: _recordingFocus,
                fill: Colors.transparent,
                title: _l10n.diagnosticsRecording,
                value: _status.enabled,
                onChanged: _visualBusy || externalBusy ? null : _toggle,
              ),
              SettingsActionRow(
                title: retainedTitle,
                subtitle:
                    !_status.clearing && !_clearing && _status.hasLogs == null
                    ? _l10n.diagnosticsStatusFailedHint
                    : null,
                actions: [
                  if (!_status.clearing &&
                      !_clearing &&
                      _status.hasLogs == null)
                    KButton(
                      _l10n.commonRetry,
                      key: const Key('diagnostics-retry'),
                      kind: KButtonKind.tonal,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _visualBusy ? null : _refresh,
                    ),
                  KButton(
                    _l10n.commonExportEllipsis,
                    key: const Key('diagnostics-export'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    busy: _exporting || _status.exportInProgress,
                    onPressed: canExport ? _export : null,
                  ),
                  KButton(
                    _l10n.commonClear,
                    key: const Key('diagnostics-clear'),
                    focusNode: _clearFocus,
                    kind: KButtonKind.danger,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    busy: _clearing || _status.clearing,
                    onPressed: canClear ? _clear : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
