import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:keeva/platform/android_fill_bridge.dart';
import 'package:keeva/src/rust/api/access.dart' as access;
import 'package:keeva/src/rust/api/ui.dart' as ui;

import 'support/actions.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android 真实宿主边界：FRB 挂载与 keeva/system_fill 状态查询', (t) async {
    await initTestRustLib();
    final frame = await ui.attachUi(windowId: 'integration-android').first;
    try {
      expect(frame, isA<ui.UiPushFrameView_Bootstrap>());
      final bootstrap = frame as ui.UiPushFrameView_Bootstrap;
      expect(bootstrap.revisions.access, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.workspace, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.settings, greaterThanOrEqualTo(BigInt.zero));
      expect(bootstrap.revisions.autofill, greaterThanOrEqualTo(BigInt.zero));
      expect(
        bootstrap.revisions.diagnostics,
        greaterThanOrEqualTo(BigInt.zero),
      );
      expect(access.accessView().phase, isA<access.AccessPhase>());
    } finally {
      ui.detachUi(windowId: 'integration-android');
    }

    const bridge = AndroidFillBridge();
    final status = await bridge.getSystemFillStatus();
    expect(status, isNotNull);
  }, skip: !Platform.isAndroid);
}
