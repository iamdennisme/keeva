import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart' show EffectHost, usesDesktopWindows;
import '../l10n/l10n.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'fill_policy_ui.dart' show showGroupFillPolicyDialog;
import 'workspace_controller.dart';
import 'workspace_draft_editor.dart';
import 'workspace_list.dart';
import 'workspace_models.dart';
import 'workspace_navigation.dart';
import 'workspace_reader.dart';

Widget buildWorkspaceNavigationPane({
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required VaultSummary? target,
  List<VaultSummary> recent = const [],
  List<AccessAction> accessActions = const [],
  ValueChanged<String>? onSelectVault,
  VoidCallback? onOpenVaultSource,
  VoidCallback? onCreateVault,
  required VoidCallback onLock,
  required VoidCallback? onSettings,
  required bool rail,
  required bool drawer,
}) {
  final start = controller.start;
  final results = controller.results;
  return WorkspaceNavigationPane(
    model: WorkspaceNavigationModel(
      scope: controller.scope,
      rail: rail,
      drawer: drawer,
      canWrite: controller.canWrite,
      hasVault: start != null,
      target: target,
      recent: recent,
      accessActions: accessActions,
      rootGroup: start?.groups,
      recycleGroups: start?.recycleGroups ?? const [],
      tags: start?.tags ?? const [],
      writeRestriction: start?.writeRestriction,
      weakRemoteVersion: start?.weakRemoteVersion ?? false,
      totalEntries: results?.totalEntries ?? start?.totalEntries,
      favoriteEntries: results?.favoriteEntries ?? start?.favoriteEntries,
      totpEntries: results?.totpEntries ?? start?.totpEntries,
      passkeyEntries: results?.passkeyEntries ?? start?.passkeyEntries,
    ),
    controls: WorkspaceNavigationControls(
      generatorFocus: controller.generatorFocus,
    ),
    actions: WorkspaceNavigationActions(
      onNavigateScope: (scope) => unawaited(controller.navigate(scope)),
      onOpenTagSheet: () => unawaited(controller.openTagSheet()),
      onOpenGenerator: () => unawaited(controller.openGenerator()),
      onOpenStructure: (request) =>
          unawaited(controller.openStructure(request)),
      onLock: onLock,
      onVaultInfoVisibilityChanged: controller.vaultInfoVisibilityChanged,
      onSelectVault: onSelectVault,
      onOpenVaultSource: onOpenVaultSource,
      onCreateVault: onCreateVault,
      onOpenSettings: onSettings == null
          ? null
          : () {
              if (drawer) scaffoldKey.currentState?.closeDrawer();
              onSettings();
            },
    ),
  );
}

Widget buildWorkspaceListPane({
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required bool compact,
  required bool single,
  required bool rail,
  Widget? topBanner,
}) => WorkspaceEntryList(
  topBanner: topBanner,
  model: WorkspaceListModel(
    session: controller.activeSession,
    scope: controller.scope,
    order: controller.order,
    descending: controller.descending,
    canWrite: controller.canWrite,
    canAscend: controller.canAscend,
    inRecycle: controller.inRecycle,
    compact: compact,
    single: single,
    rail: rail,
    page: controller.results,
    error: controller.error,
    selectedEntryId: controller.selected?.id,
    savedEntryId: controller.savedEntryId,
    query: controller.searchController.text,
    undoState: controller.currentUndoState(),
    refreshToken: controller.readerRefresh,
    offlineCache:
        controller.start?.writeRestriction == WriteRestrictionView.offlineCache,
    tags: controller.tags,
  ),
  controls: WorkspaceListControls(
    searchController: controller.searchController,
    searchFocus: controller.searchFocus,
    drawerFocus: controller.drawerFocus,
    newEntryFocus: controller.newEntryFocus,
    scrollController: controller.listScrollController,
    savedEntryKey: controller.savedEntryKey,
  ),
  actions: WorkspaceListActions(
    onOpenDrawer: () => scaffoldKey.currentState?.openDrawer(),
    onToggleRail: () => controller.toggleRail(rail),
    onBack: () => controller.back(
      isDrawerOpen: scaffoldKey.currentState?.isDrawerOpen ?? false,
    ),
    onQueryChanged: controller.queryChanged,
    onClearQuery: () => unawaited(controller.clearQuery()),
    onSortChanged: (order) => unawaited(controller.sort(order)),
    onSelectEntry: (entry) => unawaited(controller.select(entry)),
    onNavigateScope: (scope, {drill = false}) =>
        unawaited(controller.navigate(scope, drill: drill)),
    onBeginNewEntry: () => unawaited(controller.beginDraft()),
    onBeginNewTotp: () => unawaited(controller.beginTotpAdd()),
    onCopyTotp: controller.copyTotp,
    onOpenStructure: (request) => unawaited(controller.openStructure(request)),
    onOpenGroupPolicy: controller.activeSession == null
        ? null
        : (groupId) => unawaited(() async {
            final context = scaffoldKey.currentContext;
            final session = controller.activeSession;
            if (context == null || session == null) return;
            final saved = await showGroupFillPolicyDialog(
              context,
              session: session,
              groupId: groupId,
              showAutoTypeControls: usesDesktopWindows(
                Theme.of(context).platform,
              ),
            );
            if (saved == true && context.mounted) {
              KStatusToast.show(
                context,
                context.l10n.fillPolicyGroupSavedToast,
              );
            }
          }()),
    onSubmitUndo: (reference, direction) =>
        unawaited(controller.submitUndo(reference, direction)),
    onRetry: controller.retry,
    onReloadLatest: () => unawaited(controller.reloadLatest()),
    onOpenTagSheet: () => unawaited(controller.openTagSheet()),
  ),
);

