import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../platform/android_fill_bridge.dart';
import '../src/rust/api/autofill.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_detail_pane.dart' show SettingsNote;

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
      ? body.substring(0, 8)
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
    this.androidBridge = const AndroidFillBridge(),
    this.onAndroidStatusChanged,
  });

  final EffectHost host;
  final ValueChanged<bool> onBusyChanged;
  final AndroidFillBridge androidBridge;
  final ValueChanged<AndroidFillStatus?>? onAndroidStatusChanged;

  @override
  State<AutofillSettings> createState() => _AutofillSettingsState();
}

class _AutofillSettingsState extends State<AutofillSettings> {
  final _enabledFocus = FocusNode();
  final _confirmation = KConfirmationController();
  bool _running = false;
  bool _showRunningBusy = false;
  bool _reportedBusy = false;
  Timer? _runningBusyTimer;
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
    _runningBusyTimer?.cancel();
    _runningBusyTimer = null;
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
          if (_isAndroid != true) _view = autofillView();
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
      return _AndroidAutofillSettings(
        bridge: widget.androidBridge,
        onStatusChanged: widget.onAndroidStatusChanged,
      );
    }
    final ui = KUi.of(context);
    final view = _view!;
    final visualBusy = _showRunningBusy || view.busy;
    final showClients =
        view.clientIds.isNotEmpty ||
        (view.enabled && view.listening && view.issue == null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildServiceSection(view, visualBusy),
        if (showClients) ...[
          SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg),
          _buildClientsSection(view, visualBusy),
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

class AndroidAutofillBanner extends StatefulWidget {
  const AndroidAutofillBanner({
    super.key,
    this.bridge = const AndroidFillBridge(),
    required this.onOpenSettings,
    this.onDismiss,
    this.refreshVersion = 0,
  });

  final AndroidFillBridge bridge;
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
