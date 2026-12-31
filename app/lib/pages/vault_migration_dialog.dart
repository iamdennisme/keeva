import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/migration.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart' show Glyph;
import '../ui/ui.dart';

typedef PickMigrationFileFn = Future<MigrationPickOutcomeView> Function();
typedef PickMigrationKeyFileFn = Future<bool> Function({
  required BigInt offerId,
});
typedef ClearMigrationKeyFileFn = Future<void> Function({
  required BigInt offerId,
});
typedef CancelMigrationFn = Future<void> Function();
typedef ExportMigratedVaultFn = Future<MigrationOutcomeView> Function({
  required BigInt offerId,
  required String password,
  required KdfUpgradePolicyView kdfPolicy,
  required bool openAfterExport,
});
typedef WorkspaceUpgradeVaultFn = Future<MigrationOutcomeView> Function({
  required String session,
  required KdfUpgradePolicyView kdfPolicy,
  required bool openAfterExport,
});

String formatKdbxVersion(KdbxVersionView version) =>
    '${version.major}.${version.minor}';

String migrationErrorText(
  MigrationErrorView error, {
  required AppLocalizations l10n,
}) => switch (error) {
  MigrationErrorView.wrongPassword ||
  MigrationErrorView.passwordTooLong => l10n.vaultUpgradeErrorWrongPassword,
  MigrationErrorView.invalidKeyFile => l10n.vaultUpgradeErrorInvalidKeyFile,
  MigrationErrorView.unmodeledData => l10n.vaultUpgradeErrorUnmodeled,
  MigrationErrorView.unresolvedReferences => l10n.vaultUpgradeErrorReferences,
  MigrationErrorView.ambiguousKeys => l10n.vaultUpgradeErrorAmbiguousKeys,
  MigrationErrorView.sameAsSource => l10n.vaultUpgradeErrorSameAsSource,
  MigrationErrorView.corrupted ||
  MigrationErrorView.notKdbx => l10n.vaultUpgradeErrorCorrupted,
  MigrationErrorView.tooLarge ||
  MigrationErrorView.resourceLimit => l10n.vaultUpgradeErrorResourceLimit,
  MigrationErrorView.unsupportedSource ||
  MigrationErrorView.unsupportedTarget => l10n.vaultUpgradeErrorUnsupported,
  MigrationErrorView.alreadyAtOrAboveTarget =>
    l10n.vaultUpgradeErrorAlreadyLatest,
  MigrationErrorView.verifyFailed => l10n.vaultUpgradeErrorVerifyFailed,
  MigrationErrorView.writeFailed ||
  MigrationErrorView.storageFailed => l10n.vaultUpgradeErrorWriteFailed,
};

KModalRoute<MigrationOutcomeView_Exported?> buildLegacyMigrationModalRoute({
  required BuildContext context,
  required ValueListenable<MigrationOfferView?> offerListenable,
  PickMigrationKeyFileFn? onPickKeyFile,
  ClearMigrationKeyFileFn? onClearKeyFile,
  CancelMigrationFn? onCancel,
  ExportMigratedVaultFn? onExport,
}) => KModalRoute<MigrationOutcomeView_Exported?>(
  context: context,
  dismissResult: null,
  barrierDismissible: false,
  barrierLabel: context.l10n.vaultUpgradeCloseLabel,
  sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
  builder: (_) => VaultLegacyMigrationDialog(
    offerListenable: offerListenable,
    onPickKeyFile: onPickKeyFile,
    onClearKeyFile: onClearKeyFile,
    onCancel: onCancel,
    onExport: onExport,
  ),
);

class VaultLegacyMigrationDialog extends StatefulWidget {
  const VaultLegacyMigrationDialog({
    super.key,
    required this.offerListenable,
    this.onPickKeyFile,
    this.onClearKeyFile,
    this.onCancel,
    this.onExport,
  });

  final ValueListenable<MigrationOfferView?> offerListenable;
  final PickMigrationKeyFileFn? onPickKeyFile;
  final ClearMigrationKeyFileFn? onClearKeyFile;
  final CancelMigrationFn? onCancel;
  final ExportMigratedVaultFn? onExport;

  @override
  State<VaultLegacyMigrationDialog> createState() =>
      _VaultLegacyMigrationDialogState();
}

