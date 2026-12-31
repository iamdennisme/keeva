import 'dart:async';

import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/fill_policy.dart';
import 'package:keeva/src/rust/api/vault.dart';
import 'package:keeva/src/rust/api/workspace.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';

import 'reader_media_fixture.dart';
import 'workspace_fixture.dart';

DraftAttachmentStatusView? attachmentReply({
  DraftAttachmentStatusView? status,
}) => status;

class WorkspaceDraftFixture extends ReaderMediaFixture {
  final began = <({String session, String? entryId, String? groupId})>[];
  final updates =
      <({String revision, BigInt operation, DraftChangeView change})>[];
  final discarded = <String>[];
  final filled = <BigInt>[];
  final resumed = <String>[];
  final saved = <String>[];
  final attachmentPicks = <(String, BigInt)>[];
  final attachmentDecisions = <(BigInt, bool)>[];
  DraftAttachmentStatusView? Function()? attachmentRequest;
  DraftAttachmentStatusView? Function(bool)? attachmentDecision;
  List<DraftAttachmentView> initialAttachments = const [];
  Future<SavedDraftView> Function(String revision)? saveReply;
  List<DraftStandardFieldView> initialStandardFields = const [];
  DraftView Function(DraftView, DraftView, DraftChangeView)? projectUpdate;
  bool rejectNext = false;
  DraftView? current;
  final totpRequests =
      <
        ({
          TotpSetupSourceView source,
          String session,
          String? revision,
          int? displayId,
        })
      >[];
  final totpManualRequests =
      <({String session, String? revision, String input})>[];
  final totpConfirmations =
      <
        ({String session, String revision, BigInt operation, BigInt candidate})
      >[];
  final totpRefreshes =
      <({String session, String? revision, BigInt candidate})>[];
  final totpCancellations = <String>[];
  final totpNewDraftConfirmations = <({String session, BigInt candidate})>[];
  final totpOrder = <String>[];
  final totpDrops = <({String handle, DropContextView? context})>[];
  TotpSetupStatusView Function(TotpSetupSourceView)? totpRequest;
  TotpPreviewView Function()? totpManualPreview;
  TotpPreviewView Function(BigInt)? totpRefresh;
  DraftView Function(BigInt)? totpConfirmation;
  DraftView Function(BigInt)? totpNewDraftConfirmation;
  FutureOr<FileDropOutcomeView> Function(DropContextView?)? totpDrop;

  TotpSetupStatusView _beginTotp(
    TotpSetupSourceView source,
    String session,
    String? revision, {
    int? displayId,
  }) {
    totpOrder.add('begin/${source.name}');
    totpRequests.add((
      source: source,
      session: session,
      revision: revision,
      displayId: displayId,
    ));
    return totpRequest?.call(source) ?? const TotpSetupStatusView.cancelled();
  }

  @override
  Future<TotpSetupStatusView>
  crateApiWorkspaceDraftWorkspaceBeginDraftTotpPickImage({
    required String session,
    String? revision,
  }) async => _beginTotp(TotpSetupSourceView.pickImage, session, revision);

  @override
  Future<TotpSetupStatusView>
  crateApiWorkspaceDraftWorkspaceBeginDraftTotpClipboardImage({
    required String session,
    String? revision,
  }) async => _beginTotp(TotpSetupSourceView.clipboardImage, session, revision);

  @override
  Future<TotpSetupStatusView>
  crateApiWorkspaceDraftWorkspaceBeginDraftTotpScreenCapture({
    required String session,
    String? revision,
    int? displayId,
  }) async => _beginTotp(
    TotpSetupSourceView.screenCapture,
    session,
    revision,
    displayId: displayId,
  );

  @override
  Future<TotpSetupStatusView>
  crateApiWorkspaceDraftWorkspaceBeginDraftTotpPhotoImage({
    required String session,
    String? revision,
  }) async => _beginTotp(TotpSetupSourceView.photoImage, session, revision);

