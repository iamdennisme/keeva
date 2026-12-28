import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/frb_generated.dart';

import 'support/access_fixture.dart';
import 'support/ui_push_fixture.dart';

class _DropPlatform extends PlatformChannel {
  final drops = StreamController<DroppedFile>.broadcast();

  @override
  Stream<DroppedFile> fileDrops() => drops.stream;

  Future<void> close() => drops.close();
}

DomainRevisionsView _revs({
  int access = 0,
  int workspace = 0,
  int settings = 0,
  int autofill = 0,
  int diagnostics = 0,
  int update = 0,
}) => DomainRevisionsView(
  access: BigInt.from(access),
  workspace: BigInt.from(workspace),
  settings: BigInt.from(settings),
  autofill: BigInt.from(autofill),
  diagnostics: BigInt.from(diagnostics),
  update: BigInt.from(update),
);

void main() {
  final api = AccessFixture();
  RustLib.initMock(api: api);

  setUp(() {
    api.drops.clear();
    api.activityTimes.clear();
  });

  test('atomic attach delivers Bootstrap first and drains once', () async {
    final hub = FakeUiPushHub()
      ..setPending(
        initialIntent: UiLaunchIntentView.openGenerator,
        pendingNotices: const [
          GlobalNoticeView.locked(reason: LockReasonView.idle),
          GlobalNoticeView.clipboardCleared(),
        ],
        isReattach: true,
      );
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      windowId: 'main',
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    await Future<void>.delayed(Duration.zero);

    expect(hub.calls, ['attach:main']);
    expect(host.isReattach, isTrue);
    expect(host.initialIntent, UiLaunchIntentView.openGenerator);
    expect(host.pendingNotices, hasLength(2));
    expect(host.takeInitialIntent(), UiLaunchIntentView.openGenerator);
    expect(host.takeInitialIntent(), isNull);
    expect(host.takePendingNotices(), hasLength(2));
    expect(host.takePendingNotices(), isEmpty);

    host.dispose();
    expect(hub.calls, ['attach:main', 'detach:main']);
    host.dispose();
    expect(hub.calls.where((c) => c == 'detach:main'), hasLength(1));
  });

  test('async Bootstrap after take calls delivers via notices, intents, and reattachments streams', () async {
    final hub = FakeUiPushHub()
      ..setPending(
        initialIntent: UiLaunchIntentView.openSettings,
        pendingNotices: const [GlobalNoticeView.clipboardCleared()],
        isReattach: true,
      );
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: (id) => hub.attach(id, autoBootstrap: false),
      detachUiFn: hub.detach,
    );
    addTearDown(host.dispose);

    final notices = <GlobalNoticeView>[];
    final intents = <UiLaunchIntentView>[];
    var reattachments = 0;
    host.notices.listen(notices.add);
    host.intents.listen(intents.add);
    host.reattachments.listen((_) => reattachments++);

    expect(host.takeInitialIntent(), isNull);
    expect(host.takePendingNotices(), isEmpty);

    hub.flushBootstrap();
    await Future<void>.delayed(Duration.zero);

    expect(host.isReattach, isTrue);
    expect(reattachments, 1);
    expect(intents, const [UiLaunchIntentView.openSettings]);
    expect(notices, const [GlobalNoticeView.clipboardCleared()]);
  });

  test(
    'ignores out-of-order and duplicate DomainRevisions and isolates domains',
    () async {
      final hub = FakeUiPushHub();
      final platform = _DropPlatform();
      addTearDown(() async {
        hub.reset();
        await platform.close();
      });

      final host = EffectHost(
        platform,
        attachUiFn: hub.attach,
        detachUiFn: hub.detach,
      );
      addTearDown(host.dispose);

      var accessCount = 0;
      var workspaceCount = 0;
      var settingsCount = 0;
      var autofillCount = 0;
      var diagnosticsCount = 0;
      host.accessChanges.listen((_) => accessCount++);
      host.workspaceChanges.listen((_) => workspaceCount++);
      host.settingsChanges.listen((_) => settingsCount++);
      host.autofillChanges.listen((_) => autofillCount++);
      host.diagnosticsChanges.listen((_) => diagnosticsCount++);

      hub.emitDelta(revisions: _revs(settings: 3));
      hub.emitDelta(revisions: _revs(settings: 2));
      hub.emitDelta(revisions: _revs(settings: 3));
      hub.emitDelta(revisions: _revs(settings: 3, access: 1));
      await Future<void>.delayed(Duration.zero);

      expect(settingsCount, 1);
      expect(accessCount, 1);
      expect(workspaceCount, 0);
      expect(autofillCount, 0);
      expect(diagnosticsCount, 0);
    },
  );

  test('push stream drives notices and domain changes', () async {
    final hub = FakeUiPushHub();
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    addTearDown(host.dispose);

    final notices = <GlobalNoticeView>[];
    var accessChanges = 0;
    var workspaceChanges = 0;
    var settingsChanges = 0;
    var autofillChanges = 0;
    var diagnosticsChanges = 0;
    host.notices.listen(notices.add);
    host.accessChanges.listen((_) => accessChanges++);
    host.workspaceChanges.listen((_) => workspaceChanges++);
    host.settingsChanges.listen((_) => settingsChanges++);
    host.autofillChanges.listen((_) => autofillChanges++);
    host.diagnosticsChanges.listen((_) => diagnosticsChanges++);

    expect(notices, isEmpty);
    expect(accessChanges, 0);
    expect(workspaceChanges, 0);
    expect(settingsChanges, 0);
    expect(autofillChanges, 0);
    expect(diagnosticsChanges, 0);

    hub.emitDelta(
      revisions: _revs(access: 1),
      notices: const [GlobalNoticeView.locked(reason: LockReasonView.idle)],
    );
    await Future<void>.delayed(Duration.zero);

    expect(notices, const [
      GlobalNoticeView.locked(reason: LockReasonView.idle),
    ]);
    expect(accessChanges, 1);
  });

  test(
    'routes file drops with active drop context and clears on release',
    () async {
      final platform = _DropPlatform();
      final hub = FakeUiPushHub();
      addTearDown(() async {
        hub.reset();
        await platform.close();
      });
      final host = EffectHost(
        platform,
        attachUiFn: hub.attach,
        detachUiFn: hub.detach,
      );
      addTearDown(host.dispose);

      final oldTasks = <Future<FileDropOutcomeView>>[];
      final newTasks = <Future<FileDropOutcomeView>>[];
      const older = DropContextView.access();
      const newer = DropContextView.totpSetup(session: 's1', revision: 'r1');

      final releaseOld = host.pushDropContext(older, onDrop: oldTasks.add);
      final releaseNew = host.pushDropContext(newer, onDrop: newTasks.add);

      platform.drops.add(const DroppedFile('drop-a'));
      await Future<void>.delayed(Duration.zero);
      await host.drain();
      expect(api.drops, ['drop-a']);
      expect(oldTasks, isEmpty);
      expect(newTasks, hasLength(1));

      releaseOld();
      releaseNew();
      platform.drops.add(const DroppedFile('drop-b'));
      await Future<void>.delayed(Duration.zero);
      await host.drain();
      expect(api.drops, ['drop-a', 'drop-b']);
      expect(newTasks, hasLength(1));
    },
  );

  test('throttles activity reports to once per second', () async {
    var now = BigInt.from(5000);
    final platform = _DropPlatform();
    addTearDown(platform.close);
    final host = EffectHost(
      platform,
      observeSystemEvents: false,
      clock: () => now,
    );
    addTearDown(host.dispose);

    var events = 0;
    host.accessChanges.listen((_) => events++);
    host.workspaceChanges.listen((_) => events++);
    host.settingsChanges.listen((_) => events++);
    host.autofillChanges.listen((_) => events++);
    host.diagnosticsChanges.listen((_) => events++);
    await host.activity();
    now = BigInt.from(5500);
    await host.activity();
    now = BigInt.from(6000);
    await host.activity();
    await host.drain();
    expect(api.activityTimes, [BigInt.from(5000), BigInt.from(6000)]);
    expect(events, 0);
  });

  test('does not attach or detach when observeSystemEvents is false', () {
    var detached = false;
    final host = EffectHost(
      const PlatformChannel(),
      observeSystemEvents: false,
      detachUiFn: (_) => detached = true,
    );
    host.dispose();
    expect(detached, isFalse);
  });

  test('survives attachUi stream errors and close cleanly', () async {
    final controller = StreamController<UiPushFrameView>();
    final platform = _DropPlatform();
    addTearDown(platform.close);
    var detached = false;

    final host = EffectHost(
      platform,
      attachUiFn: (_) => controller.stream,
      detachUiFn: (_) => detached = true,
    );

    controller.addError(StateError('synthetic stream failure'));
    await controller.close();
    await Future<void>.delayed(Duration.zero);

    host.dispose();
    expect(detached, isTrue);
  });

  test(
    'asserts in debug when active host is used after push stream closes',
    () async {
      final controller = StreamController<UiPushFrameView>();
      final platform = _DropPlatform();
      addTearDown(platform.close);

      final host = EffectHost(
        platform,
        attachUiFn: (_) => controller.stream,
        detachUiFn: (_) {},
      );
      addTearDown(host.dispose);

      await controller.close();
      await host.bootstrapped;
      expect(host.isPushStreamClosed, isTrue);

      await expectLater(host.activity(), throwsA(isA<AssertionError>()));
      expect(
        () => host.submitAccessIntent(
          const AccessIntent(kind: AccessIntentKind.openFile),
        ),
        throwsA(isA<AssertionError>()),
      );
    },
  );

  test('disposing EffectHost from synchronous notices listener mid-batch does not throw and closes notices', () async {
    final hub = FakeUiPushHub();
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    final seen = <GlobalNoticeView>[];
    var noticesDone = false;
    var accessChanges = 0;
    host.notices.listen((notice) {
      seen.add(notice);
      host.dispose();
    }, onDone: () => noticesDone = true);
    host.accessChanges.listen((_) => accessChanges++);

    hub.emitDelta(
      revisions: _revs(access: 1),
      notices: const [
        GlobalNoticeView.clipboardCleared(),
        GlobalNoticeView.locked(reason: LockReasonView.idle),
      ],
    );
    await Future<void>.delayed(Duration.zero);

    expect(seen, const [GlobalNoticeView.clipboardCleared()]);
    expect(noticesDone, isTrue);
    expect(accessChanges, 1);
  });

  test('VaultEntriesUpdated emits on vaultEntriesChanges only and bumps zero domain streams', () async {
    final hub = FakeUiPushHub();
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    addTearDown(host.dispose);

    final notices = <GlobalNoticeView>[];
    var vaultEntriesCount = 0;
    var accessCount = 0;
    var workspaceCount = 0;
    var settingsCount = 0;
    var autofillCount = 0;
    var diagnosticsCount = 0;
    host.notices.listen(notices.add);
    host.vaultEntriesChanges.listen((_) => vaultEntriesCount++);
    host.accessChanges.listen((_) => accessCount++);
    host.workspaceChanges.listen((_) => workspaceCount++);
    host.settingsChanges.listen((_) => settingsCount++);
    host.autofillChanges.listen((_) => autofillCount++);
    host.diagnosticsChanges.listen((_) => diagnosticsCount++);

    hub.emitDelta(notices: const [GlobalNoticeView.vaultEntriesUpdated()]);
    await Future<void>.delayed(Duration.zero);

    expect(vaultEntriesCount, 1);
    expect(notices, isEmpty);
    expect(accessCount, 0);
    expect(workspaceCount, 0);
    expect(settingsCount, 0);
    expect(autofillCount, 0);
    expect(diagnosticsCount, 0);
  });

  test('bootstrapped completes after Frame 0 Bootstrap, immediately when unattached, and on dispose', () async {
    final hub = FakeUiPushHub()..bump(settings: true);
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: (id) => hub.attach(id, autoBootstrap: false),
      detachUiFn: hub.detach,
    );
    addTearDown(host.dispose);

    var done = false;
    unawaited(host.bootstrapped.then((_) => done = true));
    var settingsCount = 0;
    host.settingsChanges.listen((_) => settingsCount++);

    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);

    hub.flushBootstrap();
    await host.bootstrapped;
    await Future<void>.delayed(Duration.zero);
    expect(done, isTrue);
    expect(settingsCount, 1);

    // Unattached host completes immediately.
    final unattached = EffectHost(
      platform,
      observeSystemEvents: false,
      detachUiFn: (_) {},
    );
    addTearDown(unattached.dispose);
    var unattachedDone = false;
    unawaited(unattached.bootstrapped.then((_) => unattachedDone = true));
    await Future<void>.delayed(Duration.zero);
    expect(unattachedDone, isTrue);

    // Disposing before Bootstrap completes cleanly without hanging.
    final disposedEarly = EffectHost(
      platform,
      windowId: 'early',
      attachUiFn: (id) => hub.attach(id, autoBootstrap: false),
      detachUiFn: hub.detach,
    );
    var disposedDone = false;
    unawaited(disposedEarly.bootstrapped.then((_) => disposedDone = true));
    await Future<void>.delayed(Duration.zero);
    expect(disposedDone, isFalse);
    disposedEarly.dispose();
    await disposedEarly.bootstrapped;
    expect(disposedDone, isTrue);
  });
}
