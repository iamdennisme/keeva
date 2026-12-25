import 'package:material_ui/material_ui.dart';

import '../src/rust/api/passkey.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/entry_visuals.dart';

String passkeyBlockReasonText(PasskeyBlockReasonView reason) =>
    switch (reason) {
      PasskeyBlockReasonView.readOnly ||
      PasskeyBlockReasonView.offlineCache => '密码库为只读',
      PasskeyBlockReasonView.draftActive ||
      PasskeyBlockReasonView.saveBlocked => '有未完成的修改',
      PasskeyBlockReasonView.excludedCredential => '此网站已有通行密钥',
    };

String passkeySessionErrorText(PasskeySessionErrorView error) =>
    switch (error) {
      PasskeySessionErrorView.locked => '密码库已锁定',
      PasskeySessionErrorView.unsupported => '不支持此通行密钥请求',
      PasskeySessionErrorView.unsupportedAlgorithm => '不支持此站点算法',
      PasskeySessionErrorView.excludedCredential => '此网站已有通行密钥',
      PasskeySessionErrorView.noMatchingCredential => '没有通行密钥',
      PasskeySessionErrorView.readOnly ||
      PasskeySessionErrorView.offlineCache => '密码库为只读',
      PasskeySessionErrorView.draftActive ||
      PasskeySessionErrorView.saveBlocked => '有未完成的修改',
      PasskeySessionErrorView.expired => '请求已过期，请重试',
      PasskeySessionErrorView.saveFailed => '保存失败',
      PasskeySessionErrorView.readbackUncertain => '保存状态未确认',
      PasskeySessionErrorView.invalidRequest ||
      PasskeySessionErrorView.invalidOrigin ||
      PasskeySessionErrorView.rpIdMismatch ||
      PasskeySessionErrorView.invalidToken ||
      PasskeySessionErrorView.overwriteConfirmationRequired ||
      PasskeySessionErrorView.busy ||
      PasskeySessionErrorView.unavailable => '当前无法完成请求',
    };

/// Entry detail read-only passkey card. Never displays private key material.
class WorkspacePasskeyCard extends StatelessWidget {
  const WorkspacePasskeyCard({super.key, required this.passkey});

  final PasskeySummaryView passkey;

  @override
  Widget build(BuildContext context) {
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
            spacing: KSpace.sm,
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
                      '通行密钥',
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
    final ui = KUi.of(context);
    final c = ui.colors;
    final packageName = appId?.trim() ?? '';
    final user = username?.trim() ?? '';
    final titleText = rpId.isNotEmpty
        ? rpId
        : (packageName.isNotEmpty ? packageName : originLabel);
    final unverifiedLabel = packageName.isNotEmpty
        ? '未验证来源 · $packageName'
        : '未验证来源';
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
            title: '通行密钥',
            titleKey: const Key('passkey-assert-title'),
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: '取消',
              glyph: Glyph.close,
              style: KIconActionStyle.standard,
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
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.only(top: KSpace.lg),
                            child: SettingsRows(
                              children: [
                                SettingsActionRow(
                                  key: Key('passkey-assert-empty'),
                                  title: '没有通行密钥',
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
                              '选择账号',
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
            title: '保存通行密钥',
            titleKey: const Key('passkey-create-title'),
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: '取消',
              glyph: Glyph.close,
              style: KIconActionStyle.standard,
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
                                          '重试',
                                          key: const Key(
                                            'passkey-create-retry',
                                          ),
                                          kind: KButtonKind.primary,
                                          onPressed: onRetry,
                                        ),
                                        KButton(
                                          '取消',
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
                                        '正在准备…',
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
    final ui = KUi.of(context);
    final c = ui.colors;
    final preview = widget.preview;
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final overwrite = _pendingOverwrite;
    final selected = _selectedCandidate;
    final hasCandidates = preview.candidates.isNotEmpty;
    final primaryLabel = selected != null
        ? '绑定'
        : (hasCandidates ? '新建' : '保存');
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
                                    '正在保存…',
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
                                ? passkeyBlockReasonText(preview.blockReason!)
                                : '当前无法保存',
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
                        '已有条目',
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
                              ? '${candidate.title}，已有密钥'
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
                                  const KStatusChip(
                                    label: '已有密钥',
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
                          '新建条目',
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
                            label: _editingInfo ? '收起编辑信息' : '展开编辑信息',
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
                                    '编辑信息',
                                    style: ui.style(
                                      ui.type.caption,
                                      color: c.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    _editingInfo ? '收起' : '展开',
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
                                    label: '标题',
                                    fieldKey: const Key('passkey-new-title'),
                                    controller: _title,
                                    enabled: !widget.busy,
                                    reserveValidationSpace: false,
                                  ),
                                  KField(
                                    label: '网址',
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
                      '取消',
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
                  title: '保存通行密钥',
                  titleKey: const Key('passkey-create-title'),
                  leading: KIconAction(
                    key: const Key('autofill-cancel'),
                    label: '取消',
                    glyph: Glyph.close,
                    style: KIconActionStyle.standard,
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
              title: '替换通行密钥？',
              subject: overwrite.title,
              detail: '旧密钥会保留在历史记录中。',
              cancel: '取消',
              action: '替换',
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
