import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/backup.dart';
import '../src/rust/api/remote.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources.dart';

Widget buildBackupTargetMark(
  BackupTargetKindView kind, {
  bool compact = false,
}) => switch (kind) {
  BackupTargetKindView.local => KRemoteMark.folder(compact: compact),
  BackupTargetKindView.webDav => KRemoteMark.provider(
    ConnectionKindView.webDav,
    compact: compact,
  ),
  BackupTargetKindView.dropbox => KRemoteMark.provider(
    ConnectionKindView.dropbox,
    compact: compact,
  ),
  BackupTargetKindView.oneDrive => KRemoteMark.provider(
    ConnectionKindView.oneDrive,
    compact: compact,
  ),
};

Future<bool> showVaultBackupDialog(
  BuildContext context, {
  required EffectHost host,
  required VaultSummary vault,
  required List<ConnectionSummaryView> connections,
  VaultBackupSummaryView? initialBackup,
}) async {
  final previousFocus = FocusManager.instance.primaryFocus;
  final changed = await Navigator.of(context).push(
    confirmationRoute<bool>(
      context,
      cancelled: false,
      barrierDismissible: true,
      barrierLabel: context.l10n.vaultBackupCloseLabel,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (close) => VaultBackupDialog(
        host: host,
        vault: vault,
        initialConnections: connections,
        initialBackup: initialBackup,
        onClose: close,
      ),
    ),
  );
  if (previousFocus?.context != null) previousFocus!.requestFocus();
  return changed ?? false;
}

class VaultBackupDialog extends StatefulWidget {
  const VaultBackupDialog({
    super.key,
    required this.host,
    required this.vault,
    required this.initialConnections,
    required this.onClose,
    this.initialBackup,
  });

  final EffectHost host;
  final VaultSummary vault;
  final List<ConnectionSummaryView> initialConnections;
  final VaultBackupSummaryView? initialBackup;
  final ValueChanged<bool> onClose;

  @override
  State<VaultBackupDialog> createState() => _VaultBackupDialogState();
}

class _VaultBackupDialogState extends State<VaultBackupDialog> {
  late List<ConnectionSummaryView> _connections = widget.initialConnections;
  late VaultBackupSummaryView? _backup = widget.initialBackup;
  late bool _picking = widget.initialBackup == null;
  bool _busy = false;
  bool _didChange = false;
  String? _error;

  void _reloadBackup() {
    for (final item in listVaultBackups()) {
      if (item.vaultId == widget.vault.id) {
        _backup = item;
        return;
      }
    }
    _backup = null;
  }

