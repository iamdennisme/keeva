import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keeva/host/effect_host.dart';
import 'package:keeva/platform/platform_channel.dart';
import 'package:keeva/src/rust/api/access.dart';
import 'package:keeva/src/rust/api/session_views.dart';
import 'package:keeva/src/rust/api/ui.dart';
import 'package:keeva/src/rust/frb_generated.dart';

import 'support/access_fixture.dart';

class _DropPlatform extends PlatformChannel {
  final drops = StreamController<DroppedFile>.broadcast();

  @override
  Stream<DroppedFile> fileDrops() => drops.stream;

  Future<void> close() => drops.close();
}

void main() {
  final api = AccessFixture();
  RustLib.initMock(api: api);

  setUp(() {
    api.drops.clear();
  });

  test(
    'subscribes before taking bootstrap and exposes initial state',
    () async {
      final calls = <String>[];
      final updates = StreamController<UiUpdateView>.broadcast();
      final platform = _DropPlatform();
      addTearDown(() async {
        await updates.close();
        await platform.close();
      });

      final host = EffectHost(
        platform,
        windowId: 'main',
        attachUiFn: (id) {
          calls.add('attach:$id');
          return updates.stream;
        },
        takeUiBootstrapFn: (id) {
          calls.add('bootstrap:$id');
          return UiBootstrapView(
            stateSeq: BigInt.from(4),
            initialIntent: UiLaunchIntentView.openGenerator,
            pendingNotices: const [
              EventView.locked(reason: LockReasonView.idle),
              EventView.clipboardCleared(),
            ],
            isReattach: true,
          );
        },
        detachUiFn: (id) => calls.add('detach:$id'),
      );

      expect(calls, ['attach:main', 'bootstrap:main']);
      expect(host.stateSeq, BigInt.from(4));
      expect(host.isReattach, isTrue);
      expect(host.initialIntent, UiLaunchIntentView.openGenerator);
      expect(host.pendingNotices, hasLength(2));
      expect(host.takeInitialIntent(), UiLaunchIntentView.openGenerator);
      expect(host.takeInitialIntent(), isNull);
      expect(host.takePendingNotices(), hasLength(2));
      expect(host.takePendingNotices(), isEmpty);

      host.dispose();
      expect(calls, ['attach:main', 'bootstrap:main', 'detach:main']);
      host.dispose();
      expect(calls.where((c) => c == 'detach:main'), hasLength(1));
    },
  );

  test('forwards pushed UiUpdateView events, changes, and intents', () async {
    final updates = StreamController<UiUpdateView>.broadcast();
    final platform = _DropPlatform();
    addTearDown(() async {
      await updates.close();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: (_) => updates.stream,
      takeUiBootstrapFn: (_) => UiBootstrapView(
        stateSeq: BigInt.zero,
        pendingNotices: const [],
        isReattach: false,
      ),
      detachUiFn: (_) {},
    );
    addTearDown(host.dispose);

    final events = <EventView>[];
    final intents = <UiLaunchIntentView>[];
    var changes = 0;
    host.events.listen(events.add);
    host.intents.listen(intents.add);
    host.accessChanges.listen((_) => changes++);

    updates.add(
      UiUpdateView(
        stateSeq: BigInt.from(10),
        changed: true,
        domains: UiDomainView.values,
        events: const [EventView.unlocked()],
        intent: UiLaunchIntentView.openMain,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(host.stateSeq, BigInt.from(10));
    expect(events, const [EventView.unlocked()]);
    expect(changes, 1);
    expect(intents, const [UiLaunchIntentView.openMain]);
  });

  test(
    'deduplicates CommandResultView and UiUpdateView with same stateSeq',
    () async {
      final updates = StreamController<UiUpdateView>.broadcast();
      final platform = _DropPlatform();
      addTearDown(() async {
        await updates.close();
        await platform.close();
      });

      final host = EffectHost(
        platform,
        attachUiFn: (_) => updates.stream,
        takeUiBootstrapFn: (_) => UiBootstrapView(
          stateSeq: BigInt.zero,
          pendingNotices: const [],
          isReattach: false,
        ),
        detachUiFn: (_) {},
      );
      addTearDown(host.dispose);

      final events = <EventView>[];
      var changes = 0;
      host.events.listen(events.add);
      host.accessChanges.listen((_) => changes++);

      // Command resolves first with seq 7, then push arrives with seq 7.
      final returned = await host.run(
        commandResult(
          stateSeq: BigInt.from(7),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.clipboardCleared()],
        ),
      );
      updates.add(
        UiUpdateView(
          stateSeq: BigInt.from(7),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.clipboardCleared()],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(returned, const [EventView.clipboardCleared()]);
      expect(events, const [EventView.clipboardCleared()]);
      expect(changes, 1);

      // Push arrives first with seq 8, then command resolves with seq 8.
      updates.add(
        UiUpdateView(
          stateSeq: BigInt.from(8),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.unlocked()],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final returned2 = await host.run(
        commandResult(
          stateSeq: BigInt.from(8),
          changed: true,
          domains: const [UiDomainView.access],
          events: const [EventView.unlocked()],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(returned2, const [EventView.unlocked()]);
      expect(events, const [
        EventView.clipboardCleared(),
        EventView.unlocked(),
      ]);
      expect(changes, 2);
    },
  );

  test('empty no-op CommandResultView never poisons stateSeq for subsequent UiUpdateView', () async {
    final updates = StreamController<UiUpdateView>.broadcast();
    final platform = _DropPlatform();
    addTearDown(() async {
      await updates.close();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: (_) => updates.stream,
      takeUiBootstrapFn: (_) => UiBootstrapView(
        stateSeq: BigInt.zero,
        pendingNotices: const [],
        isReattach: false,
      ),
      detachUiFn: (_) {},
    );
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
    updates.add(
      UiUpdateView(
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

  test(
    'routes file drops with active drop context and clears on release',
    () async {
      final platform = _DropPlatform();
      addTearDown(platform.close);
      final host = EffectHost(
        platform,
        attachUiFn: (_) => const Stream.empty(),
        takeUiBootstrapFn: (_) => UiBootstrapView(
          stateSeq: BigInt.zero,
          pendingNotices: const [],
          isReattach: false,
        ),
        detachUiFn: (_) {},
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

  test('isolates domain-scoped UiUpdateView notifications', () async {
    final updates = StreamController<UiUpdateView>.broadcast();
    final platform = _DropPlatform();
    addTearDown(() async {
      await updates.close();
      await platform.close();
    });

    final host = EffectHost(
      platform,
      attachUiFn: (_) => updates.stream,
      takeUiBootstrapFn: (_) => UiBootstrapView(
        stateSeq: BigInt.zero,
        pendingNotices: const [],
        isReattach: false,
      ),
      detachUiFn: (_) {},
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

    updates.add(
      UiUpdateView(
        stateSeq: BigInt.from(20),
        changed: true,
        domains: const [UiDomainView.settings],
        events: const [],
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(settingsCount, 1);
    expect(accessCount, 0);
    expect(workspaceCount, 0);
    expect(autofillCount, 0);
    expect(diagnosticsCount, 0);
  });

  test(
    'asserts when changed=true omits explicit UiDomainView targets',
    () async {
      final platform = _DropPlatform();
      addTearDown(platform.close);
      final host = EffectHost(
        platform,
        attachUiFn: (_) => const Stream.empty(),
        takeUiBootstrapFn: (_) => UiBootstrapView(
          stateSeq: BigInt.zero,
          pendingNotices: const [],
          isReattach: false,
        ),
        detachUiFn: (_) {},
      );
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
    },
  );
}
