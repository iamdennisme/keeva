import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/passkey.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/entry_visuals.dart';

String passkeyBlockReasonText(
  PasskeyBlockReasonView reason, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (reason) {
    PasskeyBlockReasonView.readOnly ||
    PasskeyBlockReasonView.offlineCache => l.passkeyBlockReadOnly,
    PasskeyBlockReasonView.draftActive ||
    PasskeyBlockReasonView.saveBlocked => l.passkeyBlockSaveBlocked,
    PasskeyBlockReasonView.excludedCredential => l.passkeyBlockExcluded,
  };
}

String passkeySessionErrorText(
  PasskeySessionErrorView error, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (error) {
    PasskeySessionErrorView.locked => l.passkeyErrorLocked,
    PasskeySessionErrorView.unsupported => l.passkeyErrorUnsupported,
    PasskeySessionErrorView.unsupportedAlgorithm =>
      l.passkeyErrorUnsupportedAlgorithm,
    PasskeySessionErrorView.excludedCredential => l.passkeyBlockExcluded,
    PasskeySessionErrorView.noMatchingCredential => l.passkeyErrorNoMatch,
    PasskeySessionErrorView.readOnly ||
    PasskeySessionErrorView.offlineCache => l.passkeyBlockReadOnly,
    PasskeySessionErrorView.draftActive ||
    PasskeySessionErrorView.saveBlocked => l.passkeyBlockSaveBlocked,
    PasskeySessionErrorView.expired => l.passkeyErrorExpired,
    PasskeySessionErrorView.saveFailed => l.passkeyErrorSaveFailed,
    PasskeySessionErrorView.readbackUncertain =>
      l.passkeyErrorReadbackUncertain,
    PasskeySessionErrorView.invalidRequest ||
    PasskeySessionErrorView.invalidOrigin ||
    PasskeySessionErrorView.rpIdMismatch ||
    PasskeySessionErrorView.invalidToken ||
    PasskeySessionErrorView.overwriteConfirmationRequired ||
    PasskeySessionErrorView.busy ||
    PasskeySessionErrorView.unavailable => l.passkeyErrorUnavailable,
  };
}

/// Entry detail read-only passkey card. Never displays private key material.
class WorkspacePasskeyCard extends StatelessWidget {
  const WorkspacePasskeyCard({super.key, required this.passkey});