  @override
  Future<TotpSetupStatusView>
  crateApiWorkspaceDraftWorkspaceBeginDraftTotpCameraImage({
    required String session,
    String? revision,
  }) async => _beginTotp(TotpSetupSourceView.cameraImage, session, revision);

  @override
  TotpPreviewView crateApiWorkspaceDraftWorkspacePreviewDraftTotpManual({
    required String session,
    String? revision,
    required String input,
  }) {
    totpManualRequests.add((
      session: session,
      revision: revision,
      input: input,
    ));
    return totpManualPreview?.call() ?? totpPreview();
  }

  @override
  TotpPreviewView crateApiWorkspaceDraftWorkspaceRefreshDraftTotpPreview({
    required String session,
    String? revision,
    required BigInt candidate,
  }) {
    totpRefreshes.add((
      session: session,
      revision: revision,
      candidate: candidate,
    ));
    return totpRefresh?.call(candidate) ?? totpPreview(candidate: candidate);
  }

  @override
  DraftView crateApiWorkspaceDraftWorkspaceBeginDraftFromTotpCandidate({
    required String session,
    required BigInt candidate,
  }) {
    totpNewDraftConfirmations.add((session: session, candidate: candidate));
    final draft = totpNewDraftConfirmation?.call(candidate);
    if (draft == null) throw StateError('No totpNewDraftConfirmation stub');
    current = draft;
    return draft;
  }

  @override
  DraftView crateApiWorkspaceDraftWorkspaceConfirmDraftTotpCandidate({
    required String session,
    required String revision,
    required BigInt operation,
    required BigInt candidate,
  }) {
    totpConfirmations.add((
      session: session,
      revision: revision,
      operation: operation,
      candidate: candidate,
    ));
    return current =
        totpConfirmation?.call(candidate) ??
        draftProjection(
          current!,
          revision: 'fixture-totp-$operation',
          hasTotp: true,
          dirty: true,
        );
  }

  @override
  void crateApiWorkspaceDraftWorkspaceCancelDraftTotpSetup({
    required String session,
  }) {
    totpOrder.add('cancel/$session');
    totpCancellations.add(session);
  }

  @override
  Future<FileDropOutcomeView> crateApiAccessFileDropped({
    required String handle,
    DropContextView? context,
  }) async {
    totpOrder.add('drop/$handle');
    totpDrops.add((handle: handle, context: context));
    final reply = totpDrop;
    if (reply != null) return await reply(context);
    return super.crateApiAccessFileDropped(handle: handle, context: context);
  }

  void resetDraft() {
    resetMenu();
    resetWebTotp();
    resetGenerator();
    workspaceWriteRestriction = null;
    workspaceGroupsRoot = workspaceRoot;
    draftGroupsReply = null;
    began.clear();
    updates.clear();
    discarded.clear();
    filled.clear();
    resumed.clear();
    rejectNext = false;
    current = null;
    saved.clear();
    attachmentPicks.clear();
    attachmentDecisions.clear();
    attachmentRequest = null;
    attachmentDecision = null;
    initialAttachments = const [];
    saveReply = null;
    saveBlock = null;
    reloaded.clear();
    initialStandardFields = const [];
    projectUpdate = null;
    totpRequests.clear();
    totpManualRequests.clear();
    totpConfirmations.clear();
    totpRefreshes.clear();
    totpCancellations.clear();
    totpOrder.clear();
    totpDrops.clear();
    totpRequest = null;
    totpManualPreview = null;
    totpRefresh = null;
    totpConfirmation = null;
    totpDrop = null;
    workspaceQueries.clear();
    browseReply = null;
    initialWorkspaceScope = const BrowseScopeView(kind: ScopeKindView.all);
  }

  @override
  Future<DraftAttachmentStatusView?>
  crateApiWorkspaceDraftWorkspacePickDraftAttachment({
    required String session,
    required String revision,
    required BigInt operation,
  }) async {
    attachmentPicks.add((revision, operation));
    return attachmentRequest!();
  }

