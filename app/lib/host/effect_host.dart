import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart'
    show TargetPlatform, VoidCallback, debugPrint;
import 'package:flutter/services.dart';

import '../platform/platform_channel.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart' as remote;
import '../src/rust/api/session.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/ui.dart' as ui;
import '../src/rust/api/workspace_save.dart'
    show SaveEventView_RecentSaveFailed;

ui.GlobalNoticeView? eventToGlobalNotice(EventView event) => switch (event) {
  EventView_Locked(:final reason) => ui.GlobalNoticeView.locked(reason: reason),
  EventView_ClipboardCopied(:final source, :final field, :final clearAfterMs) =>
    ui.GlobalNoticeView.clipboardCopied(
      source: source,
      field: field,
      clearAfterMs: clearAfterMs,
    ),
  EventView_ClipboardCopyFailed() =>
    const ui.GlobalNoticeView.clipboardCopyFailed(),
  EventView_ClipboardCleared() => const ui.GlobalNoticeView.clipboardCleared(),
  EventView_WebsiteOpenFailed() =>
    const ui.GlobalNoticeView.websiteOpenFailed(),
  EventView_AttachmentExported() =>
    const ui.GlobalNoticeView.attachmentExported(),
  EventView_AttachmentExportFailed(:final error) =>
    ui.GlobalNoticeView.attachmentExportFailed(error: error),
  EventView_RecentSaveFailed() ||
  EventView_Save(
    event: SaveEventView_RecentSaveFailed(),
  ) => const ui.GlobalNoticeView.recentSaveFailed(),
  EventView_ConnectionFailed(:final error) =>
    ui.GlobalNoticeView.connectionFailed(error: error),
  EventView_RemoteBrowseFailed(:final error) =>
    ui.GlobalNoticeView.remoteBrowseFailed(error: error),
  EventView_CloseSaveSettled(:final requestId) =>
    ui.GlobalNoticeView.closeSaveSettled(requestId: requestId),
  _ => null,
};

BigInt _now() => BigInt.from(DateTime.now().millisecondsSinceEpoch);

bool usesDesktopWindows(TargetPlatform platform) => switch (platform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};

bool hasSystemMenuBar(TargetPlatform platform) =>
    platform == TargetPlatform.macOS;

bool supportsBrowserAutofill(TargetPlatform platform) =>
    platform == TargetPlatform.macOS ||
    platform == TargetPlatform.windows ||
    platform == TargetPlatform.linux;

bool supportsSystemAutofillSettings(TargetPlatform platform) =>
    supportsBrowserAutofill(platform) || platform == TargetPlatform.android;

String fileManagerRevealLabel(TargetPlatform platform) => switch (platform) {
  TargetPlatform.macOS => '在 Finder 中显示',
  TargetPlatform.windows => '在资源管理器中显示',
  _ => '在文件管理器中显示',
};

class _DropRegistration {
  const _DropRegistration(this.context, this.onDrop);

  final DropContextView context;
  final void Function(Future<List<EventView>> task)? onDrop;
}

class EffectHost {
  EffectHost(
    this._platform, {
    this.windowId = 'main',
    bool observeSystemEvents = true,
    bool observeFileDrops = true,
    BigInt Function()? clock,
    Stream<ui.UiPushFrameView> Function(String windowId)? attachUiFn,
    void Function(String windowId)? detachUiFn,
    // ignore: prefer_initializing_formals
  }) : _clock = clock,
       _detachUiFn = detachUiFn ?? _defaultDetachUi {
    final shouldAttach = attachUiFn != null || observeSystemEvents;
    if (shouldAttach) {
      final attach = attachUiFn ?? _defaultAttachUi;
      // Atomic attach emits UiPushFrameView.bootstrap as frame #0.
      _attached = true;
      _uiSub = attach(windowId)
          .listen(_onPushFrame, onError: _streamError('ui'));
    }
    if (observeSystemEvents && observeFileDrops) {
      _drops = _platform.fileDrops().listen((file) {
        if (_disposed) return;
        final active = _dropRegistration;
        final task = run(
          fileDropped(handle: file.handle, context: active?.context),
        );
        active?.onDrop?.call(task);
      }, onError: _streamError('fileDrops'));
    }
  }