  final PasskeySummaryView passkey;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final displayName = passkey.userDisplayName?.trim();
    final showDistinctDisplay =
        displayName != null &&
        displayName.isNotEmpty &&
        displayName != passkey.username;
    return Padding(
      key: const Key('workspace-reader-passkey-card'),
      padding: const EdgeInsets.only(top: KSpace.md),
      child: workspaceGlassRows(ui, [
        Padding(
          padding: EdgeInsets.symmetric(
            vertical: workspaceFieldRowInset(context),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.lg,
            children: [
              workspaceFieldBadge(
                context,
                GlyphIcon(
                  Glyph.fingerprint,
                  size: KIconSize.md,
                  color: c.onTealC,
                ),
                c.tealC,
                c.onTealC,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: KSpace.xs,
                  children: [
                    Text(
                      l10n.autofillPasskeyTitle,
                      style: ui.style(
                        ui.type.fieldLabel,
                        color: c.onSurfaceVariant,
                      ),
                    ),
                    Text(passkey.rpId, style: ui.style(ui.type.rowTitle)),
                    if (passkey.username.isNotEmpty)
                      Text(
                        passkey.username,
                        style: ui.style(
                          ui.type.caption,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    if (showDistinctDisplay)
                      Text(
                        displayName,
                        style: ui.style(
                          ui.type.caption,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Compact identity hero card displaying `rpId` and optional `username`,
/// plus a single-line warning capsule when a native Android origin is unverified.
class PasskeyOriginSummaryCard extends StatelessWidget {
  const PasskeyOriginSummaryCard({
    super.key,
    required this.rpId,
    required this.originLabel,
    required this.originVerifiedByBrowser,
    this.username,
    this.appId,
  });

  final String rpId;
  final String originLabel;
  final bool originVerifiedByBrowser;
  final String? username;
  final String? appId;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final packageName = appId?.trim() ?? '';
    final user = username?.trim() ?? '';
    final titleText = rpId.isNotEmpty
        ? rpId
        : (packageName.isNotEmpty ? packageName : originLabel);
    final unverifiedLabel = packageName.isNotEmpty
        ? l10n.passkeyUnverifiedSourceWithPackage(packageName)
        : l10n.passkeyUnverifiedSource;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.sm,
      children: [
        workspaceGlassRows(ui, [
          Padding(
            key: const Key('passkey-origin-rpid'),
            padding: const EdgeInsets.symmetric(vertical: KSpace.md),
            child: Row(
              spacing: KSpace.md,
              children: [
                workspaceFieldBadge(
                  context,
                  GlyphIcon(
                    Glyph.fingerprint,
                    size: KIconSize.md,
                    color: c.onTealC,
                  ),
                  c.tealC,
                  c.onTealC,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: KSpace.xs,
                    children: [
                      Text(
                        titleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(ui.type.rowTitle, color: c.onSurface),
                      ),
                      if (user.isNotEmpty)
                        Text(
                          user,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.style(
                            ui.type.caption,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ]),
        if (!originVerifiedByBrowser)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: KStatusChip(
              key: const Key('passkey-origin-unverified-warning'),
              label: unverifiedLabel,
              tone: KStatusTone.warning,
              glyph: Glyph.error,
              pill: true,
            ),
          ),
      ],
    );
  }
}

class PasskeyAssertFlowView extends StatelessWidget {
  const PasskeyAssertFlowView({
    super.key,
    required this.rpId,
    required this.originLabel,
    required this.originVerifiedByBrowser,
    required this.items,
    required this.busy,
    required this.onCancel,
    required this.onSelect,
    this.appId,
    this.errorText,
  });

  final String rpId;
  final String originLabel;
  final bool originVerifiedByBrowser;
  final String? appId;
  final List<PasskeyAssertCandidateView> items;
  final bool busy;
  final String? errorText;
  final VoidCallback onCancel;
  final ValueChanged<PasskeyAssertCandidateView> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
        child: KScrollUnderBar(
          headerPadding: EdgeInsetsDirectional.fromSTEB(
            KSpace.compactSettingsInset + chrome.start,
            KWindowChrome.topBarSpacing(context, fallback: KSpace.sm),
            KSpace.compactSettingsInset + chrome.end,
            KSpace.sm,
          ),
          header: KPageHeader(
            compact: true,
            title: l10n.autofillPasskeyTitle,
            titleKey: const Key('passkey-assert-title'),
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: l10n.commonCancel,
              glyph: Glyph.close,
              style: KIconActionStyle.liquidToolbar,
              onPressed: busy ? null : onCancel,
            ),
          ),
          body: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  KSpace.compactSettingsInset + chrome.start,
                  KSpace.sm,
                  KSpace.compactSettingsInset + chrome.end,
                  KSpace.xl + chrome.bottom,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: PasskeyOriginSummaryCard(
                        rpId: rpId,
                        originLabel: originLabel,
                        originVerifiedByBrowser: originVerifiedByBrowser,
                        appId: appId,
                      ),
                    ),
                    if (errorText case final message?)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: KSpace.lg),
                          child: SettingsRows(
                            children: [
                              Padding(
                                key: const Key('passkey-assert-error'),
                                padding: const EdgeInsets.all(KSpace.md),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    message,
                                    style: ui.style(
                                      ui.type.caption,
                                      color: c.error,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (items.isNotEmpty || errorText == null) ...[
                      if (items.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(top: KSpace.lg),
                            child: SettingsRows(
                              children: [
                                SettingsActionRow(
                                  key: const Key('passkey-assert-empty'),
                                  title: l10n.passkeyErrorNoMatch,
                                ),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(
                              top: KSpace.lg,
                              bottom: KSpace.sm,
                            ),
                            child: Text(
                              l10n.passkeyChooseAccount,
                              style: ui.style(
                                KTypeTokens.settingsSection,
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: workspaceGlassRows(ui, [
                            for (final item in items)
                              KNavigationItem(
                                key: ValueKey('passkey-assert-${item.token}'),
                                label: item.username.isNotEmpty
                                    ? item.username
                                    : item.entryTitle,
                                subtitle:
                                    item.entryTitle.isNotEmpty &&
                                        item.entryTitle != item.username
                                    ? item.entryTitle
                                    : null,
                                glyph: IdentityGlyph.key,
                                iconFill: item.requiresConfirmation
                                    ? c.orangeC
                                    : c.tealC,
                                iconInk: item.requiresConfirmation
                                    ? c.onOrangeC
                                    : c.onTealC,
                                drillIn: true,
                                onPressed: busy ? null : () => onSelect(item),
                              ),
                          ]),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PasskeyCreatePendingView extends StatelessWidget {
  const PasskeyCreatePendingView({
    super.key,
    required this.rpId,
    required this.originLabel,
    required this.originVerifiedByBrowser,
    required this.onCancel,
    required this.onRetry,
    this.appId,
    this.errorText,
  });

  final String rpId;
  final String originLabel;
  final bool originVerifiedByBrowser;
  final String? appId;
  final String? errorText;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
        child: KScrollUnderBar(
          headerPadding: EdgeInsetsDirectional.fromSTEB(
            KSpace.compactSettingsInset + chrome.start,
            KWindowChrome.topBarSpacing(context, fallback: KSpace.sm),
            KSpace.compactSettingsInset + chrome.end,
            KSpace.sm,
          ),
          header: KPageHeader(
            compact: true,
            title: l10n.passkeySaveTitle,
            titleKey: const Key('passkey-create-title'),
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: l10n.commonCancel,
              glyph: Glyph.close,
              style: KIconActionStyle.liquidToolbar,
              onPressed: onCancel,
            ),
          ),
          body: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  KSpace.compactSettingsInset + chrome.start,
                  KSpace.sm,
                  KSpace.compactSettingsInset + chrome.end,
                  KSpace.xl + chrome.bottom,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: PasskeyOriginSummaryCard(
                        rpId: rpId,
                        originLabel: originLabel,
                        originVerifiedByBrowser: originVerifiedByBrowser,
                        appId: appId,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: KSpace.lg),
                        child: SettingsRows(
                          children: [
                            if (errorText case final message?)
                              Padding(
                                key: const Key('passkey-create-error'),
                                padding: const EdgeInsets.all(KSpace.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: KSpace.md,
                                  children: [
                                    Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        message,
                                        style: ui.style(
                                          ui.type.caption,
                                          color: c.error,
                                        ),
                                      ),
                                    ),
                                    Wrap(
                                      spacing: KSpace.sm,
                                      runSpacing: KSpace.sm,
                                      children: [
                                        KButton(
                                          l10n.commonRetry,
                                          key: const Key(
                                            'passkey-create-retry',
                                          ),
                                          kind: KButtonKind.primary,
                                          onPressed: onRetry,
                                        ),
                                        KButton(
                                          l10n.commonCancel,
                                          kind: KButtonKind.neutral,
                                          onPressed: onCancel,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              )
                            else
                              Padding(
                                key: const Key('passkey-create-loading'),
                                padding: const EdgeInsets.all(KSpace.md),
                                child: Row(
                                  spacing: KSpace.sm,
                                  children: [
                                    KSpinner(color: c.primary),
                                    Expanded(
                                      child: Text(
                                        l10n.passkeyPreparing,
                                        style: ui.style(
                                          ui.type.caption,
                                          color: c.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PasskeyCreateFlowView extends StatefulWidget {
  const PasskeyCreateFlowView({
    super.key,
    required this.preview,
    required this.busy,
    required this.saving,
    required this.onCancel,
    required this.onConfirmExisting,
    required this.onConfirmNewLogin,
    this.errorText,
    this.embedded = false,
  });

  final PasskeyCreatePreviewView preview;
  final bool busy;
  final bool saving;
  final bool embedded;
  final String? errorText;
  final VoidCallback onCancel;
  final void Function(PasskeyCreateCandidateView candidate, bool overwrite)
  onConfirmExisting;
  final void Function(String title, String username, String url)
  onConfirmNewLogin;

  @override
  State<PasskeyCreateFlowView> createState() => PasskeyCreateFlowViewState();
}

class PasskeyCreateFlowViewState extends State<PasskeyCreateFlowView> {
  late final TextEditingController _title = TextEditingController(
    text: widget.preview.prefillTitle,
  );
  late final TextEditingController _url = TextEditingController(
    text: widget.preview.prefillUrl,
  );
  PasskeyCreateCandidateView? _pendingOverwrite;
  PasskeyCreateCandidateView? _selectedCandidate;
  bool _editingInfo = false;

  bool dismissPendingOverlay() {
    if (_pendingOverwrite == null) return false;
    setState(() => _pendingOverwrite = null);
    return true;
  }

  PasskeyCreateCandidateView? _recommendedCandidate() {
    final targetUser = widget.preview.username.trim().toLowerCase();
    PasskeyCreateCandidateView? firstUnbound;
    for (final candidate in widget.preview.candidates) {
      if (candidate.hasExistingPasskey) continue;
      firstUnbound ??= candidate;
      if (targetUser.isNotEmpty &&
          candidate.username.trim().toLowerCase() == targetUser) {
        return candidate;
      }
    }
    return firstUnbound;
  }

  @override
  void initState() {
    super.initState();
    _selectedCandidate = _recommendedCandidate();
  }

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final preview = widget.preview;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final overwrite = _pendingOverwrite;
    final selected = _selectedCandidate;
    final hasCandidates = preview.candidates.isNotEmpty;
    final primaryLabel = selected != null
        ? l10n.commonBind
        : (hasCandidates ? l10n.commonNew : l10n.commonSave);
    final scrollView = CustomScrollView(
      slivers: [
        SliverPadding(
          padding: widget.embedded
              ? const EdgeInsets.all(KSpace.md)
              : EdgeInsetsDirectional.fromSTEB(
                  KSpace.compactSettingsInset + chrome.start,
                  KSpace.sm,
                  KSpace.compactSettingsInset + chrome.end,
                  KSpace.lg,
                ),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: PasskeyOriginSummaryCard(
                  rpId: preview.rpId,
                  username: preview.username,
                  originLabel: preview.originLabel,
                  originVerifiedByBrowser: preview.originVerifiedByBrowser,
                  appId: preview.appId,
                ),
              ),
              if (widget.saving)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: KSpace.lg),
                    child: SettingsRows(
                      children: [
                        Padding(
                          key: const Key('passkey-create-saving'),
                          padding: const EdgeInsets.all(KSpace.md),
                          child: Semantics(
                            liveRegion: true,
                            child: Row(
                              spacing: KSpace.sm,
                              children: [
                                KSpinner(color: c.primary),
                                Expanded(
                                  child: Text(
                                    l10n.passkeySaving,
                                    style: ui.style(
                                      ui.type.caption,
                                      color: c.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (widget.errorText case final err?)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: KSpace.lg),
                    child: SettingsRows(
                      children: [
                        Padding(
                          key: const Key('passkey-create-error'),
                          padding: const EdgeInsets.all(KSpace.md),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              err,
                              style: ui.style(ui.type.caption, color: c.error),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!preview.canSave)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: KSpace.lg),
                    child: SettingsRows(
                      children: [
                        Padding(
                          key: const Key('passkey-create-blocked'),
                          padding: const EdgeInsets.all(KSpace.md),
                          child: Text(
                            preview.blockReason != null
                                ? passkeyBlockReasonText(
                                    preview.blockReason!,
                                    l10n: l10n,
                                  )
                                : l10n.passkeyCannotSave,
                            style: ui.style(ui.type.rowTitle, color: c.error),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                if (hasCandidates) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(
                        top: KSpace.lg,
                        bottom: KSpace.sm,
                      ),
                      child: Text(
                        l10n.passkeyExistingEntries,
                        style: ui.style(
                          KTypeTokens.settingsSection,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: workspaceGlassRows(ui, [
                      for (final candidate in preview.candidates)
                        KListAction(
                          key: ValueKey('passkey-bind-${candidate.entryId}'),
                          label: candidate.hasExistingPasskey
                              ? l10n.passkeyCandidateHasKeyA11y(candidate.title)
                              : candidate.title,
                          selected: selected?.entryId == candidate.entryId,
                          onPressed: widget.busy
                              ? null
                              : () {
                                  if (candidate.hasExistingPasskey) {
                                    setState(
                                      () => _pendingOverwrite = candidate,
                                    );
                                  } else if (selected?.entryId ==
                                      candidate.entryId) {
                                    widget.onConfirmExisting(candidate, false);
                                  } else {
                                    setState(
                                      () => _selectedCandidate = candidate,
                                    );
                                  }
                                },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: KSpace.sm,
                            ),
                            child: Row(
                              spacing: KSpace.sm,
                              children: [
                                workspaceFieldBadge(
                                  context,
                                  IdentityGlyphIcon(
                                    IdentityGlyph.key,
                                    size: KIconSize.md,
                                    color: candidate.hasExistingPasskey
                                        ? c.onOrangeC
                                        : c.onBlueC,
                                  ),
                                  candidate.hasExistingPasskey
                                      ? c.orangeC
                                      : c.blueC,
                                  candidate.hasExistingPasskey
                                      ? c.onOrangeC
                                      : c.onBlueC,
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: KSpace.xs,
                                    children: [
                                      Text(
                                        candidate.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ui.style(
                                          ui.type.rowTitle,
                                          color: c.onSurface,
                                        ),
                                      ),
                                      if (candidate.username.isNotEmpty)
                                        Text(
                                          candidate.username,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ui.style(
                                            ui.type.caption,
                                            color: c.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (candidate.hasExistingPasskey)
                                  KStatusChip(
                                    label: l10n.passkeyHasKeyChip,
                                    tone: KStatusTone.warning,
                                    pill: true,
                                  )
                                else if (selected?.entryId == candidate.entryId)
                                  GlyphIcon(
                                    Glyph.check,
                                    size: KIconSize.md,
                                    color: c.primary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ]),
                  ),
                ],
                if (selected != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: KSpace.sm),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: KButton(
                          l10n.passkeyNewEntry,
                          key: const Key('passkey-switch-new'),
                          kind: KButtonKind.quiet,
                          layout: KButtonLayout.compact,
                          onPressed: widget.busy
                              ? null
                              : () => setState(() => _selectedCandidate = null),
                        ),
                      ),
                    ),
                  ),
                if (selected == null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: KSpace.lg),
                      child: SettingsRows(
                        children: [
                          KListAction(
                            key: const Key('passkey-new-login-toggle'),
                            label: _editingInfo
                                ? l10n.passkeyCollapseEditInfo
                                : l10n.passkeyExpandEditInfo,
                            onPressed: widget.busy
                                ? null
                                : () => setState(
                                    () => _editingInfo = !_editingInfo,
                                  ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: KSpace.md,
                                vertical: KSpace.sm,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    l10n.passkeyEditInfo,
                                    style: ui.style(
                                      ui.type.caption,
                                      color: c.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    _editingInfo
                                        ? l10n.commonHide
                                        : l10n.commonShow,
                                    style: ui.style(
                                      ui.type.caption,
                                      color: c.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_editingInfo)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                KSpace.md,
                                KSpace.xs,
                                KSpace.md,
                                KSpace.md,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: KSpace.sm,
                                children: [
                                  KField(
                                    label: l10n.fieldTitle,
                                    fieldKey: const Key('passkey-new-title'),
                                    controller: _title,
                                    enabled: !widget.busy,
                                    reserveValidationSpace: false,
                                  ),
                                  KField(
                                    label: l10n.fieldUrl,
                                    fieldKey: const Key('passkey-new-url'),
                                    controller: _url,
                                    enabled: !widget.busy,
                                    reserveValidationSpace: false,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
    final footer = !preview.canSave
        ? null
        : Container(
            padding: widget.embedded
                ? const EdgeInsets.symmetric(
                    horizontal: KSpace.md,
                    vertical: KSpace.md,
                  )
                : EdgeInsetsDirectional.fromSTEB(
                    KSpace.compactSettingsInset + chrome.start,
                    KSpace.md,
                    KSpace.compactSettingsInset + chrome.end,
                    KSpace.md + chrome.bottom,
                  ),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: c.outline, width: KStroke.border),
              ),
            ),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _title,
              builder: (context, value, _) {
                final canSubmit =
                    !widget.busy &&
                    (selected != null || value.text.trim().isNotEmpty);
                final primaryButton = KButton(
                  primaryLabel,
                  key: const Key('passkey-create-new-submit'),
                  kind: KButtonKind.primary,
                  capsule: true,
                  busy: widget.saving,
                  onPressed: !canSubmit
                      ? null
                      : () {
                          if (selected != null) {
                            widget.onConfirmExisting(selected, false);
                          } else {
                            widget.onConfirmNewLogin(
                              _title.text,
                              preview.prefillUsername,
                              _url.text,
                            );
                          }
                        },
                );
                if (!widget.embedded) {
                  return primaryButton;
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: KSpace.sm,
                  children: [
                    KButton(
                      l10n.commonCancel,
                      kind: KButtonKind.neutral,
                      capsule: true,
                      onPressed: widget.saving ? null : widget.onCancel,
                    ),
                    primaryButton,
                  ],
                );
              },
            ),
          );
    final bodyWithFooter = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: scrollView),
        ?footer,
      ],
    );
    final content = widget.embedded
        ? bodyWithFooter
        : Align(
            alignment: AlignmentDirectional.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
              child: KScrollUnderBar(
                headerPadding: EdgeInsetsDirectional.fromSTEB(
                  KSpace.compactSettingsInset + chrome.start,
                  KWindowChrome.topBarSpacing(context, fallback: KSpace.sm),
                  KSpace.compactSettingsInset + chrome.end,
                  KSpace.sm,
                ),
                header: KPageHeader(
                  compact: true,
                  title: l10n.passkeySaveTitle,
                  titleKey: const Key('passkey-create-title'),
                  leading: KIconAction(
                    key: const Key('autofill-cancel'),
                    label: l10n.commonCancel,
                    glyph: Glyph.close,
                    style: KIconActionStyle.liquidToolbar,
                    onPressed: widget.saving ? null : widget.onCancel,
                  ),
                ),
                body: bodyWithFooter,
              ),
            ),
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: overwrite != null,
          child: ExcludeSemantics(excluding: overwrite != null, child: content),
        ),
        if (overwrite != null) ...[
          KModalScrim(
            dismissible: !widget.busy,
            onDismiss: () => setState(() => _pendingOverwrite = null),
          ),
          Center(
            child: KConfirmation(
              key: const Key('passkey-overwrite-confirm'),
              title: l10n.passkeyOverwriteTitle,
              subject: overwrite.title,
              detail: l10n.passkeyOverwriteDetail,
              cancel: l10n.commonCancel,
              action: l10n.commonReplace,
              danger: true,
              onCancel: () => setState(() => _pendingOverwrite = null),
              onAction: () {
                final target = overwrite;
                setState(() => _pendingOverwrite = null);
                widget.onConfirmExisting(target, true);
              },
            ),
          ),
        ],
      ],
    );
  }
}
