import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/totp.dart';
import '../src/rust/api/ui.dart';
import '../src/rust/api/workspace.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'access_feedback.dart';
import 'shared/entry_visuals.dart';
import 'shared/totp_preview_card.dart';
import 'workspace_controller_operations.dart';
import 'workspace_models.dart';
import 'workspace_structure_menus.dart';

class WorkspaceTotpList extends StatefulWidget {
  const WorkspaceTotpList({
    super.key,
    required this.model,
    required this.controls,
    required this.actions,
    required this.entries,
    required this.query,
    required this.padding,
  });

  final WorkspaceListModel model;
  final WorkspaceListControls controls;
  final WorkspaceListActions actions;
  final List<BrowseEntryView> entries;
  final String query;
  final EdgeInsetsGeometry padding;

  @override
  State<WorkspaceTotpList> createState() => _WorkspaceTotpListState();
}

class _WorkspaceTotpListState extends State<WorkspaceTotpList>
    with WidgetsBindingObserver {
  final Map<String, TotpCodeView> _codes = {};
  late final ValueNotifier<({int nowMs, int generation})> _tick;
  int _lastNowMs = 0;
  int _generation = 0;
  Timer? _tickTimer;
  Timer? _copiedTimer;
  String? _copiedEntryId;
  int _copiedClearSeconds = 0;
  String? _readError;
  bool _readErrorTerminal = false;
  int _copyToken = 0;
  bool _paused = false;

  DateTime _now() => widget.model.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshCodes(notify: false);
    _tick = ValueNotifier((nowMs: _lastNowMs, generation: _generation));
    _scheduleTick();
  }

  @override
  void didUpdateWidget(covariant WorkspaceTotpList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final idsChanged = !_sameIds(oldWidget.entries, widget.entries);
    if (oldWidget.model.session != widget.model.session ||
        oldWidget.model.refreshToken != widget.model.refreshToken ||
        idsChanged) {
      _refreshCodes(notify: false);
      _scheduleTick();
    } else if (oldWidget.model.clock != widget.model.clock) {
      _scheduleTick();
    }
  }

  bool _sameIds(List<BrowseEntryView> a, List<BrowseEntryView> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      if (mounted) {
        final errChanged = _refreshCodes();
        if (errChanged) setState(() {});
        _scheduleTick();
      }
    } else {
      _paused = true;
      _tickTimer?.cancel();
      _tickTimer = null;
    }
  }

  bool _refreshCodes({bool notify = true}) {
    final prevError = _readError;
    final session = widget.model.session;
    if (session == null || widget.entries.isEmpty) {
      _codes.clear();
      _readError = null;
      _readErrorTerminal = false;
    } else {
      try {
        final ids = [for (final entry in widget.entries) entry.id];
        final fetched = workspaceReadTotpCodes(session: session, ids: ids);
        _codes
          ..clear()
          ..addEntries([
            for (final item in fetched) MapEntry(item.id, item.code),
          ]);
        _readError = null;
        _readErrorTerminal = false;
      } on OpenErrorView catch (error) {
        _codes.clear();
        _readError = errorText(error);
        _readErrorTerminal = error != OpenErrorView.busy;
      }
    }
    _generation++;
    _lastNowMs = _now().millisecondsSinceEpoch;
    if (notify) {
      _tick.value = (nowMs: _lastNowMs, generation: _generation);
    }
    return prevError != _readError;
  }

  void _scheduleTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
    if (!mounted ||
        _paused ||
        widget.entries.isEmpty ||
        _readErrorTerminal ||
        (_codes.isEmpty && _readError == null)) {
      return;
    }
    final nowMs = _now().millisecondsSinceEpoch;
    final delayMs =
        Duration.millisecondsPerSecond -
        (nowMs % Duration.millisecondsPerSecond);
    _tickTimer = Timer(Duration(milliseconds: delayMs), _onTick);
  }

  void _onTick() {
    _tickTimer = null;
    if (!mounted || _paused) return;
    final nowMs = _now().millisecondsSinceEpoch;
    final needsRefresh =
        (_readError != null && !_readErrorTerminal) ||
        _codes.values.any((code) => code.validUntilMs.toInt() <= nowMs);
    if (needsRefresh) {
      final errChanged = _refreshCodes();
      if (errChanged && mounted) setState(() {});
    } else {
      _lastNowMs = nowMs;
      _tick.value = (nowMs: nowMs, generation: _generation);
    }
    _scheduleTick();
  }

  Future<void> _copy(String entryId) async {
    final copyTotp = widget.actions.onCopyTotp;
    if (copyTotp == null) return;
    final token = ++_copyToken;
    try {
      final outcome = await copyTotp(entryId);
      if (!mounted || token != _copyToken) return;
      switch (outcome) {
        case ClipboardCopyOutcomeView_Copied(:final clearAfterMs):
          _copiedTimer?.cancel();
          final clearSecs = clearAfterMs.toInt() ~/ 1000;
          setState(() {
            _copiedEntryId = entryId;
            _copiedClearSeconds = clearSecs > 0 ? clearSecs : 0;
          });
          _copiedTimer = Timer(KDurations.totpCopied, () {
            if (!mounted || token != _copyToken) return;
            setState(() {
              if (_copiedEntryId == entryId) {
                _copiedEntryId = null;
                _copiedClearSeconds = 0;
              }
            });
          });
        case ClipboardCopyOutcomeView_Failed():
          break;
      }
    } on OpenErrorView catch (error) {
      if (mounted && token == _copyToken) {
        KStatusToast.show(context, errorText(error), tone: KToastTone.error);
      }
    } on Object catch (error) {
      if (mounted && token == _copyToken) {
        final message = workspaceOperationErrorText(error);
        if (message != null) {
          KStatusToast.show(context, message, tone: KToastTone.error);
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickTimer?.cancel();
    _copiedTimer?.cancel();
    _tick.dispose();
    _codes.clear();
    super.dispose();
  }

  bool? _isFavoritesSectionBefore(int index, bool showSections) {
    if (!showSections) return null;
    final entry = widget.entries[index];
    if (index == 0) return entry.favorite ? true : null;
    final prev = widget.entries[index - 1];
    if (prev.favorite && !entry.favorite) return false;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final entries = widget.entries;
    final hasFavorites = entries.any((entry) => entry.favorite);
    final showSections = widget.query.isEmpty && hasFavorites;

    final list = ListView.separated(
      key: PageStorageKey(widget.model.scope),
      controller: widget.controls.scrollController,
      padding: widget.padding,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: KSpace.sm),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final isFavorites = _isFavoritesSectionBefore(index, showSections);
        final card = _buildCard(context, entry);
        if (isFavorites == null) return card;
        final section = isFavorites ? l.commonFavorited : l.commonAll;
        final headingKey = isFavorites
            ? const Key('workspace-totp-section-favorites')
            : const Key('workspace-totp-section-all');
        final ui = KUi.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(
                left: KSpace.xs,
                right: KSpace.xs,
                top: index == 0 ? 0 : KSpace.xs,
                bottom: KSpace.xs,
              ),
              child: Text(
                section,
                key: headingKey,
                style: ui.style(
                  KTypeTokens.workspaceListSection,
                  color: ui.colors.onSurfaceVariant,
                ),
              ),
            ),
            card,
          ],
        );
      },
    );
    if (_readError == null) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: KSpace.sm),
          child: KNotice(
            key: const Key('workspace-totp-read-error'),
            tone: KNoticeTone.error,
            body: _readError!,
            actions: [
              KButton(
                l.commonRetry,
                kind: KButtonKind.secondary,
                layout: KButtonLayout.compact,
                onPressed: () {
                  final errChanged = _refreshCodes();
                  if (errChanged) setState(() {});
                  _scheduleTick();
                },
              ),
            ],
          ),
        ),
        Expanded(child: list),
      ],
    );
  }

  Widget _buildCard(BuildContext context, BrowseEntryView entry) {
    final l = context.l10n;
    final isSelected =
        !widget.model.compact && widget.model.selectedEntryId == entry.id;
    final isCopied = _copiedEntryId == entry.id;
    final copiedLabel = isCopied && _copiedClearSeconds > 0
        ? l.totpCopiedClearInSeconds(_copiedClearSeconds)
        : isCopied
        ? l.commonCopied
        : l.totpCopyCode;
    final subtitle = (entry.username?.trim().isNotEmpty ?? false)
        ? entry.username!.trim()
        : l.totpCodeOnly;
    final card = widget.model.compact
        ? _TotpCompactCard(
            entry: entry,
            subtitle: subtitle,
            tick: _tick,
            readCode: () => _codes[entry.id],
            nowMs: () => _lastNowMs,
            isCopied: isCopied,
            copiedLabel: copiedLabel,
            session: widget.model.session ?? '',
            onCopy: () => unawaited(_copy(entry.id)),
            onOpenDetail: () => widget.actions.onSelectEntry(entry),
          )
        : _TotpDesktopCard(
            entry: entry,
            subtitle: subtitle,
            tick: _tick,
            readCode: () => _codes[entry.id],
            nowMs: () => _lastNowMs,
            isSelected: isSelected,
            isCopied: isCopied,
            copiedLabel: copiedLabel,
            session: widget.model.session ?? '',
            onSelect: () => widget.actions.onSelectEntry(entry),
            onCopy: () => unawaited(_copy(entry.id)),
          );
    if (widget.model.canWrite && !KUi.of(context).touch) {
      return EntryStructureMenu(
        key: ValueKey((entry.id, widget.model.refreshToken)),
        entry: entry,
        onOpen: widget.actions.onOpenStructure,
        child: card,
      );
    }
    return card;
  }
}