  static Stream<ui.UiPushFrameView> _defaultAttachUi(String windowId) =>
      ui.attachUi(windowId: windowId);

  static void _defaultDetachUi(String windowId) =>
      ui.detachUi(windowId: windowId);

  static const _maxSeenSeqs = 64;
  static final _activityInterval = BigInt.from(1000);

  final PlatformChannel _platform;
  final String windowId;
  final BigInt Function()? _clock;
  final void Function(String windowId) _detachUiFn;

  // Deliver events and notices synchronously before the caller starts its next action.
  final _events = StreamController<EventView>.broadcast(sync: true);
  final _notices = StreamController<ui.GlobalNoticeView>.broadcast(sync: true);
  final _accessChanges = StreamController<void>.broadcast();
  final _workspaceChanges = StreamController<void>.broadcast();
  final _settingsChanges = StreamController<void>.broadcast();
  final _autofillChanges = StreamController<void>.broadcast();
  final _diagnosticsChanges = StreamController<void>.broadcast();
  final _intents = StreamController<ui.UiLaunchIntentView>.broadcast();
  final _reattachments = StreamController<void>.broadcast();
  final _accepted = <Future<List<EventView>>>{};
  final _disposers = <VoidCallback>[];
  final _seenSeqs = HashSet<BigInt>();
  final _seenSeqOrder = Queue<BigInt>();

  StreamSubscription<ui.UiPushFrameView>? _uiSub;
  StreamSubscription<DroppedFile>? _drops;
  _DropRegistration? _dropRegistration;
  bool _attached = false;
  bool _disposed = false;
  int _syncDispatchDepth = 0;
  BigInt? _lastActivityMs;
  BigInt _stateSeq = BigInt.zero;
  BigInt _seenAccess = BigInt.zero;
  BigInt _seenWorkspace = BigInt.zero;
  BigInt _seenSettings = BigInt.zero;
  BigInt _seenAutofill = BigInt.zero;
  BigInt _seenDiagnostics = BigInt.zero;
  ui.UiLaunchIntentView? _initialIntent;
  bool _initialIntentConsumed = false;
  List<ui.GlobalNoticeView> _pendingNotices = const [];
  bool _pendingNoticesConsumed = false;
  bool _isReattach = false;

  Stream<EventView> get events => _events.stream;
  Stream<ui.GlobalNoticeView> get notices => _notices.stream;
  Stream<void> get accessChanges => _accessChanges.stream;
  Stream<void> get workspaceChanges => _workspaceChanges.stream;
  Stream<void> get settingsChanges => _settingsChanges.stream;
  Stream<void> get autofillChanges => _autofillChanges.stream;
  Stream<void> get diagnosticsChanges => _diagnosticsChanges.stream;
  Stream<ui.UiLaunchIntentView> get intents => _intents.stream;
  Stream<void> get reattachments => _reattachments.stream;
  BigInt get stateSeq => _stateSeq;
  ui.UiLaunchIntentView? get initialIntent => _initialIntent;
  List<ui.GlobalNoticeView> get pendingNotices =>
      List.unmodifiable(_pendingNotices);
  bool get isReattach => _isReattach;

  ui.UiLaunchIntentView? takeInitialIntent() {
    _initialIntentConsumed = true;
    final intent = _initialIntent;
    _initialIntent = null;
    return intent;
  }

  List<ui.GlobalNoticeView> takePendingNotices() {
    _pendingNoticesConsumed = true;
    if (_pendingNotices.isEmpty) return const [];
    final notices = _pendingNotices;
    _pendingNotices = const [];
    return notices;
  }

  void addDisposer(VoidCallback disposer) {
    if (_disposed) {
      disposer();
      return;
    }
    _disposers.add(disposer);
  }

