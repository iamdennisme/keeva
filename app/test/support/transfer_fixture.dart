import 'dart:async';

import 'package:keeva/src/rust/api/workspace_transfer.dart';

import 'structure_fixture.dart';

class TransferFixture extends WorkspaceStructureFixture {
  ImportPhaseView importPhase = const ImportPhaseView.idle();
  ExportPhaseView exportPhase = ExportPhaseView.idle;
  bool? canImportOverride;
  bool? canExportOverride;
  bool? exportBusyOverride;

  final statusCalls = <String>[];
  final pickFileCalls = <String>[];
  final pickKeyFileCalls = <String>[];
  final clearKeyFileCalls = <String>[];
  final unlockKdbxCalls = <({String session, bool hasPassword})>[];
  final cancelCalls = <String>[];
  final commitCalls = <String>[];
  final exportCalls =
      <
        ({
          String session,
          ExportFormatView format,
          bool hasPassword,
          bool? matchesExpected,
        })
      >[];
  String? expectedExportPassword;

  ImportStepOutcomeView Function(String session)? onPickFile;
  ImportStepOutcomeView Function(String session)? onPickKeyFile;
  void Function(String session)? onClearKeyFile;
  FutureOr<ImportStepOutcomeView> Function(String session, String password)?
  onUnlockKdbx;
  void Function(String session)? onCancelImport;
  FutureOr<ImportCommitOutcomeView> Function(String session)? onCommitImport;
  FutureOr<VaultExportOutcomeView> Function(
    String session,
    ExportFormatView format,
    String? password,
  )?
  onExportVault;

  void resetTransfer() {
    resetStructure();
    importPhase = const ImportPhaseView.idle();
    exportPhase = ExportPhaseView.idle;
    canImportOverride = null;
    canExportOverride = null;
    exportBusyOverride = null;
    statusCalls.clear();
    pickFileCalls.clear();
    pickKeyFileCalls.clear();
    clearKeyFileCalls.clear();
    unlockKdbxCalls.clear();
    cancelCalls.clear();
    commitCalls.clear();
    exportCalls.clear();
    expectedExportPassword = null;
    onPickFile = null;
    onPickKeyFile = null;
    onClearKeyFile = null;
    onUnlockKdbx = null;
    onCancelImport = null;
    onCommitImport = null;
    onExportVault = null;
  }

  bool get _importBusy => switch (importPhase) {
    ImportPhaseView_Choosing() ||
    ImportPhaseView_Reading() ||
    ImportPhaseView_Saving() => true,
    _ => false,
  };

  @override
  TransferStatusView crateApiWorkspaceTransferWorkspaceTransferStatus({
    required String session,
  }) {
    statusCalls.add(session);
    final exportBusy =
        exportBusyOverride ?? (exportPhase != ExportPhaseView.idle);
    return TransferStatusView(
      importPhase: importPhase,
      exportPhase: exportPhase,
      canImport:
          canImportOverride ??
          (workspaceWriteRestriction == null &&
              saveBlock == null &&
              !_importBusy),
      canExport: canExportOverride ?? !exportBusy,
      exportBusy: exportBusy,
    );
  }

  @override
  Future<ImportStepOutcomeView>
  crateApiWorkspaceTransferWorkspaceImportPickFile({
    required String session,
  }) async {
    pickFileCalls.add(session);
    final res = onPickFile != null
        ? onPickFile!(session)
        : const ImportStepOutcomeView.changed();
    uiHub.bump(workspace: true);
    return res;
  }

  @override
  Future<ImportStepOutcomeView>
  crateApiWorkspaceTransferWorkspaceImportPickKeyFile({
    required String session,
  }) async {
    pickKeyFileCalls.add(session);
    final res = onPickKeyFile != null
        ? onPickKeyFile!(session)
        : const ImportStepOutcomeView.changed();
    uiHub.bump(workspace: true);
    return res;
  }

  @override
  void crateApiWorkspaceTransferWorkspaceImportClearKeyFile({
    required String session,
  }) {
    clearKeyFileCalls.add(session);
    if (onClearKeyFile case final handler?) {
      handler(session);
      uiHub.bump(workspace: true);
      return;
    }
    if (importPhase case ImportPhaseView_NeedsCredentials(
      :final fileName,
      :final error,
    )) {
      importPhase = ImportPhaseView.needsCredentials(
        fileName: fileName,
        hasKeyFile: false,
        keyFileName: null,
        error: error,
      );
    }
    uiHub.bump(workspace: true);
  }

  @override
  Future<ImportStepOutcomeView>
  crateApiWorkspaceTransferWorkspaceImportUnlockKdbx({
    required String session,
    required String password,
  }) async {
    unlockKdbxCalls.add((session: session, hasPassword: password.isNotEmpty));
    final res = onUnlockKdbx != null
        ? await onUnlockKdbx!(session, password)
        : const ImportStepOutcomeView.changed();
    uiHub.bump(workspace: true);
    return res;
  }

  @override
  void crateApiWorkspaceTransferWorkspaceImportCancel({
    required String session,
  }) {
    cancelCalls.add(session);
    if (onCancelImport case final handler?) {
      handler(session);
      uiHub.bump(workspace: true);
      return;
    }
    importPhase = const ImportPhaseView.idle();
    uiHub.bump(workspace: true);
  }

  @override
  Future<ImportCommitOutcomeView>
  crateApiWorkspaceTransferWorkspaceCommitImport({
    required String session,
  }) async {
    commitCalls.add(session);
    if (onCommitImport case final handler?) {
      final res = await handler(session);
      uiHub.bump(workspace: true);
      return res;
    }
    importPhase = const ImportPhaseView.idle();
    uiHub.bump(workspace: true);
    return ImportCommitOutcomeView.saved(
      importedEntries: BigInt.from(3),
      targetGroupName: '导入 · 2026-12-10',
    );
  }

  @override
  Future<VaultExportOutcomeView> crateApiWorkspaceTransferWorkspaceExportVault({
    required String session,
    required ExportFormatView format,
    String? currentPassword,
  }) async {
    exportCalls.add((
      session: session,
      format: format,
      hasPassword: currentPassword != null,
      matchesExpected: expectedExportPassword == null
          ? null
          : currentPassword == expectedExportPassword,
    ));
    final res = onExportVault != null
        ? await onExportVault!(session, format, currentPassword)
        : VaultExportOutcomeView.exported(format: format);
    uiHub.bump(workspace: true);
    return res;
  }
}
