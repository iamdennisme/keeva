import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart' show supportsSystemAutofillSettings;
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/diagnostics.dart';
import '../src/rust/api/update.dart';
import '../src/rust/api/vault.dart'
    show
        ClipboardTimeoutView,
        IdleTimeoutView,
        SettingsProjectionView,
        UnlockLandingView;
import '../src/rust/api/workspace_save.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_appearance.dart';
import 'shared/core_labels.dart';
import 'workspace_library_settings_views.dart';

Map<IdleTimeoutView, String> idleOptions(AppLocalizations l10n) => {
  IdleTimeoutView.oneMinute: l10n.settingsMinutes(1),
  IdleTimeoutView.fiveMinutes: l10n.settingsMinutes(5),
  IdleTimeoutView.fifteenMinutes: l10n.settingsMinutes(15),
  IdleTimeoutView.thirtyMinutes: l10n.settingsMinutes(30),
};

Map<ClipboardTimeoutView, String> clipboardOptions(AppLocalizations l10n) => {
  ClipboardTimeoutView.fifteenSeconds: l10n.settingsSeconds(15),
  ClipboardTimeoutView.thirtySeconds: l10n.settingsSeconds(30),
  ClipboardTimeoutView.oneMinute: l10n.settingsMinutes(1),
};

Map<UnlockLandingView, String> unlockLandingOptions(AppLocalizations l10n) => {
  UnlockLandingView.all: l10n.settingsUnlockLandingAll,
  UnlockLandingView.totp: l10n.settingsUnlockLandingTotp,
  UnlockLandingView.lastSection: l10n.settingsUnlockLandingLastSection,
};

enum SettingsCategory {
  appearance(IdentityGlyph.palette),
  security(IdentityGlyph.timer),
  autofill(IdentityGlyph.key),
  vaults(IdentityGlyph.vault),
  storage(IdentityGlyph.globe),
  advanced(IdentityGlyph.terminal),
  about(IdentityGlyph.star),
  general(IdentityGlyph.vault, LibrarySettingsSection.general),
  credentials(IdentityGlyph.lock, LibrarySettingsSection.credentials),
  transfer(IdentityGlyph.folder, LibrarySettingsSection.transfer);

  const SettingsCategory(this.glyph, [this.section]);

  final IdentityGlyph glyph;
  final LibrarySettingsSection? section;

  String localizedTitle(AppLocalizations l10n) => switch (this) {
    appearance => l10n.settingsCategoryAppearance,
    security => l10n.settingsCategorySecurity,
    autofill => l10n.settingsCategoryAutofill,
    vaults => l10n.settingsCategoryVaults,
    storage => l10n.settingsCategoryStorage,
    advanced => l10n.settingsCategoryAdvanced,
    about => l10n.settingsCategoryAbout,
    general => l10n.settingsCategoryGeneral,
    credentials => l10n.settingsCategoryCredentials,
    transfer => l10n.settingsCategoryTransfer,
  };

  (Color, Color) mark(KColors c) => switch (this) {
    appearance || general || vaults || about => (c.blueC, c.onBlueC),
    autofill => (c.orangeC, c.onOrangeC),
    security || transfer || storage => (c.tealC, c.onTealC),
    advanced => (c.neutralC, c.onNeutralC),
    credentials => (c.roseC, c.onRoseC),
  };
}

class SettingsFocusNodes {
  final navScope = FocusScopeNode(
    debugLabel: 'settings-navigation',
    traversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
  );
  final navFocus = {
    for (final c in SettingsCategory.values)
      c: FocusNode(debugLabel: 'settings-category-${c.name}'),
  };
  final detailHeading = FocusNode(
    debugLabel: 'settings-detail-heading',
    skipTraversal: true,
  );
  final backFocus = FocusNode(debugLabel: 'settings-back');

  void focusAfterLayout(
    FocusNode target, {
    required bool Function() isMounted,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isMounted() && target.context != null && target.canRequestFocus) {
        target.requestFocus();
      }
    });
  }

  void dispose() {
    navScope.dispose();
    for (final node in navFocus.values) {
      node.dispose();
    }
    detailHeading.dispose();
    backFocus.dispose();
  }
}

/// Close/return button wrapped with pointer-down blur suppression.
Widget buildSettingsReturnButton({
  required String label,
  required Glyph glyph,
  required bool busy,
  required VoidCallback onLeaveRoute,
  VoidCallback? onPrepareLeaveRoute,
  VoidCallback? onCancelLeavePointer,
}) => Listener(
  onPointerDown: busy ? null : (_) => onPrepareLeaveRoute?.call(),
  onPointerUp: busy ? null : (_) => onCancelLeavePointer?.call(),
  onPointerCancel: busy ? null : (_) => onCancelLeavePointer?.call(),
  child: KIconAction(
    key: const Key('settings-return'),
    label: label,
    glyph: glyph,
    style: KIconActionStyle.standard,
    onPressed: busy ? null : onLeaveRoute,
  ),
);

