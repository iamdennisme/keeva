import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:material_ui/material_ui.dart';

import 'support/structure_fixture.dart';
import 'support/workspace_harness.dart';

void main() {
  final api = WorkspaceStructureFixture();
  RustLib.initMock(api: api);

  testWidgets('折叠导航的浏览、分组和底部工具托盘各使用对应的间距', (tester) async {
    api.resetStructure();
    await mountWorkspace(tester, api, size: const Size(900, 800));

    Rect row(String key) => tester.getRect(workspaceKey(key));
    final all = row('group-all');
    final favorite = row('workspace-favorites');
    final totp = row('workspace-totp');
    final passkey = row('workspace-passkey');
    final create = row('workspace-new-group');
    final work = row('group-work');
    final home = row('group-home');
    final last = row('group-finance');
    final recycle = row('workspace-recycle');
    final generator = row('workspace-generator');
    final settings = row('workspace-settings');
    final lock = row('lock');

    final browsingGap = favorite.top - all.bottom;
    final headerGap = create.top - passkey.bottom;
    final recycleGap = recycle.top - last.bottom;
    expect(totp.top - favorite.bottom, browsingGap);
    expect(passkey.top - totp.bottom, browsingGap);
    expect(headerGap, greaterThan(browsingGap));
    expect(headerGap, lessThan(recycleGap));
    expect(work.top - create.bottom, browsingGap);
    expect(home.top, work.bottom);
    expect(work.height, all.height);
    expect(settings.top, greaterThan(generator.bottom));
    expect(lock.top, greaterThan(settings.bottom));
    expect(generator.center.dx, closeTo(lock.center.dx, 0.5));
  });

  testWidgets('触控折叠导航保留分组间隔和底部工具托盘布局', (tester) async {
    api.resetStructure();
    await mountWorkspace(
      tester,
      api,
      size: const Size(900, 800),
      inputPlatform: TargetPlatform.android,
    );
    Rect row(String key) => tester.getRect(workspaceKey(key));
    final browsingGap =
        row('workspace-favorites').top - row('group-all').bottom;
    final groupGap = row('group-home').top - row('group-work').bottom;
    final recycleGap =
        row('workspace-recycle').top - row('group-finance').bottom;
    expect(groupGap, browsingGap);
    expect(recycleGap, greaterThan(browsingGap));
    expect(
      row('workspace-settings').top,
      greaterThan(row('workspace-generator').bottom),
    );
    expect(row('lock').top, greaterThan(row('workspace-settings').bottom));
  });
}
