import 'package:material_ui/material_ui.dart';

import '../host/effect_host.dart';
import '../l10n/l10n.dart';
import '../src/rust/api/session_views.dart';
import '../src/rust/api/totp.dart';
import '../src/rust/api/ui.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'shared/entry_visuals.dart';
import 'shared/totp_preview_card.dart';
import 'workspace_reader_fields.dart';

class TotpRow extends StatefulWidget {
  const TotpRow({
    super.key,
    required this.code,
    required this.onCopy,
    this.onRefresh,
    this.nowMs,
    this.clock,
  });

  final TotpCodeView code;
  final Future<ClipboardCopyOutcomeView> Function() onCopy;
  final VoidCallback? onRefresh;
  final int Function()? nowMs;
  final DateTime Function()? clock;

  @override
  State<TotpRow> createState() => _TotpRowState();
}

class _TotpRowState extends State<TotpRow> with WidgetsBindingObserver {
  late final TotpCountdownController _countdown;

  DateTime _now() =>
      widget.clock?.call() ??
      (widget.nowMs != null
          ? DateTime.fromMillisecondsSinceEpoch(widget.nowMs!())
          : DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _countdown = TotpCountdownController(
      now: _now,
      onExpired: () {
        if (mounted) widget.onRefresh?.call();
      },
    );
    _countdown.update(widget.code.validUntilMs.toInt(), notify: false);
  }

  @override
  void didUpdateWidget(covariant TotpRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code.validUntilMs != widget.code.validUntilMs) {
      _countdown.update(widget.code.validUntilMs.toInt(), notify: false);
    } else if (oldWidget.clock != widget.clock ||
        oldWidget.nowMs != widget.nowMs) {
      _countdown.restart(widget.code.validUntilMs.toInt(), notify: false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _countdown.handleLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final colors = ui.colors;
    const tabular = [FontFeature.tabularFigures()];
    final labelStyle = ui.style(
      ui.type.fieldLabel,
      color: colors.onSurfaceVariant,
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: workspaceFieldRowInset(context)),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: KSpace.sm,
        runSpacing: KSpace.xs,
        children: [
          _buildCodeSection(context, ui, labelStyle, tabular),
          _buildCountdownSection(labelStyle.copyWith(fontFeatures: tabular)),
        ],
      ),
    );
  }

  Widget _buildCodeSection(
    BuildContext context,
    KUi ui,
    TextStyle labelStyle,
    List<FontFeature> tabular,
  ) {
    final colors = ui.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.lg,
      children: [
        workspaceFieldBadge(
          context,
          const IdentityGlyphIcon(IdentityGlyph.timer),
          colors.tealC,
          colors.onTealC,
        ),
        Flexible(
          child: ValueListenableBuilder<int>(
            valueListenable: _countdown,
            builder: (_, _, _) {
              final remaining = _countdown.remainingSeconds;
              final urgent = isTotpUrgent(remaining, widget.code.period);
              final codeStyle = ui
                  .style(
                    KTypeTokens.totpCode,
                    color: urgent ? colors.error : colors.onSurface,
                  )
                  .copyWith(
                    fontFeatures: tabular,
                    letterSpacing: KTypeTokens.totpCodeSpacing,
                  );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.totpRefreshLabel(widget.code.period),
                    style: labelStyle,
                  ),
                  Text(
                    formatTotpCode(
                      widget.code.code,
                      remainingMs: _countdown.remainingMs,
                    ),
                    style: codeStyle,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCountdownSection(TextStyle timerStyle) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: KSpace.sm,
    children: [
      ValueListenableBuilder<int>(
        valueListenable: _countdown,
        builder: (_, _, _) {
          final remaining = _countdown.remainingSeconds;
          return KTotpRing(
            remainingSeconds: remaining,
            period: widget.code.period,
            urgent: isTotpUrgent(remaining, widget.code.period),
            size: KControlShared.totpRingLarge,
          );
        },
      ),
      ReaderCopyAction(
        actionKey: const Key('workspace-copy-totp'),
        label: context.l10n.totpCopyCode,
        onCopy: widget.onCopy,
      ),
    ],
  );
}

class WorkspaceRelatedCard extends StatefulWidget {
  const WorkspaceRelatedCard({
    super.key,
    required this.session,
    required this.entryId,
    required this.host,
    required this.attachments,
    this.clock,
  });

  final String session;
  final String entryId;
  final EffectHost host;
  final List<Widget> attachments;
  final DateTime Function()? clock;

  @override
  State<WorkspaceRelatedCard> createState() => _WorkspaceRelatedCardState();
}

class _WorkspaceRelatedCardState extends State<WorkspaceRelatedCard> {
  TotpCodeView? _value;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant WorkspaceRelatedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session ||
        oldWidget.entryId != widget.entryId) {
      _read();
    }
  }

  void _read() {
    try {
      _value = workspaceReadTotp(session: widget.session, id: widget.entryId);
    } on OpenErrorView {
      _value = null;
    }
  }

  @override
  void dispose() {
    _value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    if (value == null && widget.attachments.isEmpty) {
      return const SizedBox.shrink();
    }
    final l = context.l10n;
    final ui = KUi.of(context);
    final attachmentHeading = Padding(
      padding: const EdgeInsetsDirectional.only(
        start: KSpace.xs,
        bottom: KSpace.xs,
      ),
      child: Text(
        l.commonAttachments,
        style: ui.style(ui.type.fieldLabel, color: ui.colors.onSurfaceVariant),
      ),
    );
    if (value == null) {
      return Padding(
        key: const Key('workspace-related-card'),
        padding: const EdgeInsets.only(top: KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            attachmentHeading,
            workspaceGlassRows(ui, widget.attachments),
          ],
        ),
      );
    }
    final rows = <Widget>[
      TotpRow(
        code: value,
        clock: widget.clock,
        onRefresh: () {
          if (mounted) setState(_read);
        },
        onCopy: () =>
            workspaceCopyTotp(session: widget.session, id: widget.entryId),
      ),
      if (widget.attachments.isNotEmpty) ...[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: KSpace.sm),
              child: Text(
                l.commonAttachments,
                style: ui.style(
                  ui.type.fieldLabel,
                  color: ui.colors.onSurfaceVariant,
                ),
              ),
            ),
            widget.attachments.first,
          ],
        ),
        ...widget.attachments.skip(1),
      ],
    ];
    return Padding(
      key: const Key('workspace-related-card'),
      padding: const EdgeInsets.only(top: KSpace.md),
      child: workspaceGlassRows(ui, rows),
    );
  }
}
