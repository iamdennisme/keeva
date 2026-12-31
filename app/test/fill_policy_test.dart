import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/pages/fill_policy_ui.dart';
import 'package:keeva/pages/workspace_draft_fields.dart';
import 'package:keeva/src/rust/api/fill_policy.dart';
import 'package:keeva/src/rust/api/workspace_draft.dart';
import 'package:keeva/theme/theme.dart';
import 'package:keeva/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/l10n_test_helper.dart';

Widget _wrap(Widget child, {double textScale = 1.0}) => MaterialApp(
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: kTestSupportedLocales,
  locale: kTestLocaleZh,
  theme: keevaTheme(brightness: Brightness.light),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

const _samplePolicies = <FillPolicyView>[
  FillPolicyView(
    id: 'builtin:standard',
    name: 'Standard login',
    builtin: true,
    autotypeEnabled: true,
    autotypeSequence: '',
    urlMatchMode: UrlMatchModeView.domain,
  ),
  FillPolicyView(
    id: 'builtin:two_step',
    name: 'Two-step login',
    builtin: true,
    autotypeEnabled: true,
    autotypeSequence: '{USERNAME}{ENTER}{DELAY 1000}{PASSWORD}{ENTER}',
    urlMatchMode: UrlMatchModeView.domain,
  ),
  FillPolicyView(
    id: 'custom-sso',
    name: '公司 SSO',
    builtin: false,
    autotypeEnabled: true,
    autotypeSequence: '{USERNAME}{TAB}{S:企业号}{TAB}{PASSWORD}{ENTER}',
    urlMatchMode: UrlMatchModeView.host,
  ),
];

void main() {
  testWidgets(
    'Draft policy section avoids duplicate preview, shows ancestor warning, inserts {S:企业号}, and fits narrow viewports',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var current = const DraftAutoTypeView(
        enabled: true,
        defaultSequence: '',
        associations: [],
      );
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => WorkspaceDraftAutoTypeSection(
              draftId: 'draft-1',
              autotype: current,
              readOnly: false,
              policies: _samplePolicies,
              inherited: const InheritedFillPolicyView(
                effectiveAutotypeEnabled: false,
                disabledByGroupName: '公司内网',
                effectiveSequence:
                    '{USERNAME}{ENTER}{DELAY 1000}{PASSWORD}{ENTER}',
                effectiveUrlMatchMode: UrlMatchModeView.host,
                sourcePolicyId: 'builtin:two_step',
                sourceGroupName: '公司内网',
              ),
              customFieldNames: const ['企业号'],
              onChanged: (next) => setState(() => current = next),
            ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();

      // Single section heading and collapsed inherited policy name.
      expect(find.text('填充策略'), findsOneWidget);
      expect(find.textContaining('两步登录'), findsOneWidget);

      // Expand section.
      await tester.tap(find.byKey(const Key('draft-autotype-toggle')));
      await tester.pumpAndSettle();

      // Expanded header no longer duplicates the rule preview.
      expect(
        find.byKey(const Key('draft-fill-policy-preview')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('draft-fill-policy-preview')),
          matching: find.text('已关闭'),
        ),
        findsOneWidget,
      );

      // Ancestor group disabled warning is visible.
      expect(
        find.byKey(const Key('draft-autotype-ancestor-disabled-notice')),
        findsOneWidget,
      );
      expect(find.textContaining('公司内网'), findsWidgets);

      // Select Custom mode and verify dynamic {S:企业号} chip inserts placeholder.
      final picker = find.byKey(const Key('draft-fill-policy-picker'));
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('draft-fill-policy-custom')));
      await tester.pumpAndSettle();

      final customChip = find.byKey(const Key('draft-autotype-chip-S:企业号'));
      expect(customChip, findsOneWidget);
      await tester.ensureVisible(customChip);
      await tester.pumpAndSettle();
      await tester.tap(customChip);
      await tester.pumpAndSettle();

      expect(current.defaultSequence, '{S:企业号}');
      expect(current.policyId, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FillPoliciesSettingsSection collapses built-ins by default, duplicates presets, edits in place, and deletes cleanly',
    (tester) async {
      final savedInputs = <SaveFillPolicyInput>[];
      final deletedIds = <String>[];
      await tester.pumpWidget(
        _wrap(
          FillPoliciesSettingsSection(
            session: 'session-1',
            writable: true,
            readPolicies: (_) => _samplePolicies,
            readImpact: (_, _) => FillPolicyImpactView(
              affectedGroups: BigInt.from(2),
              affectedEntries: BigInt.from(5),
            ),
            savePolicy: (_, input) async {
              savedInputs.add(input);
              return FillPolicyImpactView(
                affectedGroups: BigInt.from(2),
                affectedEntries: BigInt.from(5),
              );
            },
            deletePolicy: (_, id) async {
              deletedIds.add(id);
              return FillPolicyImpactView(
                affectedGroups: BigInt.from(2),
                affectedEntries: BigInt.from(5),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('公司 SSO'), findsOneWidget);
      // Built-in presets stay collapsed until toggled.
      expect(find.text('标准登录'), findsNothing);
      await tester.tap(find.byKey(const Key('fill-policies-builtin-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('标准登录'), findsOneWidget);
      expect(find.text('两步登录'), findsOneWidget);
      expect(find.text('内置'), findsNothing);

      // Duplicate a built-in preset as a new custom policy.
      final duplicate = find.byKey(
        const Key('fill-policy-duplicate-builtin:two_step'),
      );
      await tester.ensureVisible(duplicate);
      await tester.pumpAndSettle();
      await tester.tap(duplicate);
      await tester.pumpAndSettle();
      expect(find.text('新建填充策略'), findsOneWidget);
      expect(find.text('两步登录（副本）'), findsOneWidget);
      await tester.tap(find.byKey(const Key('fill-policy-editor-save')));
      await tester.pumpAndSettle();
      expect(savedInputs.last.id, isNull);
      expect(savedInputs.last.name, '两步登录（副本）');
      expect(
        savedInputs.last.autotypeSequence,
        '{USERNAME}{ENTER}{DELAY 1000}{PASSWORD}{ENTER}',
      );

      // Edit existing custom policy in place.
      await tester.tap(find.byKey(const Key('fill-policy-edit-custom-sso')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('fill-policy-impact-notice')),
        findsOneWidget,
      );
      expect(find.textContaining('2 个分组与 5 个条目'), findsOneWidget);

      // Save is disabled until something changes.
      expect(
        tester
            .widget<KButton>(find.byKey(const Key('fill-policy-editor-save')))
            .onPressed,
        isNull,
      );

      await tester.enterText(
        find.byKey(const Key('fill-policy-name-input')),
        '公司 SSO v2',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fill-policy-editor-save')));
      await tester.pumpAndSettle();

      expect(savedInputs.last.id, 'custom-sso');
      expect(savedInputs.last.name, '公司 SSO v2');

      await tester.tap(find.byKey(const Key('fill-policy-delete-custom-sso')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fill-policy-delete-confirm')));
      await tester.pumpAndSettle();

      expect(deletedIds, ['custom-sso']);
    },
  );

  testWidgets(
    'GroupFillPolicyDialog disables save until dirty, previews selected policy, and sends resetOverridden flag',
    (tester) async {
      PolicyAssignmentView? savedAssignment;
      bool? savedReset;
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => KButton(
              'open',
              onPressed: () {
                showGroupFillPolicyDialog(
                  context,
                  session: 'session-1',
                  groupId: 'group-1',
                  showAutoTypeControls: true,
                  initialView: GroupFillPolicyView(
                    groupId: 'group-1',
                    groupName: '工作',
                    assignment: const PolicyAssignmentView.inherit(),
                    inherited: const InheritedFillPolicyView(
                      effectiveAutotypeEnabled: true,
                      effectiveSequence: '{USERNAME}{TAB}{PASSWORD}{ENTER}',
                      effectiveUrlMatchMode: UrlMatchModeView.domain,
                    ),
                    inheritingEntries: BigInt.from(4),
                    overriddenEntries: BigInt.from(3),
                  ),
                  initialPolicies: _samplePolicies,
                  onSave: (assignment, reset) async {
                    savedAssignment = assignment;
                    savedReset = reset;
                    return FillPolicyImpactView(
                      affectedGroups: BigInt.one,
                      affectedEntries: BigInt.from(3),
                    );
                  },
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Default sequence is shown in plain language, not raw DSL.
      expect(find.text('默认输入序列'), findsOneWidget);
      // Save button is disabled when nothing changed.
      expect(
        tester
            .widget<KButton>(find.byKey(const Key('group-fill-policy-save')))
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const Key('group-fill-policy-picker')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('group-fill-policy-option-custom-sso')),
      );
      await tester.pumpAndSettle();

      // Live preview remains visible for the selected policy.
      expect(
        find.text('{USERNAME}{TAB}{S:企业号}{TAB}{PASSWORD}{ENTER}'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('group-fill-policy-reset-overridden')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('group-fill-policy-save')));
      await tester.pumpAndSettle();

      expect(
        savedAssignment,
        const PolicyAssignmentView.policy(policyId: 'custom-sso'),
      );
      expect(savedReset, isTrue);
    },
  );
}