  VoidCallback pushDropContext(
    DropContextView context, {
    void Function(Future<List<EventView>> task)? onDrop,
  }) {
    final registration = _DropRegistration(context, onDrop);
    _dropRegistration = registration;
    var released = false;
    return () {
      if (released) return;
      released = true;
      if (identical(_dropRegistration, registration)) _dropRegistration = null;
    };
  }

  void Function(Object error, StackTrace stack) _streamError(String label) =>
      (Object error, StackTrace stack) {
        if (error is! MissingPluginException) {
          debugPrint('EffectHost $label stream error: ${error.runtimeType}');
        }
      };

  bool _recordSeq(BigInt seq) {
    if (seq == BigInt.zero) return true;
    if (seq > _stateSeq) _stateSeq = seq;
    if (!_seenSeqs.add(seq)) return false;
    _seenSeqOrder.addLast(seq);
    while (_seenSeqOrder.length > _maxSeenSeqs) {
      _seenSeqs.remove(_seenSeqOrder.removeFirst());
    }
    return true;
  }

  void _emitEventSync(EventView event) {
    if (_disposed) return;
    _syncDispatchDepth++;
    try {
      _events.add(event);
    } finally {
      _syncDispatchDepth--;
      if (_disposed && _syncDispatchDepth == 0) {
        _closeSyncControllers();
      }
    }
  }

  void _emitNoticeSync(ui.GlobalNoticeView notice) {
    if (_disposed) return;
    _syncDispatchDepth++;
    try {
      _notices.add(notice);
    } finally {
      _syncDispatchDepth--;
      if (_disposed && _syncDispatchDepth == 0) {
        _closeSyncControllers();
      }
    }
  }

  void _closeSyncControllers() {
    if (!_events.isClosed) _events.close();
    if (!_notices.isClosed) _notices.close();
  }

  void _dispatchDomains(bool changed, List<ui.UiDomainView> domains) {
    if (_disposed) return;
    assert(
      !changed || domains.isNotEmpty,
      'UiUpdate/CommandResult with changed=true must declare explicit UiDomainView targets',
    );
    if (domains.isEmpty) return;
    for (final domain in domains) {
      if (_disposed) return;
      switch (domain) {
        case ui.UiDomainView.access:
          _accessChanges.add(null);
        case ui.UiDomainView.workspace:
          _workspaceChanges.add(null);
        case ui.UiDomainView.settings:
          _settingsChanges.add(null);
        case ui.UiDomainView.autofill:
          _autofillChanges.add(null);
        case ui.UiDomainView.diagnostics:
          _diagnosticsChanges.add(null);
      }
    }
  }

  void _applyRevisions(ui.DomainRevisionsView incoming) {
    if (_disposed) return;
    if (incoming.access > _seenAccess) {
      _seenAccess = incoming.access;
      _accessChanges.add(null);
    }
    if (!_disposed && incoming.workspace > _seenWorkspace) {
      _seenWorkspace = incoming.workspace;
      _workspaceChanges.add(null);
    }
    if (!_disposed && incoming.settings > _seenSettings) {
      _seenSettings = incoming.settings;
      _settingsChanges.add(null);
    }
    if (!_disposed && incoming.autofill > _seenAutofill) {
      _seenAutofill = incoming.autofill;
      _autofillChanges.add(null);
    }
    if (!_disposed && incoming.diagnostics > _seenDiagnostics) {
      _seenDiagnostics = incoming.diagnostics;
      _diagnosticsChanges.add(null);
    }
  }

