import 'dart:async' show FutureOr;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'unlock_page.dart';

String autofillCandidatePrimaryLabel(
  SystemAutofillCandidateView item, {
  AppLocalizations? l10n,
}) {
  final primary = item.primaryDisplay?.trim();
  return (primary != null && primary.isNotEmpty)
      ? primary
      : (l10n ?? lookupAppLocalizations(const Locale('zh'))).commonUnnamedEntry;
}

String autofillMatchLabel(
  SystemAutofillCandidateView item, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  final level = switch (item.matchLevel) {
    SystemAutofillMatchLevelView.app => l.autofillMatchApp,
    SystemAutofillMatchLevelView.host => l.autofillMatchHost,
    SystemAutofillMatchLevelView.site => l.autofillMatchSite,
    SystemAutofillMatchLevelView.manual => l.autofillMatchManual,
  };
  return item.hasTotp ? l.autofillMatchWithTotp(level) : level;
}

String autofillCandidateSubtitle(
  SystemAutofillCandidateView item, {
  AppLocalizations? l10n,
}) {
  final match = autofillMatchLabel(item, l10n: l10n);
  final secondary = item.secondaryDisplay?.trim();
  return (secondary != null && secondary.isNotEmpty)
      ? '$secondary · $match'
      : match;
}

class AutofillUnlockView extends StatelessWidget {
  const AutofillUnlockView({
    super.key,
    required this.access,
    required this.onIntent,
    required this.onCancel,
    this.onTryAutoQuickUnlock,
    this.onAutoQuickUnlockInput,
    this.isAutoQuickUnlockUnobstructed,
  });

  final AccessView access;
  final FutureOr<void> Function(AccessIntent) onIntent;
  final VoidCallback onCancel;
  final Future<void> Function(UnlockPresentationView presentation)?
  onTryAutoQuickUnlock;
  final VoidCallback? onAutoQuickUnlockInput;
  final bool Function()? isAutoQuickUnlockUnobstructed;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final chrome = KWindowChrome.directionalPaddingOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            KSpace.compactSettingsInset + chrome.start,
            KWindowChrome.topBarSpacing(context, fallback: KSpace.sm),
            KSpace.compactSettingsInset + chrome.end,
            KSpace.xs,
          ),
          child: KPageHeader(
            compact: true,
            title: l10n.autofillUnlockTitle,
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: l10n.commonCancel,
              glyph: Glyph.close,
              style: KIconActionStyle.standard,
              onPressed: onCancel,
            ),
          ),
        ),
        Expanded(
          child: KWindowChrome.consume(
            top: true,
            child: UnlockPage(
              view: access,
              onTryAutoQuickUnlock: onTryAutoQuickUnlock,
              onAutoQuickUnlockInput: onAutoQuickUnlockInput,
              isAutoQuickUnlockUnobstructed: isAutoQuickUnlockUnobstructed,
              onIntent: onIntent,
              onCreate: () => showToast(
                context,
                l10n.autofillOpenMainToCreate,
                tone: KToastTone.info,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AutofillCandidatePickerView extends StatelessWidget {
  const AutofillCandidatePickerView({
    super.key,
    required this.target,
    required this.showAppSearch,
    required this.searchController,
    required this.searchFocusNode,
    required this.candidates,
    required this.busy,
    required this.onCancel,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onSearchClear,
    required this.onSelectCandidate,
  });

  final String target;
  final bool showAppSearch;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final List<SystemAutofillCandidateView> candidates;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onSearchChanged;
  final VoidCallback onSearchSubmitted;
  final VoidCallback onSearchClear;
  final ValueChanged<SystemAutofillCandidateView> onSelectCandidate;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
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
            title: l10n.autofillSelectEntryTitle,
            titleKey: const Key('autofill-picker-title'),
            leading: KIconAction(
              key: const Key('autofill-cancel'),
              label: l10n.commonCancel,
              glyph: Glyph.close,
              style: KIconActionStyle.standard,
              onPressed: busy ? null : onCancel,
            ),
          ),
          body: _buildBody(l10n, ui, chrome),
        ),
      ),
    );
  }

  Widget _buildBody(
    AppLocalizations l10n,
    KUi ui,
    EdgeInsetsDirectional chrome,
  ) {
    final c = ui.colors;
    return CustomScrollView(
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
                child: SettingsSection(
                  title: l10n.autofillRequestSource,
                  child: SettingsRows(
                    children: [SettingsActionRow(title: target)],
                  ),
                ),
              ),
              if (showAppSearch)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: KSpace.lg),
                    child: _buildSearchInput(l10n, ui, c),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: KSpace.lg,
                    bottom: KSpace.sm,
                  ),
                  child: Semantics(
                    header: true,
                    child: Row(
                      spacing: KSpace.sm,
                      children: [
                        Text(
                          searchController.text.trim().isEmpty
                              ? l10n.autofillMatchedEntries
                              : l10n.autofillSearchResults,
                          style: ui.style(
                            KTypeTokens.settingsSection,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                        if (busy) const KSpinner(),
                      ],
                    ),
                  ),
                ),
              ),
              _buildCandidateList(l10n),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchInput(AppLocalizations l10n, KUi ui, KColors c) =>
      KInputSurface(
        key: const Key('autofill-search'),
        pill: true,
        controller: searchController,
        focusNode: searchFocusNode,
        leading: GlyphIcon(
          Glyph.search,
          size: ui.metrics.buttonIcon,
          color: c.onSurfaceVariant,
        ),
        hint: l10n.autofillSearchHint,
        semanticLabel: l10n.autofillSearchHint,
        onChanged: (_) => onSearchChanged(),
        onSubmitted: (_) => onSearchSubmitted(),
        trailing: searchController.text.isEmpty
            ? null
            : KIconAction(
                key: const Key('autofill-search-clear'),
                label: l10n.autofillClearSearch,
                glyph: Glyph.close,
                onPressed: onSearchClear,
              ),
      );

  Widget _buildCandidateList(AppLocalizations l10n) {
    if (candidates.isEmpty) {
      final keyword = searchController.text.trim();
      final message = !showAppSearch
          ? l10n.autofillNoMatches
          : keyword.isNotEmpty
          ? l10n.autofillNoSearchResults(keyword)
          : l10n.autofillNoMatchesSearchHint;
      return SliverToBoxAdapter(
        child: SettingsRows(
          children: [
            SettingsActionRow(key: const Key('autofill-empty'), title: message),
          ],
        ),
      );
    }
    return SliverList.builder(
      itemCount: candidates.length,
      itemBuilder: (context, index) => _PickerCandidateRow(
        item: candidates[index],
        isFirst: index == 0,
        isLast: index == candidates.length - 1,
        onPressed: busy ? null : () => onSelectCandidate(candidates[index]),
      ),
    );
  }
}

