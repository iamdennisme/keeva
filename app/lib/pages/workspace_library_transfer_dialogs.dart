import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_transfer.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';

class CsvExportConfirmationDialog extends StatefulWidget {
  const CsvExportConfirmationDialog({
    super.key,
    required this.onSubmitPassword,
    required this.onClose,
  });

  final FutureOr<VaultExportOutcomeView?> Function(
    String password,
    ValueChanged<String> onInlineError,
  )
  onSubmitPassword;
  final ValueChanged<VaultExportOutcomeView?> onClose;

  @override
  State<CsvExportConfirmationDialog> createState() =>
      _CsvExportConfirmationDialogState();
}

class _CsvExportConfirmationDialogState
    extends State<CsvExportConfirmationDialog> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _reveal = false;
  bool _submitting = false;
  bool _closing = false;
  String? _error;

  @override
  void dispose() {
    _password.clear();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_closing || _submitting) return;
    final submitted = _password.text;
    _password.clear();
    setState(() => _submitting = true);
    VaultExportOutcomeView? reply;
    try {
      reply = await widget.onSubmitPassword(submitted, (message) {
        if (!mounted) return;
        setState(() => _error = message);
        _passwordFocus.requestFocus();
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (reply != null && mounted && !_closing) {
      _closing = true;
      widget.onClose(reply);
    }
  }

  Widget _buildFooter(AppLocalizations l, KUi ui, bool compact) {
    final cancel = KButton(
      l.commonCancel,
      key: const Key('transfer-export-csv-cancel'),
      kind: KButtonKind.neutral,
      layout: KButtonLayout.confirmation,
      onPressed: _submitting ? null : () => widget.onClose(null),
    );
    final action = KButton(
      l.transferExportPlainCsv,
      key: const Key('transfer-export-csv-confirm'),
      kind: KButtonKind.primary,
      layout: KButtonLayout.confirmation,
      busy: _submitting,
      onPressed: _submitting ? null : _confirm,
    );
    if (!compact) {
      return Wrap(
        alignment: WrapAlignment.end,
        spacing: KSpace.sm,
        runSpacing: KConfirm.stackGap,
        children: [cancel, action],
      );
    }
    return buildCompactConfirmationActions(
      ui: ui,
      cancelLabel: l.commonCancel,
      cancelButton: cancel,
      actionLabel: l.transferExportPlainCsv,
      actionButton: action,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    return PopScope<VaultExportOutcomeView?>(
      canPop: !_submitting,
      child: KDialogShell(
        key: const Key('transfer-export-csv-dialog'),
        title: l.transferExportPlainCsvTitle,
        compact: compact,
        maxWidth: KLayout.dialogMax,
        showClose: false,
        onClose: _submitting ? null : () => widget.onClose(null),
        footer: _buildFooter(l, ui, compact),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.fieldGap,
          children: [
            KNotice(
              key: const Key('transfer-export-csv-warning'),
              tone: KNoticeTone.warning,
              body: l.transferExportPlainCsvWarning,
            ),
            KField(
              label: l.commonCurrentMasterPassword,
              fieldKey: const Key('transfer-export-csv-password'),
              controller: _password,
              focusNode: _passwordFocus,
              sensitive: true,
              obscure: !_reveal,
              enabled: !_submitting,
              autofocus: true,
              reserveValidationSpace: false,
              error: _error,
              trailing: KIconAction(
                key: const Key('transfer-export-csv-password-toggle'),
                glyph: _reveal ? Glyph.eyeOff : Glyph.eye,
                label: _reveal
                    ? l.transferHideCurrentPassword
                    : l.transferShowCurrentPassword,
                onPressed: _submitting
                    ? null
                    : () => setState(() => _reveal = !_reveal),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ),
      ),
    );
  }
}
