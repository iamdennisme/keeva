import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/ui.dart';
import 'app_settings_detail_pane.dart' show SettingsNote;

class AutofillSettings extends StatefulWidget {
  const AutofillSettings({
    super.key,
    required this.host,
    required this.onBusyChanged,
    this.androidBridge = const AndroidFillBridge(),
  });

  final EffectHost host;
  final ValueChanged<bool> onBusyChanged;
  final AndroidFillBridge androidBridge;

  @override
  State<AutofillSettings> createState() => _AutofillSettingsState();
}

class _AutofillSettingsState extends State<AutofillSettings> {
  final _enabledFocus = FocusNode();
  final _confirmation = KConfirmationController();
  bool _running = false;
  bool _reportedBusy = false;
  bool? _isAndroid;
  AutofillView? _view;
  StreamSubscription<void>? _changes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    if (_isAndroid == isAndroid) return;
    _isAndroid = isAndroid;
    if (isAndroid) {
      unawaited(_changes?.cancel());
      _changes = null;
      _view = null;
    } else {
      _view = autofillView();
      _changes ??= widget.host.autofillChanges.listen((_) => _refresh());
    }
  }

  void _refresh() {
    if (mounted && _isAndroid != true) setState(() => _view = autofillView());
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
    if (_reportedBusy) {
      _reportedBusy = false;
      final onBusyChanged = widget.onBusyChanged;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        onBusyChanged(false);
      });
    }
    unawaited(_changes?.cancel());
    _enabledFocus.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    final view = _view;
    if (_running || view == null || view.busy) return;
    setState(() => _running = true);
    _syncBusy(true);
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
      _running = false;
      if (mounted) {
        setState(() {
          if (_isAndroid != true) _view = autofillView();
        });
      }
      _syncBusy(false);
    }
  }

  Future<void> _revokeClient(String id, String label, FocusNode trigger) async {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final confirmed = await _confirmation.ask(
      context,
      title: l10n.autofillRevokeTitle,
      subject: label,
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
      return _AndroidAutofillSettings(bridge: widget.androidBridge);
    }
    final ui = KUi.of(context);
    final view = _view!;
    final busy = _running || view.busy;
    final showClients =
        view.clientIds.isNotEmpty ||
        (view.enabled && view.listening && view.issue == null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildServiceSection(view, busy),
        if (showClients) ...[
          SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg),
          _buildClientsSection(view, busy),
        ],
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
          if (view.issue case final issue?)
            Padding(
              padding: ui.settingsRowPadding,
              child: KNotice(
                tone: KNoticeTone.error,
                body: _issueText(l10n, view, issue),
                actions: [
                  KButton(
                    l10n.commonRetry,
                    key: const Key('autofill-retry'),
                    kind: KButtonKind.secondary,
                    layout: KButtonLayout.compact,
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

  String _issueText(
    AppLocalizations l10n,
    AutofillView view,
    AutofillIssueView issue,
  ) => switch (issue) {
    AutofillIssueView.secureStore => l10n.autofillIssueSecureStore,
    AutofillIssueView.connection =>
      view.enabled && !view.listening
          ? l10n.autofillIssueStartFailed
          : l10n.autofillIssueConnectFailed,
  };
}

class _AndroidAutofillSettings extends StatefulWidget {
  const _AndroidAutofillSettings({required this.bridge});

  final AndroidFillBridge bridge;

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

  Future<void> _openChromeSettings() async {
    if (_opening) return;
    setState(() => _opening = true);
    var opened = false;
    try {
      opened = await widget.bridge.openSystemFillSettings(
        target: 'chrome',
        packageName: _status?.chromePackage,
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
            l10n.autofillAndroidChromeOpenFailed,
            tone: KToastTone.error,
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
    final chromeStatus =
        status?.chromeThirdPartyAutofill ??
        ChromeThirdPartyAutofillStatus.unknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: l10n.autofillAndroidSectionTitle,
          child: SettingsRows(
            children: [
              SettingsActionRow(
                key: const Key('android-autofill-status'),
                title: statusLabel,
                subtitle: l10n.autofillAndroidSubtitle,
                actions: [
                  if (_loaded && status == null)
                    KButton(
                      l10n.commonRetry,
                      key: const Key('android-autofill-retry'),
                      kind: KButtonKind.tonal,
                      capsule: true,
                      onPressed: () => unawaited(_refresh()),
                    ),
                  KButton(
                    l10n.autofillAndroidOpenSettings,
                    key: const Key('android-autofill-open-settings'),
                    kind: KButtonKind.neutral,
                    capsule: true,
                    busy: _opening,
                    onPressed: _opening ? null : _openSystemSettings,
                  ),
                ],
              ),
              if (chromeStatus != ChromeThirdPartyAutofillStatus.unknown)
                SettingsActionRow(
                  key: const Key('android-chrome-autofill-status'),
                  title: chromeStatus == ChromeThirdPartyAutofillStatus.enabled
                      ? l10n.autofillAndroidChromeEnabled
                      : l10n.autofillAndroidChromeDisabled,
                  subtitle:
                      chromeStatus == ChromeThirdPartyAutofillStatus.enabled
                      ? l10n.autofillAndroidChromeEnabledDesc
                      : l10n.autofillAndroidChromeDisabledDesc,
                  actions: [
                    if (chromeStatus == ChromeThirdPartyAutofillStatus.disabled)
                      KButton(
                        l10n.autofillAndroidOpenChromeSettings,
                        key: const Key('android-chrome-autofill-open-settings'),
                        kind: KButtonKind.neutral,
                        capsule: true,
                        busy: _opening,
                        onPressed: _opening ? null : _openChromeSettings,
                      ),
                  ],
                ),
            ],
          ),
        ),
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
  final void Function(String id, String label, FocusNode trigger)? onRevoke;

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
    final abbreviation = id.length <= 8 ? id : id.substring(0, 8);
    final label = l10n.autofillExtensionRowLabel(abbreviation);
    final onRevoke = widget.onRevoke;
    return SettingsActionRow(
      title: label,
      actions: [
        KButton(
          l10n.commonRevoke,
          key: ValueKey('autofill-revoke-$id'),
          focusNode: _revokeFocus,
          kind: KButtonKind.neutral,
          layout: KButtonLayout.compact,
          capsule: true,
          onPressed: onRevoke == null
              ? null
              : () => onRevoke(id, label, _revokeFocus),
        ),
      ],
    );
  }
}