  @override
  Future<DraftAttachmentStatusView?>
  crateApiWorkspaceDraftWorkspaceDecideDraftAttachment({
    required BigInt token,
    required bool replace,
  }) async {
    attachmentDecisions.add((token, replace));
    return attachmentDecision!(replace);
  }

  DraftView attachmentView(DraftAttachmentView file) {
    final draft = current!;
    return current = draftProjection(
      draft,
      revision: 'fixture-attachment-${attachmentPicks.last.$2}',
      attachments: [file],
      dirty: true,
    );
  }

  @override
  Future<SavedDraftView> crateApiWorkspaceSaveWorkspaceSaveDraft({
    required String session,
    required String revision,
  }) async {
    saved.add(revision);
    final res = saveReply != null
        ? await saveReply!(revision)
        : SavedDraftView(
            entryId: current?.entryId ?? 'synthetic',
            groupId: current?.groupId ?? 'work',
            newlyCreated: current?.entryId == null,
            groupChanged: false,
            targetScope: BrowseScopeView(
              kind: ScopeKindView.group,
              value: current?.groupId ?? 'work',
            ),
            clearSearch: false,
            rememberScope: false,
          );
    return res;
  }

  // 与 Rust 门面一致：规则的唯一执行点在 keeva_facade 的单元测试里。
  @override
  bool crateApiWorkspaceSaveDraftSaveIssueRetryable({
    required DraftSaveIssueView issue,
  }) => switch (issue) {
    DraftSaveIssueView.writeFailed ||
    DraftSaveIssueView.readFailed ||
    DraftSaveIssueView.readbackUnavailable => true,
    _ => false,
  };

  @override
  bool crateApiWorkspaceSaveDraftSaveIssueBlocksSave({
    required DraftSaveIssueView issue,
  }) =>
      issue == DraftSaveIssueView.externalModification ||
      issue == DraftSaveIssueView.conflict ||
      issue == DraftSaveIssueView.outcomeUncertain;

  @override
  DraftView? crateApiWorkspaceDraftWorkspaceResumeDraft({
    required String session,
  }) {
    resumed.add(session);
    return current;
  }

  @override
  DraftView crateApiWorkspaceDraftWorkspaceBeginDraft({
    required String session,
    String? entryId,
    String? groupId,
  }) {
    began.add((session: session, entryId: entryId, groupId: groupId));
    final fields = [
      draftField('Title', entryId == null ? '' : 'Atlas 工作空间'),
      if (!initialStandardFields.contains(DraftStandardFieldView.username))
        draftField('UserName', 'lin@atlas.example'),
      if (!initialStandardFields.contains(DraftStandardFieldView.password))
        draftField('Password', 'fixture-draft-placeholder', secret: true),
      if (!initialStandardFields.contains(DraftStandardFieldView.url))
        draftField('URL', 'https://atlas.example'),
      if (!initialStandardFields.contains(DraftStandardFieldView.notes))
        draftField('Notes', '合成备注'),
      draftField('项目别名', '合成标签', fixed: false),
    ];
    return current = draftModel(
      draftId: 'fixture-draft',
      revision: 'fixture-revision-0',
      entryId: entryId,
      groupId: groupId ?? (entryId == null ? 'root' : 'work'),
      template: DraftTemplateView.login,
      fields: fields,
      tags: const ['团队'],
      hasTotp: false,
      attachments: initialAttachments,
      dirty: false,
      canUndo: false,
      canRedo: false,
      availableStandardFields: initialStandardFields,
    );
  }

