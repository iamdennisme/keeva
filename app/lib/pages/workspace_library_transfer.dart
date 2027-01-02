import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart' show accessView;
import '../src/rust/api/migration.dart';
import '../src/rust/api/workspace_save.dart';
import '../src/rust/api/workspace_transfer.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'access_feedback.dart' show showToast;
import 'vault_migration_dialog.dart';
import 'workspace_library_transfer_copy.dart';
import 'workspace_library_transfer_csv_dialog.dart';
import 'workspace_library_transfer_import_dialog.dart';

export 'workspace_library_transfer_copy.dart';
export 'workspace_library_transfer_csv_dialog.dart';
export 'workspace_library_transfer_import_dialog.dart';

class WorkspaceLibraryTransfer extends StatefulWidget {
  const WorkspaceLibraryTransfer({
    super.key,
    required this.session,
    required this.compact,
    required this.writable,
    required this.host,
    required this.onRefresh,
    this.settings,
    this.saveBlock,
    this.onBusyChanged,
    this.onUpgradeVault,
    this.onPickMigrationFile,
    this.onPickMigrationKeyFile,
    this.onClearMigrationKeyFile,
    this.onCancelMigration,
    this.onExportMigratedVault,
  });

  final String session;
  final bool compact;
  final bool writable;
  final EffectHost host;
  final VoidCallback onRefresh;
  final LibrarySettingsView? settings;
  final SaveBlockKindView? saveBlock;
  final ValueChanged<bool>? onBusyChanged;
  final WorkspaceUpgradeVaultFn? onUpgradeVault;
  final PickMigrationFileFn? onPickMigrationFile;
  final PickMigrationKeyFileFn? onPickMigrationKeyFile;
  final ClearMigrationKeyFileFn? onClearMigrationKeyFile;
  final CancelMigrationFn? onCancelMigration;
  final ExportMigratedVaultFn? onExportMigratedVault;

  @override
  State<WorkspaceLibraryTransfer> createState() =>
      _WorkspaceLibraryTransferState();
}

class _WorkspaceLibraryTransferState extends State<WorkspaceLibraryTransfer> {
  static final _emptyStatus = TransferStatusView(
    importPhase: const ImportPhaseView.idle(),
    exportPhase: ExportPhaseView.idle,
    canImport: false,
    canExport: false,
    exportBusy: false,
    csvExportAudit: ExportAuditView(
      exportableEntries: BigInt.zero,
      omittedPasskeys: BigInt.zero,
      omittedAttachments: BigInt.zero,
      omittedExtendedEntries: BigInt.zero,
      warningText: '',
    ),
  );

  late TransferStatusView _status;
  final _pickFocus = FocusNode();
  final _exportKdbxFocus = FocusNode();
  final _exportCsvFocus = FocusNode();
  final _upgradeCurrentFocus = FocusNode();
  final _upgradePickFocus = FocusNode();
  StreamSubscription<void>? _workspaceSub;
  StreamSubscription<void>? _entriesSub;
  StreamSubscription<void>? _accessSub;
  KModalRoute<ImportDialogResult?>? _importDialogRoute;
  KModalRoute<CsvExportDialogResult?>? _csvDialogRoute;
  KModalRoute<MigrationOutcomeView_Exported?>? _migrationDialogRoute;
  ValueNotifier<MigrationOfferView?>? _migrationOfferNotifier;
  String? _importNoticeMessage;
  bool _pickingImport = false;
  bool _committingImport = false;
  bool _kdbxExporting = false;
  bool _csvExporting = false;
  bool _pickingMigrationFile = false;
  bool _upgradingCurrent = false;
  bool _reportedBusy = false;
  ExportFormatView? _activeExportFormat;

  bool get _importChoosingOrReading =>
      _pickingImport ||
      _status.importPhase is ImportPhaseView_Choosing ||
      _status.importPhase is ImportPhaseView_Reading;

  bool get _importSaving =>
      _committingImport || _status.importPhase is ImportPhaseView_Saving;

  bool get _externalExportBusy =>
      _status.exportBusy || _status.exportPhase != ExportPhaseView.idle;

