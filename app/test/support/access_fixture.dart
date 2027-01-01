import 'dart:async';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64, PlatformInt64Util;
// Synthetic view and replies for page tests. Rust flow tests own file and KDBX behavior.
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/backup.dart';
import 'package:keeva/src/rust/api/autofill.dart';
import 'package:keeva/src/rust/api/close.dart';
import 'package:keeva/src/rust/api/diagnostics.dart';
import 'package:keeva/src/rust/api/menu.dart';
import 'package:keeva/src/rust/api/migration.dart';
import 'package:keeva/src/rust/api/passkey.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/session.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/api/update.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/api/workspace_transfer.dart';
import 'package:keeva/src/rust/frb_generated.dart';

import 'ui_push_fixture.dart';
import 'workspace_fixture.dart';

class AccessFixture with WorkspaceFixtureResponses implements RustLibApi {
  bool autoCheckUpdates = true;
  UpdateStateView updateState = UpdateStateView(
    currentVersion: '1.1.1',
    currentBuild: BigInt.from(4),
    phase: UpdatePhaseView.idle,
    downloadedBytes: BigInt.zero,
    totalBytes: BigInt.zero,
    showBanner: false,
  );

  @override
  UpdateStateView crateApiUpdateUpdateState() => updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCheck({
    required bool manual,
  }) async => updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateDownload() async => updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateCancelDownload() async =>
      updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateInstall() async => updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateRemindLater() async =>
      updateState;

  @override
  Future<UpdateStateView> crateApiUpdateUpdateSkipVersion() async =>
      updateState;

  @override
  Future<bool> crateApiUpdateSetAutoCheckUpdates({
    required bool enabled,
  }) async {
    autoCheckUpdates = enabled;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiUpdateOpenAboutLink({
    required AboutLinkView link,
  }) async => true;

  @override
  AutofillView crateApiAutofillAutofillView() => const AutofillView(
    enabled: false,
    listening: false,
    busy: false,
    clientIds: [],
  );

  @override
  final uiHub = FakeUiPushHub();

  @override
  Stream<UiPushFrameView> crateApiUiAttachUi({required String windowId}) =>
      uiHub.attach(windowId);

  @override
  void crateApiUiDetachUi({required String windowId}) => uiHub.detach(windowId);

  @override
  Future<void> crateApiAutofillAutofillSetEnabled({
    required bool enabled,
  }) async {
    uiHub.bump(autofill: true);
  }

  @override
  Future<void> crateApiAutofillAutofillRegisterBrowserHost() async {
    uiHub.bump(autofill: true);
  }

  @override
  Future<void> crateApiAutofillAutofillUnregisterBrowserHost() async {
    uiHub.bump(autofill: true);
  }

  @override
  Future<void> crateApiAutofillAutofillRevokeClient({
    required String id,
  }) async {
    uiHub.bump(autofill: true);
  }

  AutoTypeSettingsView autoTypeSettings = const AutoTypeSettingsView(
    enabled: false,
    alwaysConfirm: true,
    capability: AutoTypeCapabilityView.ready,
  );
  AutoTypeView? autoTypeSession;
  final autoTypeCancels = <String>[];
  final autoTypeDismisses = <String>[];
  final autoTypeConfirms =
      <({String sessionId, String entryId, bool rememberWindow})>[];
  int autoTypeAccessibilityOpenCalls = 0;
  bool autoTypeAccessibilityOpenResult = true;

  @override
  AutoTypeSettingsView crateApiAutofillAutotypeSettingsView() =>
      autoTypeSettings;

  @override
  Future<AutoTypeSettingsView> crateApiAutofillAutotypeSaveSettings({
    required bool enabled,
    AutoTypeHotkeyView? hotkey,
    required bool alwaysConfirm,
  }) async {
    autoTypeSettings = AutoTypeSettingsView(
      enabled: enabled && hotkey != null,
      hotkey: hotkey,
      alwaysConfirm: alwaysConfirm,
      capability: autoTypeSettings.capability,
    );
    uiHub.bump(autofill: true);
    return autoTypeSettings;
  }

  @override
  Future<AutoTypeCapabilityView>
  crateApiAutofillAutotypeRefreshCapability() async {
    uiHub.bump(autofill: true);
    return autoTypeSettings.capability;
  }

  @override
  Future<bool> crateApiAutofillAutotypeOpenAccessibilitySettings() async {
    autoTypeAccessibilityOpenCalls++;
    return autoTypeAccessibilityOpenResult;
  }

  @override
  AutoTypeView? crateApiAutofillAutotypeView({String? search}) =>
      autoTypeSession;

  @override
  Future<void> crateApiAutofillAutotypeConfirm({
    required String sessionId,
    required String entryId,
    required bool rememberWindow,
  }) async {
    autoTypeConfirms.add((
      sessionId: sessionId,
      entryId: entryId,
      rememberWindow: rememberWindow,
    ));
    autoTypeSession = null;
    uiHub.bump(autofill: true);
  }

  @override
  void crateApiAutofillAutotypeCancel({required String sessionId}) {
    autoTypeCancels.add(sessionId);
    autoTypeSession = null;
    uiHub.bump(autofill: true);
  }

  @override
  void crateApiAutofillAutotypeDismiss({required String sessionId}) {
    autoTypeDismisses.add(sessionId);
    autoTypeSession = null;
    uiHub.bump(autofill: true);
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
  }) async => true;

