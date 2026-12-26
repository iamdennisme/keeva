import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../theme/theme.dart';
import 'k_context.dart';

/// 仅展示 Rust 返回的强度分值。不接收密码，也不评估密码。
class KStrengthMeter extends StatelessWidget {
  const KStrengthMeter({super.key, required this.empty, required this.score})
    : assert(score >= 0 && score <= 4);

  final bool empty;
  final int score;

  static List<String> _labels(AppLocalizations l10n) => [
    l10n.uiStrengthVeryWeak,
    l10n.uiStrengthWeak,
    l10n.uiStrengthFair,
    l10n.uiStrengthStrong,
    l10n.uiStrengthVeryStrong,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final labels = _labels(l10n);
    final ui = KUi.of(context);
    final c = ui.colors;
    final level = empty ? '—' : labels[score];
    final activeColor = switch (score) {
      0 || 1 => c.error,
      2 => c.orange,
      3 => c.blue,
      _ => c.teal,
    };
    final levelColor = empty
        ? c.onSurfaceVariant
        : switch (score) {
            0 || 1 => c.error,
            4 => c.teal,
            _ => c.onSurface,
          };
    final trackFill = c.surface.withValues(alpha: KStateOpacity.subtleTop);
    return Semantics(
      container: true,
      liveRegion: true,
      label: l10n.uiStrengthLabel,
      value: level,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KControlShared.strengthGap,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: KSpace.sm,
            children: [
              Text(
                l10n.uiStrengthLabel,
                style: ui.style(ui.type.caption, color: c.onSurfaceVariant),
              ),
              Text(
                level,
                style: ui
                    .style(ui.type.caption, color: levelColor)
                    .copyWith(fontWeight: KTypeTokens.medium),
              ),
            ],
          ),
          SizedBox(
            height: KControlShared.strengthBarHeight,
            child: Row(
              spacing: KControlShared.strengthGap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < labels.length; index++)
                  Expanded(
                    child: DecoratedBox(
                      decoration: kCornerDecoration(
                        color: !empty && index <= score
                            ? activeColor
                            : trackFill,
                        side: !empty && index <= score
                            ? BorderSide.none
                            : BorderSide(
                                color: c.outline,
                                width: KStroke.border,
                              ),
                        borderRadius: BorderRadius.circular(
                          KRadius.strengthBar,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
