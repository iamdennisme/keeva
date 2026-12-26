import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph, GlyphIcon;
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'remote_sources.dart';

Future<bool> showRelocateVaultDialog(
  BuildContext context, {
  required EffectHost host,
  required VaultSummary vault,
  required List<ConnectionSummaryView> connections,
}) async {
  final previousFocus = FocusManager.instance.primaryFocus;
  final moved = await Navigator.of(context).push(
    confirmationRoute<bool>(
      context,
      cancelled: false,
      barrierDismissible: true,
      barrierLabel: context.l10n.vaultRelocateCloseLabel,
      sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
      builder: (close) => _RelocateVaultDialog(
        host: host,
        vault: vault,
        initialConnections: connections,
        onClose: close,
      ),
    ),
  );
  if (previousFocus?.context != null) previousFocus!.requestFocus();
  return moved ?? false;
}

class _RelocateVaultDialog extends StatefulWidget {
  const _RelocateVaultDialog({
    required this.host,
    required this.vault,
    required this.initialConnections,
    required this.onClose,
  });

  final EffectHost host;
  final VaultSummary vault;
  final List<ConnectionSummaryView> initialConnections;
  final ValueChanged<bool> onClose;

  @override
  State<_RelocateVaultDialog> createState() => _RelocateVaultDialogState();
}

class _RelocateVaultDialogState extends State<_RelocateVaultDialog> {
  late List<ConnectionSummaryView> _connections = widget.initialConnections;
  bool _busy = false;
  String? _error;

  Future<void> _moveLocal() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await relocateVaultLocal(vaultId: widget.vault.id);
      if (!mounted) return;
      _handleOutcome(outcome);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = context.l10n.vaultRelocateFailed;
      });
    }
  }

  Future<void> _moveRemote(ConnectionSummaryView connection) async {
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
      final outcome = await relocateVaultRemote(
        vaultId: widget.vault.id,
        connectionId: pick.connection.id,
        folderPath: pick.folderPath,
      );
      if (!mounted) return;
      _handleOutcome(outcome);
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = context.l10n.vaultRelocateFailed;
      });
    }
  }

  void _handleOutcome(RelocateOutcomeView outcome) {
    switch (outcome) {
      case RelocateOutcomeView_Relocated():
        showToast(
          context,
          context.l10n.vaultRelocateSuccess,
          tone: KToastTone.success,
        );
        widget.onClose(true);
      case RelocateOutcomeView_Cancelled():
        setState(() => _busy = false);
      case RelocateOutcomeView_Failed(:final error):
        setState(() {
          _busy = false;
          _error = relocateErrorText(error, l10n: context.l10n);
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

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    return PopScope<bool>(
      canPop: !_busy,
      child: KDialogShell(
        key: const Key('relocate-vault-dialog'),
        title: l.vaultRelocateTitle,
        subtitle: Text(
          widget.vault.label,
          style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
        ),
        compact: compact,
        maxWidth: KLayout.dialogMax,
        headerDivider: true,
        closeKey: const Key('relocate-close'),
        closeLabel: l.vaultRelocateCloseLabel,
        onClose: _busy ? null : () => widget.onClose(false),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.md,
          children: [
            Text(
              l.vaultRelocateDescription,
              style: ui.style(
                ui.type.caption,
                color: ui.colors.onSurfaceVariant,
              ),
            ),
            KRemoteGroup(
              children: [
                _destinationRow(
                  ui,
                  key: const Key('relocate-dest-local'),
                  leading: const KRemoteMark.folder(),
                  title: l.commonLocal,
                  onPressed: () => unawaited(_moveLocal()),
                ),
                for (final conn in _connections)
                  _destinationRow(
                    ui,
                    key: Key('relocate-dest-${conn.id}'),
                    leading: KRemoteMark.provider(conn.kind),
                    title: conn.displayName,
                    subtitle: conn.subtitle,
                    onPressed: () => unawaited(_moveRemote(conn)),
                  ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: KButton(
                l.vaultRelocateAddStorage,
                key: const Key('relocate-add-storage'),
                glyph: Glyph.plus,
                kind: KButtonKind.quiet,
                layout: KButtonLayout.compact,
                onPressed: _busy ? null : () => unawaited(_addStorage()),
              ),
            ),
            if (_error case final message?)
              KNotice(tone: KNoticeTone.error, body: message, liveRegion: true),
          ],
        ),
      ),
    );
  }
}