  @override
  Future<void> crateApiDiagnosticsClearDiagnosticLogs() async {}

  @override
  Future<void> crateApiDiagnosticsExportDiagnosticLogs() async {}

  @override
  WebPasskeyCreateView? crateApiPasskeyAutofillWebPasskeyCreateView() => null;

  // Web TOTP bind: tests supply the Rust projection. Phase, gate and match
  // rules stay in Rust. The mock only records the submitted intents.
  WebTotpBindView? webTotpBind;
  final webTotpConfirmations = <WebTotpBindConfirmInput>[];
  final webTotpCancels = <String>[];
  final webTotpDismisses = <String>[];
  final webTotpReadbackRetries = <({String session, String bindId})>[];
  WebTotpBindOutcomeView Function(WebTotpBindConfirmInput)? webTotpConfirm;
  WebTotpBindOutcomeView Function(String session, String bindId)?
  webTotpReadbackRetry;
  bool? canSaveWebTotpBindOverride;
  bool Function(WebTotpBindConfirmInput input)? onCanSaveWebTotpBind;

  void resetWebTotp() {
    webTotpBind = null;
    webTotpConfirmations.clear();
    webTotpCancels.clear();
    webTotpDismisses.clear();
    webTotpReadbackRetries.clear();
    webTotpConfirm = null;
    webTotpReadbackRetry = null;
    canSaveWebTotpBindOverride = null;
    onCanSaveWebTotpBind = null;
  }

  @override
  WebTotpBindView? crateApiAutofillAutofillWebTotpBindView() => webTotpBind;

  @override
  bool crateApiAutofillAutofillCanSaveWebTotpBind({
    required WebTotpBindConfirmInput input,
  }) =>
      onCanSaveWebTotpBind?.call(input) ??
      canSaveWebTotpBindOverride ??
      (webTotpBind?.canSave ?? false);

  @override
  Future<WebTotpBindOutcomeView> crateApiAutofillAutofillConfirmWebTotpBind({
    required WebTotpBindConfirmInput input,
  }) async {
    webTotpConfirmations.add(input);
    final res =
        webTotpConfirm?.call(input) ?? const WebTotpBindOutcomeView.unchanged();
    uiHub.bump(autofill: true);
    if (res is WebTotpBindOutcomeView_Saved) {
      uiHub.emitNotice(const GlobalNoticeView.vaultEntriesUpdated());
    }
    return res;
  }

  @override
  void crateApiAutofillAutofillCancelWebTotpBind({required String bindId}) {
    webTotpCancels.add(bindId);
    uiHub.bump(autofill: true);
  }

  @override
  void crateApiAutofillAutofillDismissWebTotpBind({required String bindId}) {
    webTotpDismisses.add(bindId);
    uiHub.bump(autofill: true);
  }

  @override
  Future<WebTotpBindOutcomeView>
  crateApiWorkspaceSaveWorkspaceRetryWebTotpReadback({
    required String session,
    required String bindId,
  }) async {
    webTotpReadbackRetries.add((session: session, bindId: bindId));
    final res =
        webTotpReadbackRetry?.call(session, bindId) ??
        const WebTotpBindOutcomeView.unchanged();
    uiHub.bump(workspace: true, autofill: true);
    if (res is WebTotpBindOutcomeView_Saved) {
      uiHub.emitNotice(const GlobalNoticeView.vaultEntriesUpdated());
    }
    return res;
  }

  CredentialSaveView? credentialSave;

  @override
  CredentialSaveView? crateApiAutofillCredentialSaveView({String? saveId}) =>
      credentialSave;

  @override
  bool crateApiAutofillCanSaveCredential({
    required CredentialSaveConfirmInput input,
  }) => credentialSave?.canSave ?? false;

  @override
  Future<CredentialSaveOutcomeView> crateApiAutofillConfirmCredentialSave({
    required CredentialSaveConfirmInput input,
  }) async {
    uiHub.bump(autofill: true);
    return const CredentialSaveOutcomeView.unchanged();
  }

  @override
  void crateApiAutofillCancelCredentialSave({required String saveId}) {
    uiHub.bump(autofill: true);
  }

  @override
  void crateApiAutofillDismissCredentialSave({required String saveId}) {
    uiHub.bump(autofill: true);
  }

  @override
  Future<CredentialSaveOutcomeView>
  crateApiAutofillRetryCredentialSaveReadback({
    required String session,
    required String saveId,
  }) async {
    uiHub.bump(workspace: true, autofill: true);
    return const CredentialSaveOutcomeView.unchanged();
  }

  // Tests supply the Rust projection and resolution independently. Keep all
  // command policy, history selection and stale-reference checks in Rust.
  List<BoundMenuItemView> menuItems = const [];
  final menuContexts = <MenuContextView>[];
  final menuExecutions = <({String reference, MenuContextView context})>[];
  final menuResults = <String, MenuResultView Function()>{};