class SettingsNavigationPane extends StatelessWidget {
  const SettingsNavigationPane({
    super.key,
    required this.compact,
    required this.selected,
    required this.busy,
    required this.canLeaveRoute,
    required this.projection,
    required this.diagnostics,
    this.updateState,
    required this.accessTarget,
    this.vaultCount = 0,
    this.storageCount = 0,
    required this.library,
    required this.writable,
    required this.navFocus,
    required this.onSelectCategory,
    required this.onLeaveRoute,
    this.onPrepareLeaveRoute,
    this.onCancelLeavePointer,
  });

  final bool compact;
  final SettingsCategory selected;
  final bool busy;
  final bool canLeaveRoute;
  final SettingsProjectionView projection;
  final DiagnosticStatusView diagnostics;
  final UpdateStateView? updateState;
  final VaultSummary? accessTarget;
  final int vaultCount;
  final int storageCount;
  final LibrarySettingsView? library;
  final bool writable;
  final Map<SettingsCategory, FocusNode> navFocus;
  final ValueChanged<SettingsCategory> onSelectCategory;
  final VoidCallback onLeaveRoute;
  final VoidCallback? onPrepareLeaveRoute;
  final VoidCallback? onCancelLeavePointer;

  String _vaultDisplayName(AppLocalizations l10n, String? libraryName) {
    final trimmed = libraryName?.trim();
    final primary = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : accessTarget?.displayName;
    return fallbackVaultName(primary, accessTarget?.fileName, l10n: l10n);
  }

