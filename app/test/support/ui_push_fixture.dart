import 'dart:async';

import 'package:keeva/src/rust/api/ui.dart';

class _SinkEntry {
  _SinkEntry(this.sink, {required this.bootstrapped});

  final MultiStreamController<UiPushFrameView> sink;
  bool bootstrapped;
}

class FakeUiPushHub {
  static const mainWindowId = 'main';
  static const maxPendingNotices = 16;

  BigInt _access = BigInt.zero;
  BigInt _workspace = BigInt.zero;
  BigInt _settings = BigInt.zero;
  BigInt _autofill = BigInt.zero;
  BigInt _diagnostics = BigInt.zero;
  BigInt _update = BigInt.zero;

  UiLaunchIntentView? _pendingIntent;
  final List<GlobalNoticeView> _pendingNotices = [];
  bool _isReattach = false;
  bool _hasEverAttachedMain = false;

  final Map<String, _SinkEntry> _sinks = {};
  final List<String> calls = [];

  DomainRevisionsView get revisions => DomainRevisionsView(
    access: _access,
    workspace: _workspace,
    settings: _settings,
    autofill: _autofill,
    diagnostics: _diagnostics,
    update: _update,
  );

  bool get isMainAttached => _sinks.containsKey(mainWindowId);

  void setPending({
    UiLaunchIntentView? initialIntent,
    List<GlobalNoticeView> pendingNotices = const [],
    bool? isReattach,
  }) {
    _pendingIntent = initialIntent;
    _pendingNotices
      ..clear()
      ..addAll(pendingNotices);
    if (isReattach != null) {
      _isReattach = isReattach;
      _hasEverAttachedMain = isReattach;
    }
  }

  Stream<UiPushFrameView> attach(String windowId, {bool autoBootstrap = true}) {
    calls.add('attach:$windowId');
    return Stream<UiPushFrameView>.multi((sink) {
      final entry = _SinkEntry(sink, bootstrapped: false);
      _sinks[windowId] = entry;
      if (autoBootstrap) {
        _emitBootstrap(windowId, entry);
      }
      sink.onCancel = () {
        if (identical(_sinks[windowId], entry)) {
          _sinks.remove(windowId);
        }
      };
    });
  }

  void flushBootstrap([String windowId = mainWindowId]) {
    final entry = _sinks[windowId];
    if (entry == null || entry.bootstrapped) return;
    _emitBootstrap(windowId, entry);
  }

  void _emitBootstrap(String windowId, _SinkEntry entry) {
    entry.bootstrapped = true;
    final isMain = windowId == mainWindowId;
    final isReattach = isMain ? (_isReattach || _hasEverAttachedMain) : false;
    UiLaunchIntentView? intent;
    List<GlobalNoticeView> notices = const [];
    if (isMain) {
      _hasEverAttachedMain = true;
      _isReattach = false;
      intent = _pendingIntent;
      _pendingIntent = null;
      if (_pendingNotices.isNotEmpty) {
        notices = List<GlobalNoticeView>.of(_pendingNotices);
        _pendingNotices.clear();
      }
    }
    entry.sink.add(
      UiPushFrameView.bootstrap(
        revisions: revisions,
        initialIntent: intent,
        pendingNotices: notices,
        isReattach: isReattach,
      ),
    );
  }

  void detach(String windowId) {
    calls.add('detach:$windowId');
    final entry = _sinks.remove(windowId);
    if (entry != null) {
      unawaited(entry.sink.close());
    }
  }

  void bump({
    bool access = false,
    bool workspace = false,
    bool settings = false,
    bool autofill = false,
    bool diagnostics = false,
    bool update = false,
  }) {
    if (access) _access += BigInt.one;
    if (workspace) _workspace += BigInt.one;
    if (settings) _settings += BigInt.one;
    if (autofill) _autofill += BigInt.one;
    if (diagnostics) _diagnostics += BigInt.one;
    if (update) _update += BigInt.one;
    if (!access &&
        !workspace &&
        !settings &&
        !autofill &&
        !diagnostics &&
        !update) {
      return;
    }
    _broadcastDelta();
  }

  void bumpAll() => bump(
    access: true,
    workspace: true,
    settings: true,
    autofill: true,
    diagnostics: true,
    update: true,
  );

  void emitDelta({
    DomainRevisionsView? revisions,
    List<GlobalNoticeView> notices = const [],
    UiLaunchIntentView? intent,
  }) {
    final frame = UiPushFrameView.delta(
      revisions: revisions ?? this.revisions,
      notices: notices,
      intent: intent,
    );
    for (final entry in _sinks.values.toList(growable: false)) {
      entry.sink.add(frame);
    }
  }

  void emitNotice(GlobalNoticeView notice) {
    if (!isMainAttached && _isBufferable(notice)) {
      if (_pendingNotices.length >= maxPendingNotices) {
        _pendingNotices.removeAt(0);
      }
      _pendingNotices.add(notice);
    }
    _broadcastDelta(notices: [notice]);
  }

  void emitIntent(UiLaunchIntentView intent) {
    final entry = _sinks[mainWindowId];
    if (entry == null) {
      _pendingIntent = intent;
      return;
    }
    entry.sink.add(
      UiPushFrameView.delta(
        revisions: revisions,
        notices: const [],
        intent: intent,
      ),
    );
  }

  void _broadcastDelta({List<GlobalNoticeView> notices = const []}) {
    final frame = UiPushFrameView.delta(
      revisions: revisions,
      notices: notices,
      intent: null,
    );
    for (final entry in _sinks.values.toList(growable: false)) {
      entry.sink.add(frame);
    }
  }

  static bool _isBufferable(GlobalNoticeView notice) => switch (notice) {
    GlobalNoticeView_Locked() ||
    GlobalNoticeView_ClipboardCleared() ||
    GlobalNoticeView_RecentSaveFailed() ||
    GlobalNoticeView_ConnectionFailed() => true,
    _ => false,
  };

  void reset() {
    for (final entry in _sinks.values.toList(growable: false)) {
      unawaited(entry.sink.close());
    }
    _sinks.clear();
    _access = BigInt.zero;
    _workspace = BigInt.zero;
    _settings = BigInt.zero;
    _autofill = BigInt.zero;
    _diagnostics = BigInt.zero;
    _pendingIntent = null;
    _pendingNotices.clear();
    _isReattach = false;
    _hasEverAttachedMain = false;
    calls.clear();
  }
}
