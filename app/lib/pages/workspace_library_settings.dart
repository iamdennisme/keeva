import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart' show VaultSummary;
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart' show ConnectionSummaryView;
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'vault_backup_dialog.dart';
import 'vault_migration_dialog.dart';
import 'workspace_library_credential_bridge.dart';
import 'workspace_library_credentials.dart';
import 'workspace_library_credentials_views.dart';
import 'workspace_library_settings_views.dart';
import 'workspace_library_transfer.dart';

export 'workspace_library_settings_views.dart' show LibrarySettingsSection;

enum _Field { name, count, size }

class LibrarySettingsDetail extends StatefulWidget {
  const LibrarySettingsDetail({
    super.key,
    required this.compact,
    required this.contentPadding,
    required this.session,
    required this.settings,
    required this.section,
    required this.writable,
    required this.host,
    required this.keyFileName,
    required this.onRefresh,
    this.vault,
    this.connections = const [],
    this.backup,
    this.onBusyChanged,
    this.onOpenCredentials,
    this.onUpgradeVault,
    this.onPickMigrationFile,
    this.onPickMigrationKeyFile,
    this.onClearMigrationKeyFile,
    this.onCancelMigration,
    this.onExportMigratedVault,
    this.saveBlock,
    this.active = true,
  });

  final bool compact, writable, active;
  final EdgeInsetsDirectional contentPadding;
  final String session;
  final LibrarySettingsView settings;
  final LibrarySettingsSection section;
  final EffectHost host;
  final String? keyFileName;
  final VaultSummary? vault;
  final List<ConnectionSummaryView> connections;
  final VaultBackupSummaryView? backup;
  final SaveBlockKindView? saveBlock;
  final VoidCallback onRefresh;
  final VoidCallback? onOpenCredentials;
  final WorkspaceUpgradeVaultFn? onUpgradeVault;
  final PickMigrationFileFn? onPickMigrationFile;
  final PickMigrationKeyFileFn? onPickMigrationKeyFile;
  final ClearMigrationKeyFileFn? onClearMigrationKeyFile;
  final CancelMigrationFn? onCancelMigration;
  final ExportMigratedVaultFn? onExportMigratedVault;
  final ValueChanged<bool>? onBusyChanged;

  @override
  State<LibrarySettingsDetail> createState() => LibrarySettingsDetailState();
}

class LibrarySettingsDetailState extends State<LibrarySettingsDetail> {
  final _inputs = {for (final f in _Field.values) f: TextEditingController()};
  final _focus = {for (final f in _Field.values) f: FocusNode()};
  final _historySwitch = FocusScopeNode();
  GlobalKey<LibraryCredentialsFormState> _credentials = GlobalKey();
  final _confirmation = KConfirmationController();
  LibrarySettingsPreviewView? _preview;
  FocusNode? _origin;
  DraftSaveIssueView? _issue;
  LibrarySettingsEditView? _retryEdit;
  bool _reloadingConfirm = false,
      _saving = false,
      _showSaveBusy = false,
      _reloading = false;
  bool _reportedBusy = false, _credentialBusy = false, _transferBusy = false;
  Timer? _saveBusyTimer;
  int _blurCommitSuppressionDepth = 0;
  String? _credentialIssue;
  late bool _credentialsMounted =
      widget.section == LibrarySettingsSection.credentials;
  late bool _transferMounted =
      widget.section == LibrarySettingsSection.transfer;

  bool get _blurCommitSuppressed => _blurCommitSuppressionDepth > 0;

  bool get _busy =>
      _saving ||
      _reloading ||
      _preview != null ||
      _credentialBusy ||
      _transferBusy;
  bool get _editable =>
      widget.writable &&
      widget.saveBlock == null &&
      !_busy &&
      widget.settings.pendingSettingsReadback == null &&
      widget.settings.pendingCredentialsReadback == null;

