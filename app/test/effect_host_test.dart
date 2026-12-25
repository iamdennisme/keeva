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
}) => DomainRevisionsView(
  access: BigInt.from(access),
  workspace: BigInt.from(workspace),
  settings: BigInt.from(settings),
  autofill: BigInt.from(autofill),
  diagnostics: BigInt.from(diagnostics),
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

  test('when attached, push stream is sole driver of notices and domain changes while non-global events pass through', () async {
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
    final events = <EventView>[];
    var accessChanges = 0;
    host.notices.listen(notices.add);
    host.events.listen(events.add);
    host.accessChanges.listen((_) => accessChanges++);

    hub.emitDelta(
      revisions: _revs(access: 1),
      notices: const [GlobalNoticeView.locked(reason: LockReasonView.idle)],
    );
    final returned = await host.run(
      commandResult(
        stateSeq: BigInt.from(7),
        changed: true,
        domains: const [UiDomainView.access],
        events: const [
          EventView.locked(reason: LockReasonView.idle),
          EventView.created(),
        ],
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(returned, const [
      EventView.locked(reason: LockReasonView.idle),
      EventView.created(),
    ]);
    expect(notices, const [
      GlobalNoticeView.locked(reason: LockReasonView.idle),
    ]);
    expect(events, const [EventView.created()]);
    expect(accessChanges, 1);
  });

  test(
    'unattached legacy path deduplicates stateSeq and bridges global notices',
    () async {
      final platform = _DropPlatform();
      addTearDown(platform.close);
      final host = EffectHost(platform, observeSystemEvents: false);
      addTearDown(host.dispose);

      final events = <EventView>[];
      final notices = <GlobalNoticeView>[];
      var changes = 0;
      host.events.listen(events.add);
      host.notices.listen(notices.add);
      host.accessChanges.listen((_) => changes++);

      await host.run(
        commandResult(
          stateSeq: BigInt.from(7),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.clipboardCleared()],
        ),
      );
      await host.run(
        commandResult(
          stateSeq: BigInt.from(7),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.clipboardCleared()],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(events, const [EventView.clipboardCleared()]);
      expect(notices, const [GlobalNoticeView.clipboardCleared()]);
      expect(changes, 1);
    },
  );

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

      final oldTasks = <Future<List<EventView>>>[];
      final newTasks = <Future<List<EventView>>>[];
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

    final events = <EventView>[];
    host.events.listen(events.add);

    controller.addError(StateError('synthetic stream failure'));
    await controller.close();
    await Future<void>.delayed(Duration.zero);

    await host.run(commandResult(events: const [EventView.created()]));
    expect(events, const [EventView.created()]);

    host.dispose();
    expect(detached, isTrue);
  });

  // Legacy !_attached regression test; PR-2 deletes this alongside _seenSeqs.
  test('empty no-op CommandResultView never poisons stateSeq for subsequent CommandResultView', () async {
    final platform = _DropPlatform();
    addTearDown(platform.close);
    final host = EffectHost(platform, observeSystemEvents: false);
    addTearDown(host.dispose);

    var settingsChanges = 0;
    host.settingsChanges.listen((_) => settingsChanges++);

    await host.run(
      commandResult(
        stateSeq: BigInt.from(11),
        changed: false,
        domains: const [],
        events: const [],
      ),
    );
    await host.run(
      commandResult(
        stateSeq: BigInt.from(11),
        changed: true,
        domains: const [UiDomainView.settings],
        events: const [],
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(settingsChanges, 1);
    expect(host.stateSeq, BigInt.from(11));
  });

  test('disposing EffectHost from synchronous events listener mid-batch does not throw', () async {
    final hub = FakeUiPushHub();
    final platform = _DropPlatform();
    addTearDown(() async {
      hub.reset();
      await platform.close();
    });

    final attachedHost = EffectHost(
      platform,
      attachUiFn: hub.attach,
      detachUiFn: hub.detach,
    );
    final attachedSeen = <EventView>[];
    attachedHost.events.listen((event) {
      attachedSeen.add(event);
      attachedHost.dispose();
    });
    await attachedHost.run(
      commandResult(events: const [EventView.created(), EventView.unlocked()]),
    );
    expect(attachedSeen, const [EventView.created()]);

    final legacyHost = EffectHost(platform, observeSystemEvents: false);
    final legacySeen = <EventView>[];
    final legacyNotices = <GlobalNoticeView>[];
    var legacyChanges = 0;
    legacyHost.events.listen((event) {
      legacySeen.add(event);
      legacyHost.dispose();
    });
    legacyHost.notices.listen(legacyNotices.add);
    legacyHost.accessChanges.listen((_) => legacyChanges++);
    await legacyHost.run(
      commandResult(
        stateSeq: BigInt.from(12),
        changed: true,
        domains: const [UiDomainView.access],
        events: const [EventView.clipboardCleared(), EventView.created()],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(legacySeen, const [EventView.clipboardCleared()]);
    expect(legacyNotices, isEmpty);
    expect(legacyChanges, 0);
  });

  test('asserts when changed=true omits explicit UiDomainView targets on unattached legacy path', () async {
    final platform = _DropPlatform();
    addTearDown(platform.close);
    final host = EffectHost(platform, observeSystemEvents: false);
    addTearDown(host.dispose);

    await expectLater(
      host.run(
        CommandResultView(
          stateSeq: BigInt.from(99),
          changed: true,
          domains: const [],
          events: const [],
        ),
      ),
      throwsA(isA<AssertionError>()),
    );
  });
}