class _PickerCandidateRow extends StatelessWidget {
  const _PickerCandidateRow({
    required this.item,
    required this.isFirst,
    required this.isLast,
    required this.onPressed,
  });

  final SystemAutofillCandidateView item;
  final bool isFirst;
  final bool isLast;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(KRadius.row) : Radius.zero,
      bottom: isLast ? const Radius.circular(KRadius.row) : Radius.zero,
    );
    return ClipRSuperellipse(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ui.liquid
              ? c.surface.withValues(alpha: ui.liquidTone.settingsCard)
              : c.surface,
          border: isFirst && ui.liquid
              ? Border(
                  top: BorderSide(
                    color: c.surface.withValues(
                      alpha: KStateOpacity.settingsRim,
                    ),
                  ),
                )
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!isFirst)
              Divider(
                height: KStroke.border,
                color: c.outline,
                indent: KSpace.md,
                endIndent: KSpace.md,
              ),
            KNavigationItem(
              key: ValueKey('autofill-candidate-${item.entryToken}'),
              label: autofillCandidatePrimaryLabel(
                item,
                l10n:
                    AppLocalizations.of(context) ??
                    lookupAppLocalizations(const Locale('en')),
              ),
              subtitle: autofillCandidateSubtitle(
                item,
                l10n:
                    AppLocalizations.of(context) ??
                    lookupAppLocalizations(const Locale('en')),
              ),
              glyph: IdentityGlyph.key,
              iconFill: item.requiresConfirmation ? c.orangeC : c.blueC,
              iconInk: item.requiresConfirmation ? c.onOrangeC : c.onBlueC,
              drillIn: true,
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    );
  }
}
