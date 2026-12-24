import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/pages/autofill_picker.dart';
import 'package:keeva/pages/autofill_settings.dart';
import 'package:keeva/pages/diagnostics_settings.dart';
import 'package:keeva/pages/web_passkey_create.dart';
import 'package:keeva/pages/web_totp_bind.dart';
import 'package:keeva/pages/workspace_controller.dart';
import 'package:keeva/pages/workspace_library_transfer_dialogs.dart';
import 'package:keeva/pages/workspace_models.dart';
import 'package:keeva/pages/workspace_structure_menus.dart';
import 'package:keeva/pages/workspace_totp_list.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/diagnostics.dart';
import 'package:keeva/src/rust/api/passkey.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/totp.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/api/workspace_structure.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/access_fixture.dart';

class _NoopPlatform extends PlatformChannel {
  const _NoopPlatform();
}

class _FakeAndroidFillBridge extends AndroidFillBridge {
  const _FakeAndroidFillBridge();

  @override
  Future<AndroidFillStatus?> getSystemFillStatus() async =>
      const AndroidFillStatus(
        autofillEnabled: false,
        chromeThirdPartyAutofill: ChromeThirdPartyAutofillStatus.unknown,
      );
}

class _F8Api extends AccessFixture {
  int autofillViewCalls = 0;
  int totpBatchCalls = 0;
  OpenErrorView? nextTotpError;
  Completer<bool>? diagToggleGate;
  CommandResultView Function(String)? onCancelBind;
  CommandResultView Function(String)? onCancelPasskey;
  Future<SystemAutofillQueryResultView> Function(SystemAutofillQueryView)?
  queryHandler;
  int beginDraftCalls = 0;
  int undoCalls = 0;
  bool throwOnStart = false;

  void reset() {
    autofillViewCalls = 0;
    totpBatchCalls = 0;
    nextTotpError = null;
    diagToggleGate = null;
    onCancelBind = null;
    onCancelPasskey = null;
    queryHandler = null;
    beginDraftCalls = 0;
    undoCalls = 0;
    throwOnStart = false;
    phase = AccessPhase.unlocked;
    recent = const [
      VaultSummary(
        sourceKind: VaultSourceKindView.local,
        id: 'vault-f8',
        displayName: 'Synthetic Vault',
        fileName: 'synthetic.kdbx',
        directory: '/synthetic',
        readOnly: false,
        canRevealInFileManager: true,
      ),
    ];
    target = recent.first;
  }

  @override
  AutofillView crateApiAutofillAutofillView() {
    autofillViewCalls++;
    return super.crateApiAutofillAutofillView();
  }

  @override
  List<EntryTotpCodeView> crateApiTotpWorkspaceReadTotpCodes({
    required String session,
    required List<String> ids,
  }) {
    totpBatchCalls++;
    if (nextTotpError case final error?) throw error;
    return [
      for (final id in ids)
        EntryTotpCodeView(
          id: id,
          code: TotpCodeView(
            digits: 6,
            period: 30,
            code: '123456',
            validUntilMs: DateTime(2030, 1, 1).millisecondsSinceEpoch,
          ),
        ),
    ];
  }

  @override
  Future<DiagnosticStatusView> crateApiDiagnosticsDiagnosticStatus() async =>
      const DiagnosticStatusView(
        enabled: false,
        hasLogs: false,
        clearing: false,
        exportInProgress: false,
        canExport: false,
        canClear: false,
      );

  @override
  Future<bool> crateApiDiagnosticsSetDiagnosticLoggingEnabled({
    required bool enabled,
  }) async => await (diagToggleGate?.future ?? Future.value(true));

  @override
  Future<SystemAutofillQueryResultView> crateApiAutofillSystemAutofillQuery({
    required SystemAutofillQueryView query,
    BigInt? nowMs,
  }) async {
    if (queryHandler case final handler?) return handler(query);
    return const SystemAutofillQueryResultView.candidates(
      targetLabel: 'Synthetic',
      showAppSearch: true,
      items: [],
    );
  }

