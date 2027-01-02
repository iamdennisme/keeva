import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'draft_save_feedback.dart';
import 'shared/settings_feedback.dart';

class LibrarySettingsFeedbackPanel extends StatelessWidget {
  const LibrarySettingsFeedbackPanel({
    super.key,
    required this.saving,
    required this.reloading,
    required this.writable,
    required this.editable,
    required this.busy,
    required this.showCredentials,
    this.showTransfer = false,
    required this.hasRetryEdit,
    this.saveBlock,
    this.pendingSettingsReadback,
    this.pendingCredentialsReadback,
    this.issue,
    this.credentialIssue,
    this.onReload,
    this.onOpenCredentials,
    this.onRetryPendingReadback,
    this.onRetrySave,
  });

  final bool saving,
      reloading,
      writable,
      editable,
      busy,
      showCredentials,
      showTransfer,
      hasRetryEdit;
  final SaveBlockKindView? saveBlock;
  final BigInt? pendingSettingsReadback, pendingCredentialsReadback;
  final DraftSaveIssueView? issue;
  final String? credentialIssue;
  final VoidCallback? onReload,
      onOpenCredentials,
      onRetryPendingReadback,
      onRetrySave;

  Widget _recovery(
    KUi ui,
    String text, {
    LibraryFeedbackTone tone = LibraryFeedbackTone.error,
    String? btn,
    String? key,
    bool busy = false,
    VoidCallback? onPressed,
  }) => librarySaveFeedback(
    ui,
    text,
    tone: tone,
    actions: [
      if (btn != null && key != null)
        KButton(
          btn,
          key: Key(key),
          kind: KButtonKind.tonal,
          layout: KButtonLayout.compact,
          busy: busy,
          onPressed: onPressed,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final pending = pendingSettingsReadback;
    final items = <Widget>[
      if (saving)
        Padding(
          padding: const EdgeInsets.only(bottom: KSpace.sm),
          child: Row(
            spacing: KSpace.sm,
            children: [
              const KSpinner(
                key: Key('workspace-library-settings-saving-spinner'),
              ),
              Expanded(
                child: Text(
                  l.commonSavingEllipsis,
                  style: ui.style(
                    ui.type.caption,
                    color: ui.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (!writable && saveBlock == null)
        KNotice(
          tone: KNoticeTone.warning,
          body: showTransfer
              ? l.transferReadOnlyImportNotice
              : l.libraryReadOnlyNotice,
        ),
      if (saveBlock case final block?)
        _recovery(
          ui,
          switch (block) {
            SaveBlockKindView.externalModification =>
              l.librarySaveBlockExternal,
            SaveBlockKindView.conflict => l.librarySaveBlockConflict,
            SaveBlockKindView.outcomeUncertain => l.librarySaveBlockUncertain,
          },
          tone: LibraryFeedbackTone.warning,
          btn: l.fieldSaveBlockReload,
          key: 'library-settings-reload',
          busy: reloading,
          onPressed: busy ? null : onReload,
        ),
      if (!showCredentials && pendingCredentialsReadback != null)
        _recovery(
          ui,
          l.libraryPendingCredentialsReadback,
          tone: LibraryFeedbackTone.warning,
          btn: onOpenCredentials != null ? l.libraryGoCheck : null,
          key: 'library-settings-open-credentials-readback',
          onPressed: busy ? null : onOpenCredentials,
        ),
      if (pending != null || issue != null)
        _recovery(
          ui,
          pending != null
              ? draftSaveIssueText(
                  DraftSaveIssueView.readbackUnavailable,
                  l10n: l,
                )
              : issue == DraftSaveIssueView.invalidHistoryLimit
              ? l.libraryInvalidHistoryLimitHint
              : draftSaveIssueText(issue!, l10n: l),
          tone: pending != null
              ? LibraryFeedbackTone.warning
              : LibraryFeedbackTone.error,
          btn: pending != null
              ? l.credentialsCheckSaveResult
              : (hasRetryEdit && editable ? l.commonRetrySave : null),
          key: pending != null
              ? 'library-settings-retry'
              : 'library-settings-retry-save',
          busy: pending != null && saving,
          onPressed: pending != null
              ? (saving || !writable ? null : onRetryPendingReadback)
              : onRetrySave,
        ),
      if (showCredentials)
        if ((credentialIssue ??
                (pendingCredentialsReadback != null
                    ? l.credentialsSaveStatusUnknown
                    : null))
            case final msg?)
          librarySaveFeedback(
            ui,
            msg,
            tone: credentialIssue != null
                ? LibraryFeedbackTone.error
                : LibraryFeedbackTone.warning,
          ),
    ];
    return items.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: KSpace.sm,
            children: items,
          );
  }
}

Widget _settingsRowShell(KUi ui, Widget child, {EdgeInsetsGeometry? padding}) =>
    ConstrainedBox(
      constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
      child: Padding(padding: padding ?? ui.settingsRowPadding, child: child),
    );

class LibrarySettingsRow extends StatelessWidget {
  const LibrarySettingsRow({
    super.key,
    required this.compact,
    required this.label,
    required this.value,
    this.name = false,
  });

  final bool compact, name;
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final caption = Text(label, style: ui.style(ui.settingsRowTitle));
    return _settingsRowShell(
      ui,
      Row(
        spacing: KSpace.md,
        children: [
          Expanded(child: caption),
          Expanded(
            flex: name ? 2 : 1,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: name
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: KLayout.settingsNameInputMax,
                      ),
                      child: value,
                    )
                  : value,
            ),
          ),
        ],
      ),
    );
  }
}

class LibraryHistoryLimitRow extends StatelessWidget {
  const LibraryHistoryLimitRow({
    super.key,
    required this.label,
    required this.unit,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.editable,
    required this.onSubmitted,
    required this.onChanged,
    this.decimal = false,
  });

  final String label, unit, fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool editable, decimal;
  final VoidCallback onSubmitted, onChanged;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return _settingsRowShell(
      ui,
      OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: KSpace.md,
        overflowSpacing: KSpace.xs,
        children: [
          Text(label, style: ui.style(ui.settingsRowTitle)),
          SizedBox(
            width: KControlShared.numberFieldWidth + KSpace.xl,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final hasValue = value.text.trim().isNotEmpty;
                return KInputSurface(
                  key: Key('library-settings-$fieldKey'),
                  controller: controller,
                  focusNode: focusNode,
                  semanticLabel: '$label（$unit）',
                  enabled: editable,
                  pill: true,
                  compact: true,
                  hint: context.l10n.libraryUnlimitedHint,
                  textAlign: TextAlign.end,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: decimal,
                  ),
                  trailing: hasValue
                      ? Padding(
                          padding: const EdgeInsets.only(
                            left: KSpace.xs,
                            right: KSpace.xs,
                          ),
                          child: Text(
                            unit,
                            maxLines: 1,
                            softWrap: false,
                            style: ui.style(
                              ui.type.caption,
                              color: ui.colors.onSurfaceVariant,
                            ),
                          ),
                        )
                      : null,
                  onSubmitted: (_) => onSubmitted(),
                  onChanged: (_) => onChanged(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
