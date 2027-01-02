import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        LogicalKeyboardKey,
        PhysicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_detail_pane.dart' show SettingsNote;
import 'autotype_picker.dart' show autoTypeErrorText;
import 'fill_policy_ui.dart' show FillPoliciesSettingsSection;

export '../platform/android_fill_bridge.dart' show AndroidFillStatus;

const int autoTypeModCtrl = 1;
const int autoTypeModAlt = 2;
const int autoTypeModShift = 4;
const int autoTypeModMeta = 8;

final _physicalKeyWireNames = <PhysicalKeyboardKey, String>{
  PhysicalKeyboardKey.keyA: 'a',
  PhysicalKeyboardKey.keyB: 'b',
  PhysicalKeyboardKey.keyC: 'c',
  PhysicalKeyboardKey.keyD: 'd',
  PhysicalKeyboardKey.keyE: 'e',
  PhysicalKeyboardKey.keyF: 'f',
  PhysicalKeyboardKey.keyG: 'g',
  PhysicalKeyboardKey.keyH: 'h',
  PhysicalKeyboardKey.keyI: 'i',
  PhysicalKeyboardKey.keyJ: 'j',
  PhysicalKeyboardKey.keyK: 'k',
  PhysicalKeyboardKey.keyL: 'l',
  PhysicalKeyboardKey.keyM: 'm',
  PhysicalKeyboardKey.keyN: 'n',
  PhysicalKeyboardKey.keyO: 'o',
  PhysicalKeyboardKey.keyP: 'p',
  PhysicalKeyboardKey.keyQ: 'q',
  PhysicalKeyboardKey.keyR: 'r',
  PhysicalKeyboardKey.keyS: 's',
  PhysicalKeyboardKey.keyT: 't',
  PhysicalKeyboardKey.keyU: 'u',
  PhysicalKeyboardKey.keyV: 'v',
  PhysicalKeyboardKey.keyW: 'w',
  PhysicalKeyboardKey.keyX: 'x',
  PhysicalKeyboardKey.keyY: 'y',
  PhysicalKeyboardKey.keyZ: 'z',
  PhysicalKeyboardKey.digit0: 'digit0',
  PhysicalKeyboardKey.digit1: 'digit1',
  PhysicalKeyboardKey.digit2: 'digit2',
  PhysicalKeyboardKey.digit3: 'digit3',
  PhysicalKeyboardKey.digit4: 'digit4',
  PhysicalKeyboardKey.digit5: 'digit5',
  PhysicalKeyboardKey.digit6: 'digit6',
  PhysicalKeyboardKey.digit7: 'digit7',
  PhysicalKeyboardKey.digit8: 'digit8',
  PhysicalKeyboardKey.digit9: 'digit9',
  PhysicalKeyboardKey.backquote: 'backquote',
  PhysicalKeyboardKey.space: 'space',
  PhysicalKeyboardKey.f1: 'f1',
  PhysicalKeyboardKey.f2: 'f2',
  PhysicalKeyboardKey.f3: 'f3',
  PhysicalKeyboardKey.f4: 'f4',
  PhysicalKeyboardKey.f5: 'f5',
  PhysicalKeyboardKey.f6: 'f6',
  PhysicalKeyboardKey.f7: 'f7',
  PhysicalKeyboardKey.f8: 'f8',
  PhysicalKeyboardKey.f9: 'f9',
  PhysicalKeyboardKey.f10: 'f10',
  PhysicalKeyboardKey.f11: 'f11',
  PhysicalKeyboardKey.f12: 'f12',
};

final _logicalKeyWireNames = <LogicalKeyboardKey, String>{
  LogicalKeyboardKey.keyA: 'a',
  LogicalKeyboardKey.keyB: 'b',
  LogicalKeyboardKey.keyC: 'c',
  LogicalKeyboardKey.keyD: 'd',
  LogicalKeyboardKey.keyE: 'e',
  LogicalKeyboardKey.keyF: 'f',
  LogicalKeyboardKey.keyG: 'g',
  LogicalKeyboardKey.keyH: 'h',
  LogicalKeyboardKey.keyI: 'i',
  LogicalKeyboardKey.keyJ: 'j',
  LogicalKeyboardKey.keyK: 'k',
  LogicalKeyboardKey.keyL: 'l',
  LogicalKeyboardKey.keyM: 'm',
  LogicalKeyboardKey.keyN: 'n',
  LogicalKeyboardKey.keyO: 'o',
  LogicalKeyboardKey.keyP: 'p',
  LogicalKeyboardKey.keyQ: 'q',
  LogicalKeyboardKey.keyR: 'r',
  LogicalKeyboardKey.keyS: 's',
  LogicalKeyboardKey.keyT: 't',
  LogicalKeyboardKey.keyU: 'u',
  LogicalKeyboardKey.keyV: 'v',
  LogicalKeyboardKey.keyW: 'w',
  LogicalKeyboardKey.keyX: 'x',
  LogicalKeyboardKey.keyY: 'y',
  LogicalKeyboardKey.keyZ: 'z',
  LogicalKeyboardKey.digit0: 'digit0',
  LogicalKeyboardKey.digit1: 'digit1',
  LogicalKeyboardKey.digit2: 'digit2',
  LogicalKeyboardKey.digit3: 'digit3',
  LogicalKeyboardKey.digit4: 'digit4',
  LogicalKeyboardKey.digit5: 'digit5',
  LogicalKeyboardKey.digit6: 'digit6',
  LogicalKeyboardKey.digit7: 'digit7',
  LogicalKeyboardKey.digit8: 'digit8',
  LogicalKeyboardKey.digit9: 'digit9',
  LogicalKeyboardKey.backquote: 'backquote',
  LogicalKeyboardKey.space: 'space',
  LogicalKeyboardKey.f1: 'f1',
  LogicalKeyboardKey.f2: 'f2',
  LogicalKeyboardKey.f3: 'f3',
  LogicalKeyboardKey.f4: 'f4',
  LogicalKeyboardKey.f5: 'f5',
  LogicalKeyboardKey.f6: 'f6',
  LogicalKeyboardKey.f7: 'f7',
  LogicalKeyboardKey.f8: 'f8',
  LogicalKeyboardKey.f9: 'f9',
  LogicalKeyboardKey.f10: 'f10',
  LogicalKeyboardKey.f11: 'f11',
  LogicalKeyboardKey.f12: 'f12',
};

