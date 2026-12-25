import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/main.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/remote.dart';
import 'package:keeva/src/rust/api/workspace_save.dart';
import 'package:keeva/src/rust/frb_generated.dart';
import 'package:keeva/ui/ui.dart';

import 'support/credentials_fixture.dart';
import 'support/library_settings_harness.dart';

class _DropPlatform extends PlatformChannel {
  _DropPlatform() : super(windowId: 'main');

  final drops = StreamController<DroppedFile>.broadcast();

  @override
  Stream<DroppedFile> fileDrops() => drops.stream;

  Future<void> close() => drops.close();
}

class _ReleaseFixture extends CredentialsFixture {
  final pendingDrop = Completer<FileDropOutcomeView>();
  final dropStarted = Completer<void>();

  @override
  Future<FileDropOutcomeView> crateApiAccessFileDropped({
    required String handle,
    DropContextView? context,
  }) {
    if (!dropStarted.isCompleted) dropStarted.complete();
    return pendingDrop.future;
  }

  @override
  void crateApiWorkspaceSaveWorkspaceClearCredentialKeyFile({
    required String session,
    required BigInt reference,
  }) {
    released.add(reference);
  }
}

void main() {
  LiveTestWidgetsFlutterBinding().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
  final api = _ReleaseFixture();
  RustLib.initMock(api: api);

  testWidgets('主窗口关闭前归还设置页未用密钥文件，并等待未完成任务', (t) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1120, 760);
    addTearDown(t.view.reset);

    final selected = BigInt.from(51);
    api.target = const VaultSummary(
      sourceKind: VaultSourceKindView.local,
      id: 's',
      displayName: 'Synthetic',
      fileName: 's.kdbx',
      directory: '',
      readOnly: false,
      canRevealInFileManager: false,
    );
    api.phase = AccessPhase.unlocked;
    api.workspaceWriteRestriction = null;
    api.picks.add(
      CredentialKeyFileSelectionView(
        reference: selected,
        displayName: 'synthetic.keyx',
      ),
    );

    final platform = _DropPlatform();
    addTearDown(platform.close);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('keeva/ui/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('keeva/ui'),
      (_) async => null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('keeva/ui'), null);
      messenger.setMockStreamHandler(
        const EventChannel('keeva/ui/events'),
        null,
      );
    });

    final host = EffectHost(
      platform,
      windowId: 'main',
      observeSystemEvents: true,
    );
    platform.drops.add(const DroppedFile('pending-drop'));
    await api.dropStarted.future;

    await t.pumpWidget(bindMainWindow(host, platform));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('workspace-settings')));
    await t.pumpAndSettle();

    await selectLibrarySection(t, 'credentials');
    final trigger = find.descendant(
      of: settingsKey('library-credentials-key-policy'),
      matching: find.byType(KSelectionTrigger),
    );
    await t.ensureVisible(trigger);
    await t.tap(trigger);
    await t.pumpAndSettle();
    await t.tap(find.text('选择已有文件'));
    await t.pumpAndSettle();
    expect(
      t.widget<KFileButton>(settingsKey('library-credentials-key-file')).label,
      'synthetic.keyx',
    );
    expect(api.released, isEmpty);

    const codec = StandardMethodCodec();
    Object? reply;
    final closing = messenger.handlePlatformMessage(
      'keeva/ui',
      codec.encodeMethodCall(
        const MethodCall('windowWillClose', {'windowId': 'main'}),
      ),
      (data) => reply = codec.decodeEnvelope(data!),
    );
    await t.idle();
    expect(api.released, [selected]);
    expect(reply, isNull, reason: '宿主必须等待未完成任务结束');
    api.pendingDrop.complete(const FileDropOutcomeView.handled());
    await closing;
    expect(reply, isTrue);
  });
}