  void resetMenu() {
    menuItems = const [];
    menuContexts.clear();
    menuExecutions.clear();
    menuResults.clear();
  }

  @override
  MenuSnapshotView crateApiMenuMenuSnapshot({
    required MenuContextView context,
  }) {
    menuContexts.add(context);
    return MenuSnapshotView(items: menuItems);
  }

  @override
  MenuResultView crateApiMenuMenuExecute({
    required String reference,
    required MenuContextView context,
  }) {
    menuExecutions.add((reference: reference, context: context));
    return menuResults[reference]?.call() ?? const MenuResultView();
  }

  List<VaultSummary> recent = const [];
  VaultSummary? target;
  AccessPhase phase = AccessPhase.welcome;
  BiometricMethod? biometric = BiometricMethod.touchId;
  AccessIssue? issue;
  final intents = <AccessIntent>[];
  final accessTimes = <BigInt>[];
  final drops = <String>[];
  final created = <(String, String)>[];
  final createRequests = <({String name, bool generateKeyFile})>[];
  final createDestinations = <CreateDestinationView>[];
  FutureOr<CreateVaultOutcomeView> Function(
    String name,
    CreateDestinationView destination,
  )?
  localCreateReply;
  FutureOr<CreateVaultOutcomeView> Function(
    String name,
    CreateDestinationView destination,
  )?
  remoteCreateReply;
  FutureOr<ClipboardCopyOutcomeView> Function()? copyDropboxRedirectReply;
  final copiedDropboxRedirects = <OAuthRedirectKindView>[];
  final copiedOnedriveRedirects = <OAuthRedirectKindView>[];
  CreateValidationErrorView? nextCreateValidationError;
  SaveBlockKindView? saveBlock;
  final reloaded = <String>[];

  bool hang = false;
  bool quick = false;
  bool paused = false;
  OpenErrorView? unlockError = OpenErrorView.wrongPassword;
  ColorStyleView settingsStyle = ColorStyleView.ocean;
  AppearanceModeView settingsMode = AppearanceModeView.system;
  AppLanguageView settingsLanguage = AppLanguageView.system;
  SurfaceMaterialView settingsMaterial = SurfaceMaterialView.liquid;
  IconPackView settingsPack = IconPackView.mingcute;
  UnlockLandingView settingsUnlockLanding = UnlockLandingView.all;
  bool dropboxEnabled = false;
  bool hasBuiltinDropboxAppKey = false;
  String customDropboxAppKey = '';
  bool canChangeDropboxAppKey = true;
  bool onedriveEnabled = false;
  bool hasBuiltinOnedriveClientId = false;
  String customOnedriveClientId = '';
  bool canChangeOnedriveClientId = true;
  List<AccessIntentKind> recovery = [AccessIntentKind.retry];
  int _serial = 0;

  List<String> submitted(AccessIntentKind kind) => [
    for (final i in intents)
      if (i.kind == kind) i.id!,
  ];

  set startup(String? id) {
    target = recent.where((v) => v.id == id).firstOrNull;
    phase = target == null ? AccessPhase.welcome : AccessPhase.locked;
    issue = null;
    paused = false;
  }

  // A bridge projection, not a second implementation of the strength estimator.
  int strengthScore = 2;

  @override
  StrengthView crateApiVaultPasswordStrength({required String password}) =>
      StrengthView(score: strengthScore, guessesLog10: 0);

  AccessRecoveryView? _buildRecoveryView(VaultSummary vault, bool interactive) {
    final reason = vault.unavailableReason;
    if (reason == null) return null;
    RecoveryActionKindView? mapKind(AccessIntentKind kind) => switch (kind) {
      AccessIntentKind.retry => const RecoveryActionKindView.retry(),
      AccessIntentKind.reauthorize => switch (vault.sourceKind) {
        VaultSourceKindView.local =>
          const RecoveryActionKindView.pickOriginalFile(),
        VaultSourceKindView.dropbox =>
          const RecoveryActionKindView.reauthorizeDropbox(),
        VaultSourceKindView.oneDrive =>
          const RecoveryActionKindView.reauthorizeOneDrive(),
        VaultSourceKindView.webDav => RecoveryActionKindView.reauthorizeWebDav(
          connectionId: vault.connectionId ?? '',
        ),
      },
      AccessIntentKind.openOfflineCache =>
        const RecoveryActionKindView.openOfflineCache(),
      AccessIntentKind.openFile => const RecoveryActionKindView.chooseAnother(),
      _ => null,
    };
    final includeChooseAnother =
        !(vault.sourceKind == VaultSourceKindView.local &&
            reason == UnavailableReasonView.permissionDenied) &&
        !recovery.contains(AccessIntentKind.openFile);
    final kinds = <(AccessIntentKind, RecoveryActionKindView)>[
      for (final kind in recovery)
        if (mapKind(kind) case final mapped?) (kind, mapped),
      if (includeChooseAnother)
        (
          AccessIntentKind.openFile,
          const RecoveryActionKindView.chooseAnother(),
        ),
    ];
    return AccessRecoveryView(
      reason: reason,
      actions: [
        for (var i = 0; i < kinds.length; i++)
          RecoveryActionView(
            kind: kinds[i].$2,
            id: kinds[i].$1 == AccessIntentKind.openFile ? null : vault.id,
            enabled: interactive,
            isPrimary: i == 0,
          ),
      ],
    );
  }