bool _isModifierKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.control ||
    key == LogicalKeyboardKey.controlLeft ||
    key == LogicalKeyboardKey.controlRight ||
    key == LogicalKeyboardKey.alt ||
    key == LogicalKeyboardKey.altLeft ||
    key == LogicalKeyboardKey.altRight ||
    key == LogicalKeyboardKey.shift ||
    key == LogicalKeyboardKey.shiftLeft ||
    key == LogicalKeyboardKey.shiftRight ||
    key == LogicalKeyboardKey.meta ||
    key == LogicalKeyboardKey.metaLeft ||
    key == LogicalKeyboardKey.metaRight;

String? hotkeyKeyWireNameFromEvent(KeyEvent event) =>
    _physicalKeyWireNames[event.physicalKey] ??
    _logicalKeyWireNames[event.logicalKey];

int hotkeyModifiersFromHardware(HardwareKeyboard keyboard) {
  var mods = 0;
  if (keyboard.isControlPressed) mods |= autoTypeModCtrl;
  if (keyboard.isAltPressed) mods |= autoTypeModAlt;
  if (keyboard.isShiftPressed) mods |= autoTypeModShift;
  if (keyboard.isMetaPressed) mods |= autoTypeModMeta;
  return mods;
}

String formatAutoTypeHotkey(
  AutoTypeHotkeyView hotkey,
  TargetPlatform platform,
) {
  final isMac = platform == TargetPlatform.macOS;
  final parts = <String>[
    if ((hotkey.modifiers & autoTypeModCtrl) != 0) isMac ? '⌃' : 'Ctrl',
    if ((hotkey.modifiers & autoTypeModAlt) != 0) isMac ? '⌥' : 'Alt',
    if ((hotkey.modifiers & autoTypeModShift) != 0) isMac ? '⇧' : 'Shift',
    if ((hotkey.modifiers & autoTypeModMeta) != 0) isMac ? '⌘' : 'Super',
  ];
  final keyLabel = switch (hotkey.key) {
    final k when k.startsWith('digit') && k.length == 6 => k.substring(5),
    'backquote' => '`',
    'space' => 'Space',
    final k when k.startsWith('f') => k.toUpperCase(),
    final k => k.toUpperCase(),
  };
  if (isMac) {
    return '${parts.join()}$keyLabel';
  }
  return [...parts, keyLabel].join('+');
}

({String browserLabel, String rowLabel, String shortId, bool startsWithAscii})
parseAutofillClientId(String raw, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  final hashIndex = raw.indexOf('#');
  final head = hashIndex >= 0 ? raw.substring(0, hashIndex) : raw;
  final fingerprint = hashIndex >= 0 ? raw.substring(hashIndex + 1) : '';
  final (label, rowLabel, body, ascii) = switch (head) {
    final s when s.startsWith('chrome:') => (
      l.autofillBrowserChrome,
      'Chrome',
      s.substring(7),
      true,
    ),
    final s when s.startsWith('edge:') => (
      l.autofillBrowserEdge,
      'Edge',
      s.substring(5),
      true,
    ),
    final s when s.startsWith('firefox:') => (
      l.autofillBrowserFirefox,
      'Firefox',
      s.substring(8),
      true,
    ),
    _ => (l.autofillBrowserGeneric, l.autofillBrowserRowGeneric, head, false),
  };
  final shortId = fingerprint.isNotEmpty
      ? fingerprint
      : body.length > 8
      ? '${body.substring(0, 8)}…'
      : body;
  return (
    browserLabel: label,
    rowLabel: rowLabel,
    shortId: shortId,
    startsWithAscii: ascii,
  );
}

class AutofillSettings extends StatefulWidget {
  const AutofillSettings({
    super.key,
    required this.host,
    required this.onBusyChanged,
    this.session,
    this.writable = false,
    this.androidBridge = const AndroidFillBridge(),
    this.onAndroidStatusChanged,
    this.readAutoTypeSettings,
    this.saveAutoTypeSettings,
    this.refreshAutoTypeCapability,
    this.openAutoTypeAccessibilitySettings,
  });