typedef _TotpTick = ({int nowMs, int generation});

typedef _TotpTiming = ({
  TotpCodeView? codeView,
  int remainingMs,
  int remainingSeconds,
  int period,
  bool urgent,
});

_TotpTiming _computeTotpTiming(TotpCodeView? codeView, int nowMs) {
  final remainingMs = codeView == null
      ? 0
      : codeView.validUntilMs.toInt() - nowMs;
  final remainingSeconds = totpRemainingSeconds(remainingMs);
  final period = codeView?.period ?? 30;
  final urgent = codeView != null && isTotpUrgent(remainingSeconds, period);
  return (
    codeView: codeView,
    remainingMs: remainingMs,
    remainingSeconds: remainingSeconds,
    period: period,
    urgent: urgent,
  );
}

class _TotpDesktopCard extends StatelessWidget {
  const _TotpDesktopCard({
    required this.entry,
    required this.subtitle,
    required this.tick,
    required this.readCode,
    required this.nowMs,
    required this.isSelected,
    required this.isCopied,
    required this.copiedLabel,
    required this.session,
    required this.onSelect,
    required this.onCopy,
  });

  final BrowseEntryView entry;
  final String subtitle;
  final ValueListenable<_TotpTick> tick;
  final TotpCodeView? Function() readCode;
  final int Function() nowMs;
  final bool isSelected;
  final bool isCopied;
  final String copiedLabel;
  final String session;
  final VoidCallback onSelect;
  final VoidCallback onCopy;