  bool autoQuickUnlockReady = false;
  final visibilityReports = <(WindowVisibilityView, bool)>[];
  int autoQuickUnlockInputReports = 0;
  int autoQuickUnlockAutofillArms = 0;
  final autoQuickUnlockTries = <UnlockPresentationView>[];
  void Function(WindowVisibilityView visibility, bool pageUnobstructed)?
  onReportWindowVisibility;
  void Function()? onReportAutoQuickUnlockInput;
  void Function()? onArmAutoQuickUnlockForAutofill;
  FutureOr<void> Function(UnlockPresentationView presentation)?
  onTryAutoQuickUnlock;

  @override
  void crateApiAccessReportWindowVisibility({
    required WindowVisibilityView visibility,
    required bool pageUnobstructed,
  }) {
    visibilityReports.add((visibility, pageUnobstructed));
    onReportWindowVisibility?.call(visibility, pageUnobstructed);
  }

  @override
  void crateApiAccessReportAutoQuickUnlockInput() {
    autoQuickUnlockInputReports++;
    onReportAutoQuickUnlockInput?.call();
  }

  @override
  void crateApiAccessArmAutoQuickUnlockForAutofill() {
    autoQuickUnlockAutofillArms++;
    onArmAutoQuickUnlockForAutofill?.call();
  }

  @override
  Future<void> crateApiAccessTryAutoQuickUnlock({
    required UnlockPresentationView presentation,
  }) async {
    autoQuickUnlockTries.add(presentation);
    await onTryAutoQuickUnlock?.call(presentation);
  }

  @override
  AccessView crateApiAccessAccessView() {
    final vault = target;
    final unavailable = vault?.unavailableReason != null;
    final interactive =
        phase == AccessPhase.locked || phase == AccessPhase.welcome;
    return AccessView(
      phase: phase,
      target: vault,
      recent: recent,
      recovery: vault != null && unavailable
          ? _buildRecoveryView(vault, interactive)
          : null,
      issue: issue,
      biometric: biometric,
      autoQuickUnlockReady: autoQuickUnlockReady,
      actions: [
        AccessAction(
          kind: AccessIntentKind.openFile,
          enabled: interactive || phase == AccessPhase.unlocked,
        ),
        for (final row in recent)
          for (final kind in [
            AccessIntentKind.selectRecent,
            AccessIntentKind.revealRecent,
            AccessIntentKind.forgetRecent,
          ])
            AccessAction(kind: kind, id: row.id, enabled: interactive),
        if (vault != null) ...[
          AccessAction(
            kind: AccessIntentKind.unlockWithPassword,
            id: vault.id,
            enabled: interactive && !unavailable,
          ),
          if (quick)
            AccessAction(
              kind: AccessIntentKind.quickUnlock,
              id: vault.id,
              enabled: interactive && !unavailable && !paused,
            ),
          AccessAction(
            kind: AccessIntentKind.chooseKeyFile,
            id: vault.id,
            enabled: interactive && !unavailable,
          ),
          if (vault.keyFileName != null)
            AccessAction(
              kind: AccessIntentKind.clearKeyFile,
              id: vault.id,
              enabled: interactive,
            ),
          if (unavailable)
            for (final kind in recovery)
              AccessAction(kind: kind, id: vault.id, enabled: interactive),
        ],
      ],
    );
  }

  void fail(
    AccessIssueKind kind, {
    OpenErrorView? error,
    QuickUnlockErrorView? quickError,
  }) {
    issue = AccessIssue(
      kind: kind,
      id: target?.id,
      serial: BigInt.from(++_serial),
      openError: error,
      quickError: quickError,
    );
  }

  @override
  Future<RemoteSubmitOutcomeView> crateApiAccessSubmitAccessAt({
    required AccessIntent intent,
    BigInt? nowMs,
  }) async {
    if (nowMs != null) accessTimes.add(nowMs);
    // Record the target and kind only. An assertion failure must not print credentials.
    intents.add(AccessIntent(kind: intent.kind, id: intent.id));
    switch (intent.kind) {
      case AccessIntentKind.quickUnlock:
        phase = AccessPhase.unlocking;
      case AccessIntentKind.selectRecent:
        startup = intent.id;
      case AccessIntentKind.forgetRecent:
        recent = recent.where((v) => v.id != intent.id).toList();
        if (target?.id == intent.id) startup = recent.firstOrNull?.id;
      case AccessIntentKind.unlockWithPassword:
        if (hang) {
          phase = AccessPhase.unlocking;
        } else if (intent.secret?.isEmpty ?? true) {
          fail(AccessIssueKind.password, error: OpenErrorView.emptyPassword);
        } else if (unlockError == OpenErrorView.notFound ||
            unlockError == OpenErrorView.permissionDenied) {
          fail(AccessIssueKind.unavailable, error: unlockError);
        } else if (unlockError != null) {
          fail(AccessIssueKind.password, error: unlockError);
        }
      case AccessIntentKind.openFile:
        fail(AccessIssueKind.open, error: OpenErrorView.permissionDenied);
      default:
        break;
    }
    uiHub.bump(access: true);
    return const RemoteSubmitOutcomeView(
      navigation: RemoteSubmitNavigationView.unchanged(),
      clearCredentials: false,
      connectionsChanged: false,
      needsAccessRefresh: false,
      cancelled: false,
      remoteBrowseChanged: false,
    );
  }