  final EffectHost host;
  final String? session;
  final bool writable;
  final ValueChanged<bool> onBusyChanged;
  final AndroidFillBridge androidBridge;
  final ValueChanged<AndroidFillStatus?>? onAndroidStatusChanged;
  final AutoTypeSettingsView Function()? readAutoTypeSettings;
  final Future<AutoTypeSettingsView> Function({
    required bool enabled,
    AutoTypeHotkeyView? hotkey,
    required bool alwaysConfirm,
  })?
  saveAutoTypeSettings;
  final Future<AutoTypeCapabilityView> Function()? refreshAutoTypeCapability;
  final Future<bool> Function()? openAutoTypeAccessibilitySettings;

  @override
  State<AutofillSettings> createState() => _AutofillSettingsState();
}

class _AutofillSettingsState extends State<AutofillSettings>
    with WidgetsBindingObserver {
  final _enabledFocus = FocusNode();
  final _confirmation = KConfirmationController();
  bool _running = false;
  bool _showRunningBusy = false;
  bool _reportedBusy = false;
  Timer? _runningBusyTimer;
  bool _recordingHotkey = false;
  bool _recordingHandlerAttached = false;
  bool _enableAfterHotkeyRecord = false;
  String? _hotkeyNotice;
  bool? _isAndroid;
  AutofillView? _view;
  AutoTypeSettingsView? _autoType;
  StreamSubscription<void>? _changes;

  AutoTypeSettingsView _readAutoType() =>
      (widget.readAutoTypeSettings ?? autotypeSettingsView)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isAndroid != true) {
      unawaited(_refreshCapabilitySilently());
    }
  }

  void _setRecordingHandler(bool attach) {
    if (attach == _recordingHandlerAttached) return;
    if (attach) {
      HardwareKeyboard.instance.addHandler(_handleHardwareKeyEvent);
    } else {
      HardwareKeyboard.instance.removeHandler(_handleHardwareKeyEvent);
    }
    _recordingHandlerAttached = attach;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    if (_isAndroid == isAndroid) return;
    _isAndroid = isAndroid;
    if (isAndroid) {
      _setRecordingHandler(false);
      unawaited(_changes?.cancel());
      _changes = null;
      _view = null;
      _autoType = null;
    } else {
      _view = autofillView();
      _autoType = _readAutoType();
      _changes ??= widget.host.autofillChanges.listen((_) => _refresh());
      if (widget.refreshAutoTypeCapability == null) {
        unawaited(_refreshCapabilitySilently());
      }
    }
  }

  void _refresh() {
    if (mounted && _isAndroid != true) {
      setState(() {
        _view = autofillView();
        _autoType = _readAutoType();
      });
    }
  }

  void _syncBusy(bool busy) {
    if (busy == _reportedBusy) return;
    _reportedBusy = busy;
    final onBusyChanged = widget.onBusyChanged;
    if (mounted) {
      onBusyChanged(busy);
    } else if (!busy) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        onBusyChanged(false);
      });
    }
  }

  @override
  void dispose() {
    _runningBusyTimer?.cancel();
    _runningBusyTimer = null;
    if (_reportedBusy) {
      _reportedBusy = false;
      final onBusyChanged = widget.onBusyChanged;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        onBusyChanged(false);
      });
    }
    WidgetsBinding.instance.removeObserver(this);
    _setRecordingHandler(false);
    unawaited(_changes?.cancel());
    _enabledFocus.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    final view = _view;
    if (_running || view == null || view.busy) return;
    _running = true;
    _syncBusy(true);
    _runningBusyTimer?.cancel();
    _runningBusyTimer = Timer(KDurations.feedback, () {
      _runningBusyTimer = null;
      if (mounted && _running && !_showRunningBusy) {
        setState(() => _showRunningBusy = true);
      }
    });
    try {
      await action();
    } on Object {
      if (mounted) {
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('en'));
        KStatusToast.show(
          context,
          l10n.autofillSettingsUpdateFailed,
          tone: KToastTone.error,
        );
      }
    } finally {
      _runningBusyTimer?.cancel();
      _runningBusyTimer = null;
      _running = false;
      _showRunningBusy = false;
      if (mounted) {
        setState(() {
          if (_isAndroid != true) {
            _view = autofillView();
            _autoType = _readAutoType();
          }
        });
      }
      _syncBusy(false);
    }
  }

  Future<void> _revokeClient(String id, FocusNode trigger) async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final parsed = parseAutofillClientId(id, l10n: l10n);
    final subject = parsed.shortId.isEmpty
        ? parsed.rowLabel
        : '${parsed.rowLabel} · ${parsed.shortId}';
    final confirmed = await _confirmation.ask(
      context,
      title: l10n.autofillRevokeTitle,
      subject: subject,
      detail: l10n.autofillRevokeDetail,
      action: l10n.autofillRevokeAction,
      danger: true,
    );
    if (!mounted) return;
    if (confirmed) await _run(() => autofillRevokeClient(id: id));
    if (!mounted) return;
    restoreSettingsFocus(context, [trigger, _enabledFocus]);
  }

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).platform == TargetPlatform.android) {
      final ui = KUi.of(context);
      final sectionGap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AndroidAutofillSettings(
            bridge: widget.androidBridge,
            onStatusChanged: widget.onAndroidStatusChanged,
          ),
          sectionGap,
          FillPoliciesSettingsSection(
            session: widget.session,
            writable: widget.writable,
            host: widget.host,
          ),
        ],
      );
    }
    final ui = KUi.of(context);
    final view = _view!;
    final autoType = _autoType;
    final visualBusy = _showRunningBusy || view.busy;
    final showClients =
        view.clientIds.isNotEmpty ||
        (view.enabled && view.listening && view.issue == null);
    final sectionGap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildServiceSection(view, visualBusy),
        if (showClients) ...[
          sectionGap,
          _buildClientsSection(view, visualBusy),
        ],
        if (autoType != null &&
            supportsBrowserAutofill(Theme.of(context).platform)) ...[
          sectionGap,
          _buildAutoTypeSection(autoType, visualBusy),
        ],
        sectionGap,
        FillPoliciesSettingsSection(
          session: widget.session,
          writable: widget.writable,
          host: widget.host,
        ),
      ],
    );
  }

  Widget _buildServiceSection(AutofillView view, bool busy) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final status = busy
        ? l10n.commonUpdating
        : view.enabled && !view.listening && view.issue == null
        ? l10n.autofillServiceStopped
        : null;
    return SettingsSection(
      title: l10n.autofillChromeExtensionTitle,
      child: SettingsRows(
        children: [
          KSwitchRow(
            key: const Key('autofill-enabled'),
            focusNode: _enabledFocus,
            fill: Colors.transparent,
            title: l10n.autofillBrowserTitle,
            subtitle: status,
            value: view.enabled,
            onChanged: busy
                ? null
                : (enabled) => _run(() => autofillSetEnabled(enabled: enabled)),
          ),
          if (view.browserHost case final host?)
            _buildBrowserHostItem(l10n, ui, view, host, busy),
          if (view.issue case final issue?)
            Padding(
              padding: ui.settingsRowPadding,
              child: KNotice(
                tone: KNoticeTone.error,
                body: _issueText(l10n, view, issue),
                actions: [
                  if (issue == AutofillIssueView.identityUnreadable)
                    KButton(
                      l10n.autofillResetConnectionAction,
                      key: const Key('autofill-reset-identity'),
                      kind: KButtonKind.danger,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      busy: busy,
                      onPressed: busy ? null : _confirmResetIdentity,
                    ),
                  KButton(
                    l10n.commonRetry,
                    key: const Key('autofill-retry'),
                    kind: KButtonKind.secondary,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    busy: busy,
                    onPressed: busy
                        ? null
                        : () => _run(
                            () => autofillSetEnabled(enabled: view.enabled),
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _saveAutoType({
    required bool enabled,
    required AutoTypeHotkeyView? hotkey,
    required bool alwaysConfirm,
  }) async {
    final saver = widget.saveAutoTypeSettings ?? autotypeSaveSettings;
    await _run(() async {
      final updated = await saver(
        enabled: enabled,
        hotkey: hotkey,
        alwaysConfirm: alwaysConfirm,
      );
      if (mounted) {
        setState(() {
          _autoType = updated;
          _hotkeyNotice = null;
        });
      }
    });
  }

  Future<void> _refreshCapabilitySilently() async {
    final refresher =
        widget.refreshAutoTypeCapability ?? autotypeRefreshCapability;
    try {
      await refresher();
      if (mounted && _isAndroid != true) {
        setState(() => _autoType = _readAutoType());
      }
    } on Object {
      // Silent refresh must not interrupt settings interaction.
    }
  }

  Future<void> _refreshCapability() async {
    final refresher =
        widget.refreshAutoTypeCapability ?? autotypeRefreshCapability;
    await _run(() async {
      await refresher();
      if (mounted) setState(() => _autoType = _readAutoType());
    });
  }

  Future<void> _openAccessibilitySettings() async {
    final l10n = context.l10n;
    final opener =
        widget.openAutoTypeAccessibilitySettings ??
        autotypeOpenAccessibilitySettings;
    final opened = await opener();
    if (!opened && mounted) {
      KStatusToast.show(
        context,
        l10n.autotypeOpenAccessibilityHint,
        tone: KToastTone.error,
      );
    }
  }

  void _startRecordingHotkey({bool enableAfter = false, String? notice}) {
    _setRecordingHandler(true);
    setState(() {
      _recordingHotkey = true;
      _enableAfterHotkeyRecord = enableAfter;
      _hotkeyNotice = notice;
    });
  }

  void _stopRecordingHotkey() {
    _setRecordingHandler(false);
    if (!_recordingHotkey &&
        _hotkeyNotice == null &&
        !_enableAfterHotkeyRecord) {
      return;
    }
    setState(() {
      _recordingHotkey = false;
      _enableAfterHotkeyRecord = false;
      _hotkeyNotice = null;
    });
  }

  bool _handleHardwareKeyEvent(KeyEvent event) {
    final settings = _autoType;
    if (!_recordingHotkey || !mounted || settings == null) {
      return false;
    }
    if (event is! KeyDownEvent) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _stopRecordingHotkey();
      return true;
    }
    if (_isModifierKey(key)) {
      return true;
    }
    final l10n = context.l10n;
    final wire = hotkeyKeyWireNameFromEvent(event);
    final mods = hotkeyModifiersFromHardware(HardwareKeyboard.instance);
    if (wire == null || mods == 0) {
      setState(() => _hotkeyNotice = l10n.autotypeHotkeyInvalid);
      return true;
    }
    final hotkey = AutoTypeHotkeyView(modifiers: mods, key: wire);
    final enable = settings.enabled || _enableAfterHotkeyRecord;
    _setRecordingHandler(false);
    setState(() {
      _recordingHotkey = false;
      _enableAfterHotkeyRecord = false;
      _hotkeyNotice = null;
    });
    unawaited(
      _saveAutoType(
        enabled: enable,
        hotkey: hotkey,
        alwaysConfirm: settings.alwaysConfirm,
      ),
    );
    return true;
  }

  Widget _buildAutoTypeSection(AutoTypeSettingsView settings, bool busy) {
    final l10n = context.l10n;
    final ui = KUi.of(context);
    final platform = Theme.of(context).platform;
    final isMac = platform == TargetPlatform.macOS;
    final hotkey = settings.hotkey;
    final hotkeyText = _recordingHotkey
        ? l10n.autotypeHotkeyRecording
        : hotkey != null
        ? formatAutoTypeHotkey(hotkey, platform)
        : l10n.autotypeHotkeyUnset;

    final showHotkeyRow = settings.enabled || _recordingHotkey;
    return SettingsSection(
      title: l10n.autotypeSectionTitle,
      child: SettingsRows(
        children: [
          if (settings.capability == AutoTypeCapabilityView.permissionRequired)
            Padding(
              padding: ui.settingsRowPadding,
              child: KNotice(
                key: const Key('autotype-permission-notice'),
                tone: KNoticeTone.warning,
                body: isMac
                    ? l10n.autotypePermissionRequiredBodyMac
                    : l10n.autotypePermissionRequiredBody,
                actions: [
                  KButton(
                    l10n.autotypeRefreshCapabilityAction,
                    key: const Key('autotype-refresh-capability'),
                    kind: KButtonKind.secondary,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    busy: busy,
                    onPressed: busy ? null : _refreshCapability,
                  ),
                  if (isMac)
                    KButton(
                      l10n.autotypeOpenAccessibilityAction,
                      key: const Key('autotype-open-accessibility'),
                      kind: KButtonKind.tonal,
                      layout: KButtonLayout.compact,
                      capsule: true,
                      onPressed: busy ? null : _openAccessibilitySettings,
                    ),
                ],
              ),
            ),
          if (settings.capability == AutoTypeCapabilityView.unsupported)
            Padding(
              padding: ui.settingsRowPadding,
              child: KNotice(
                key: const Key('autotype-unsupported-notice'),
                tone: KNoticeTone.neutral,
                body: l10n.autotypeUnsupportedBody,
              ),
            ),
          if (settings.hotkeyError case final err?)
            Padding(
              padding: ui.settingsRowPadding,
              child: KNotice(
                key: const Key('autotype-hotkey-error-notice'),
                tone: KNoticeTone.error,
                body: autoTypeErrorText(err, l10n: l10n),
              ),
            ),
          KSwitchRow(
            key: const Key('autotype-enabled'),
            fill: Colors.transparent,
            title: l10n.autotypeEnableTitle,
            value: settings.enabled,
            onChanged: busy
                ? null
                : (enabled) {
                    if (enabled && settings.hotkey == null) {
                      _startRecordingHotkey(
                        enableAfter: true,
                        notice: l10n.autotypeRecordHotkeyRequired,
                      );
                      return;
                    }
                    unawaited(
                      _saveAutoType(
                        enabled: enabled,
                        hotkey: settings.hotkey,
                        alwaysConfirm: settings.alwaysConfirm,
                      ),
                    );
                  },
          ),
          if (showHotkeyRow) ...[
            SettingsActionRow(
              key: const Key('autotype-hotkey-row'),
              title: l10n.autotypeHotkeyTitle,
              subtitle: hotkeyText,
              actions: [
                if (hotkey != null && !_recordingHotkey)
                  KButton(
                    l10n.autotypeHotkeyClearAction,
                    key: const Key('autotype-clear-hotkey'),
                    kind: KButtonKind.secondary,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: busy
                        ? null
                        : () => unawaited(
                            _saveAutoType(
                              enabled: false,
                              hotkey: null,
                              alwaysConfirm: settings.alwaysConfirm,
                            ),
                          ),
                  ),
                KButton(
                  _recordingHotkey
                      ? l10n.commonCancel
                      : l10n.autotypeHotkeyRecordAction,
                  key: const Key('autotype-record-hotkey'),
                  kind: _recordingHotkey
                      ? KButtonKind.secondary
                      : KButtonKind.tonal,
                  layout: KButtonLayout.compact,
                  capsule: true,
                  onPressed: busy
                      ? null
                      : _recordingHotkey
                      ? _stopRecordingHotkey
                      : _startRecordingHotkey,
                ),
              ],
            ),
            if (_hotkeyNotice case final notice?)
              Padding(
                padding: ui.settingsRowPadding,
                child: KNotice(
                  key: const Key('autotype-hotkey-notice'),
                  tone: KNoticeTone.warning,
                  body: notice,
                ),
              ),
          ],
          if (settings.enabled)
            KSwitchRow(
              key: const Key('autotype-always-confirm'),
              fill: Colors.transparent,
              title: l10n.autotypeAlwaysConfirmTitle,
              value: settings.alwaysConfirm,
              onChanged: busy
                  ? null
                  : (alwaysConfirm) => unawaited(
                      _saveAutoType(
                        enabled: settings.enabled,
                        hotkey: settings.hotkey,
                        alwaysConfirm: alwaysConfirm,
                      ),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _buildClientsSection(AutofillView view, bool busy) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    return SettingsSection(
      title: l10n.autofillAuthorizedBrowsersTitle,
      child: SettingsRows(
        children: [
          if (view.clientIds.isEmpty)
            SettingsNote(
              view.busy
                  ? l10n.autofillRefreshing
                  : l10n.autofillNoAuthorizedExtensions,
            ),
          for (final id in view.clientIds)
            _AuthorizedBrowserRow(
              key: ValueKey(id),
              id: id,
              onRevoke: busy ? null : _revokeClient,
            ),
        ],
      ),
    );
  }

  Future<void> _confirmResetIdentity() async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final confirmed = await _confirmation.ask(
      context,
      title: l10n.autofillResetConnectionConfirmTitle,
      detail: l10n.autofillResetConnectionConfirmDetail,
      action: l10n.autofillResetConnectionAction,
      danger: true,
    );
    if (confirmed && mounted) {
      await _run(autofillResetIdentity);
    }
  }

  Widget _buildBrowserHostItem(
    AppLocalizations l10n,
    KUi ui,
    AutofillView view,
    BrowserHostRegistrationView host,
    bool busy,
  ) {
    final conflictText = switch (host.conflictPath) {
      final path? when path.isNotEmpty => l10n.autofillBrowserHostConflictAt(
        path,
      ),
      _ => l10n.autofillBrowserHostConflict,
    };
    if (view.enabled &&
        host.status == BrowserHostRegistrationStatusView.conflict) {
      return Padding(
        padding: ui.settingsRowPadding,
        child: KNotice(
          key: const Key('autofill-browser-host-conflict-notice'),
          tone: KNoticeTone.warning,
          body: conflictText,
          actions: [
            KButton(
              l10n.autofillBrowserHostSwitchHereAction,
              key: const Key('autofill-browser-host-register'),
              kind: KButtonKind.tonal,
              layout: KButtonLayout.compact,
              capsule: true,
              busy: busy,
              onPressed: busy ? null : () => _run(autofillRegisterBrowserHost),
            ),
          ],
        ),
      );
    }
    if (view.enabled &&
        host.status == BrowserHostRegistrationStatusView.failed) {
      return Padding(
        padding: ui.settingsRowPadding,
        child: KNotice(
          key: const Key('autofill-browser-host-error-notice'),
          tone: KNoticeTone.error,
          body: _browserHostErrorText(l10n, host.error),
          actions: [
            KButton(
              l10n.commonRetry,
              key: const Key('autofill-browser-host-register'),
              kind: KButtonKind.secondary,
              layout: KButtonLayout.compact,
              capsule: true,
              busy: busy,
              onPressed: busy ? null : () => _run(autofillRegisterBrowserHost),
            ),
          ],
        ),
      );
    }
    final (subtitle, action) = switch (host.status) {
      BrowserHostRegistrationStatusView.registered => (
        l10n.autofillBrowserHostRegistered,
        KButton(
          l10n.autofillBrowserHostUnregisterAction,
          key: const Key('autofill-browser-host-unregister'),
          kind: KButtonKind.secondary,
          layout: KButtonLayout.compact,
          capsule: true,
          busy: busy,
          onPressed: busy ? null : () => _run(autofillUnregisterBrowserHost),
        ),
      ),
      BrowserHostRegistrationStatusView.notRegistered => (
        view.enabled
            ? l10n.autofillBrowserHostNotRegistered
            : l10n.autofillBrowserHostAutoOnEnable,
        KButton(
          l10n.autofillBrowserHostRegisterAction,
          key: const Key('autofill-browser-host-register'),
          kind: KButtonKind.tonal,
          layout: KButtonLayout.compact,
          capsule: true,
          busy: busy,
          onPressed: busy ? null : () => _run(autofillRegisterBrowserHost),
        ),
      ),
      BrowserHostRegistrationStatusView.conflict => (
        conflictText,
        KButton(
          l10n.autofillBrowserHostSwitchHereAction,
          key: const Key('autofill-browser-host-register'),
          kind: KButtonKind.secondary,
          layout: KButtonLayout.compact,
          capsule: true,
          busy: busy,
          onPressed: busy ? null : () => _run(autofillRegisterBrowserHost),
        ),
      ),
      BrowserHostRegistrationStatusView.failed => (
        _browserHostErrorText(l10n, host.error),
        KButton(
          l10n.commonRetry,
          key: const Key('autofill-browser-host-register'),
          kind: KButtonKind.secondary,
          layout: KButtonLayout.compact,
          capsule: true,
          busy: busy,
          onPressed: busy ? null : () => _run(autofillRegisterBrowserHost),
        ),
      ),
    };
    return SettingsActionRow(
      key: const Key('autofill-browser-host-row'),
      title: l10n.autofillBrowserHostTitle,
      subtitle: subtitle,
      actions: [action],
    );
  }

  String _browserHostErrorText(
    AppLocalizations l10n,
    BrowserHostErrorView? error,
  ) => switch (error) {
    BrowserHostErrorView.helperMissing =>
      l10n.autofillBrowserHostFailedHelperMissing,
    BrowserHostErrorView.permissionDenied =>
      l10n.autofillBrowserHostFailedPermission,
    BrowserHostErrorView.io || null => l10n.autofillBrowserHostFailedIo,
  };

  String _issueText(
    AppLocalizations l10n,
    AutofillView view,
    AutofillIssueView issue,
  ) => switch (issue) {
    AutofillIssueView.secureStoreUnavailable => l10n.autofillIssueSecureStore,
    AutofillIssueView.identityUnreadable =>
      l10n.autofillIssueIdentityUnreadable,
    AutofillIssueView.connection =>
      view.enabled && !view.listening
          ? l10n.autofillIssueStartFailed
          : l10n.autofillIssueConnectFailed,
  };
}

class AndroidAutofillBanner extends StatefulWidget {
  const AndroidAutofillBanner({
    super.key,
    this.bridge = const AndroidFillBridge(),
    this.initialStatus,
    this.onStatusChanged,
    required this.onOpenSettings,
    this.onDismiss,
    this.refreshVersion = 0,
  });

  final AndroidFillBridge bridge;
  final AndroidFillStatus? initialStatus;
  final ValueChanged<AndroidFillStatus>? onStatusChanged;
  final VoidCallback onOpenSettings;
  final VoidCallback? onDismiss;
  final int refreshVersion;

  @override
  State<AndroidAutofillBanner> createState() => _AndroidAutofillBannerState();
}

class _AndroidAutofillBannerState extends State<AndroidAutofillBanner> {
  late final AppLifecycleListener _lifecycle;
  AndroidFillStatus? _status;
  bool _dismissed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _lifecycle = AppLifecycleListener(onResume: _refresh, onShow: _refresh);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(AndroidAutofillBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bridge != widget.bridge ||
        oldWidget.refreshVersion != widget.refreshVersion) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final gen = ++_generation;
    final status = await widget.bridge.getSystemFillStatus();
    if (!mounted || gen != _generation) return;
    if (status != null) widget.onStatusChanged?.call(status);
    setState(() {
      _status = status;
    });
  }

  String _message(AppLocalizations l10n, AndroidFillStatus status) {
    if (!status.autofillEnabled) {
      return l10n.autofillAndroidBannerServiceDisabled;
    }
    final disabled = status.disabledBrowsers;
    if (disabled.length == 1) {
      return l10n.autofillAndroidBannerBrowserDisabled(
        disabled.first.displayName,
      );
    }
    return l10n.autofillAndroidBannerBrowsersDisabled(
      disabled.first.displayName,
      disabled.length,
    );
  }

  void _dismiss() {
    setState(() => _dismissed = true);
    widget.onDismiss?.call();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (_dismissed || status == null || !status.needsAttention) {
      return const SizedBox.shrink();
    }
    final ui = KUi.of(context);
    final c = ui.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final cardRadius = BorderRadius.circular(KRadius.liquidCard);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.sm, bottom: KSpace.xs),
      child: Semantics(
        key: const Key('android-autofill-banner'),
        container: true,
        liveRegion: true,
        child: ClipRSuperellipse(
          borderRadius: cardRadius,
          child: DecoratedBox(
            decoration: ui.liquid && !highContrast
                ? BoxDecoration(
                    borderRadius: cardRadius,
                    color: c.surface.withValues(
                      alpha: ui.liquidTone.settingsCard,
                    ),
                    border: Border(
                      top: BorderSide(
                        color: c.surface.withValues(
                          alpha: KStateOpacity.settingsRim,
                        ),
                      ),
                    ),
                  )
                : kCornerDecoration(
                    borderRadius: cardRadius,
                    color: c.surface,
                    side: BorderSide(
                      color: highContrast ? c.outlineStrong : c.outline,
                      width: highContrast ? KStroke.progress : KStroke.border,
                    ),
                  ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                KSpace.md,
                KSpace.xs,
                0,
                KSpace.xs,
              ),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: KIconSize.lg,
                    child: DecoratedBox(
                      decoration: kCornerDecoration(
                        color: c.orangeC,
                        borderRadius: BorderRadius.circular(
                          KRadius.navigationMark,
                        ),
                      ),
                      child: Center(
                        child: IdentityGlyphIcon(
                          IdentityGlyph.key,
                          size: KIconSize.md,
                          color: c.onOrangeC,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: KSpace.sm),
                  Expanded(
                    child: Text(
                      _message(l10n, status),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui
                          .style(ui.type.control, color: c.onSurface)
                          .copyWith(fontWeight: KTypeTokens.medium),
                    ),
                  ),
                  const SizedBox(width: KSpace.sm),
                  KButton(
                    l10n.autofillAndroidBannerActionSetup,
                    key: const Key('android-autofill-banner-setup'),
                    kind: KButtonKind.neutral,
                    layout: KButtonLayout.compact,
                    capsule: true,
                    onPressed: widget.onOpenSettings,
                  ),
                  KIconAction(
                    key: const Key('android-autofill-banner-dismiss'),
                    glyph: Glyph.close,
                    style: KIconActionStyle.compact,
                    label: l10n.autofillAndroidBannerDismiss,
                    onPressed: _dismiss,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AndroidAutofillSettings extends StatefulWidget {
  const _AndroidAutofillSettings({required this.bridge, this.onStatusChanged});

  final AndroidFillBridge bridge;
  final ValueChanged<AndroidFillStatus?>? onStatusChanged;

  @override
  State<_AndroidAutofillSettings> createState() =>
      _AndroidAutofillSettingsState();
}

class _AndroidAutofillSettingsState extends State<_AndroidAutofillSettings> {
  late final AppLifecycleListener _lifecycle;
  AndroidFillStatus? _status;
  bool _loaded = false;
  bool _opening = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh, onShow: _refresh);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(_AndroidAutofillSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bridge != widget.bridge) {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final gen = ++_generation;
    final status = await widget.bridge.getSystemFillStatus();
    if (!mounted || gen != _generation) return;
    setState(() {
      _status = status;
      _loaded = true;
    });
    widget.onStatusChanged?.call(status);
  }

  Future<void> _openSystemSettings() async {
    if (_opening) return;
    setState(() => _opening = true);
    var opened = false;
    try {
      opened = await widget.bridge.openSystemFillSettings();
    } on Object {
      opened = false;
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        if (!opened) {
          final l10n =
              AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en'));
          KStatusToast.show(
            context,
            l10n.autofillAndroidOpenFailed,
            tone: KToastTone.error,
          );
        }
      }
    }
  }

  Future<void> _openBrowserSettings(AndroidBrowserFillStatus browser) async {
    if (_opening) return;
    setState(() => _opening = true);
    var opened = false;
    try {
      opened = await widget.bridge.openSystemFillSettings(
        target: 'browser',
        packageName: browser.packageName,
      );
    } on Object {
      opened = false;
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        if (!opened) {
          final l10n =
              AppLocalizations.of(context) ??
              lookupAppLocalizations(const Locale('en'));
          KStatusToast.show(
            context,
            l10n.autofillAndroidBrowserOpenFailed(browser.displayName),
            tone: KToastTone.error,
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final status = _status;
    final statusLabel = !_loaded
        ? l10n.autofillAndroidChecking
        : status == null
        ? l10n.autofillAndroidUnavailable
        : status.autofillEnabled
        ? l10n.autofillAndroidEnabled
        : l10n.autofillAndroidDisabled;
    final browsers = status?.browsers ?? const <AndroidBrowserFillStatus>[];
    final gap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: l10n.autofillAndroidSectionTitle,
          child: SettingsRows(
            children: [
              SettingsDisclosureRow(
                key: const Key('android-autofill-status'),
                title: l10n.autofillAndroidServiceTitle,
                value: statusLabel,
                valueColor: status?.autofillEnabled == true
                    ? ui.colors.teal
                    : (_loaded && status == null ? ui.colors.error : null),
                busy: _opening,
                onPressed: _opening ? null : _openSystemSettings,
              ),
              if (_loaded && status == null)
                SettingsDisclosureRow(
                  key: const Key('android-autofill-retry'),
                  title: l10n.autofillAndroidRecheck,
                  onPressed: () => unawaited(_refresh()),
                ),
            ],
          ),
        ),
        if (browsers.isNotEmpty) ...[
          gap,
          SettingsSection(
            title: l10n.autofillAndroidBrowsersSectionTitle,
            child: SettingsRows(
              children: [
                for (final browser in browsers)
                  SettingsDisclosureRow(
                    key: Key('android-browser-autofill-${browser.packageName}'),
                    title: browser.displayName,
                    value: browser.isEnabled
                        ? l10n.autofillAndroidEnabled
                        : l10n.autofillAndroidDisabled,
                    valueColor: browser.isEnabled ? ui.colors.teal : null,
                    busy: _opening,
                    onPressed: _opening
                        ? null
                        : () => _openBrowserSettings(browser),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AuthorizedBrowserRow extends StatefulWidget {
  const _AuthorizedBrowserRow({
    super.key,
    required this.id,
    required this.onRevoke,
  });

  final String id;
  final void Function(String id, FocusNode trigger)? onRevoke;

  @override
  State<_AuthorizedBrowserRow> createState() => _AuthorizedBrowserRowState();
}

class _AuthorizedBrowserRowState extends State<_AuthorizedBrowserRow> {
  final _revokeFocus = FocusNode();

  @override
  void dispose() {
    _revokeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final id = widget.id;
    final parsed = parseAutofillClientId(id, l10n: l10n);
    final onRevoke = widget.onRevoke;
    return SettingsActionRow(
      title: parsed.rowLabel,
      subtitle: parsed.shortId.isEmpty ? null : parsed.shortId,
      actions: [
        KButton(
          l10n.commonRevoke,
          key: ValueKey('autofill-revoke-$id'),
          focusNode: _revokeFocus,
          kind: KButtonKind.neutral,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: onRevoke == null ? null : () => onRevoke(id, _revokeFocus),
        ),
      ],
    );
  }
}