  @override
  DraftView crateApiWorkspaceDraftWorkspaceUpdateDraft({
    required String session,
    required String revision,
    required BigInt operation,
    required DraftChangeView change,
  }) {
    final draft = current!;
    updates.add((revision: revision, operation: operation, change: change));
    if (revision != draft.revision) {
      throw const DraftIssueView(kind: DraftIssueKindView.stale, fields: []);
    }
    if (rejectNext) {
      rejectNext = false;
      throw const DraftIssueView(
        kind: DraftIssueKindView.invalidField,
        fields: [],
      );
    }
    final nextFields = [
      for (final field in draft.orderedFields.where((f) => !f.isRemoved))
        if (field.name != change.field)
          field
        else if (change.kind != DraftChangeKindView.removeField)
          draftField(
            change.kind == DraftChangeKindView.renameField
                ? change.text!
                : field.name,
            change.kind == DraftChangeKindView.setValue
                ? change.text!
                : (field.value ?? ''),
            role: change.kind == DraftChangeKindView.renameField
                ? field.role
                : field.role,
            secret: change.kind == DraftChangeKindView.setProtection
                ? (change.flag ?? field.isProtected)
                : field.isProtected,
            isSecret: change.kind == DraftChangeKindView.setProtection
                ? ((change.flag ?? field.isProtected) ||
                      field.role == FieldRoleView.password)
                : field.isSecret,
            fixed: field.fixedName,
            templateFieldKind: field.templateFieldKind,
          ),
      if (change.kind == DraftChangeKindView.addField)
        draftField(
          change.field!,
          '',
          secret: change.flag ?? false,
          fixed: false,
        ),
    ];
    final nextTemplate = change.template ?? draft.template;
    final updated = draftProjection(
      draft,
      revision: 'fixture-revision-$operation',
      groupId: change.kind == DraftChangeKindView.setGroup
          ? change.text!
          : draft.groupId,
      template: nextTemplate,
      glyph: entryGlyphFor(template: nextTemplate),
      fields: nextFields,
      tags: change.tags ?? draft.tags,
      hasTotp: switch (change.kind) {
        DraftChangeKindView.setTotp => true,
        DraftChangeKindView.removeTotp => false,
        _ => draft.hasTotp,
      },
      autotype: change.kind == DraftChangeKindView.setAutoType
          ? (change.autotype ?? draft.autotype)
          : draft.autotype,
      dirty: true,
      canUndo: true,
      canRedo: false,
      lastAddedField: switch (change.kind) {
        DraftChangeKindView.addField => change.field,
        DraftChangeKindView.addStandardField => switch (change.standardField) {
          DraftStandardFieldView.username => 'UserName',
          DraftStandardFieldView.password => 'Password',
          DraftStandardFieldView.url => 'URL',
          DraftStandardFieldView.notes => 'Notes',
          null => null,
        },
        _ => null,
      },
      clearLastAddedField:
          change.kind != DraftChangeKindView.addField &&
          change.kind != DraftChangeKindView.addStandardField,
    );
    return current = projectUpdate?.call(draft, updated, change) ?? updated;
  }

  @override
  void crateApiWorkspaceDraftWorkspaceDiscardDraft({
    required String session,
    required String revision,
  }) {
    discarded.add(revision);
    current = null;
  }

  @override
  DraftView crateApiWorkspaceDraftWorkspaceFillDraftPassword({
    required String session,
    required String revision,
    required BigInt operation,
    required BigInt candidateId,
  }) {
    filled.add(candidateId);
    return crateApiWorkspaceDraftWorkspaceUpdateDraft(
      session: session,
      revision: revision,
      operation: operation,
      change: const DraftChangeView(
        kind: DraftChangeKindView.setValue,
        field: 'Password',
        text: '合成填入值',
      ),
    );
  }
}

List<DraftOrderedFieldView> buildDraftOrderedFields(
  List<DraftOrderedFieldView> fields,
  List<DraftOrderedFieldView> removed,
) {
  final ordered = <DraftOrderedFieldView>[for (final field in fields) field];
  final sortedRemoved = [...removed]
    ..sort((a, b) => (a.removedIndex ?? 0).compareTo(b.removedIndex ?? 0));
  for (final item in sortedRemoved) {
    final index = item.removedIndex ?? 0;
    final target = index.clamp(0, ordered.length);
    ordered.insert(target, item);
  }
  return ordered;
}