  @override
  CommandResultView crateApiAutofillAutofillCancelWebTotpBind({
    required String bindId,
  }) => onCancelBind?.call(bindId) ?? changed;

  @override
  CommandResultView crateApiPasskeyAutofillCancelWebPasskeyCreate({
    required String sessionId,
  }) => onCancelPasskey?.call(sessionId) ?? changed;

  @override
  WorkspaceStartView crateApiWorkspaceWorkspaceStart({int? navigationDepth}) {
    if (throwOnStart) throw OpenErrorView.staleSession;
    return WorkspaceStartView(
      session: 'sess-f8',
      groups: const GroupNodeView(
        id: 'root',
        name: 'Root',
        children: [],
        entryCount: 1,
        removeMenu: RemoveMenuKindView.moveToRecycle,
      ),
      recycleGroups: const [],
      tags: const [],
      scope: const BrowseScopeView(kind: ScopeKindView.all),
      writeRestriction: null,
      totalEntries: 1,
      favoriteEntries: 0,
      totpEntries: 0,
    );
  }

  @override
  BrowsePageView crateApiWorkspaceWorkspaceBrowse({
    required String session,
    required BrowseScopeView scope,
    required String query,
    required BrowseOrderView order,
    required bool descending,
    String? selectedId,
  }) => const BrowsePageView(
    groups: [],
    entries: [],
    total: 0,
    selectedMatches: false,
    inRecycle: false,
    totalEntries: 0,
    favoriteEntries: 0,
    totpEntries: 0,
    showSections: false,
    removeMenu: RemoveMenuKindView.moveToRecycle,
  );

  @override
  StructureUndoStateView crateApiWorkspaceStructureWorkspaceStructureUndoState({
    required String session,
  }) => StructureUndoStateView(
    reference: BigInt.one,
    canUndo: false,
    canRedo: false,
  );

  @override
  DraftView crateApiWorkspaceDraftWorkspaceBeginDraft({
    required String session,
    String? entryId,
    String? groupId,
  }) {
    beginDraftCalls++;
    return DraftView(
      draftId: 'draft-1',
      revision: 'rev-1',
      entryId: entryId,
      groupId: groupId ?? 'root',
      glyph: EntryGlyphKindView.key,
      toneSlot: 0,
      orderedFields: const [],
      tags: const [],
      hasTotp: false,
      supportsTotp: true,
      attachments: const [],
      dirty: true,
      canUndo: false,
      canRedo: false,
      availableStandardFields: const [],
    );
  }

  @override
  DraftView? crateApiWorkspaceDraftWorkspaceResumeDraft({
    required String session,
  }) => null;

  @override
  SaveBlockKindView? crateApiWorkspaceSaveSaveBlockKind() => null;

  @override
  LibrarySettingsView crateApiWorkspaceSaveWorkspaceLibrarySettings({
    required String session,
  }) => const LibrarySettingsView(
    recycleEnabled: true,
    historyEnabled: true,
    historyMaxItems: 10,
  );

  @override
  Future<CommandResultView> crateApiWorkspaceSaveWorkspaceUndoStructure({
    required String session,
    required BigInt reference,
    required StructureUndoDirectionView direction,
  }) async {
    undoCalls++;
    return changed;
  }
}

WebTotpBindView _bindView() => const WebTotpBindView(
  bindId: 'bind-f8',
  requestId: 'req-f8',
  session: 'sess-f8',
  pageUrl: 'https://example.invalid',
  topOrigin: 'https://example.invalid',
  frameOrigin: 'https://example.invalid',
  crossSiteIframe: false,
  issuer: 'Example',
  account: 'demo@example.invalid',
  digits: 6,
  period: 30,
  currentCode: '123456',
  validUntilMs: null,
  prefillTitle: 'Example',
  prefillUsername: 'demo@example.invalid',
  prefillUrl: 'https://example.invalid',
  entries: [],
  phase: WebTotpBindPhaseView.pendingConfirm(),
  canSave: true,
);

