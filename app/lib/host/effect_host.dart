import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart'
    show TargetPlatform, VoidCallback, debugPrint, visibleForTesting;
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../platform/platform_channel.dart';
import '../src/rust/api/access.dart';
import '../src/rust/api/remote.dart' as remote;
import '../src/rust/api/session.dart';
import '../src/rust/api/ui.dart' as ui;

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

String fileManagerRevealLabel(
  TargetPlatform platform, {
  AppLocalizations? l10n,
}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (platform) {
    TargetPlatform.macOS => l.hostRevealInFinder,
    TargetPlatform.windows => l.hostRevealInExplorer,
    _ => l.hostRevealInFileManager,
  };
}

class _DropRegistration {
  const _DropRegistration(this.context, this.onDrop);

  final DropContextView context;
  final void Function(Future<FileDropOutcomeView> task)? onDrop;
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
      _uiSub = attach(windowId).listen(
        _onPushFrame,
        onError: _streamError('ui'),
        onDone: () {
          if (!_disposed) _pushStreamClosed = true;
          if (!_bootstrapped.isCompleted) _bootstrapped.complete();
        },
      );
    } else if (!_bootstrapped.isCompleted) {
      _bootstrapped.complete();
    }
    if (observeSystemEvents && observeFileDrops) {
      _drops = _platform.fileDrops().listen((file) {
        if (_disposed) return;
        final active = _dropRegistration;
        final task = fileDropped(handle: file.handle, context: active?.context);
        _inFlightDrops.add(task);
        final tracked = task.whenComplete(() => _inFlightDrops.remove(task));
        active?.onDrop?.call(tracked);
      }, onError: _streamError('fileDrops'));
    }
  }

  static Stream<ui.UiPushFrameView> _defaultAttachUi(String windowId) =>
      ui.attachUi(windowId: windowId);

  static void _defaultDetachUi(String windowId) =>
      ui.detachUi(windowId: windowId);

  static final _activityInterval = BigInt.from(1000);

  final PlatformChannel _platform;
  final String windowId;
  final BigInt Function()? _clock;
  final void Function(String windowId) _detachUiFn;

  // Deliver notices synchronously before the caller starts its next action.
  final _notices = StreamController<ui.GlobalNoticeView>.broadcast(sync: true);
  final _accessChanges = StreamController<void>.broadcast();
  final _workspaceChanges = StreamController<void>.broadcast();
  final _vaultEntriesChanges = StreamController<void>.broadcast();
  final _settingsChanges = StreamController<void>.broadcast();
  final _autofillChanges = StreamController<void>.broadcast();
  final _diagnosticsChanges = StreamController<void>.broadcast();
  final _updateChanges = StreamController<void>.broadcast();
  final _intents = StreamController<ui.UiLaunchIntentView>.broadcast();
  final _reattachments = StreamController<void>.broadcast();
  final _bootstrapped = Completer<void>();
  final _inFlightDrops = <Future<FileDropOutcomeView>>{};
  final _disposers = <VoidCallback>[];
  VoidCallback? _updateInstallPreparer;

  StreamSubscription<ui.UiPushFrameView>? _uiSub;
  StreamSubscription<DroppedFile>? _drops;
  _DropRegistration? _dropRegistration;
  bool _attached = false;
  bool _disposed = false;
  bool _pushStreamClosed = false;
  bool _loggedPushStreamClosed = false;
  int _syncDispatchDepth = 0;
  BigInt? _lastActivityMs;
  BigInt _seenAccess = BigInt.zero;
  BigInt _seenWorkspace = BigInt.zero;
  BigInt _seenSettings = BigInt.zero;
  BigInt _seenAutofill = BigInt.zero;
  BigInt _seenDiagnostics = BigInt.zero;
  BigInt _seenUpdate = BigInt.zero;
  ui.UiLaunchIntentView? _initialIntent;
  bool _initialIntentConsumed = false;
  List<ui.GlobalNoticeView> _pendingNotices = const [];
  bool _pendingNoticesConsumed = false;
  bool _isReattach = false;

  Stream<ui.GlobalNoticeView> get notices => _notices.stream;
  Stream<void> get accessChanges => _accessChanges.stream;

  @visibleForTesting
  bool get isPushStreamClosed => _pushStreamClosed;

  Stream<void> get workspaceChanges => _workspaceChanges.stream;
  Stream<void> get vaultEntriesChanges => _vaultEntriesChanges.stream;
  Stream<void> get settingsChanges => _settingsChanges.stream;
  Stream<void> get autofillChanges => _autofillChanges.stream;
  Stream<void> get diagnosticsChanges => _diagnosticsChanges.stream;
  Stream<void> get updateChanges => _updateChanges.stream;
  Stream<ui.UiLaunchIntentView> get intents => _intents.stream;
  Stream<void> get reattachments => _reattachments.stream;
  Future<void> get bootstrapped => _bootstrapped.future;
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

  VoidCallback registerUpdateInstallPreparer(VoidCallback preparer) {
    _updateInstallPreparer = preparer;
    return () {
      if (identical(_updateInstallPreparer, preparer)) {
        _updateInstallPreparer = null;
      }
    };
  }

  void prepareForUpdateInstall() {
    if (_disposed) return;
    _updateInstallPreparer?.call();
  }

  VoidCallback pushDropContext(
    DropContextView context, {
    void Function(Future<FileDropOutcomeView> task)? onDrop,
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
    if (!_notices.isClosed) _notices.close();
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
    if (!_disposed && incoming.update > _seenUpdate) {
      _seenUpdate = incoming.update;
      _updateChanges.add(null);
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
        if (!_bootstrapped.isCompleted) _bootstrapped.complete();
      case ui.UiPushFrameView_Delta(
        :final revisions,
        :final notices,
        :final intent,
      ):
        _applyRevisions(revisions);
        for (final notice in notices) {
          if (_disposed) return;
          if (notice is ui.GlobalNoticeView_VaultEntriesUpdated) {
            _vaultEntriesChanges.add(null);
            continue;
          }
          _emitNoticeSync(notice);
        }
        if (!_disposed && intent != null) {
          _intents.add(intent);
        }
    }
  }

  void _assertPushStreamAlive(String action) {
    if (_disposed || !_pushStreamClosed) return;
    if (!_loggedPushStreamClosed) {
      _loggedPushStreamClosed = true;
      debugPrint(
        'EffectHost($windowId) push stream closed while host is still active ($action)',
      );
    }
    assert(
      !_pushStreamClosed,
      'EffectHost($windowId) push stream closed while host is still active ($action)',
    );
  }

  Future<remote.RemoteSubmitOutcomeView> submitAccessIntent(
    AccessIntent intent,
  ) {
    if (_disposed) {
      return Future<remote.RemoteSubmitOutcomeView>.value(
        const remote.RemoteSubmitOutcomeView(
          navigation: remote.RemoteSubmitNavigationView.unchanged(),
          clearCredentials: false,
          connectionsChanged: false,
          needsAccessRefresh: false,
          cancelled: false,
          remoteBrowseChanged: false,
        ),
      );
    }
    _assertPushStreamAlive('submitAccessIntent');
    return submitAccessAt(intent: intent, nowMs: _clock?.call());
  }

  Future<remote.RemoteSubmitOutcomeView> openRemoteVaultAt({
    required String connectionId,
    required String path,
    String? fileId,
  }) {
    if (_disposed) {
      return Future<remote.RemoteSubmitOutcomeView>.value(
        const remote.RemoteSubmitOutcomeView(
          navigation: remote.RemoteSubmitNavigationView.unchanged(),
          clearCredentials: false,
          connectionsChanged: false,
          needsAccessRefresh: false,
          cancelled: false,
          remoteBrowseChanged: false,
        ),
      );
    }
    _assertPushStreamAlive('openRemoteVaultAt');
    return remote.openRemoteVault(
      connectionId: connectionId,
      path: path,
      fileId: fileId,
      nowMs: _clock?.call(),
    );
  }

  /// Reports user activity at most once per second.
  Future<void> activity() async {
    if (_disposed) return;
    _assertPushStreamAlive('activity');
    final clock = _clock;
    final now = clock != null ? clock() : _now();
    final last = _lastActivityMs;
    if (last != null && now >= last && now - last < _activityInterval) return;
    _lastActivityMs = now;
    reportActivity(nowMs: clock?.call());
  }

  Future<void> drain() async {
    while (_inFlightDrops.isNotEmpty) {
      await Future.wait([..._inFlightDrops]);
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _updateInstallPreparer = null;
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
    _vaultEntriesChanges.close();
    _settingsChanges.close();
    _autofillChanges.close();
    _diagnosticsChanges.close();
    _updateChanges.close();
    _intents.close();
    _reattachments.close();
    if (!_bootstrapped.isCompleted) _bootstrapped.complete();
  }
}