TemplateFieldKindView? templateFieldKindForName(
  String name, [
  DraftTemplateView? template,
]) {
  switch (name.toLowerCase()) {
    case 'title':
      return TemplateFieldKindView.title;
    case 'username':
      return TemplateFieldKindView.username;
    case 'password':
      return TemplateFieldKindView.password;
    case 'url':
      return TemplateFieldKindView.url;
    case 'notes':
      return TemplateFieldKindView.notes;
  }
  return switch (template) {
    DraftTemplateView.bankCard => switch (name) {
      '持卡人' => TemplateFieldKindView.cardholder,
      '卡号' => TemplateFieldKindView.cardNumber,
      '有效期' => TemplateFieldKindView.expiryDate,
      '安全码' => TemplateFieldKindView.securityCode,
      _ => null,
    },
    DraftTemplateView.identity => switch (name) {
      '姓名' => TemplateFieldKindView.fullName,
      '证件号码' => TemplateFieldKindView.idNumber,
      '出生日期' => TemplateFieldKindView.birthDate,
      _ => null,
    },
    DraftTemplateView.server => switch (name) {
      '主机' => TemplateFieldKindView.host,
      '端口' => TemplateFieldKindView.port,
      '私钥' => TemplateFieldKindView.privateKey,
      _ => null,
    },
    _ => null,
  };
}

DraftView draftModel({
  String draftId = 'fixture-draft',
  String revision = 'fixture-revision-0',
  String? entryId,
  String groupId = 'work',
  DraftTemplateView? template = DraftTemplateView.login,
  EntryGlyphKindView? glyph,
  int toneSlot = 0,
  List<DraftOrderedFieldView> fields = const [],
  List<DraftOrderedFieldView>? orderedFields,
  List<String> tags = const [],
  bool hasTotp = false,
  bool? supportsTotp,
  List<DraftAttachmentView> attachments = const [],
  DraftAutoTypeView autotype = const DraftAutoTypeView(
    enabled: true,
    defaultSequence: '',
    associations: [],
  ),
  InheritedFillPolicyView inheritedFillPolicy = const InheritedFillPolicyView(
    effectiveAutotypeEnabled: true,
    effectiveSequence: '{USERNAME}{TAB}{PASSWORD}{ENTER}',
    effectiveUrlMatchMode: UrlMatchModeView.domain,
  ),
  bool dirty = false,
  bool canUndo = false,
  bool canRedo = false,
  List<DraftStandardFieldView> availableStandardFields = const [],
  List<DraftOrderedFieldView> removedFields = const [],
  String? lastAddedField,
}) => DraftView(
  draftId: draftId,
  revision: revision,
  entryId: entryId,
  groupId: groupId,
  template: template,
  glyph: glyph ?? entryGlyphFor(template: template),
  toneSlot: toneSlot,
  orderedFields:
      orderedFields ?? buildDraftOrderedFields(fields, removedFields),
  tags: tags,
  hasTotp: hasTotp,
  supportsTotp:
      supportsTotp ??
      ((template ?? DraftTemplateView.login) == DraftTemplateView.login ||
          hasTotp),
  attachments: attachments,
  autotype: autotype,
  inheritedFillPolicy: inheritedFillPolicy,
  dirty: dirty,
  canUndo: canUndo,
  canRedo: canRedo,
  availableStandardFields: availableStandardFields,
  lastAddedField: lastAddedField,
);