Widget _buildStageContent({
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required GlobalKey<WorkspaceDraftEditorState> editorKey,
  required EffectHost host,
  required VoidCallback? onEditMenuChanged,
  required bool compact,
  required bool single,
}) {
  final session = controller.activeSession;
  final draft = controller.draft;
  final selected = controller.selected;
  if (session == null) {
    return const WorkspaceEmptyReader();
  }
  if (draft != null) {
    return WorkspaceDraftEditor(
      key: editorKey,
      session: session,
      host: host,
      draft: draft,
      tags: controller.tags,
      entry: selected?.id == draft.entryId ? selected : null,
      compact: compact,
      single: single,
      onClose: controller.closeDraft,
      onSave: (d) => controller.saveDraft(d, single: single),
      saveBlock: controller.saveBlock,
      onReloadLatest: () => unawaited(controller.reloadLatest()),
      onOpenGenerator: controller.openDraftGenerator,
      onHistoryChanged: onEditMenuChanged,
      autofocusTitleWhenEmpty: controller.autofocusDraftTitle,
    );
  }
  if (selected == null || controller.error != null) {
    return const WorkspaceEmptyReader();
  }
  return WorkspaceReader(
    key: ValueKey((selected.id, controller.readerRefresh)),
    session: session,
    entry: selected,
    host: host,
    favorite: controller.selectionFavorite,
    hideRevealed: controller.hasPanel,
    onMedia: controller.openReaderMedia,
    onFavorite: () => unawaited(controller.favorite(selected)),
    onBack: single
        ? () => controller.back(
            isDrawerOpen: scaffoldKey.currentState?.isDrawerOpen ?? false,
          )
        : null,
    onEdit: controller.canWrite && !selected.recycled
        ? () => unawaited(controller.beginDraft(entryId: selected.id))
        : null,
    onStructure: controller.canWrite
        ? (request) => unawaited(controller.openStructure(request))
        : null,
    editFocus: controller.editEntryFocus,
  );
}

Widget _buildListContainer({
  required KUi ui,
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required double width,
  required bool compact,
  required bool single,
  Widget? listTopBanner,
}) => RepaintBoundary(
  child: KGlassSurface.workspaceList(
    ui,
    child: ListenableBuilder(
      listenable: controller.listListenable,
      builder: (context, _) => buildWorkspaceListPane(
        controller: controller,
        scaffoldKey: scaffoldKey,
        compact: compact,
        single: single,
        rail: controller.isRailForWidth(width),
        topBanner: listTopBanner,
      ),
    ),
  ),
);

Widget _buildStageContainer({
  required KUi ui,
  required TextDirection direction,
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required GlobalKey<WorkspaceDraftEditorState> editorKey,
  required EffectHost host,
  required VoidCallback? onEditMenuChanged,
  required bool compact,
  required bool single,
}) => RepaintBoundary(
  child: KGlassSurface.workspaceStage(
    ui,
    child: KWindowChrome.consume(
      left: !compact && direction == TextDirection.ltr,
      right: !compact && direction == TextDirection.rtl,
      child: ListenableBuilder(
        listenable: controller.stageListenable,
        builder: (context, _) => _buildStageContent(
          controller: controller,
          scaffoldKey: scaffoldKey,
          editorKey: editorKey,
          host: host,
          onEditMenuChanged: onEditMenuChanged,
          compact: compact,
          single: single,
        ),
      ),
    ),
  ),
);