  Widget _buildCopyButton(AppLocalizations l, KUi ui, Color foreground) {
    final c = ui.colors;
    final copyBg = isCopied
        ? c.tealC
        : (isSelected
              ? foreground.withValues(alpha: KStateOpacity.pressed)
              : c.container);
    final copyFg = isCopied ? c.onTealC : foreground;
    return KTooltip(
      message: copiedLabel,
      child: Semantics(
        button: true,
        liveRegion: isCopied,
        label: copiedLabel,
        child: ExcludeSemantics(
          child: GestureDetector(
            key: Key('workspace-totp-copy-${entry.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: onCopy,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KSpace.sm,
                vertical: KSpace.xs,
              ),
              decoration: kCornerDecoration(
                color: copyBg,
                borderRadius: BorderRadius.circular(KRadius.tag),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.xs,
                children: [
                  GlyphIcon(
                    isCopied ? Glyph.check : Glyph.copy,
                    size: KIconSize.sm,
                    color: copyFg,
                  ),
                  Text(
                    isCopied ? l.commonCopied : l.commonCopy,
                    maxLines: 1,
                    softWrap: false,
                    style: ui
                        .style(ui.type.caption, color: copyFg)
                        .copyWith(fontWeight: KTypeTokens.medium),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCodeAndRing(KUi ui, Color codeColor, _TotpTiming timing) {
    const tabular = [FontFeature.tabularFigures()];
    final codeView = timing.codeView;
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            key: Key('workspace-totp-code-${entry.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: onCopy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    formatTotpCode(
                      codeView?.code,
                      remainingMs: codeView == null ? null : timing.remainingMs,
                    ),
                    maxLines: 1,
                    softWrap: false,
                    style: ui
                        .style(KTypeTokens.totpListCode, color: codeColor)
                        .copyWith(
                          fontFeatures: tabular,
                          letterSpacing: KTypeTokens.totpCodeSpacing,
                        ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (codeView != null) ...[
          const SizedBox(width: KSpace.sm),
          KTotpRing(
            remainingSeconds: timing.remainingSeconds,
            period: timing.period,
            urgent: timing.urgent,
            onSelectedSurface: isSelected,
          ),
        ],
      ],
    );
  }

  Widget _buildCard(
    KUi ui,
    Widget header,
    Widget copyButton, {
    required bool urgent,
    _TotpTiming? timing,
  }) {
    final c = ui.colors;
    final foreground = isSelected
        ? (urgent ? c.onErrorContainer : c.onPrimaryContainer)
        : c.onSurface;
    final codeColor = urgent
        ? (isSelected ? c.onErrorContainer : c.error)
        : foreground;
    final dividerColor = isSelected
        ? (urgent ? c.error : c.primary)
        : c.outline;
    final cardBg = isSelected
        ? (urgent ? c.errorContainer : c.primaryContainer)
        : c.surface;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: Key('entry-${entry.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onSelect,
        child: Container(
          padding: const EdgeInsets.all(KSpace.sm),
          decoration: kCornerDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(KRadius.entryDetail),
            side: BorderSide(
              color: isSelected ? dividerColor : c.outline,
              width: KStroke.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: KSpace.sm),
              Divider(
                height: KStroke.border,
                thickness: KStroke.border,
                color: isSelected
                    ? dividerColor.withValues(alpha: KStateOpacity.selectionRim)
                    : dividerColor,
              ),
              const SizedBox(height: KSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: timing != null
                        ? _buildCodeAndRing(ui, codeColor, timing)
                        : ValueListenableBuilder<_TotpTick>(
                            valueListenable: tick,
                            builder: (_, _, _) {
                              final t = _computeTotpTiming(readCode(), nowMs());
                              return _buildCodeAndRing(
                                ui,
                                t.urgent ? c.error : c.onSurface,
                                t,
                              );
                            },
                          ),
                  ),
                  const SizedBox(width: KSpace.sm),
                  copyButton,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    AppLocalizations l,
    KUi ui,
    Widget badge,
    Color foreground,
    Color muted,
  ) => Row(
    children: [
      badge,
      const SizedBox(width: KSpace.sm),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.title ?? l.commonUntitledParen,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui
                  .style(ui.type.rowTitle, color: foreground)
                  .copyWith(fontWeight: KTypeTokens.semibold),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.style(ui.type.rowSubtitle, color: muted),
            ),
          ],
        ),
      ),
      if (entry.favorite) ...[
        const SizedBox(width: KSpace.xs),
        IdentityGlyphIcon(
          IdentityGlyph.star,
          size: KIconSize.sm,
          color: ui.colors.favorite,
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ui = KUi.of(context);
    final c = ui.colors;
    final badge = EntryBadge(
      entry: entry,
      visibleTitle: entry.title,
      session: session,
    );
    if (!isSelected) {
      return _buildCard(
        ui,
        _buildHeader(l, ui, badge, c.onSurface, c.onSurfaceVariant),
        _buildCopyButton(l, ui, c.onSurface),
        urgent: false,
      );
    }
    return ValueListenableBuilder<_TotpTick>(
      valueListenable: tick,
      builder: (_, _, _) {
        final timing = _computeTotpTiming(readCode(), nowMs());
        final fg = timing.urgent ? c.onErrorContainer : c.onPrimaryContainer;
        return _buildCard(
          ui,
          _buildHeader(l, ui, badge, fg, fg),
          _buildCopyButton(l, ui, fg),
          urgent: timing.urgent,
          timing: timing,
        );
      },
    );
  }
}

class _TotpCompactCard extends StatelessWidget {
  const _TotpCompactCard({
    required this.entry,
    required this.subtitle,
    required this.tick,
    required this.readCode,
    required this.nowMs,
    required this.isCopied,
    required this.copiedLabel,
    required this.session,
    required this.onCopy,
    required this.onOpenDetail,
  });

  final BrowseEntryView entry;
  final String subtitle;
  final ValueListenable<_TotpTick> tick;
  final TotpCodeView? Function() readCode;
  final int Function() nowMs;
  final bool isCopied;
  final String copiedLabel;
  final String session;
  final VoidCallback onCopy;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final c = ui.colors;
    const tabular = [FontFeature.tabularFigures()];
    return GestureDetector(
      key: Key('entry-${entry.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: onCopy,
      onLongPress: onOpenDetail,
      child: Container(
        padding: const EdgeInsets.all(KSpace.md),
        decoration: kCornerDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(KRadius.entryDetail),
          side: BorderSide(color: c.outline, width: KStroke.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                EntryBadge(
                  entry: entry,
                  visibleTitle: entry.title,
                  session: session,
                ),
                const SizedBox(width: KSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              entry.title ?? context.l10n.commonUntitledParen,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui
                                  .style(ui.type.rowTitle, color: c.onSurface)
                                  .copyWith(fontWeight: KTypeTokens.semibold),
                            ),
                          ),
                          if (entry.favorite) ...[
                            const SizedBox(width: KSpace.xs),
                            IdentityGlyphIcon(
                              IdentityGlyph.star,
                              size: KIconSize.sm,
                              color: c.favorite,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.style(
                          ui.type.rowSubtitle,
                          color: c.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                // Align the chevron's optical center with the KTotpRing axis below.
                SizedBox(
                  width: KControlShared.totpRing,
                  child: Center(
                    child: KIconAction(
                      key: Key('workspace-totp-detail-${entry.id}'),
                      glyph: Glyph.chevronRight,
                      label: context.l10n.commonDetails,
                      onPressed: onOpenDetail,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: KSpace.sm),
            Divider(
              height: KStroke.border,
              thickness: KStroke.border,
              color: c.outline,
            ),
            const SizedBox(height: KSpace.sm),
            ValueListenableBuilder<_TotpTick>(
              valueListenable: tick,
              builder: (_, _, _) {
                final timing = _computeTotpTiming(readCode(), nowMs());
                final codeView = timing.codeView;
                return Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: KSpace.sm,
                        runSpacing: KSpace.xs,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              formatTotpCode(
                                codeView?.code,
                                remainingMs: codeView == null
                                    ? null
                                    : timing.remainingMs,
                              ),
                              maxLines: 1,
                              softWrap: false,
                              style: ui
                                  .style(
                                    KTypeTokens.totpListCode,
                                    color: timing.urgent
                                        ? c.error
                                        : c.onSurface,
                                  )
                                  .copyWith(
                                    fontFeatures: tabular,
                                    letterSpacing: KTypeTokens.totpCodeSpacing,
                                  ),
                            ),
                          ),
                          if (isCopied)
                            Semantics(
                              liveRegion: true,
                              label: copiedLabel,
                              child: ExcludeSemantics(
                                child: Container(
                                  key: Key('workspace-totp-copied-${entry.id}'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: KControlShared.chipPadH,
                                    vertical: KControlShared.chipPadV,
                                  ),
                                  decoration: kCornerDecoration(
                                    color: c.tealC,
                                    borderRadius: BorderRadius.circular(
                                      KRadius.chip,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: KSpace.xs,
                                    children: [
                                      GlyphIcon(
                                        Glyph.check,
                                        size: KIconSize.sm,
                                        color: c.onTealC,
                                      ),
                                      Text(
                                        context.l10n.commonCopied,
                                        style: ui
                                            .style(
                                              ui.type.caption,
                                              color: c.onTealC,
                                            )
                                            .copyWith(
                                              fontWeight: KTypeTokens.medium,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else
                            GlyphIcon(
                              Glyph.copy,
                              size: KIconSize.sm,
                              color: c.onSurfaceVariant,
                            ),
                        ],
                      ),
                    ),
                    if (codeView != null) ...[
                      const SizedBox(width: KSpace.sm),
                      KTotpRing(
                        remainingSeconds: timing.remainingSeconds,
                        period: timing.period,
                        urgent: timing.urgent,
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