  @override
  Future<FileDropOutcomeView> crateApiAccessFileDropped({
    required String handle,
    DropContextView? context,
  }) async {
    drops.add(handle);
    return const FileDropOutcomeView.handled();
  }

  @override
  Future<QuickUnlockOutcomeView> crateApiAccessSetQuickUnlock({
    required String id,
    required bool enabled,
    BigInt? nowMs,
  }) async {
    quick = enabled;
    uiHub.bump(access: true);
    return enabled
        ? const QuickUnlockOutcomeView.enabled()
        : const QuickUnlockOutcomeView.disabled();
  }

  @override
  SettingsProjectionView crateApiVaultSettingsProjection() {
    final custom = customDropboxAppKey.trim();
    final enabled =
        dropboxEnabled || hasBuiltinDropboxAppKey || custom.isNotEmpty;
    return SettingsProjectionView(
      colorStyle: settingsStyle,
      appearanceMode: settingsMode,
      appLanguage: settingsLanguage,
      surfaceMaterial: settingsMaterial,
      iconPack: settingsPack,
      unlockLanding: settingsUnlockLanding,
      idleTimeout: IdleTimeoutView.fiveMinutes,
      lockOnScreenSleep: true,
      clipboardTimeout: ClipboardTimeoutView.thirtySeconds,
      diagnosticLoggingEnabled: false,
      autoCheckUpdates: autoCheckUpdates,
      dropboxEnabled: enabled,
      hasBuiltinDropboxAppKey: hasBuiltinDropboxAppKey,
      customDropboxAppKey: custom.isEmpty ? null : custom,
      canChangeDropboxAppKey: canChangeDropboxAppKey,
      dropboxAppKeyBlockReason: canChangeDropboxAppKey
          ? null
          : OAuthClientIdBlockReasonView.activeVault,
      canResetDropboxAppKey: canChangeDropboxAppKey && custom.isNotEmpty,
      onedriveEnabled:
          onedriveEnabled ||
          hasBuiltinOnedriveClientId ||
          customOnedriveClientId.trim().isNotEmpty,
      hasBuiltinOnedriveClientId: hasBuiltinOnedriveClientId,
      customOnedriveClientId: customOnedriveClientId.trim().isEmpty
          ? null
          : customOnedriveClientId.trim(),
      canChangeOnedriveClientId: canChangeOnedriveClientId,
      onedriveClientIdBlockReason: canChangeOnedriveClientId
          ? null
          : OAuthClientIdBlockReasonView.activeVault,
      canResetOnedriveClientId:
          canChangeOnedriveClientId && customOnedriveClientId.trim().isNotEmpty,
      quickUnlockConfigured: quick,
      canToggleQuickUnlock:
          !paused &&
          (quick || (phase == AccessPhase.unlocked && biometric != null)),
    );
  }

  @override
  Future<void> crateApiVaultSetCustomOauthClientId({
    required OAuthProviderKindView provider,
    String? clientId,
  }) async {
    final trimmed = clientId?.trim() ?? '';
    if (provider == OAuthProviderKindView.dropbox) {
      customDropboxAppKey = trimmed;
      dropboxEnabled =
          hasBuiltinDropboxAppKey || customDropboxAppKey.isNotEmpty;
    } else {
      customOnedriveClientId = trimmed;
      onedriveEnabled =
          hasBuiltinOnedriveClientId || customOnedriveClientId.isNotEmpty;
    }
    uiHub.bump(settings: true, access: true);
  }

