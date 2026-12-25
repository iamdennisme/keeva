import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/src/rust/api/generator.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:material_ui/material_ui.dart';

import 'support/draft_fixture.dart';
import 'support/workspace_harness.dart';

class _CandidateFixture extends WorkspaceDraftFixture {
  int sampleLength = 8;

  @override
  GeneratorCandidateView crateApiGeneratorGeneratorGenerateRandom({
    String? session,
    required int length,
    required int classes,
    required bool excludeSimilar,
    required String excluded,
  }) => GeneratorCandidateView(
    id: BigInt.from(sampleLength),
    value: 'x' * sampleLength,
    entropyBits: 24,
  );
}

void main() {
  final api = _CandidateFixture();
  RustLib.initMock(api: api);
  testWidgets('桌面生成器高度固定，超长候选在固定区滚动，切换模式和展开排除不跳动', (t) async {
    await mountWorkspace(t, api, textScale: 1.5);
    await tapWorkspace(t, 'workspace-generator');
    double dialogHeight() =>
        t.getSize(workspaceKey('password-generator')).height;
    double candidateHeight() =>
        t.getSize(workspaceKey('generator-candidate')).height;

    final initialDialogHeight = dialogHeight();
    final initialCandidateHeight = candidateHeight();

    api.sampleLength = 120;
    await tapWorkspace(t, 'generator-regenerate');
    expect(candidateHeight(), initialCandidateHeight);
    expect(dialogHeight(), initialDialogHeight);

    api.sampleLength = 128;
    await tapWorkspace(t, 'generator-regenerate');
    expect(candidateHeight(), initialCandidateHeight);
    expect(dialogHeight(), initialDialogHeight);
    final scroll = find.descendant(
      of: workspaceKey('generator-candidate'),
      matching: find.byType(Scrollable),
    );
    expect(
      t.state<ScrollableState>(scroll).position.maxScrollExtent,
      isPositive,
    );

    await tapWorkspace(t, 'generator-character-exclusions');
    expect(workspaceKey('generator-exclusions-dialog'), findsOneWidget);
    expect(dialogHeight(), initialDialogHeight);
    await tapWorkspace(t, 'generator-exclusions-done');
    expect(workspaceKey('generator-exclusions-dialog'), findsNothing);
    expect(dialogHeight(), initialDialogHeight);

    await t.tap(find.text('易记密码短语'));
    await t.pumpAndSettle();
    expect(dialogHeight(), initialDialogHeight);
  });
}