  bool get _visualBusy =>
      _showSaveBusy ||
      _reloading ||
      _preview != null ||
      _credentialBusy ||
      _transferBusy;

  bool get _visualEditable =>
      widget.writable &&
      widget.saveBlock == null &&
      !_visualBusy &&
      widget.settings.pendingSettingsReadback == null &&
      widget.settings.pendingCredentialsReadback == null;

  void setBlurCommitSuppressed(bool suppressed) {
    if (suppressed) {
      _blurCommitSuppressionDepth += 1;
    } else if (_blurCommitSuppressionDepth > 0) {
      _blurCommitSuppressionDepth -= 1;
    }
  }

  bool finishFieldEditing() {
    if (_preview != null || _issue != null) return false;
    if (!_editable) return true;
    for (final field in _Field.values) {
      final dirty = _inputs[field]!.text != _text(field, widget.settings);
      if (!_focus[field]!.hasFocus && !dirty) continue;
      _submitField(field);
      if (_preview != null || _issue != null) return false;
    }
    return _preview == null && _issue == null;
  }

  bool get hasUnsubmittedInput =>
      (_credentials.currentState?.hasUnsubmittedInput ?? false) ||
      (widget.settings.pendingSettingsReadback == null &&
          (_retryEdit != null ||
              _Field.values.any(
                (f) => _inputs[f]!.text != _text(f, widget.settings),
              )));

  bool get isBusy => _busy;

  void _credentialChanged({required bool busy, required String? issue}) {
    _credentialBusy = busy;
    if (_credentialIssue != issue) setState(() => _credentialIssue = issue);
    _busyChanged();
  }

  void _transferChanged(bool busy) {
    if (!mounted) return;
    _transferBusy = busy;
    _busyChanged();
  }

  void _busyChanged() {
    if (!mounted) return;
    final busy = _busy;
    if (busy == _reportedBusy) return;
    _reportedBusy = busy;
    widget.onBusyChanged?.call(busy);
    setState(() {});
  }

  String _text(_Field field, LibrarySettingsView settings) => switch (field) {
    _Field.name => settings.name ?? '',
    _Field.count => formatHistoryCount(count: settings.historyMaxItems),
    _Field.size =>
      settings.historyMaxSize == null
          ? ''
          : formatHistorySizeMib(bytes: settings.historyMaxSize!),
  };

  @override
  void initState() {
    super.initState();
    for (final field in _Field.values) {
      _inputs[field]!.text = _text(field, widget.settings);
      _focus[field]!.addListener(() {
        if (!_focus[field]!.hasFocus && mounted && !_blurCommitSuppressed) {
          _submitField(field);
        }
      });
    }
  }