  @override
  Future<bool> crateApiVaultSetColorStyle({
    required ColorStyleView style,
  }) async {
    settingsStyle = style;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetAppearanceMode({
    required AppearanceModeView mode,
  }) async {
    settingsMode = mode;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetAppLanguage({
    required AppLanguageView language,
  }) async {
    settingsLanguage = language;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetSurfaceMaterial({
    required SurfaceMaterialView material,
  }) async {
    settingsMaterial = material;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetIconPack({required IconPackView pack}) async {
    settingsPack = pack;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetUnlockLanding({
    required UnlockLandingView landing,
  }) async {
    settingsUnlockLanding = landing;
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetIdleTimeout({
    required IdleTimeoutView timeout,
  }) async {
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetLockOnScreenSleep({
    required bool enabled,
  }) async {
    uiHub.bump(settings: true);
    return true;
  }

  @override
  Future<bool> crateApiVaultSetClipboardTimeout({
    required ClipboardTimeoutView timeout,
  }) async {
    uiHub.bump(settings: true);
    return true;
  }

  @override
  bool crateApiRemoteIsLanHttpWebdavUrl({required String url}) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.host.isEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    return host == 'localhost' ||
        host.startsWith('127.') ||
        host.startsWith('10.') ||
        host.startsWith('192.168.') ||
        host.startsWith('100.64.') ||
        host == '::1' ||
        host.startsWith('fd00:');
  }

  List<ConnectionSummaryView> stubConnections = const [];
  RemoteBrowseView? stubRemoteBrowse;

  @override
  List<ConnectionSummaryView> crateApiRemoteListConnections() =>
      stubConnections;

  @override
  RemoteBrowseView? crateApiRemoteRemoteBrowse() => stubRemoteBrowse;

  @override
  Future<RemoteSubmitOutcomeView> crateApiRemoteBrowseRemoteFolder({
    required String connectionId,
    required String folderPath,
  }) async {
    stubRemoteBrowse = RemoteBrowseView(
      connectionId: connectionId,
      folderPath: folderPath,
      displayPath: folderPath,
      breadcrumbs: const [RemoteBreadcrumbView(label: 'Synthetic', path: '/')],
      entries: const [],
    );
    uiHub.bump(access: true);
    return const RemoteSubmitOutcomeView(
      navigation: RemoteSubmitNavigationView.unchanged(),
      clearCredentials: false,
      connectionsChanged: false,
      needsAccessRefresh: false,
      cancelled: false,
      remoteBrowseChanged: true,
    );
  }

  @override
  Future<void> crateApiSessionLock() async {
    phase = AccessPhase.locked;
    uiHub.bump(access: true, workspace: true, autofill: true);
    uiHub.emitNotice(
      const GlobalNoticeView.locked(reason: LockReasonView.manual),
    );
  }

  @override
  void crateApiSessionLockForSwitch() {
    if (phase == AccessPhase.unlocked) {
      phase = AccessPhase.locked;
      uiHub.bump(access: true, workspace: true, autofill: true);
      uiHub.emitNotice(
        const GlobalNoticeView.locked(reason: LockReasonView.switched),
      );
    }
  }

  final activityTimes = <BigInt?>[];

  @override
  void crateApiSessionReportActivity({BigInt? nowMs}) {
    activityTimes.add(nowMs);
  }

  final activeCloseRequests = <String>{};

  @override
  bool crateApiCloseCloseRequestActive({required String requestId}) =>
      activeCloseRequests.contains(requestId);

  @override
  CloseReplyView crateApiCloseRequestClose({
    required String requestId,
    required CloseScopeView scope,
    bool? unsubmitted,
  }) {
    if (unsubmitted == true) {
      activeCloseRequests.add(requestId);
      return const CloseReplyView.confirm(canSave: false);
    }
    activeCloseRequests.remove(requestId);
    return const CloseReplyView.allow();
  }

  @override
  CloseReplyView crateApiCloseDecideClose({
    required String requestId,
    required CloseDecisionView decision,
  }) {
    activeCloseRequests.remove(requestId);
    return switch (decision) {
      CloseDecisionView.continueEditing => const CloseReplyView.cancel(),
      CloseDecisionView.discard ||
      CloseDecisionView.save => const CloseReplyView.allow(),
    };
  }

  @override
  LibrarySettingsView crateApiWorkspaceSaveWorkspaceLibrarySettings({
    required String session,
  }) => LibrarySettingsView(
    name: target?.displayName,
    historyEnabled: true,
    historyMaxItems: 10,
    historyMaxSize: 6 * 1024 * 1024,
    recycleEnabled: true,
    kdbxVersion: const KdbxVersionView(major: 4, minor: 1),
    kdfKind: KdfKindView.argon2Id,
  );

  @override
  void crateApiWorkspaceSaveWorkspaceValidateCredentialsDetail({
    required String session,
    required CredentialChangeView change,
  }) {}

  @override
  SaveBlockKindView? crateApiWorkspaceSaveSaveBlockKind() => saveBlock;

  @override
  Future<void> crateApiWorkspaceSaveWorkspaceReloadAfterSaveBlock({
    required String session,
  }) async {
    reloaded.add(session);
    saveBlock = null;
    await crateApiSessionLock();
  }

  Future<RelocateOutcomeView> Function(String vaultId)? relocateLocalFn;
  Future<RelocateOutcomeView> Function(
    String vaultId,
    String connectionId,
    String folderPath,
  )?
  relocateRemoteFn;

  @override
  Future<RelocateOutcomeView> crateApiVaultRelocateVaultLocal({
    required String vaultId,
  }) async {
    if (relocateLocalFn case final cb?) return cb(vaultId);
    return const RelocateOutcomeView.relocated(
      newDirectory: '/synthetic/Moved',
    );
  }

  @override
  Future<RelocateOutcomeView> crateApiVaultRelocateVaultRemote({
    required String vaultId,
    required String connectionId,
    required String folderPath,
  }) async {
    if (relocateRemoteFn case final cb?) {
      return cb(vaultId, connectionId, folderPath);
    }
    return RelocateOutcomeView.relocated(newDirectory: folderPath);
  }

  @override
  Future<CreateKeyFilePickOutcomeView>
  crateApiSessionPickCreateKeyFile() async =>
      const CreateKeyFilePickOutcomeView.cancelled();

  @override
  void crateApiSessionReleaseCreateKeyFile() {}

  @override
  Future<CreateVaultOutcomeView> crateApiSessionCreateVaultValidated({
    required String name,
    required String master,
    required String confirmation,
    required CreateKeyFileModeView keyFileMode,
    required CreateDestinationView destination,
  }) async {
    if (nextCreateValidationError case final error?) {
      nextCreateValidationError = null;
      throw error;
    }
    if (name.trim().isEmpty) {
      throw CreateValidationErrorView.emptyName;
    }
    if (master.isEmpty) {
      throw CreateValidationErrorView.emptyPassword;
    }
    if (master != confirmation) {
      throw CreateValidationErrorView.passwordConfirmationMismatch;
    }
    final normalizedDestination = switch (destination) {
      CreateDestinationView_Local() => destination,
      CreateDestinationView_Remote(:final connectionId, :final folderPath) =>
        CreateDestinationView.remote(
          connectionId: connectionId,
          folderPath: folderPath.trim().isEmpty ? '/' : folderPath,
        ),
    };
    final trimmedName = name.trim();
    createDestinations.add(normalizedDestination);
    createRequests.add((
      name: trimmedName,
      generateKeyFile: keyFileMode == CreateKeyFileModeView.generate,
    ));
    if (normalizedDestination is CreateDestinationView_Local) {
      final res = localCreateReply != null
          ? await localCreateReply!(trimmedName, normalizedDestination)
          : const CreateVaultOutcomeView.cancelled();
      if (res is! CreateVaultOutcomeView_Failed) {
        uiHub.bump(access: true);
      }
      return res;
    }
    final res = remoteCreateReply != null
        ? await remoteCreateReply!(trimmedName, normalizedDestination)
        : const CreateVaultOutcomeView.created();
    if (res is! CreateVaultOutcomeView_Failed) {
      uiHub.bump(access: true);
    }
    return res;
  }

  FutureOr<SystemAutofillQueryResultView> Function(
    SystemAutofillQueryView query,
  )?
  onSystemAutofillQuery;
  final systemAutofillQueries = <SystemAutofillQueryView>[];

  @override
  List<OAuthRedirectUriView> crateApiVaultOauthRedirectUris({
    required OAuthProviderKindView provider,
  }) => switch (provider) {
    OAuthProviderKindView.dropbox => const [
      OAuthRedirectUriView(
        kind: OAuthRedirectKindView.customScheme,
        uri: 'keeva://auth/dropbox',
      ),
      OAuthRedirectUriView(
        kind: OAuthRedirectKindView.loopback,
        uri: 'http://127.0.0.1:28741/auth/dropbox',
      ),
    ],
    OAuthProviderKindView.oneDrive => const [
      OAuthRedirectUriView(
        kind: OAuthRedirectKindView.customScheme,
        uri: 'keeva://auth/onedrive',
      ),
      OAuthRedirectUriView(
        kind: OAuthRedirectKindView.loopback,
        uri: 'http://localhost:28741/auth/onedrive',
      ),
    ],
  };

  @override
  Future<ClipboardCopyOutcomeView> crateApiVaultCopyOauthRedirectUri({
    required OAuthProviderKindView provider,
    required OAuthRedirectKindView kind,
  }) async {
    if (provider == OAuthProviderKindView.dropbox) {
      copiedDropboxRedirects.add(kind);
    } else {
      copiedOnedriveRedirects.add(kind);
    }
    return await (copyDropboxRedirectReply?.call() ??
        ClipboardCopyOutcomeView.copied(clearAfterMs: BigInt.from(30000)));
  }

  @override
  String crateApiWorkspaceSaveFormatHistoryCount({PlatformInt64? count}) {
    if (count == null || count <= 0) return '';
    return count.toString();
  }

  @override
  PlatformInt64 crateApiWorkspaceSaveParseHistoryCount({
    required String input,
  }) {
    final parsed = int.tryParse(input.trim());
    if (parsed == null || parsed <= 0) {
      throw DraftSaveIssueView.invalidHistoryLimit;
    }
    return PlatformInt64Util.from(parsed);
  }

  @override
  String crateApiWorkspaceSaveFormatHistorySizeMib({
    required PlatformInt64 bytes,
  }) {
    final v = BigInt.from(bytes.toInt());
    if (v <= BigInt.zero) return '';
    final mib = BigInt.from(1024 * 1024);
    final whole = v ~/ mib;
    final rem = v % mib;
    if (rem == BigInt.zero) return whole.toString();
    final frac = (rem * BigInt.from(5).pow(20))
        .toString()
        .padLeft(20, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '$whole.$frac';
  }

  @override
  PlatformInt64 crateApiWorkspaceSaveParseHistorySizeMib({
    required String text,
  }) {
    final trimmed = text.trim();
    final match = RegExp(r'^[+]?([0-9]*)(?:\.([0-9]*))?(?:[eE]([+-]?[0-9]+))?$')
        .firstMatch(trimmed);
    if (match == null) throw DraftSaveIssueView.invalidHistoryLimit;
    final whole = match[1]!;
    final frac = match[2] ?? '';
    if (whole.isEmpty && frac.isEmpty) {
      throw DraftSaveIssueView.invalidHistoryLimit;
    }
    final digits = '$whole$frac'.replaceFirst(RegExp(r'^0+'), '');
    if (digits.isEmpty) throw DraftSaveIssueView.invalidHistoryLimit;
    final exp = BigInt.parse(match[3] ?? '0');
    final pos = BigInt.from(digits.length - frac.length) + exp;
    if (pos > BigInt.from(13) || pos < BigInt.from(-6)) {
      throw DraftSaveIssueView.invalidHistoryLimit;
    }
    final scale = digits.length - pos.toInt();
    final bytes = BigInt.parse(digits) * BigInt.from(1024 * 1024);
    final ten = BigInt.from(10);
    final rounded = scale > 0
        ? (bytes + (ten.pow(scale) >> 1)) ~/ ten.pow(scale)
        : bytes * ten.pow(-scale);
    final max = (BigInt.one << 63) - BigInt.one;
    if (rounded < BigInt.one || rounded > max) {
      throw DraftSaveIssueView.invalidHistoryLimit;
    }
    return PlatformInt64Util.from(rounded.toInt());
  }

  @override
  Future<SystemAutofillQueryResultView> crateApiAutofillSystemAutofillQuery({
    required SystemAutofillQueryView query,
    BigInt? nowMs,
  }) async {
    systemAutofillQueries.add(query);
    if (onSystemAutofillQuery case final cb?) return cb(query);
    return const SystemAutofillQueryResultView.locked(hasTargetVault: false);
  }

  @override
  bool crateApiWorkspaceSaveDraftSaveIssueBlocksSave({
    required DraftSaveIssueView issue,
  }) =>
      issue == DraftSaveIssueView.externalModification ||
      issue == DraftSaveIssueView.conflict ||
      issue == DraftSaveIssueView.outcomeUncertain;

  @override
  TransferStatusView crateApiWorkspaceTransferWorkspaceTransferStatus({
    required String session,
  }) => TransferStatusView(
    importPhase: const ImportPhaseView.idle(),
    exportPhase: ExportPhaseView.idle,
    importBlock: workspaceWriteRestriction != null
        ? ImportBlockReasonView.readOnly
        : saveBlock != null
        ? ImportBlockReasonView.saveConflict
        : null,
    canImport: workspaceWriteRestriction == null && saveBlock == null,
    canExport: true,
    exportBusy: false,
    csvExportAudit: ExportAuditView(
      exportableEntries: BigInt.zero,
      omittedPasskeys: BigInt.zero,
      omittedAttachments: BigInt.zero,
      omittedExtendedEntries: BigInt.zero,
      warningText: '所有密码将以明文保存。',
    ),
  );

  @override
  void crateApiWorkspaceTransferWorkspaceImportCancel({
    required String session,
  }) {}

  List<VaultBackupSummaryView> vaultBackups = const [];
  Future<BackupConfigureOutcomeView> Function(String vaultId)?
  onConfigureBackupLocal;
  Future<BackupConfigureOutcomeView> Function(
    String vaultId,
    String connectionId,
    String folderPath,
  )?
  onConfigureBackupRemote;
  Future<BackupRunOutcomeView> Function(String vaultId)? onRunBackupNow;
  Future<void> Function(String vaultId)? onRemoveBackup;
  Future<void> Function(String vaultId)? onRevealBackup;

  @override
  List<VaultBackupSummaryView> crateApiBackupListVaultBackups() =>
      List<VaultBackupSummaryView>.of(vaultBackups);

  @override
  Future<BackupConfigureOutcomeView> crateApiBackupConfigureVaultBackupLocal({
    required String vaultId,
  }) async =>
      await (onConfigureBackupLocal?.call(vaultId) ??
          const BackupConfigureOutcomeView.cancelled());

  @override
  Future<BackupConfigureOutcomeView> crateApiBackupConfigureVaultBackupRemote({
    required String vaultId,
    required String connectionId,
    required String folderPath,
  }) async =>
      await (onConfigureBackupRemote?.call(vaultId, connectionId, folderPath) ??
          const BackupConfigureOutcomeView.cancelled());

  @override
  Future<BackupRunOutcomeView> crateApiBackupRunVaultBackupNow({
    required String vaultId,
  }) async =>
      await (onRunBackupNow?.call(vaultId) ??
          const BackupRunOutcomeView.completed());

  @override
  Future<void> crateApiBackupRemoveVaultBackup({
    required String vaultId,
  }) async => await onRemoveBackup?.call(vaultId);

  @override
  Future<void> crateApiBackupRevealVaultBackup({
    required String vaultId,
  }) async => await onRevealBackup?.call(vaultId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
