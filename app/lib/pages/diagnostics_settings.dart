import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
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
        _showResult('无法更新记录日志开关，请稍后重试', isError: true);
      }
    } on Object {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult('无法更新记录日志开关，请稍后重试', isError: true);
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
    DiagnosticExportErrorView_NoLogs() => '没有可导出的日志',
    DiagnosticExportErrorView_Busy() => '正在处理日志，请稍后重试',
    DiagnosticExportErrorView_Unavailable() => '诊断日志服务暂不可用，请重启应用后重试',
    DiagnosticExportErrorView_File(field0: FileErrorView.alreadyExists) =>
      '文件已存在，请更换文件名',
    DiagnosticExportErrorView_File(field0: FileErrorView.permissionDenied) =>
      '没有读写权限，请检查日志文件夹或目标位置的权限后重试',
    _ => '导出诊断日志失败，请稍后重试',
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
        DiagnosticExportOutcomeView_Succeeded() => ('已导出诊断日志', false),
        DiagnosticExportOutcomeView_Cancelled() => (null, false),
        DiagnosticExportOutcomeView_OutcomeUncertain() ||
        null => ('无法确认是否导出成功，请检查目标文件', true),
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
      _showResult('导出诊断日志失败，请稍后重试', isError: true);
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
      title: '清除诊断日志？',
      detail: _status.enabled
          ? '删除全部本机日志，不可撤销；当前仍在记录中，清除后会产生新日志'
          : '删除全部本机日志，不可撤销',
      action: '清除日志',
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
      _showResult('已清除诊断日志', isError: false);
    } on DiagnosticClearErrorView catch (error) {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult(
        error == DiagnosticClearErrorView.busy
            ? '正在处理日志，请稍后重试'
            : '未能清除全部诊断日志，部分文件可能已删除，请稍后重试',
        isError: true,
      );
    } on Object {
      if (!mounted) return;
      unawaited(_refresh());
      _showResult('未能清除全部诊断日志，部分文件可能已删除，请稍后重试', isError: true);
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
        ? '正在清除…'
        : switch (_status.hasLogs) {
            true => '已有日志',
            false => '暂无日志',
            null => '无法读取日志状态',
          };
    final externalBusy = _status.exportInProgress || _status.clearing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: '诊断日志',
          footer: '诊断日志仅存本机，不含密码与路径。',
          child: SettingsRows(
            children: [
              KSwitchRow(
                key: const Key('diagnostics-enabled'),
                focusNode: _recordingFocus,
                fill: Colors.transparent,
                title: '记录日志',
                value: _status.enabled,
                onChanged: _visualBusy || externalBusy ? null : _toggle,
              ),
              SettingsActionRow(
                title: retainedTitle,
                subtitle:
                    !_status.clearing && !_clearing && _status.hasLogs == null
                    ? '请检查本机存储状态后重试'
                    : null,
                actions: [
                  if (!_status.clearing &&
                      !_clearing &&
                      _status.hasLogs == null)
                    KButton(
                      '重试',
                      key: const Key('diagnostics-retry'),
                      kind: KButtonKind.tonal,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _visualBusy ? null : _refresh,
                    ),
                  KButton(
                    '导出…',
                    key: const Key('diagnostics-export'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    busy: _exporting || _status.exportInProgress,
                    onPressed: canExport ? _export : null,
                  ),
                  KButton(
                    '清除',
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