  String? _categorySummary(AppLocalizations l10n, SettingsCategory category) {
    switch (category) {
      case SettingsCategory.appearance:
        return '${colorStyleLabel(projection.colorStyle, l10n: l10n)} · ${appearanceModeLabel(projection.appearanceMode, l10n)}';
      case SettingsCategory.security:
        final idle = idleOptions(l10n)[projection.idleTimeout]!;
        final clipboard = clipboardOptions(l10n)[projection.clipboardTimeout]!;
        return projection.quickUnlockConfigured
            ? l10n.settingsSummarySecurityWithQuick(idle, clipboard)
            : l10n.settingsSummarySecurity(idle, clipboard);
      case SettingsCategory.autofill:
        return l10n.settingsSummaryAutofill;
      case SettingsCategory.vaults:
        return l10n.settingsSummaryVaultCount(vaultCount);
      case SettingsCategory.storage:
        return l10n.settingsSummaryStorageCount(storageCount);
      case SettingsCategory.general:
        if (library == null) return null;
        final hist = library!.historyEnabled
            ? (library!.historyMaxItems != null
                  ? l10n.settingsSummaryHistoryMax(library!.historyMaxItems!)
                  : l10n.settingsSummaryHistoryEnabled)
            : l10n.settingsSummaryHistoryDisabled;
        return hist;
      case SettingsCategory.credentials:
        return accessTarget?.keyFileName != null
            ? l10n.settingsSummaryCredsWithKey
            : l10n.unlockMasterPassword;
      case SettingsCategory.transfer:
        return 'CSV · JSON · KDBX';
      case SettingsCategory.advanced:
        final switchPart = diagnostics.enabled
            ? l10n.settingsSummaryDiagnosticsEnabled
            : l10n.settingsSummaryDiagnosticsDisabled;
        final logPart = switch (diagnostics.hasLogs) {
          true => l10n.settingsSummaryDiagnosticsHasLogs,
          null => l10n.settingsSummaryDiagnosticsReadFailed,
          false => null,
        };
        return logPart == null ? switchPart : '$switchPart · $logPart';
      case SettingsCategory.about:
        final version = updateState?.currentVersion;
        return version != null && version.isNotEmpty ? 'v$version' : 'Keeva';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final c = ui.colors;
    final hasAutofill = supportsSystemAutofillSettings(
      Theme.of(context).platform,
    );
    final categories = Semantics(
      key: Key(
        compact ? 'settings-category-list' : 'settings-category-sidebar',
      ),
      container: true,
      explicitChildNodes: true,
      label: l10n.settingsCategoriesLabel,
      child: _buildCategories(l10n, ui, hasAutofill),
    );
    final list = _buildScrollArea(context, l10n, ui, categories);
    if (compact) {
      return ColoredBox(
        color: ui.liquid ? Colors.transparent : c.container,
        child: list,
      );
    }
    return KGlassSurface.sidebar(
      ui,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(end: BorderSide(color: c.outline)),
        ),
        child: list,
      ),
    );
  }

  Widget _buildCategories(AppLocalizations l10n, KUi ui, bool hasAutofill) {
    return Column(
      spacing: KSpace.lg,
      children: [
        _categoryGroup(l10n, ui, compact, l10n.settingsGroupPreferences, [
          SettingsCategory.appearance,
          SettingsCategory.security,
          if (hasAutofill) SettingsCategory.autofill,
        ]),
        _categoryGroup(l10n, ui, compact, l10n.settingsGroupData, [
          SettingsCategory.vaults,
          SettingsCategory.storage,
        ]),
        if (library case final activeLibrary?)
          _categoryGroup(
            l10n,
            ui,
            compact,
            l10n.settingsGroupCurrentVault(
              _vaultDisplayName(l10n, activeLibrary.name),
            ),
            SettingsCategory.values.where((c) => c.section != null),
            readOnly: !writable,
          ),
        _categoryGroup(l10n, ui, compact, l10n.settingsGroupSystem, [
          SettingsCategory.advanced,
          SettingsCategory.about,
        ]),
      ],
    );
  }

  Widget _buildScrollArea(
    BuildContext context,
    AppLocalizations l10n,
    KUi ui,
    Widget categories,
  ) {
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final vertical = ui.touch ? KSpace.xl : KSpace.lg;
    final (horizontal, endInset) = switch ((compact, ui.touch)) {
      (true, _) => (KSpace.compactSettingsInset, chrome.end),
      (false, true) => (KSpace.md, 0.0),
      (false, false) => (KSpace.sm, KStroke.border),
    };
    final topBar = KWindowChrome.topBarSpacing(context, fallback: vertical);
    if (compact) {
      return KScrollUnderBar(
        headerPadding: EdgeInsetsDirectional.fromSTEB(
          horizontal + chrome.start,
          topBar,
          horizontal + endInset,
          KSpace.sm,
        ),
        header: Row(
          spacing: KSpace.sm,
          children: [
            if (canLeaveRoute)
              buildSettingsReturnButton(
                label: l10n.commonBack,
                glyph: Glyph.back,
                busy: busy,
                onLeaveRoute: onLeaveRoute,
                onPrepareLeaveRoute: onPrepareLeaveRoute,
                onCancelLeavePointer: onCancelLeavePointer,
              ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l10n.settingsWindowTitle,
                  style: ui.style(
                    ui.touch ? KTypeTokens.pageTitle : KTypeTokens.dialogTitle,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: ListView(
          key: const PageStorageKey('settings-category-scroll'),
          primary: false,
          padding: EdgeInsetsDirectional.fromSTEB(
            horizontal + chrome.start,
            ui.touch ? KSpace.md : KSpace.sm,
            horizontal + endInset,
            vertical + chrome.bottom,
          ),
          children: [categories],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, viewport) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chrome.top > 0)
            SizedBox(
              height: chrome.top.clamp(0.0, viewport.maxHeight),
              child: const KWindowDragArea(),
            ),
          Expanded(
            child: ListView(
              key: const PageStorageKey('settings-category-scroll'),
              primary: false,
              padding: EdgeInsetsDirectional.fromSTEB(
                horizontal + chrome.start,
                topBar - chrome.top,
                horizontal + endInset,
                vertical + chrome.bottom,
              ),
              children: [categories],
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryGroup(
    AppLocalizations l10n,
    KUi ui,
    bool compact,
    String title,
    Iterable<SettingsCategory> items, {
    bool readOnly = false,
  }) {
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, category) in items.indexed) ...[
          if (index != 0)
            compact
                ? Divider(
                    height: KStroke.border,
                    indent: KSpace.settingsCategoryDividerStart,
                    endIndent: KSpace.settingsCategoryDividerEnd,
                    color: ui.colors.outline,
                  )
                : const SizedBox(height: KSpace.xs),
          _categoryItem(l10n, ui, category, compact),
        ],
      ],
    );
    final pointerSidebar = !compact && !ui.touch;
    final style = ui.style(
      pointerSidebar
          ? KTypeTokens.settingsCategoryGroup
          : KTypeTokens.settingsSection,
      color: ui.colors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: pointerSidebar ? KSpace.xs : KSpace.sm,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: pointerSidebar
                ? KSpace.rowGap
                : compact
                ? 0
                : KSpace.sm,
            vertical: pointerSidebar ? KSpace.settingsGroupPadV : 0,
          ),
          child: Semantics(
            header: true,
            child: Row(
              spacing: KSpace.xs,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (readOnly)
                  DecoratedBox(
                    decoration: kCornerDecoration(
                      color: ui.colors.containerHigh,
                      borderRadius: BorderRadius.circular(KRadius.tag),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KControlShared.chipPadH,
                        vertical: KControlShared.chipPadV,
                      ),
                      child: Text(l10n.commonReadOnly, style: style),
                    ),
                  ),
              ],
            ),
          ),
        ),
        compact
            ? SettingsRows(
                radius: KRadius.settingsCategoryGroup,
                children: [rows],
              )
            : rows,
      ],
    );
  }

  Widget _categoryItem(
    AppLocalizations l10n,
    KUi ui,
    SettingsCategory category,
    bool compact,
  ) {
    final (fill, ink) = category.mark(ui.colors);
    return KNavigationItem(
      key: Key('settings-category-${category.name}'),
      label: category.localizedTitle(l10n),
      subtitle: compact ? _categorySummary(l10n, category) : null,
      drillIn: compact,
      glyph: category.glyph,
      iconFill: fill,
      iconInk: ink,
      selected: !compact && category == selected,
      focusNode: navFocus[category],
      onPressed: busy ? null : () => onSelectCategory(category),
    );
  }
}