class _VaultLegacyMigrationDialogState
    extends State<VaultLegacyMigrationDialog> {
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _revealPassword = false;
  bool _upgradeKdfToArgon2id = false;
  bool _openAfterExport = true;
  bool _busy = false;
  bool _closed = false;
  String? _passwordError;
  String? _generalError;
  late MigrationOfferView? _lastOffer = widget.offerListenable.value;

  @override
  void initState() {
    super.initState();
    widget.offerListenable.addListener(_onOfferChanged);
  }

  @override
  void didUpdateWidget(VaultLegacyMigrationDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offerListenable != widget.offerListenable) {
      oldWidget.offerListenable.removeListener(_onOfferChanged);
      widget.offerListenable.addListener(_onOfferChanged);
      _onOfferChanged();
    }
  }

  void _onOfferChanged() {
    final next = widget.offerListenable.value;
    if (next == null) {
      if (!_busy && !_closed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_closed && widget.offerListenable.value == null) {
            _pop(null);
          }
        });
      }
      return;
    }
    if (mounted) {
      setState(() => _lastOffer = next);
    }
  }

  @override
  void dispose() {
    widget.offerListenable.removeListener(_onOfferChanged);
    _passwordController.clear();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _pop([MigrationOutcomeView_Exported? result]) {
    if (_closed) return;
    _passwordController.clear();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _closed = true;
    Navigator.of(context).pop(result);
  }

  Future<void> _cancel() async {
    if (_busy || _closed) return;
    setState(() => _busy = true);
    try {
      final cancel = widget.onCancel ?? accessCancelMigration;
      await cancel();
    } on Object {
      // Always allow dismissing the dialog even if cancel fails.
    } finally {
      _busy = false;
    }
    if (mounted) _pop(null);
  }

  Future<void> _pickKeyFile(MigrationOfferView offer) async {
    if (_busy || _closed) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _generalError = null;
    });
    try {
      final pick = widget.onPickKeyFile ?? accessPickMigrationKeyFile;
      await pick(offerId: offer.id);
    } on MigrationErrorView catch (error) {
      if (mounted && !_closed) {
        setState(() => _generalError = migrationErrorText(error, l10n: l10n));
      }
    } on Object {
      if (mounted && !_closed) {
        setState(() => _generalError = l10n.vaultUpgradeErrorInvalidKeyFile);
      }
    } finally {
      if (mounted && !_closed) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _clearKeyFile(MigrationOfferView offer) async {
    if (_busy || _closed) return;
    setState(() {
      _busy = true;
      _generalError = null;
    });
    try {
      final clear = widget.onClearKeyFile ?? accessClearMigrationKeyFile;
      await clear(offerId: offer.id);
    } on Object {
      // Ignore cleanup failures and restore interactive state.
    } finally {
      if (mounted && !_closed) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _submit(MigrationOfferView offer) async {
    if (_busy || _closed) return;
    final l10n = context.l10n;
    final password = _passwordController.text;
    if (password.isEmpty && offer.keyFileName == null) {
      setState(() => _passwordError = l10n.vaultUpgradeErrorWrongPassword);
      _passwordFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _passwordError = null;
      _generalError = null;
    });
    try {
      final isV4OrNewer = offer.sourceVersion.major >= 4;
      final policy = isV4OrNewer && _upgradeKdfToArgon2id
          ? KdfUpgradePolicyView.alwaysRecommendedArgon2Id
          : KdfUpgradePolicyView.upgradeWhenLegacy;
      final runExport = widget.onExport ?? accessExportMigratedVaultLocal;
      final outcome = await runExport(
        offerId: offer.id,
        password: password,
        kdfPolicy: policy,
        openAfterExport: _openAfterExport,
      );
      if (!mounted || _closed) return;
      switch (outcome) {
        case final MigrationOutcomeView_Exported exported:
          _pop(exported);
        case MigrationOutcomeView_Cancelled():
          break;
        case MigrationOutcomeView_Failed(:final error):
          if (error == MigrationErrorView.wrongPassword ||
              error == MigrationErrorView.passwordTooLong) {
            setState(
              () => _passwordError = migrationErrorText(error, l10n: l10n),
            );
            _passwordFocus.requestFocus();
          } else {
            setState(
              () => _generalError = migrationErrorText(error, l10n: l10n),
            );
          }
      }
    } on Object {
      if (mounted && !_closed) {
        setState(() => _generalError = l10n.vaultUpgradeErrorWriteFailed);
      }
    } finally {
      if (mounted && !_closed) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offerListenable.value ?? _lastOffer;
    if (offer == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final fromLabel = formatKdbxVersion(offer.sourceVersion);
    final toLabel = formatKdbxVersion(offer.targetVersion);
    final isLegacyMajor = offer.sourceVersion.major < 4;
    final showKdfToggle =
        !isLegacyMajor &&
        offer.sourceKdf != null &&
        offer.sourceKdf != KdfKindView.argon2Id;
    final summaryBody = isLegacyMajor
        ? '${l10n.vaultUpgradeSummary(fromLabel, toLabel)}\n${l10n.vaultUpgradeLegacyCryptoNote}'
        : l10n.vaultUpgradeSummary(fromLabel, toLabel);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_busy) _cancel();
          },
        },
        child: KDialogShell(
          key: const Key('vault-migration-dialog'),
          title: l10n.vaultUpgradeDialogTitle(toLabel),
          compact: compact,
          showClose: !compact,
          showHandle: true,
          maxWidth: KLayout.dialogMax,
          headerDivider: true,
          footerDivider: true,
          closeKey: const Key('vault-migration-close'),
          closeLabel: l10n.commonCancel,
          onClose: _busy ? null : _cancel,
          footer: Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.sm,
            runSpacing: KSpace.sm,
            children: [
              KButton(
                l10n.commonCancel,
                key: const Key('vault-migration-cancel'),
                kind: KButtonKind.neutral,
                capsule: true,
                onPressed: _busy ? null : _cancel,
              ),
              KButton(
                l10n.vaultUpgradeSubmitAction,
                key: const Key('vault-migration-submit'),
                kind: KButtonKind.primary,
                capsule: true,
                busy: _busy,
                onPressed: _busy ? null : () => _submit(offer),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.md,
            children: [
              Row(
                spacing: KSpace.sm,
                children: [
                  if (offer.fileName case final name? when name.isNotEmpty)
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.type.rowTitle),
                      ),
                    ),
                  KStatusChip(
                    key: const Key('vault-migration-version-chip'),
                    label: 'KDBX $fromLabel -> $toLabel',
                    tone: KStatusTone.accent,
                    pill: true,
                  ),
                ],
              ),
              KNotice(
                key: const Key('vault-migration-summary'),
                tone: KNoticeTone.info,
                body: summaryBody,
              ),
              if (_generalError case final error?)
                KNotice(
                  key: const Key('vault-migration-error'),
                  tone: KNoticeTone.error,
                  body: error,
                ),
              KField(
                key: const Key('vault-migration-password'),
                label: l10n.commonCurrentMasterPassword,
                controller: _passwordController,
                focusNode: _passwordFocus,
                obscure: !_revealPassword,
                sensitive: true,
                autofocus: true,
                enabled: !_busy,
                reserveValidationSpace: false,
                error: _passwordError,
                trailing: KIconAction(
                  label: _revealPassword
                      ? l10n.transferHidePassword
                      : l10n.transferShowPassword,
                  glyph: _revealPassword ? Glyph.eyeOff : Glyph.eye,
                  onPressed: _busy
                      ? null
                      : () =>
                            setState(() => _revealPassword = !_revealPassword),
                ),
                onChanged: (_) {
                  if (_passwordError != null || _generalError != null) {
                    setState(() {
                      _passwordError = null;
                      _generalError = null;
                    });
                  }
                },
                onSubmitted: (_) => _submit(offer),
              ),
              Row(
                key: const Key('vault-migration-keyfile-row'),
                spacing: KSpace.sm,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.vaultUpgradeKeyFileLabel,
                          style: ui.style(ui.type.caption),
                        ),
                        Text(
                          offer.keyFileName ?? l10n.commonNotSet,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(
                            ui.type.body,
                            color: ui.colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (offer.keyFileName != null)
                    KButton(
                      l10n.vaultUpgradeClearKeyFile,
                      key: const Key('vault-migration-clear-keyfile'),
                      kind: KButtonKind.neutral,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: _busy ? null : () => _clearKeyFile(offer),
                    ),
                  KButton(
                    l10n.vaultUpgradePickKeyFile,
                    key: const Key('vault-migration-pick-keyfile'),
                    kind: KButtonKind.tonal,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: _busy ? null : () => _pickKeyFile(offer),
                  ),
                ],
              ),
              if (showKdfToggle)
                KSwitchRow(
                  key: const Key('vault-migration-kdf-toggle'),
                  title: l10n.vaultUpgradeKdfToggleTitle,
                  value: _upgradeKdfToArgon2id,
                  onChanged: _busy
                      ? null
                      : (value) =>
                            setState(() => _upgradeKdfToArgon2id = value),
                ),
              KSwitchRow(
                key: const Key('vault-migration-open-after'),
                title: l10n.vaultUpgradeOpenAfterToggle,
                value: _openAfterExport,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _openAfterExport = value),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

KModalRoute<MigrationOutcomeView_Exported?> buildWorkspaceUpgradeModalRoute({
  required BuildContext context,
  required String session,
  required KdbxVersionView sourceVersion,
  required KdbxVersionView targetVersion,
  required KdfKindView kdfKind,
  WorkspaceUpgradeVaultFn? onUpgrade,
}) => KModalRoute<MigrationOutcomeView_Exported?>(
  context: context,
  dismissResult: null,
  barrierDismissible: false,
  barrierLabel: context.l10n.vaultUpgradeCloseLabel,
  sheetTransition: MediaQuery.sizeOf(context).width < KBreakpoint.medium,
  builder: (_) => WorkspaceVaultUpgradeDialog(
    session: session,
    sourceVersion: sourceVersion,
    targetVersion: targetVersion,
    kdfKind: kdfKind,
    onUpgrade: onUpgrade,
  ),
);

class WorkspaceVaultUpgradeDialog extends StatefulWidget {
  const WorkspaceVaultUpgradeDialog({
    super.key,
    required this.session,
    required this.sourceVersion,
    required this.targetVersion,
    required this.kdfKind,
    this.onUpgrade,
  });

  final String session;
  final KdbxVersionView sourceVersion;
  final KdbxVersionView targetVersion;
  final KdfKindView kdfKind;
  final WorkspaceUpgradeVaultFn? onUpgrade;

  @override
  State<WorkspaceVaultUpgradeDialog> createState() =>
      _WorkspaceVaultUpgradeDialogState();
}

class _WorkspaceVaultUpgradeDialogState
    extends State<WorkspaceVaultUpgradeDialog> {
  bool _upgradeKdfToArgon2id = false;
  bool _openAfterExport = true;
  bool _busy = false;
  bool _closed = false;
  String? _error;

  void _close([MigrationOutcomeView_Exported? result]) {
    if (_closed) return;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    _closed = true;
    Navigator.of(context).pop(result);
  }

  Future<void> _submit() async {
    if (_busy || _closed) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final runUpgrade = widget.onUpgrade ?? workspaceUpgradeVaultLocal;
      final policy = _upgradeKdfToArgon2id
          ? KdfUpgradePolicyView.alwaysRecommendedArgon2Id
          : KdfUpgradePolicyView.upgradeWhenLegacy;
      final outcome = await runUpgrade(
        session: widget.session,
        kdfPolicy: policy,
        openAfterExport: _openAfterExport,
      );
      if (!mounted || _closed) return;
      switch (outcome) {
        case final MigrationOutcomeView_Exported exported:
          _close(exported);
        case MigrationOutcomeView_Cancelled():
          break;
        case MigrationOutcomeView_Failed(:final error):
          setState(() => _error = migrationErrorText(error, l10n: l10n));
      }
    } on Object {
      if (mounted && !_closed) {
        setState(() => _error = l10n.vaultUpgradeErrorWriteFailed);
      }
    } finally {
      if (mounted && !_closed) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final compact = MediaQuery.sizeOf(context).width < KBreakpoint.medium;
    final fromLabel = formatKdbxVersion(widget.sourceVersion);
    final toLabel = formatKdbxVersion(widget.targetVersion);
    final showKdfToggle = widget.kdfKind != KdfKindView.argon2Id;
    return PopScope(
      canPop: !_busy,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_busy) _close(null);
          },
        },
        child: KDialogShell(
          key: const Key('vault-upgrade-dialog'),
          title: l10n.vaultUpgradeDialogTitle(toLabel),
          compact: compact,
          showClose: !compact,
          showHandle: true,
          maxWidth: KLayout.dialogMax,
          headerDivider: true,
          footerDivider: true,
          closeKey: const Key('vault-upgrade-close'),
          closeLabel: l10n.commonCancel,
          onClose: _busy ? null : () => _close(null),
          footer: Wrap(
            alignment: WrapAlignment.end,
            spacing: KSpace.sm,
            runSpacing: KSpace.sm,
            children: [
              KButton(
                l10n.commonCancel,
                key: const Key('vault-upgrade-cancel'),
                kind: KButtonKind.neutral,
                capsule: true,
                onPressed: _busy ? null : () => _close(null),
              ),
              KButton(
                l10n.vaultUpgradeSubmitAction,
                key: const Key('vault-upgrade-submit'),
                kind: KButtonKind.primary,
                capsule: true,
                busy: _busy,
                onPressed: _busy ? null : _submit,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.md,
            children: [
              KNotice(
                key: const Key('vault-upgrade-summary'),
                tone: KNoticeTone.info,
                body: l10n.vaultUpgradeSummary(fromLabel, toLabel),
              ),
              if (_error case final error?)
                KNotice(
                  key: const Key('vault-upgrade-error'),
                  tone: KNoticeTone.error,
                  body: error,
                ),
              if (showKdfToggle)
                KSwitchRow(
                  key: const Key('vault-upgrade-kdf-toggle'),
                  title: l10n.vaultUpgradeKdfToggleTitle,
                  value: _upgradeKdfToArgon2id,
                  onChanged: _busy
                      ? null
                      : (value) =>
                            setState(() => _upgradeKdfToArgon2id = value),
                ),
              KSwitchRow(
                key: const Key('vault-upgrade-open-after'),
                title: l10n.vaultUpgradeOpenAfterToggle,
                value: _openAfterExport,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _openAfterExport = value),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