  Future<void> _configureLocal() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await configureVaultBackupLocal(vaultId: widget.vault.id);
      if (!mounted) return;
      _handleConfigureOutcome(outcome);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = context.l10n.vaultBackupErrWriteFailed;
      });
    }
  }

  Future<void> _configureRemote(ConnectionSummaryView connection) async {
    if (_busy) return;
    final pick = await showRemoteSources(
      context,
      host: widget.host,
      pickFolderMode: true,
      initialConnection: connection,
    );
    if (!mounted || pick == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await configureVaultBackupRemote(
        vaultId: widget.vault.id,
        connectionId: pick.connection.id,
        folderPath: pick.folderPath,
      );
      if (!mounted) return;
      _handleConfigureOutcome(outcome);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = context.l10n.vaultBackupErrWriteFailed;
      });
    }
  }

  void _handleConfigureOutcome(BackupConfigureOutcomeView outcome) {
    switch (outcome) {
      case BackupConfigureOutcomeView_Configured():
        _didChange = true;
        _reloadBackup();
        showToast(
          context,
          context.l10n.vaultBackupConfiguredToast,
          tone: KToastTone.success,
        );
        setState(() {
          _busy = false;
          _picking = false;
          _error = null;
        });
      case BackupConfigureOutcomeView_Cancelled():
        setState(() => _busy = false);
      case BackupConfigureOutcomeView_Failed(:final error):
        setState(() {
          _busy = false;
          _error = backupErrorText(error, l10n: context.l10n);
        });
    }
  }

  Future<void> _runNow() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await runVaultBackupNow(vaultId: widget.vault.id);
      if (!mounted) return;
      _didChange = true;
      _reloadBackup();
      switch (outcome) {
        case BackupRunOutcomeView_Completed():
          setState(() {
            _busy = false;
            _error = null;
          });
        case BackupRunOutcomeView_Failed(:final reason):
          setState(() {
            _busy = false;
            _error = backupFailureText(reason, l10n: context.l10n);
          });
      }
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = context.l10n.vaultBackupErrWriteFailed;
      });
    }
  }

  Future<void> _reveal() async {
    try {
      await revealVaultBackup(vaultId: widget.vault.id);
    } on Object {
      if (!mounted) return;
      showToast(
        context,
        context.l10n.vaultBackupErrNotFound,
        tone: KToastTone.error,
      );
    }
  }

  Future<void> _confirmStop() async {
    if (_busy) return;
    final l = context.l10n;
    final confirmed = await Navigator.of(context).push(
      confirmationRoute<bool>(
        context,
        cancelled: false,
        builder: (choose) => KConfirmation(
          key: const Key('vault-backup-stop-confirm'),
          glyph: Glyph.trash,
          title: l.vaultBackupStopConfirmTitle,
          detail: l.vaultBackupStopConfirmDetail,
          cancel: l.commonCancel,
          action: l.vaultBackupStop,
          danger: true,
          onCancel: () => choose(false),
          onAction: () => choose(true),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await removeVaultBackup(vaultId: widget.vault.id);
      if (!mounted) return;
      _didChange = true;
      setState(() {
        _busy = false;
      });
      widget.onClose(true);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l.vaultBackupErrStorageFailed;
      });
    }
  }

  Future<void> _addStorage() async {
    if (_busy) return;
    await showRemoteSources(context, host: widget.host, addStorageOnly: true);
    if (!mounted) return;
    setState(() => _connections = listConnections());
  }

  Widget _destinationRow(
    KUi ui, {
    required Key key,
    required Widget leading,
    required String title,
    String? subtitle,
    required VoidCallback onPressed,
  }) => IgnorePointer(
    ignoring: _busy,
    child: KListAction(
      key: key,
      cornerRadius: 0,
      label: title,
      onPressed: () {
        if (!_busy) onPressed();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.md,
          vertical: KSpace.sm,
        ),
        child: Row(
          spacing: KSpace.md,
          children: [
            leading,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.style(
                      ui.type.control,
                      color: _busy ? ui.disabled : ui.colors.onSurface,
                    ),
                  ),
                  if (subtitle case final text? when text.isNotEmpty)
                    Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.style(
                        ui.type.caption,
                        color: _busy ? ui.disabled : ui.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (_busy)
              const KSpinner()
            else
              GlyphIcon(
                Glyph.chevronRight,
                size: KIconSize.sm,
                color: ui.colors.onSurfaceVariant,
              ),
          ],
        ),
      ),
    ),
  );

  Widget _buildPickerBody(BuildContext context, KUi ui) {
    final l = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        Text(
          l.vaultBackupChooseDestination,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        KRemoteGroup(
          children: [
            _destinationRow(
              ui,
              key: const Key('backup-dest-local'),
              leading: const KRemoteMark.folder(),
              title: l.commonLocal,
              onPressed: () => unawaited(_configureLocal()),
            ),
            for (final conn in _connections)
              _destinationRow(
                ui,
                key: Key('backup-dest-${conn.id}'),
                leading: KRemoteMark.provider(conn.kind),
                title: conn.displayName,
                subtitle: conn.subtitle,
                onPressed: () => unawaited(_configureRemote(conn)),
              ),
          ],
        ),
        Row(
          spacing: KSpace.sm,
          children: [
            KButton(
              l.vaultRelocateAddStorage,
              key: const Key('backup-add-storage'),
              glyph: Glyph.plus,
              kind: KButtonKind.neutral,
              layout: KButtonLayout.compact,
              capsule: true,
              onPressed: _busy ? null : () => unawaited(_addStorage()),
            ),
            if (_backup != null)
              KButton(
                l.commonCancel,
                key: const Key('backup-change-cancel'),
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _picking = false;
                        _error = null;
                      }),
              ),
          ],
        ),
        KNotice(tone: KNoticeTone.info, body: l.vaultBackupKeyFileNote),
        if (_error case final message?)
          KNotice(tone: KNoticeTone.error, body: message, liveRegion: true),
      ],
    );
  }

  Widget _buildConfiguredBody(
    BuildContext context,
    KUi ui,
    VaultBackupSummaryView backup,
  ) {
    final l = context.l10n;
    final colors = ui.colors;
    final targetTitle = backup.connectionLabel?.trim().isNotEmpty == true
        ? backup.connectionLabel!.trim()
        : l.commonLocal;
    final isFailed = backup.status == BackupStatusKindView.failed;
    final isRunning = _busy || backup.status == BackupStatusKindView.running;
    final showReveal =
        usesDesktopWindows(Theme.of(context).platform) &&
        backup.canRevealInFileManager;
    final statusColor = isFailed ? colors.error : colors.onSurfaceVariant;
    final statusLabel = isRunning
        ? l.vaultBackupStatusRunning
        : backupStatusText(backup, l10n: l);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.md,
      children: [
        KRemoteGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(KSpace.md),
              child: Row(
                spacing: KSpace.md,
                children: [
                  buildBackupTargetMark(backup.targetKind),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: KSpace.xs,
                      children: [
                        Text(
                          targetTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(
                            ui.type.control,
                            color: colors.onSurface,
                          ),
                        ),
                        Text(
                          backupFullPath(backup),
                          style: ui.style(
                            KTypeTokens.infoValue,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          statusLabel,
                          style: ui.style(ui.type.caption, color: statusColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        KNotice(tone: KNoticeTone.info, body: l.vaultBackupKeyFileNote),
        if (_error case final message?)
          KNotice(tone: KNoticeTone.error, body: message, liveRegion: true),
        Wrap(
          spacing: KSpace.sm,
          runSpacing: KSpace.sm,
          children: [
            KButton(
              isFailed ? l.commonRetry : l.vaultBackupNow,
              key: const Key('vault-backup-run-now'),
              glyph: Glyph.refresh,
              kind: KButtonKind.primary,
              layout: KButtonLayout.compact,
              capsule: true,
              busy: isRunning,
              onPressed: isRunning ? null : () => unawaited(_runNow()),
            ),
            KButton(
              l.vaultBackupChangeLocation,
              key: const Key('vault-backup-change-location'),
              glyph: Glyph.move,
              kind: KButtonKind.neutral,
              layout: KButtonLayout.compact,
              capsule: true,
              onPressed: isRunning
                  ? null
                  : () => setState(() {
                      _picking = true;
                      _error = null;
                    }),
            ),
            if (showReveal)
              KButton(
                l.commonRevealFile,
                key: const Key('vault-backup-reveal'),
                glyph: Glyph.folder,
                kind: KButtonKind.neutral,
                layout: KButtonLayout.compact,
                capsule: true,
                onPressed: isRunning ? null : () => unawaited(_reveal()),
              ),
            KButton(
              l.vaultBackupStop,
              key: const Key('vault-backup-stop'),
              glyph: Glyph.trash,
              kind: KButtonKind.danger,
              layout: KButtonLayout.compact,
              capsule: true,
              onPressed: isRunning ? null : () => unawaited(_confirmStop()),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final backup = _backup;
    return PopScope<bool>(
      canPop: !_busy,
      child: KDialogShell(
        key: const Key('vault-backup-dialog'),
        title: l.vaultBackupDialogTitle,
        subtitle: Text(
          widget.vault.localizedLabel(l),
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        compact: compact,
        maxWidth: KLayout.dialogMax,
        headerDivider: true,
        closeKey: const Key('vault-backup-close'),
        closeLabel: l.vaultBackupCloseLabel,
        onClose: _busy ? null : () => widget.onClose(_didChange),
        child: _picking || backup == null
            ? _buildPickerBody(context, ui)
            : _buildConfiguredBody(context, ui, backup),
      ),
    );
  }
}