Widget _buildCompactDrawer({
  required BuildContext context,
  required WorkspaceController controller,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required VaultSummary? target,
  required List<VaultSummary> recent,
  required List<AccessAction> accessActions,
  required ValueChanged<String>? onSelectVault,
  required VoidCallback? onOpenVaultSource,
  required VoidCallback? onCreateVault,
  required VoidCallback onLock,
  required VoidCallback? onSettings,
  required KUi ui,
  required double width,
}) => Drawer(
  width: (width - ui.metrics.target).clamp(0, KLayout.entryList),
  backgroundColor: ui.liquid ? Colors.transparent : ui.colors.container,
  elevation: 0,
  shadowColor: Colors.transparent,
  surfaceTintColor: Colors.transparent,
  shape: const RoundedSuperellipseBorder(
    borderRadius: BorderRadiusDirectional.horizontal(
      end: Radius.circular(KRadius.dialog),
    ),
  ),
  clipBehavior: Clip.antiAlias,
  semanticLabel: context.l10n.workspaceNavMenuLabel,
  child: (() {
    final pane = ListenableBuilder(
      listenable: controller.navigationListenable,
      builder: (context, _) => buildWorkspaceNavigationPane(
        controller: controller,
        scaffoldKey: scaffoldKey,
        target: target,
        recent: recent,
        accessActions: accessActions,
        onSelectVault: onSelectVault,
        onOpenVaultSource: onOpenVaultSource,
        onCreateVault: onCreateVault,
        onLock: onLock,
        onSettings: onSettings,
        rail: false,
        drawer: true,
      ),
    );
    return ui.liquid ? KAmbientCanvas.workspace(child: pane) : pane;
  })(),
);

Widget _buildDesktopNavigation({
  required GlobalKey<ScaffoldState> scaffoldKey,
  required WorkspaceController controller,
  required VaultSummary? target,
  required List<VaultSummary> recent,
  required List<AccessAction> accessActions,
  required ValueChanged<String>? onSelectVault,
  required VoidCallback? onOpenVaultSource,
  required VoidCallback? onCreateVault,
  required VoidCallback onLock,
  required VoidCallback? onSettings,
  required double width,
}) => ListenableBuilder(
  listenable: controller.navigationListenable,
  builder: (context, _) {
    final rail = controller.isRailForWidth(width);
    return RepaintBoundary(
      child: SizedBox(
        width: rail ? KLayout.rail : KLayout.sidebar,
        child: buildWorkspaceNavigationPane(
          controller: controller,
          scaffoldKey: scaffoldKey,
          target: target,
          recent: recent,
          accessActions: accessActions,
          onSelectVault: onSelectVault,
          onOpenVaultSource: onOpenVaultSource,
          onCreateVault: onCreateVault,
          onLock: onLock,
          onSettings: onSettings,
          rail: rail,
          drawer: false,
        ),
      ),
    );
  },
);

Widget _buildSingleStageSwitcher({
  required TextDirection direction,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required GlobalKey<WorkspaceDraftEditorState> editorKey,
  required WorkspaceController controller,
  required EffectHost host,
  required VoidCallback? onEditMenuChanged,
  required KUi ui,
  required double width,
  required bool compact,
  Widget? listTopBanner,
}) => ListenableBuilder(
  listenable: controller.singleStageActiveListenable,
  builder: (context, _) {
    final stageActive = controller.draft != null || controller.showDetail;
    return stageActive
        ? _buildStageContainer(
            ui: ui,
            direction: direction,
            controller: controller,
            scaffoldKey: scaffoldKey,
            editorKey: editorKey,
            host: host,
            onEditMenuChanged: onEditMenuChanged,
            compact: compact,
            single: true,
          )
        : _buildListContainer(
            ui: ui,
            controller: controller,
            scaffoldKey: scaffoldKey,
            width: width,
            compact: compact,
            single: true,
            listTopBanner: listTopBanner,
          );
  },
);