  bool get _kdbxExportBusy =>
      _kdbxExporting ||
      (!_csvExporting &&
          _activeExportFormat != ExportFormatView.csv &&
          _externalExportBusy);

  bool get _csvExportBusy =>
      _csvExporting ||
      (_activeExportFormat == ExportFormatView.csv && _externalExportBusy);

  bool get _busy =>
      _importDialogRoute != null ||
      _csvDialogRoute != null ||
      _migrationDialogRoute != null ||
      _importChoosingOrReading ||
      _importSaving ||
      _kdbxExporting ||
      _csvExporting ||
      _pickingMigrationFile ||
      _upgradingCurrent ||
      _externalExportBusy;

  bool get _hasCancelableImport =>
      _importDialogRoute != null ||
      _pickingImport ||
      _status.importPhase is ImportPhaseView_Choosing ||
      _status.importPhase is ImportPhaseView_Reading ||
      _status.importPhase is ImportPhaseView_Staged;

  @override
  void initState() {
    super.initState();
    _attachHost(widget.host);
    _status = _readStatus(widget.session).$1;
    _syncBusy();
    _scheduleInitialStagedDialogIfNeeded();
  }

  @override
  void didUpdateWidget(WorkspaceLibraryTransfer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host != widget.host) {
      _detachHost();
      _attachHost(widget.host);
    }
    if (oldWidget.session != widget.session) {
      final shouldCancelOld = _hasCancelableImport;
      _dismissOpenDialogs(inDispose: false);
      if (shouldCancelOld) {
        tryCancelWorkspaceImport(oldWidget.session);
      }
      _importNoticeMessage = null;
      _pickingImport = false;
      _committingImport = false;
      _kdbxExporting = false;
      _csvExporting = false;
      _pickingMigrationFile = false;
      _upgradingCurrent = false;
      _activeExportFormat = null;
      _status = _readStatus(widget.session).$1;
      _syncBusy();
      _scheduleInitialStagedDialogIfNeeded();
    }
  }

  @override
  void dispose() {
    final shouldCancel = _hasCancelableImport;
    _dismissOpenDialogs(inDispose: true);
    if (shouldCancel) {
      tryCancelWorkspaceImport(widget.session);
    }
    if (_reportedBusy) {
      _reportedBusy = false;
      final onBusyChanged = widget.onBusyChanged;
      if (onBusyChanged != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          onBusyChanged(false);
        });
      }
    }
    _detachHost();
    _pickFocus.dispose();
    _exportKdbxFocus.dispose();
    _exportCsvFocus.dispose();
    _upgradeCurrentFocus.dispose();
    _upgradePickFocus.dispose();
    super.dispose();
  }

  void _attachHost(EffectHost host) {
    _workspaceSub = host.workspaceChanges.listen((_) => _refreshStatus());
    _entriesSub = host.vaultEntriesChanges.listen((_) => _refreshStatus());
    _accessSub = host.accessChanges.listen((_) => _syncMigrationOffer());
  }

  void _detachHost() {
    unawaited(_workspaceSub?.cancel());
    _workspaceSub = null;
    unawaited(_entriesSub?.cancel());
    _entriesSub = null;
    unawaited(_accessSub?.cancel());
    _accessSub = null;
  }

  void _syncMigrationOffer() {
    final notifier = _migrationOfferNotifier;
    if (notifier == null || _migrationDialogRoute == null) return;
    try {
      final latest = accessView().pendingMigration;
      notifier.value = latest;
    } on Object {
      // Ignore transient access read errors during modal updates.
    }
  }

  void _dismissOpenDialogs({required bool inDispose}) {
    final importRoute = _importDialogRoute;
    final csvRoute = _csvDialogRoute;
    final migrationRoute = _migrationDialogRoute;
    final notifier = _migrationOfferNotifier;
    _importDialogRoute = null;
    _csvDialogRoute = null;
    _migrationDialogRoute = null;
    _migrationOfferNotifier = null;
    notifier?.dispose();
    if (inDispose) {
      scheduleSafeRouteRemoval(importRoute);
      scheduleSafeRouteRemoval(csvRoute);
      scheduleSafeRouteRemoval(migrationRoute);
    } else {
      removeRouteSafely(importRoute);
      removeRouteSafely(csvRoute);
      removeRouteSafely(migrationRoute);
    }
  }

  (TransferStatusView, bool) _readStatus(String session) {
    try {
      return (workspaceTransferStatus(session: session), false);
    } on TransferApiErrorView catch (error) {
      return (_emptyStatus, error == TransferApiErrorView.stale);
    } on Object {
      return (_emptyStatus, false);
    }
  }

  void _refreshStatus() {
    if (!mounted) return;
    final (next, stale) = _readStatus(widget.session);
    if (stale) {
      _dismissOpenDialogs(inDispose: false);
    } else if (_importDialogRoute != null &&
        !_committingImport &&
        next.importPhase is! ImportPhaseView_Staged &&
        next.importPhase is! ImportPhaseView_Saving) {
      final importRoute = _importDialogRoute;
      _importDialogRoute = null;
      removeRouteSafely(importRoute);
    }
    setState(() => _status = next);
    _syncBusy();
  }

  void _syncBusy() {
    final busy = _busy;
    if (busy == _reportedBusy) return;
    _reportedBusy = busy;
    final onBusyChanged = widget.onBusyChanged;
    if (onBusyChanged == null) return;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) onBusyChanged(_reportedBusy);
      });
      return;
    }
    onBusyChanged(busy);
  }

  void _scheduleInitialStagedDialogIfNeeded() {
    if (_status.importPhase is! ImportPhaseView_Staged) return;
    final expectedSession = widget.session;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.session != expectedSession) return;
      if (!Visibility.of(context)) return;
      if (_importDialogRoute != null ||
          _csvDialogRoute != null ||
          _pickingImport) {
        return;
      }
      if (_status.importPhase case ImportPhaseView_Staged(:final preview)) {
        unawaited(_openImportDialog(preview));
      }
    });
  }

  Future<void> _onPickImportFile() async {
    if (!widget.writable ||
        widget.saveBlock != null ||
        !_status.canImport ||
        _busy ||
        _importDialogRoute != null ||
        _csvDialogRoute != null) {
      return;
    }
    final activeSession = widget.session;
    setState(() {
      _importNoticeMessage = null;
      _pickingImport = true;
    });
    _syncBusy();
    ImportPreviewView? stagedPreview;
    try {
      final outcome = await workspaceImportPickFile(session: activeSession);
      if (!mounted || widget.session != activeSession) return;
      switch (outcome) {
        case ImportPickOutcomeView_Staged(:final preview):
          stagedPreview = preview;
        case ImportPickOutcomeView_Cancelled():
          break;
        case ImportPickOutcomeView_Failed(:final error):
          _importNoticeMessage = transferFailureText(error, l10n: context.l10n);
      }
    } on TransferApiErrorView catch (error) {
      if (!mounted || widget.session != activeSession) return;
      _importNoticeMessage = transferApiErrorText(error, l10n: context.l10n);
    } on Object {
      if (!mounted || widget.session != activeSession) return;
      _importNoticeMessage = transferErrorText(
        TransferErrorView.corrupted,
        l10n: context.l10n,
      );
    } finally {
      if (widget.session == activeSession) {
        _pickingImport = false;
        if (mounted) {
          _status = _readStatus(activeSession).$1;
          setState(() {});
        }
        _syncBusy();
      }
    }
    if (stagedPreview != null && mounted && widget.session == activeSession) {
      await _openImportDialog(stagedPreview);
    }
  }

  Future<void> _openImportDialog(ImportPreviewView preview) async {
    if (!mounted || _importDialogRoute != null) return;
    final activeSession = widget.session;
    final route = buildImportModalRoute(
      context: context,
      session: activeSession,
      initialPreview: preview,
      onCommittingChanged: (committing) {
        if (widget.session != activeSession) return;
        _committingImport = committing;
        _syncBusy();
        if (mounted) setState(() {});
      },
    );
    _importDialogRoute = route;
    setState(() {});
    _syncBusy();
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    if (identical(_importDialogRoute, route)) {
      _importDialogRoute = null;
    }
    if (!mounted || widget.session != activeSession) return;
    _committingImport = false;
    _refreshStatus();
    restoreSettingsFocus(context, [_pickFocus, _exportCsvFocus]);
    if (result case ImportDialogSaved(:final importedEntries)) {
      widget.onRefresh();
      showToast(
        context,
        context.l10n.transferImportedToast('$importedEntries'),
        tone: KToastTone.success,
      );
    }
  }

  Future<void> _onExportKdbx() async {
    if (!_status.canExport ||
        _busy ||
        _importDialogRoute != null ||
        _csvDialogRoute != null) {
      return;
    }
    final activeSession = widget.session;
    setState(() {
      _kdbxExporting = true;
      _activeExportFormat = ExportFormatView.kdbx;
    });
    _syncBusy();
    try {
      final outcome = await workspaceExportVault(
        session: activeSession,
        format: ExportFormatView.kdbx,
      );
      if (!mounted || widget.session != activeSession) return;
      switch (outcome) {
        case VaultExportOutcomeView_Exported():
          showToast(
            context,
            context.l10n.transferExportedBackupToast,
            tone: KToastTone.success,
          );
        case VaultExportOutcomeView_Cancelled():
          break;
        case VaultExportOutcomeView_Failed(:final error):
          showToast(
            context,
            transferFailureText(error, l10n: context.l10n),
            tone: KToastTone.error,
          );
      }
    } on TransferApiErrorView catch (error) {
      if (!mounted || widget.session != activeSession) return;
      showToast(
        context,
        transferApiErrorText(error, l10n: context.l10n),
        tone: KToastTone.error,
      );
    } on Object {
      if (!mounted || widget.session != activeSession) return;
      showToast(
        context,
        transferErrorText(TransferErrorView.encodeFailed, l10n: context.l10n),
        tone: KToastTone.error,
      );
    } finally {
      if (widget.session == activeSession) {
        _kdbxExporting = false;
        if (_activeExportFormat == ExportFormatView.kdbx) {
          _activeExportFormat = null;
        }
        if (mounted) {
          _status = _readStatus(activeSession).$1;
          setState(() {});
        }
        _syncBusy();
      }
    }
  }

  Future<void> _onOpenCsvExportDialog() async {
    if (!_status.canExport ||
        _busy ||
        _importDialogRoute != null ||
        _csvDialogRoute != null) {
      return;
    }
    final activeSession = widget.session;
    final latest = _readStatus(activeSession).$1;
    _status = latest;
    final route = buildCsvExportModalRoute(
      context: context,
      session: activeSession,
      warningText: csvExportWarningText(
        latest.csvExportAudit,
        l10n: context.l10n,
      ),
      onExportingChanged: (exporting) {
        if (widget.session != activeSession) return;
        _csvExporting = exporting;
        _activeExportFormat = exporting ? ExportFormatView.csv : null;
        _syncBusy();
        if (mounted) setState(() {});
      },
    );
    _csvDialogRoute = route;
    setState(() {});
    _syncBusy();
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    if (identical(_csvDialogRoute, route)) {
      _csvDialogRoute = null;
    }
    if (!mounted || widget.session != activeSession) return;
    _csvExporting = false;
    if (_activeExportFormat == ExportFormatView.csv) {
      _activeExportFormat = null;
    }
    _refreshStatus();
    restoreSettingsFocus(context, [_exportCsvFocus, _pickFocus]);
    switch (result) {
      case CsvExportSucceeded():
        showToast(
          context,
          context.l10n.transferExportedCsvToast,
          tone: KToastTone.success,
        );
      case CsvExportFailed(:final message):
        showToast(context, message, tone: KToastTone.error);
      case null:
        break;
    }
  }

  Widget? _buildImportInlineNotice(AppLocalizations l10n) {
    if (!widget.writable && widget.saveBlock == null) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.rowGap),
        child: KNotice(
          key: const Key('transfer-import-notice'),
          tone: KNoticeTone.warning,
          body: l10n.transferReadOnlyImportNotice,
        ),
      );
    }
    if (_status.importBlock == ImportBlockReasonView.unsavedEntryDraft) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.rowGap),
        child: KNotice(
          key: const Key('transfer-import-notice'),
          tone: KNoticeTone.warning,
          body: l10n.transferApiUnsavedDraft,
        ),
      );
    }
    if (_importNoticeMessage case final message?) {
      return Padding(
        padding: const EdgeInsets.only(top: KSpace.rowGap),
        child: KNotice(
          key: const Key('transfer-import-notice'),
          tone: KNoticeTone.error,
          body: message,
        ),
      );
    }
    return null;
  }

  Future<void> _onUpgradeCurrentVault(KdbxVersionView target) async {
    final settings = widget.settings;
    if (settings == null || _busy) return;
    final activeSession = widget.session;
    final route = buildWorkspaceUpgradeModalRoute(
      context: context,
      session: activeSession,
      sourceVersion: settings.kdbxVersion,
      targetVersion: target,
      kdfKind: settings.kdfKind,
      onUpgrade: widget.onUpgradeVault,
    );
    _upgradingCurrent = true;
    _migrationDialogRoute = route;
    setState(() {});
    _syncBusy();
    try {
      final result = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      if (identical(_migrationDialogRoute, route)) {
        _migrationDialogRoute = null;
      }
      if (!mounted || widget.session != activeSession) return;
      if (result case final MigrationOutcomeView_Exported exported) {
        final l10n = context.l10n;
        showToast(
          context,
          l10n.vaultUpgradeSuccessToast(
            formatKdbxVersion(exported.report.to),
            exported.report.entries.toInt(),
          ),
          tone: KToastTone.success,
        );
        widget.onRefresh();
      }
    } finally {
      _upgradingCurrent = false;
      if (identical(_migrationDialogRoute, route)) {
        _migrationDialogRoute = null;
      }
      if (mounted) {
        _syncBusy();
        setState(() {});
        restoreSettingsFocus(context, [
          _upgradeCurrentFocus,
          _upgradePickFocus,
        ]);
      }
    }
  }

  Future<void> _onPickMigrationFile() async {
    if (_busy) return;
    final activeSession = widget.session;
    setState(() => _pickingMigrationFile = true);
    _syncBusy();
    MigrationOfferView? stagedOffer;
    try {
      final pick = widget.onPickMigrationFile ?? accessPickMigrationFile;
      final outcome = await pick();
      if (!mounted || widget.session != activeSession) return;
      switch (outcome) {
        case MigrationPickOutcomeView_Staged(:final offer):
          stagedOffer = offer;
        case MigrationPickOutcomeView_Cancelled():
          break;
        case MigrationPickOutcomeView_Failed(:final error):
          showToast(
            context,
            migrationErrorText(error, l10n: context.l10n),
            tone: KToastTone.error,
          );
      }
    } on Object {
      if (!mounted || widget.session != activeSession) return;
      showToast(
        context,
        context.l10n.vaultUpgradeErrorCorrupted,
        tone: KToastTone.error,
      );
    } finally {
      if (widget.session == activeSession) {
        _pickingMigrationFile = false;
        if (mounted) setState(() {});
        _syncBusy();
      }
    }
    if (stagedOffer != null && mounted && widget.session == activeSession) {
      await _openFileMigrationDialog(stagedOffer);
    }
  }

  Future<void> _openFileMigrationDialog(MigrationOfferView offer) async {
    if (!mounted || _migrationDialogRoute != null) return;
    final activeSession = widget.session;
    final notifier = ValueNotifier<MigrationOfferView?>(offer);
    final route = buildLegacyMigrationModalRoute(
      context: context,
      offerListenable: notifier,
      onPickKeyFile: widget.onPickMigrationKeyFile,
      onClearKeyFile: widget.onClearMigrationKeyFile,
      onCancel: widget.onCancelMigration,
      onExport: widget.onExportMigratedVault,
    );
    _migrationOfferNotifier = notifier;
    _migrationDialogRoute = route;
    setState(() {});
    _syncBusy();
    try {
      final result = await Navigator.of(
        context,
        rootNavigator: true,
      ).push(route);
      if (identical(_migrationDialogRoute, route)) {
        _migrationDialogRoute = null;
      }
      if (!mounted || widget.session != activeSession) return;
      if (result case final MigrationOutcomeView_Exported exported) {
        final l10n = context.l10n;
        showToast(
          context,
          l10n.vaultUpgradeSuccessToast(
            formatKdbxVersion(exported.report.to),
            exported.report.entries.toInt(),
          ),
          tone: KToastTone.success,
        );
        widget.onRefresh();
      }
    } finally {
      if (identical(_migrationOfferNotifier, notifier)) {
        _migrationOfferNotifier = null;
      }
      notifier.dispose();
      if (identical(_migrationDialogRoute, route)) {
        _migrationDialogRoute = null;
      }
      if (mounted) {
        _syncBusy();
        setState(() {});
        restoreSettingsFocus(context, [_upgradePickFocus]);
      }
    }
  }

  Widget _buildUpgradeSection(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final settings = widget.settings;
    final target = settings?.upgradeTarget;
    final modalOpen =
        _importDialogRoute != null ||
        _csvDialogRoute != null ||
        _migrationDialogRoute != null;
    final canUpgrade = !_busy && !modalOpen;
    return SettingsSection(
      title: l10n.vaultUpgradeSectionTitle,
      footer: l10n.vaultUpgradeSectionFooter,
      child: SettingsRows(
        children: [
          if (settings != null && target != null)
            SettingsActionRow(
              key: const Key('transfer-kdbx-version'),
              title: l10n.vaultUpgradeCurrentLabel,
              actions: [
                Text(
                  l10n.vaultUpgradeCurrentVersion(
                    formatKdbxVersion(settings.kdbxVersion),
                  ),
                  style: ui.style(
                    ui.type.caption,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
                KButton(
                  l10n.vaultUpgradeCurrentAction(formatKdbxVersion(target)),
                  key: const Key('transfer-upgrade-current-vault'),
                  focusNode: _upgradeCurrentFocus,
                  kind: KButtonKind.tonal,
                  layout: KButtonLayout.compact,
                  capsule: true,
                  onPressed: canUpgrade
                      ? () => unawaited(_onUpgradeCurrentVault(target))
                      : null,
                ),
              ],
            )
          else if (settings != null)
            SettingsDisclosureRow(
              key: const Key('transfer-kdbx-version'),
              title: l10n.vaultUpgradeCurrentLabel,
              value: l10n.vaultUpgradeCurrentVersion(
                formatKdbxVersion(settings.kdbxVersion),
              ),
              showChevron: false,
            ),
          SettingsDisclosureRow(
            key: const Key('transfer-upgrade-pick-file'),
            focusNode: _upgradePickFocus,
            title: l10n.vaultUpgradePickFileAction,
            busy: _pickingMigrationFile,
            onPressed: canUpgrade
                ? () => unawaited(_onPickMigrationFile())
                : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final modalOpen =
        _importDialogRoute != null ||
        _csvDialogRoute != null ||
        _migrationDialogRoute != null;
    final canPickImport =
        widget.writable &&
        widget.saveBlock == null &&
        _status.canImport &&
        !_busy &&
        !modalOpen;
    final canExport = _status.canExport && !_busy && !modalOpen;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: l10n.commonImport,
          child: SettingsRows(
            children: [
              SettingsDisclosureRow(
                key: const Key('transfer-import-pick'),
                focusNode: _pickFocus,
                title: l10n.transferPickFromFile,
                busy: _importChoosingOrReading,
                onPressed: canPickImport ? _onPickImportFile : null,
              ),
            ],
          ),
        ),
        ?_buildImportInlineNotice(l10n),
        SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg),
        SettingsSection(
          title: l10n.commonExport,
          child: SettingsRows(
            children: [
              SettingsDisclosureRow(
                key: const Key('transfer-export-kdbx'),
                focusNode: _exportKdbxFocus,
                title: l10n.transferExportKdbxBackup,
                busy: _kdbxExportBusy,
                onPressed: canExport ? _onExportKdbx : null,
              ),
              SettingsDisclosureRow(
                key: const Key('transfer-export-csv'),
                focusNode: _exportCsvFocus,
                title: l10n.transferExportPlaintextCsv,
                busy: _csvExportBusy,
                onPressed: canExport ? _onOpenCsvExportDialog : null,
              ),
            ],
          ),
        ),
        SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg),
        _buildUpgradeSection(context),
      ],
    );
  }
}