  void _onPushFrame(ui.UiPushFrameView frame) {
    if (_disposed) return;
    switch (frame) {
      case ui.UiPushFrameView_Bootstrap(
        :final revisions,
        :final initialIntent,
        :final pendingNotices,
        :final isReattach,
      ):
        _applyRevisions(revisions);
        _isReattach = isReattach;
        if (isReattach && !_disposed) {
          _reattachments.add(null);
        }
        if (!_disposed && initialIntent != null) {
          if (_initialIntentConsumed) {
            _intents.add(initialIntent);
          } else {
            _initialIntent = initialIntent;
          }
        }
        if (!_disposed && pendingNotices.isNotEmpty) {
          if (_pendingNoticesConsumed) {
            for (final notice in pendingNotices) {
              if (_disposed) return;
              _emitNoticeSync(notice);
            }
          } else {
            _pendingNotices = [..._pendingNotices, ...pendingNotices];
          }
        }
      case ui.UiPushFrameView_Delta(
        :final revisions,
        :final notices,
        :final intent,
      ):
        _applyRevisions(revisions);
        for (final notice in notices) {
          if (_disposed) return;
          _emitNoticeSync(notice);
        }
        if (!_disposed && intent != null) {
          _intents.add(intent);
        }
    }
  }

  Future<List<EventView>> run(FutureOr<ui.CommandResultView> response) {
    final task = _accept(response);
    _accepted.add(task);
    return task.whenComplete(() => _accepted.remove(task));
  }

  Future<List<EventView>> _accept(
    FutureOr<ui.CommandResultView> response,
  ) async {
    final result = await response;
    if (_disposed) return result.events;
    if (_attached) {
      // Push stream is the sole driver of *Changes and _notices when attached.
      // Forward only non-global events on the legacy _events stream until PR-2.
      for (final event in result.events) {
        if (_disposed) return result.events;
        if (eventToGlobalNotice(event) == null) {
          _emitEventSync(event);
        }
      }
      return result.events;
    }
    final hasPayload =
        result.changed || result.domains.isNotEmpty || result.events.isNotEmpty;
    if (hasPayload && _recordSeq(result.stateSeq)) {
      for (final event in result.events) {
        if (_disposed) return result.events;
        _emitEventSync(event);
        final notice = eventToGlobalNotice(event);
        if (notice != null && !_disposed) {
          _emitNoticeSync(notice);
        }
      }
      if (!_disposed) {
        _dispatchDomains(result.changed, result.domains);
      }
    }
    return result.events;
  }

  Future<List<EventView>> submitAccessIntent(AccessIntent intent) => _disposed
      ? Future<List<EventView>>.value(const [])
      : run(submitAccessAt(intent: intent, nowMs: _clock?.call()));

  Future<List<EventView>> openRemoteVaultAt({
    required String connectionId,
    required String path,
    String? fileId,
  }) => _disposed
      ? Future<List<EventView>>.value(const [])
      : run(
          remote.openRemoteVault(
            connectionId: connectionId,
            path: path,
            fileId: fileId,
            nowMs: _clock?.call(),
          ),
        );

  /// Reports user activity at most once per second.
  Future<void> activity() async {
    if (_disposed) return;
    final clock = _clock;
    final now = clock != null ? clock() : _now();
    final last = _lastActivityMs;
    if (last != null && now >= last && now - last < _activityInterval) return;
    _lastActivityMs = now;
    await run(reportActivity(nowMs: clock?.call()));
  }

  Future<void> drain() async {
    while (_accepted.isNotEmpty) {
      await Future.wait(_accepted.toList());
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final disposers = List<VoidCallback>.of(_disposers);
    _disposers.clear();
    for (final disposer in disposers) {
      disposer();
    }
    final uiSub = _uiSub;
    _uiSub = null;
    if (uiSub != null) unawaited(uiSub.cancel());
    final drops = _drops;
    _drops = null;
    if (drops != null) unawaited(drops.cancel());
    _dropRegistration = null;
    if (_attached) {
      _attached = false;
      _detachUiFn(windowId);
    }
    if (_syncDispatchDepth == 0) {
      _closeSyncControllers();
    }
    _accessChanges.close();
    _workspaceChanges.close();
    _settingsChanges.close();
    _autofillChanges.close();
    _diagnosticsChanges.close();
    _intents.close();
    _reattachments.close();
  }
}