DraftView draftProjection(
  DraftView draft, {
  List<DraftOrderedFieldView>? fields,
  List<DraftOrderedFieldView>? orderedFields,
  List<DraftStandardFieldView>? available,
  List<DraftOrderedFieldView>? removed,
  DraftTemplateView? template,
  EntryGlyphKindView? glyph,
  int? toneSlot,
  bool? canUndo,
  bool? canRedo,
  bool? dirty,
  bool? hasTotp,
  bool? supportsTotp,
  String? revision,
  String? groupId,
  List<String>? tags,
  List<DraftAttachmentView>? attachments,
  DraftAutoTypeView? autotype,
  InheritedFillPolicyView? inheritedFillPolicy,
  String? lastAddedField,
  bool clearLastAddedField = false,
}) {
  final nextFields =
      fields ?? draft.orderedFields.where((f) => !f.isRemoved).toList();
  final nextRemoved =
      removed ?? draft.orderedFields.where((f) => f.isRemoved).toList();
  final nextTemplate = template ?? draft.template;
  final nextHasTotp = hasTotp ?? draft.hasTotp;
  final nextOrdered =
      orderedFields ??
      ((fields != null || removed != null)
          ? buildDraftOrderedFields(nextFields, nextRemoved)
          : draft.orderedFields);
  return DraftView(
    draftId: draft.draftId,
    revision: revision ?? draft.revision,
    entryId: draft.entryId,
    groupId: groupId ?? draft.groupId,
    template: nextTemplate,
    glyph: glyph ?? draft.glyph,
    toneSlot: toneSlot ?? draft.toneSlot,
    orderedFields: nextOrdered,
    tags: tags ?? draft.tags,
    hasTotp: nextHasTotp,
    supportsTotp:
        supportsTotp ??
        ((template != null || hasTotp != null)
            ? ((nextTemplate ?? DraftTemplateView.login) ==
                      DraftTemplateView.login ||
                  nextHasTotp)
            : draft.supportsTotp),
    attachments: attachments ?? draft.attachments,
    autotype: autotype ?? draft.autotype,
    inheritedFillPolicy: inheritedFillPolicy ?? draft.inheritedFillPolicy,
    dirty: dirty ?? draft.dirty,
    canUndo: canUndo ?? draft.canUndo,
    canRedo: canRedo ?? draft.canRedo,
    availableStandardFields: available ?? draft.availableStandardFields,
    lastAddedField: clearLastAddedField
        ? null
        : (lastAddedField ?? draft.lastAddedField),
  );
}

TotpPreviewView totpPreview({
  BigInt? candidate,
  TotpSetupSourceView source = TotpSetupSourceView.manual,
  String? issuer = 'Synthetic issuer',
  String account = 'synthetic-account@example.invalid',
  String code = '123456',
  int? validUntilMs,
  bool replacesExisting = false,
}) => TotpPreviewView(
  candidate: candidate ?? BigInt.parse('18446744073709551614'),
  source: source,
  issuer: issuer,
  account: account,
  digits: 6,
  period: 30,
  code: code,
  validUntilMs: validUntilMs ?? DateTime.now().millisecondsSinceEpoch + 60000,
  replacesExisting: replacesExisting,
);

TotpSetupStatusView totpReply(TotpSetupStatusView status) => status;

DraftOrderedFieldView draftField(
  String name,
  String value, {
  FieldRoleView? role,
  bool secret = false,
  bool? isSecret,
  bool fixed = true,
  TemplateFieldKindView? templateFieldKind,
}) {
  final resolvedRole = role ?? fieldRoleForName(name);
  return DraftOrderedFieldView(
    name: name,
    role: resolvedRole,
    isRemoved: false,
    value: value,
    isProtected: secret,
    isSecret: isSecret ?? (secret || resolvedRole == FieldRoleView.password),
    fixedName: fixed,
    templateFieldKind:
        templateFieldKind ?? templateFieldKindForName(name, null),
  );
}

DraftOrderedFieldView draftRemovedField({
  required String name,
  FieldRoleView? role,
  bool fixedName = true,
  required int index,
  TemplateFieldKindView? templateFieldKind,
}) {
  final resolvedRole = role ?? fieldRoleForName(name);
  return DraftOrderedFieldView(
    name: name,
    role: resolvedRole,
    isRemoved: true,
    isProtected: false,
    isSecret: resolvedRole == FieldRoleView.password,
    fixedName: fixedName,
    removedIndex: index,
    templateFieldKind:
        templateFieldKind ?? templateFieldKindForName(name, null),
  );
}

DraftAttachmentView draftAttachment({
  required String name,
  required BigInt size,
  required DraftAttachmentStateView state,
  bool slowSaveWarning = false,
}) => DraftAttachmentView(
  name: name,
  size: size,
  state: state,
  slowSaveWarning: slowSaveWarning,
);