  @override
  void didUpdateWidget(LibrarySettingsDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.host != widget.host ||
        oldWidget.onRefresh != widget.onRefresh) {
      _cachedCredentialCallbacks = null;
    }
    if (oldWidget.session != widget.session) {
      _confirmation.dispose();
      _credentials = GlobalKey();
      _credentialsMounted =
          widget.section == LibrarySettingsSection.credentials;
      _transferMounted = widget.section == LibrarySettingsSection.transfer;
      _preview = null;
      _origin = null;
      _issue = null;
      _retryEdit = null;
      _credentialIssue = null;
      _reloadingConfirm = false;
      _saveBusyTimer?.cancel();
      _saveBusyTimer = null;
      _saving = false;
      _showSaveBusy = false;
      _reloading = false;
      _credentialBusy = false;
      _transferBusy = false;
      _blurCommitSuppressionDepth = 0;
      if (_reportedBusy != _busy) {
        _reportedBusy = _busy;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onBusyChanged?.call(_reportedBusy);
        });
      }
    } else {
      if (widget.section == LibrarySettingsSection.credentials) {
        _credentialsMounted = true;
      }
      if (widget.section == LibrarySettingsSection.transfer) {
        _transferMounted = true;
      }
    }
    if (oldWidget.settings.pendingSettingsReadback != null &&
        widget.settings.pendingSettingsReadback == null &&
        (_issue == DraftSaveIssueView.readbackUnavailable ||
            _issue == DraftSaveIssueView.busy)) {
      _issue = null;
    }
    if (widget.settings.pendingCredentialsReadback !=
        oldWidget.settings.pendingCredentialsReadback) {
      _credentialIssue = null;
    }
    for (final field in _Field.values) {
      final latest = _text(field, widget.settings);
      if (oldWidget.session != widget.session ||
          latest != _text(field, oldWidget.settings) ||
          !widget.writable) {
        if (_inputs[field]!.text != latest) _inputs[field]!.text = latest;
      }
    }
  }

  void _onInputChanged() {
    if (_issue != null) {
      setState(() {
        _issue = null;
        _retryEdit = null;
      });
    }
  }

  void _submitField(_Field field, {bool refocus = false}) {
    if (!_editable || _reloadingConfirm) return;
    final controller = _inputs[field]!;
    final text = controller.text.trim();
    final original = _text(field, widget.settings);
    if (text == original) {
      if (controller.text != original) controller.text = original;
      return;
    }
    try {
      final edit = switch (field) {
        _Field.name => LibrarySettingsEditView(name: text),
        _Field.count => LibrarySettingsEditView(
          historyMaxItems: parseHistoryCount(input: text),
        ),
        _Field.size => LibrarySettingsEditView(
          historyMaxSize: parseHistorySizeMib(text: text),
        ),
      };
      final unchanged =
          (field == _Field.count &&
              edit.historyMaxItems == widget.settings.historyMaxItems) ||
          (field == _Field.size &&
              edit.historyMaxSize == widget.settings.historyMaxSize);
      if (unchanged) {
        controller.text = original;
        return;
      }
      _review(edit, origin: _focus[field]);
    } on DraftSaveIssueView catch (issue) {
      setState(() => _issue = issue);
      if (refocus) _focus[field]?.requestFocus();
    }
  }

  void _review(LibrarySettingsEditView edit, {FocusNode? origin}) async {
    if (!_editable) return;
    final session = widget.session;
    try {
      final preview = workspacePreviewLibrarySettings(
        session: session,
        edit: edit,
      );
      _retryEdit = edit;
      if (preview.removedVersions == BigInt.zero) {
        unawaited(_save(preview.reference, confirmed: false));
        return;
      }
      setState(() {
        _preview = preview;
        _origin = origin;
        _issue = null;
      });
      _busyChanged();
      final l = context.l10n;
      final confirmed = await _confirmation.ask(
        context,
        title: l.libraryPruneTitle,
        detail: l.libraryPruneDetail(
          preview.affectedEntries.toInt(),
          preview.removedVersions.toInt(),
        ),
        action: l.libraryPruneAction,
        danger: true,
      );
      if (!mounted || widget.session != session) return;
      if (confirmed && widget.writable && widget.saveBlock == null) {
        await _save(preview.reference, confirmed: true);
      } else {
        _cancelPreview();
      }
    } on DraftSaveIssueView catch (issue) {
      if (!mounted || widget.session != session) return;
      setState(() => _issue = issue);
      widget.onRefresh();
    } on Object {
      if (!mounted || widget.session != session) return;
      final hadPreview = _preview != null;
      setState(() {
        _preview = null;
        _origin = null;
      });
      if (hadPreview) _busyChanged();
      widget.onRefresh();
      showToast(
        context,
        context.l10n.commonOperationFailedRetry,
        tone: KToastTone.error,
      );
    }
  }

  void _cancelPreview() {
    final preview = _preview;
    if (preview == null) return;
    try {
      workspaceCancelLibrarySettings(
        session: widget.session,
        reference: preview.reference,
      );
    } on DraftSaveIssueView catch (issue) {
      if (issue != DraftSaveIssueView.expired) {
        setState(() => _issue = issue);
        return;
      }
    }
    setState(() {
      _preview = null;
      _retryEdit = null;
      for (final field in _Field.values) {
        if (_focus[field] == _origin) {
          _inputs[field]!.text = _text(field, widget.settings);
        }
      }
    });
    final focus = _origin;
    _origin = null;
    _busyChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focus == _historySwitch) {
        _historySwitch.traversalDescendants.firstOrNull?.requestFocus();
      } else {
        focus?.requestFocus();
      }
    });
  }

  Future<void> _save(BigInt reference, {required bool confirmed}) async {
    if (_saving || !widget.writable) return;
    final session = widget.session;
    setState(() {
      _saving = true;
      _preview = null;
      _origin = null;
      _issue = null;
    });
    _busyChanged();
    _saveBusyTimer?.cancel();
    _saveBusyTimer = Timer(KDurations.feedback, () {
      _saveBusyTimer = null;
      if (mounted && _saving && !_showSaveBusy) {
        setState(() => _showSaveBusy = true);
      }
    });
    try {
      await workspaceSaveLibrarySettings(
        session: session,
        reference: reference,
        confirmed: confirmed,
      );
      if (!mounted || widget.session != session) return;
      _retryEdit = null;
      showToast(
        context,
        context.l10n.librarySettingsSavedToast,
        tone: KToastTone.success,
      );
    } on DraftSaveIssueView catch (issue) {
      if (!mounted || widget.session != session) return;
      if (!draftSaveIssueRetryable(issue: issue) ||
          issue == DraftSaveIssueView.readbackUnavailable) {
        _retryEdit = null;
      }
      setState(() => _issue = issue);
    } on Object {
      if (!mounted || widget.session != session) return;
      _retryEdit = null;
      showToast(
        context,
        context.l10n.commonOperationFailedRetry,
        tone: KToastTone.error,
      );
    } finally {
      _saveBusyTimer?.cancel();
      _saveBusyTimer = null;
      _saving = false;
      _showSaveBusy = false;
      if (mounted && widget.session == session) {
        widget.onRefresh();
        _busyChanged();
        setState(() {});
      }
    }
  }

  LibraryCredentialsCallbacks? _cachedCredentialCallbacks;

  LibraryCredentialsCallbacks _credentialCallbacks() =>
      _cachedCredentialCallbacks ??=
          LibraryCredentialBridge(
            host: widget.host,
            session: widget.session,
            isMounted: () => mounted,
            onRefresh: widget.onRefresh,
            toastContext: () => context,
          ).buildCallbacks(
            onStateChanged: _credentialChanged,
            pendingCredentialsReadback: () =>
                widget.settings.pendingCredentialsReadback,
          );

  Future<bool> _confirmDiscardForReload() async {
    if (_busy || _reloadingConfirm) return false;
    if (!hasUnsubmittedInput) return true;
    _reloadingConfirm = true;
    try {
      final l = context.l10n;
      return await _confirmation.ask(
        context,
        title: l.libraryReloadDiscardTitle,
        detail: l.draftDiscardDetail,
        cancel: l.commonKeepEditing,
        action: l.libraryReloadDiscardAction,
        danger: true,
      );
    } finally {
      _reloadingConfirm = false;
    }
  }

  Future<void> _reload() async {
    final session = widget.session;
    if (_reloading ||
        !await _confirmDiscardForReload() ||
        !mounted ||
        widget.session != session) {
      return;
    }
    setState(() => _reloading = true);
    _busyChanged();
    try {
      await workspaceReloadAfterSaveBlock(session: session);
    } on DraftSaveIssueView catch (issue) {
      if (mounted && widget.session == session) setState(() => _issue = issue);
    } on Object {
      if (mounted && widget.session == session) {
        showToast(
          context,
          context.l10n.commonOperationFailedRetry,
          tone: KToastTone.error,
        );
      }
    } finally {
      if (mounted && widget.session == session) {
        widget.onRefresh();
        setState(() => _reloading = false);
        _busyChanged();
      }
    }
  }

  @override
  void dispose() {
    _saveBusyTimer?.cancel();
    _saveBusyTimer = null;
    _confirmation.dispose();
    if (_preview case final preview?) {
      try {
        workspaceCancelLibrarySettings(
          session: widget.session,
          reference: preview.reference,
        );
      } on DraftSaveIssueView {
        // Teardown must always proceed to dispose controllers and focus nodes.
      }
    }
    for (final c in _inputs.values) {
      c.dispose();
    }
    for (final n in _focus.values) {
      n.dispose();
    }
    _historySwitch.dispose();
    super.dispose();
  }

  Widget _buildGeneral(BuildContext context) => LibraryGeneralSection(
    compact: widget.compact,
    nameController: _inputs[_Field.name]!,
    nameFocusNode: _focus[_Field.name]!,
    editable: _visualEditable,
    recycleEnabled: widget.settings.recycleEnabled,
    onNameSubmitted: () => _submitField(_Field.name, refocus: true),
    onNameChanged: _onInputChanged,
    onRecycleChanged: (v) =>
        _review(LibrarySettingsEditView(recycleEnabled: v)),
  );

  Widget _buildHistory(BuildContext context) => LibraryHistorySection(
    historyEnabled: widget.settings.historyEnabled,
    editable: _visualEditable,
    historySwitchFocus: _historySwitch,
    countController: _inputs[_Field.count]!,
    sizeController: _inputs[_Field.size]!,
    countFocusNode: _focus[_Field.count]!,
    sizeFocusNode: _focus[_Field.size]!,
    onHistoryEnabledChanged: (v) => _review(
      LibrarySettingsEditView(historyEnabled: v),
      origin: _historySwitch,
    ),
    onCountSubmitted: () => _submitField(_Field.count, refocus: true),
    onSizeSubmitted: () => _submitField(_Field.size, refocus: true),
    onInputChanged: _onInputChanged,
  );

  Widget _buildTransfer(BuildContext context) => WorkspaceLibraryTransfer(
    compact: widget.compact,
    session: widget.session,
    writable: widget.writable,
    saveBlock: widget.saveBlock,
    host: widget.host,
    settings: widget.settings,
    onRefresh: widget.onRefresh,
    onBusyChanged: _transferChanged,
    onUpgradeVault: widget.onUpgradeVault,
    onPickMigrationFile: widget.onPickMigrationFile,
    onPickMigrationKeyFile: widget.onPickMigrationKeyFile,
    onClearMigrationKeyFile: widget.onClearMigrationKeyFile,
    onCancelMigration: widget.onCancelMigration,
    onExportMigratedVault: widget.onExportMigratedVault,
  );

  bool _runningBackup = false;

  Future<void> _openBackupDialog() async {
    final vault = widget.vault;
    if (vault == null) return;
    final changed = await showVaultBackupDialog(
      context,
      host: widget.host,
      vault: vault,
      connections: widget.connections,
      initialBackup: widget.backup,
    );
    if (changed && mounted) widget.onRefresh();
  }

  Future<void> _runBackupNow() async {
    final vault = widget.vault;
    if (vault == null || _runningBackup) return;
    setState(() => _runningBackup = true);
    try {
      await runVaultBackupNow(vaultId: vault.id);
    } on Object {
      // Failure notice is delivered via global notice / refreshed state.
    } finally {
      if (mounted) {
        setState(() => _runningBackup = false);
        widget.onRefresh();
      }
    }
  }

  Widget _buildBackup(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final backup = widget.backup;
    if (backup == null) {
      return SettingsRows(
        children: [
          SettingsDisclosureRow(
            key: const Key('library-settings-backup-configure'),
            title: l.vaultBackupUnconfigured,
            onPressed: _openBackupDialog,
          ),
        ],
      );
    }
    final isFailed = backup.status == BackupStatusKindView.failed;
    final isRunning =
        _runningBackup || backup.status == BackupStatusKindView.running;
    final statusColor = isFailed ? ui.colors.error : ui.colors.onSurfaceVariant;
    final statusText = isRunning
        ? l.vaultBackupStatusRunning
        : backupStatusText(backup, l10n: l);
    return SettingsRows(
      children: [
        Padding(
          key: const Key('library-settings-backup-target'),
          padding: ui.settingsRowPadding,
          child: Row(
            spacing: KSpace.md,
            children: [
              buildBackupTargetMark(backup.targetKind, compact: true),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      backup.connectionLabel?.trim().isNotEmpty == true
                          ? backup.connectionLabel!.trim()
                          : l.commonLocal,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(ui.settingsRowTitle),
                    ),
                    Text(
                      backupFullPath(backup),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: ui.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              KButton(
                l.vaultBackupChangeLocation,
                key: const Key('library-settings-backup-change'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: isRunning
                    ? null
                    : () => unawaited(_openBackupDialog()),
              ),
            ],
          ),
        ),
        Padding(
          key: const Key('library-settings-backup-status'),
          padding: ui.settingsRowPadding,
          child: Row(
            spacing: KSpace.md,
            children: [
              Expanded(
                child: Text(
                  statusText,
                  style: ui.style(ui.type.caption, color: statusColor),
                ),
              ),
              KButton(
                isFailed ? l.commonRetry : l.vaultBackupNow,
                key: const Key('library-settings-backup-run'),
                glyph: Glyph.refresh,
                kind: isFailed ? KButtonKind.primary : KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                busy: isRunning,
                onPressed: isRunning ? null : () => unawaited(_runBackupNow()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final pending = settings.pendingSettingsReadback;
    final showCredentials =
        widget.section == LibrarySettingsSection.credentials;
    final showTransfer = widget.section == LibrarySettingsSection.transfer;
    final hasFeedback =
        _showSaveBusy ||
        (!widget.writable && !showTransfer && widget.saveBlock == null) ||
        widget.saveBlock != null ||
        (!showCredentials && settings.pendingCredentialsReadback != null) ||
        pending != null ||
        _issue != null ||
        (showCredentials &&
            (_credentialIssue != null ||
                settings.pendingCredentialsReadback != null));
    return LibrarySettingsBody(
      compact: widget.compact,
      contentPadding: widget.contentPadding,
      session: widget.session,
      section: widget.section,
      verifyingCredentials: settings.pendingCredentialsReadback != null,
      credentialsEnabled:
          showCredentials &&
          widget.active &&
          widget.writable &&
          widget.saveBlock == null &&
          !_showSaveBusy &&
          pending == null &&
          _preview == null,
      keyFileName: widget.keyFileName,
      credentialsKey: _credentials,
      credentialsMounted: _credentialsMounted,
      transferMounted: _transferMounted,
      buildGeneral: _buildGeneral,
      buildHistory: _buildHistory,
      buildBackup: widget.vault == null ? null : _buildBackup,
      buildTransfer: _buildTransfer,
      credentials: _credentialCallbacks(),
      feedbackPanel: hasFeedback
          ? LibrarySettingsFeedbackPanel(
              saving: _showSaveBusy,
              reloading: _reloading,
              writable: widget.writable || showTransfer,
              editable: _visualEditable,
              busy: _visualBusy,
              showCredentials: showCredentials,
              showTransfer: showTransfer,
              hasRetryEdit: _retryEdit != null,
              saveBlock: widget.saveBlock,
              pendingSettingsReadback: pending,
              pendingCredentialsReadback: settings.pendingCredentialsReadback,
              issue: _issue,
              credentialIssue: _credentialIssue,
              onReload: _reload,
              onOpenCredentials: widget.onOpenCredentials,
              onRetryPendingReadback: () => _save(pending!, confirmed: true),
              onRetrySave: () => _review(_retryEdit!),
            )
          : null,
    );
  }
}