Widget _buildScaffoldBody({
  required TextDirection direction,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required GlobalKey<WorkspaceDraftEditorState> editorKey,
  required WorkspaceController controller,
  required EffectHost host,
  required VaultSummary? target,
  required List<VaultSummary> recent,
  required List<AccessAction> accessActions,
  required ValueChanged<String>? onSelectVault,
  required VoidCallback? onOpenVaultSource,
  required VoidCallback? onCreateVault,
  required VoidCallback onLock,
  required VoidCallback? onSettings,
  required VoidCallback? onEditMenuChanged,
  Widget? listTopBanner,
  required KUi ui,
  required Widget paneDivider,
  required double width,
  required bool compact,
  required bool single,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    if (!compact) ...[
      _buildDesktopNavigation(
        scaffoldKey: scaffoldKey,
        controller: controller,
        target: target,
        recent: recent,
        accessActions: accessActions,
        onSelectVault: onSelectVault,
        onOpenVaultSource: onOpenVaultSource,
        onCreateVault: onCreateVault,
        onLock: onLock,
        onSettings: onSettings,
        width: width,
      ),
      paneDivider,
    ],
    if (single)
      Expanded(
        child: _buildSingleStageSwitcher(
          direction: direction,
          scaffoldKey: scaffoldKey,
          editorKey: editorKey,
          controller: controller,
          host: host,
          onEditMenuChanged: onEditMenuChanged,
          ui: ui,
          width: width,
          compact: compact,
          listTopBanner: listTopBanner,
        ),
      )
    else ...[
      SizedBox(
        width: KLayout.entryList,
        child: _buildListContainer(
          ui: ui,
          controller: controller,
          scaffoldKey: scaffoldKey,
          width: width,
          compact: compact,
          single: false,
          listTopBanner: listTopBanner,
        ),
      ),
      paneDivider,
      Expanded(
        child: _buildStageContainer(
          ui: ui,
          direction: direction,
          controller: controller,
          scaffoldKey: scaffoldKey,
          editorKey: editorKey,
          host: host,
          onEditMenuChanged: onEditMenuChanged,
          compact: compact,
          single: false,
        ),
      ),
    ],
  ],
);

Widget buildWorkspaceScaffold({
  required BuildContext context,
  required GlobalKey<ScaffoldState> scaffoldKey,
  required GlobalKey<WorkspaceDraftEditorState> editorKey,
  required WorkspaceController controller,
  required EffectHost host,
  required VaultSummary? target,
  List<VaultSummary> recent = const [],
  List<AccessAction> accessActions = const [],
  ValueChanged<String>? onSelectVault,
  VoidCallback? onOpenVaultSource,
  VoidCallback? onCreateVault,
  required VoidCallback onLock,
  required VoidCallback? onSettings,
  required VoidCallback? onEditMenuChanged,
  ValueChanged<bool>? onDrawerChanged,
  Widget? listTopBanner,
  required KUi ui,
  required double width,
  required bool compact,
  required bool single,
}) {
  final direction = Directionality.of(context);
  final paneDivider = VerticalDivider(
    width: KStroke.border,
    thickness: KStroke.border,
    color: ui.liquid ? ui.workspaceRim : ui.colors.outline,
  );
  final scaffoldBody = _buildScaffoldBody(
    direction: direction,
    scaffoldKey: scaffoldKey,
    editorKey: editorKey,
    controller: controller,
    host: host,
    target: target,
    recent: recent,
    accessActions: accessActions,
    onSelectVault: onSelectVault,
    onOpenVaultSource: onOpenVaultSource,
    onCreateVault: onCreateVault,
    onLock: onLock,
    onSettings: onSettings,
    onEditMenuChanged: onEditMenuChanged,
    listTopBanner: listTopBanner,
    ui: ui,
    paneDivider: paneDivider,
    width: width,
    compact: compact,
    single: single,
  );
  final drawer = compact
      ? _buildCompactDrawer(
          context: context,
          controller: controller,
          scaffoldKey: scaffoldKey,
          target: target,
          recent: recent,
          accessActions: accessActions,
          onSelectVault: onSelectVault,
          onOpenVaultSource: onOpenVaultSource,
          onCreateVault: onCreateVault,
          onLock: onLock,
          onSettings: onSettings,
          ui: ui,
          width: width,
        )
      : null;
  return ListenableBuilder(
    listenable: controller.singleStageActiveListenable,
    child: scaffoldBody,
    builder: (context, body) {
      final stageActive = controller.draft != null || controller.showDetail;
      return Scaffold(
        key: scaffoldKey,
        backgroundColor: ui.liquid ? Colors.transparent : ui.colors.surface,
        drawerScrimColor: ui.colors.scrim,
        drawerEnableOpenDragGesture: compact && !stageActive,
        drawerEdgeDragWidth: compact ? width : null,
        onDrawerChanged: (opened) {
          if (!opened) controller.dismissVaultInfo();
          onDrawerChanged?.call(opened);
        },
        drawer: drawer,
        body: body,
      );
    },
  );
}