WebPasskeyCreateView _passkeyView() => const WebPasskeyCreateView(
  sessionId: 'passkey-f8',
  requestId: 'req-f8',
  session: 'sess-f8',
  rpId: 'example.invalid',
  rpName: 'Example',
  originLabel: 'https://example.invalid',
  originVerifiedByBrowser: true,
  username: 'demo@example.invalid',
  userDisplayName: 'Demo',
  prefillTitle: 'Example',
  prefillUsername: 'demo@example.invalid',
  prefillUrl: 'https://example.invalid',
  candidates: [],
  phase: WebPasskeyCreatePhaseView.pendingConfirm(),
  canSave: true,
);

void main() {
  final api = _F8Api();
  RustLib.initMock(api: api);

  setUp(() => api.reset());

  testWidgets('presenters do 0 FFI reads on schedule when idle', (t) async {
    final host = EffectHost(const _NoopPlatform(), observeSystemEvents: false);
    addTearDown(host.dispose);
    BuildContext? captured;
    var bindReads = 0;
    var passkeyReads = 0;
    final bindPresenter = WebTotpBindPresenter(
      host: host,
      contextGetter: () => captured,
      canPresent: () => true,
      readBind: () {
        bindReads++;
        return null;
      },
    );
    final passkeyPresenter = WebPasskeyCreatePresenter(
      host: host,
      contextGetter: () => captured,
      canPresent: () => true,
      readCreate: () {
        passkeyReads++;
        return null;
      },
    );
    addTearDown(() {
      bindPresenter.dispose();
      passkeyPresenter.dispose();
    });

    await t.pumpWidget(
      MaterialApp(
        theme: keevaTheme(brightness: Brightness.light),
        home: Builder(
          builder: (ctx) {
            captured = ctx;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      bindPresenter.schedule();
      passkeyPresenter.schedule();
    }
    await t.pump();
    expect(bindReads, 0);
    expect(passkeyReads, 0);
  });

  testWidgets('AutofillSettings makes 0 autofillView FFI calls on Android', (
    t,
  ) async {
    final host = EffectHost(const _NoopPlatform(), observeSystemEvents: false);
    addTearDown(host.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: keevaTheme(
          brightness: Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: Scaffold(
          body: AutofillSettings(
            host: host,
            onBusyChanged: (_) {},
            androidBridge: const _FakeAndroidFillBridge(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await host.run(
      CommandResultView(
        stateSeq: BigInt.one,
        changed: true,
        domains: UiDomainView.values,
        events: const [],
      ),
    );
    await t.pumpAndSettle();
    expect(api.autofillViewCalls, 0);
  });

  testWidgets('WorkspaceTotpList stops 1Hz polling on terminal read error', (
    t,
  ) async {
    api.nextTotpError = OpenErrorView.staleSession;
    const entry = BrowseEntryView(
      id: 'totp-1',
      title: 'Example',
      username: 'alice',
      groupId: 'root',
      groupName: 'Root',
      favorite: false,
      safeNote: false,
      recycled: false,
      titleSection: 'E',
      glyph: EntryGlyphKindView.key,
      toneSlot: 0,
      removeMenu: RemoveMenuKindView.moveToRecycle,
    );
    final scroll = ScrollController();
    final search = TextEditingController();
    final focusNodes = List.generate(3, (_) => FocusNode());
    addTearDown(() {
      scroll.dispose();
      search.dispose();
      for (final node in focusNodes) {
        node.dispose();
      }
    });

    await t.pumpWidget(
      MaterialApp(
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: WorkspaceTotpList(
            model: WorkspaceListModel(
              session: 'sess-f8',
              scope: const BrowseScopeView(kind: ScopeKindView.totp),
              order: BrowseOrderView.title,
              descending: false,
              canWrite: true,
              canAscend: false,
              inRecycle: false,
              compact: false,
              single: false,
              rail: false,
              clock: () => DateTime(2026, 1, 1, 0, 0, 0, 500),
            ),
            controls: WorkspaceListControls(
              searchController: search,
              searchFocus: focusNodes[0],
              drawerFocus: focusNodes[1],
              newEntryFocus: focusNodes[2],
              scrollController: scroll,
              savedEntryKey: GlobalKey(),
            ),
            actions: WorkspaceListActions(
              onOpenDrawer: () {},
              onToggleRail: () {},
              onBack: () {},
              onQueryChanged: (_) {},
              onClearQuery: () {},
              onSortChanged: (_) {},
              onSelectEntry: (_) {},
              onNavigateScope: (_, {drill = false}) {},
              onBeginNewEntry: () {},
              onOpenStructure: (_) {},
              onSubmitUndo: (_, _) {},
              onRetry: () {},
            ),
            entries: const [entry],
            query: '',
            padding: EdgeInsets.zero,
          ),
        ),
      ),
    );
    await t.pump();
    expect(find.byKey(const Key('workspace-totp-read-error')), findsOneWidget);
    expect(api.totpBatchCalls, 1);

    await t.pump(const Duration(seconds: 4));
    expect(api.totpBatchCalls, 1);

    api.nextTotpError = null;
    await t.tap(find.text('重试'));
    await t.pump();
    expect(api.totpBatchCalls, 2);
    expect(find.byKey(const Key('workspace-totp-read-error')), findsNothing);
  });

  testWidgets(
    'DiagnosticsSettings disposes while busy without locked-tree setState',
    (t) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      final gate = Completer<bool>();
      api.diagToggleGate = gate;
      final busyEvents = <bool>[];
      await t.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light),
          home: Scaffold(
            body: DiagnosticsSettings(
              host: host,
              onBusyChanged: busyEvents.add,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('diagnostics-enabled')));
      await t.pump();
      expect(busyEvents, [true]);

      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
      await t.pump();
      expect(busyEvents, [true, false]);

      gate.complete(true);
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('AutofillFlowPage ignores slow stale search response', (t) async {
    final host = EffectHost(const _NoopPlatform(), observeSystemEvents: false);
    addTearDown(host.dispose);
    final slow = Completer<SystemAutofillQueryResultView>();
    final fast = Completer<SystemAutofillQueryResultView>();
    api.queryHandler = (query) {
      if (query.search == 'old') return slow.future;
      if (query.search == 'new') return fast.future;
      return Future.value(
        const SystemAutofillQueryResultView.candidates(
          targetLabel: 'Synthetic',
          showAppSearch: true,
          items: [],
        ),
      );
    };

    await t.pumpWidget(
      MaterialApp(
        theme: keevaTheme(
          brightness: Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: AutofillFlowPage(
          host: host,
          bridge: const _FakeAndroidFillBridge(),
          request: const PendingSystemFillRequest(
            mode: 'credential_auth',
            appId: 'com.example.app',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();

    final searchField = find.byType(EditableText);
    await t.enterText(searchField, 'old');
    await t.pump(const Duration(milliseconds: 250));

    await t.enterText(searchField, 'new');
    await t.pump(const Duration(milliseconds: 250));

    fast.complete(
      const SystemAutofillQueryResultView.candidates(
        targetLabel: 'Synthetic',
        showAppSearch: true,
        items: [
          SystemAutofillCandidateView(
            entryToken: 'tok-new',
            title: 'Fresh Entry',
            username: 'fresh@example.invalid',
            primaryDisplay: 'Fresh Entry',
            hasTotp: false,
            matchLevel: SystemAutofillMatchLevelView.host,
            requiresConfirmation: false,
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Fresh Entry'), findsOneWidget);

    slow.complete(
      const SystemAutofillQueryResultView.candidates(
        targetLabel: 'Synthetic',
        showAppSearch: true,
        items: [
          SystemAutofillCandidateView(
            entryToken: 'tok-old',
            title: 'Stale Entry',
            username: 'stale@example.invalid',
            primaryDisplay: 'Stale Entry',
            hasTotp: false,
            matchLevel: SystemAutofillMatchLevelView.host,
            requiresConfirmation: false,
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Fresh Entry'), findsOneWidget);
    expect(find.text('Stale Entry'), findsNothing);
  });

  testWidgets('CsvExportConfirmationDialog prevents double submit', (t) async {
    final gate = Completer<CommandResultView?>();
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: keevaTheme(brightness: Brightness.light),
        home: Scaffold(
          body: CsvExportConfirmationDialog(
            onSubmitPassword: (_, _) {
              calls++;
              return gate.future;
            },
            onClose: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('transfer-export-csv-confirm')));
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(calls, 1);

    gate.complete(null);
    await t.pumpAndSettle();
  });

  test('WorkspaceController re-checks state after leaveDraft await', () async {
    final host = EffectHost(const _NoopPlatform(), observeSystemEvents: false);
    addTearDown(host.dispose);
    final leaveGate = Completer<bool>();
    final controller = WorkspaceController(
      host: host,
      onConfirmLeaveDraft: () => leaveGate.future,
    )..initialize();
    addTearDown(controller.dispose);

    await controller.beginDraft();
    expect(controller.draft, isNotNull);
    final beforeBegin = api.beginDraftCalls;

    final pendingUndo = controller.submitUndo(
      BigInt.one,
      StructureUndoDirectionView.undo,
    );
    final pendingStructure = controller.openStructure(
      StructureRequest.entry(StructureIntentKindView.remove, 'e1'),
    );
    final pendingTotp = controller.beginTotpAdd();
    final pendingTags = controller.openTagSheet();
    final pendingGen = controller.openGenerator();
    final pendingDraft = controller.beginDraft(entryId: 'e2');

    // Simulate session becoming unavailable while leaveDraft confirmation is open.
    api.throwOnStart = true;
    controller.refreshSnapshot();
    leaveGate.complete(true);
    await Future.wait([
      pendingUndo,
      pendingStructure,
      pendingTotp,
      pendingTags,
      pendingGen,
      pendingDraft,
    ]);
    // Because leaveDraft returns false when draft is still set, and even if
    // cleared, re-checking guards prevents NPE/stale mutations/stacking.
    expect(api.undoCalls, 0);
    expect(controller.hasPanel, isFalse);
    expect(api.beginDraftCalls, beforeBegin);
  });

  testWidgets(
    'WebTotpBindDialog keeps dialog and inline error when leave fails',
    (t) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      var closed = false;
      api.onCancelBind = (_) => CommandResultView(
        stateSeq: BigInt.one,
        changed: false,
        domains: const [],
        events: const [
          EventView.save(
            event: SaveEventView.failed(issue: DraftSaveIssueView.busy),
          ),
        ],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light),
          home: Scaffold(
            body: WebTotpBindDialog(
              initial: _bindView(),
              host: host,
              readBind: _bindView,
              onClose: () => closed = true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('workspace-web-totp-cancel')));
      await t.pumpAndSettle();
      expect(closed, isFalse);
      expect(
        find.byKey(const Key('workspace-web-totp-inline-error')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'WebPasskeyCreateDialog keeps dialog and inline error when leave fails',
    (t) async {
      final host = EffectHost(
        const _NoopPlatform(),
        observeSystemEvents: false,
      );
      addTearDown(host.dispose);
      var closed = false;
      api.onCancelPasskey = (_) => throw PasskeySessionErrorView.expired;
      await t.pumpWidget(
        MaterialApp(
          theme: keevaTheme(brightness: Brightness.light),
          home: Scaffold(
            body: WebPasskeyCreateDialog(
              initial: _passkeyView(),
              host: host,
              readCreate: _passkeyView,
              onClose: () => closed = true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('autofill-cancel')));
      await t.pumpAndSettle();
      expect(closed, isFalse);
      expect(find.byKey(const Key('web-passkey-inline-error')), findsOneWidget);
    },
  );
}
