import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../src/rust/api/vault.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_choice_grid.dart';

String appearanceModeLabel(AppearanceModeView mode, AppLocalizations l10n) =>
    switch (mode) {
      AppearanceModeView.system => l10n.settingsAppearanceModeSystem,
      AppearanceModeView.light => l10n.settingsAppearanceModeLight,
      AppearanceModeView.dark => l10n.settingsAppearanceModeDark,
    };

String surfaceMaterialLabel(
  SurfaceMaterialView material,
  AppLocalizations l10n,
) => switch (material) {
  SurfaceMaterialView.liquid => l10n.settingsSurfaceMaterialLiquid,
  SurfaceMaterialView.standard => l10n.settingsSurfaceMaterialStandard,
};

(KIconPack, String) iconPackOption(
  IconPackView pack,
  AppLocalizations l10n,
) => switch (pack) {
  IconPackView.solar => (KIconPack.solar, l10n.settingsIconPackSolar),
  IconPackView.phosphor => (KIconPack.phosphor, l10n.settingsIconPackPhosphor),
  IconPackView.mingcute => (KIconPack.mingcute, l10n.settingsIconPackMingcute),
  IconPackView.hugeicons => (
    KIconPack.hugeicons,
    l10n.settingsIconPackHugeicons,
  ),
};

String colorStyleLabel(ColorStyleView style, {AppLocalizations? l10n}) {
  final l = l10n ?? lookupAppLocalizations(const Locale('zh'));
  return switch (style) {
    ColorStyleView.ocean => l.settingsColorOcean,
    ColorStyleView.violet => l.settingsColorViolet,
    ColorStyleView.emerald => l.settingsColorEmerald,
    ColorStyleView.terracotta => l.settingsColorTerracotta,
    ColorStyleView.amber => l.settingsColorAmber,
    ColorStyleView.berry => l.settingsColorBerry,
  };
}

class AppearanceSettingsSection extends StatelessWidget {
  const AppearanceSettingsSection({
    super.key,
    required this.projection,
    required this.compact,
    required this.busy,
    required this.onColorStyle,
    required this.onAppearanceMode,
    required this.onSurfaceMaterial,
    required this.onIconPack,
    this.onAppLanguage,
  });

  final SettingsProjectionView projection;
  final bool compact, busy;
  final ValueChanged<ColorStyleView> onColorStyle;
  final ValueChanged<AppearanceModeView> onAppearanceMode;
  final ValueChanged<SurfaceMaterialView> onSurfaceMaterial;
  final ValueChanged<IconPackView> onIconPack;
  final ValueChanged<AppLanguageView>? onAppLanguage;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final gap = SizedBox(height: ui.touch ? KSpace.xl : KSpace.lg);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildColorSection(context, l10n, Theme.of(context).brightness),
        if (MediaQuery.highContrastOf(context)) ...[
          const SizedBox(height: KSpace.sm),
          Text(
            l10n.settingsHighContrastNotice,
            style: ui.style(ui.type.caption, color: ui.colors.onSurfaceVariant),
          ),
        ],
        gap,
        _segmented<AppearanceModeView>(
          title: l10n.settingsAppearanceModeTitle,
          options: {
            for (final mode in AppearanceModeView.values)
              mode: appearanceModeLabel(mode, l10n),
          },
          keyPrefix: 'mode',
          selected: projection.appearanceMode,
          onSelected: onAppearanceMode,
        ),
        gap,
        _segmented<SurfaceMaterialView>(
          title: l10n.settingsSurfaceMaterialTitle,
          options: {
            for (final mat in SurfaceMaterialView.values)
              mat: surfaceMaterialLabel(mat, l10n),
          },
          keyPrefix: 'material',
          selected: projection.surfaceMaterial,
          onSelected: onSurfaceMaterial,
        ),
        if (onAppLanguage case final onLanguage?) ...[
          gap,
          _segmented<AppLanguageView>(
            title: l10n.settingsLanguageSectionTitle,
            options: {
              AppLanguageView.system: l10n.settingsLanguageSystem,
              AppLanguageView.zhHans: '简体中文',
              AppLanguageView.en: 'English',
            },
            keyPrefix: 'language',
            selected: projection.appLanguage,
            onSelected: onLanguage,
          ),
        ],
        gap,
        _buildIconPackSection(context, l10n, ui),
      ],
    );
  }

  Widget _choiceGrid(BuildContext context, int columns, List<Widget> children) {
    final direction = Directionality.of(context);
    return Column(
      spacing: KSpace.sm,
      children: [
        for (var start = 0; start < children.length; start += columns)
          EqualChoiceRow(
            columns: columns,
            spacing: KSpace.sm,
            textDirection: direction,
            children: children
                .skip(start)
                .take(columns)
                .toList(growable: false),
          ),
      ],
    );
  }

  Widget _segmented<T extends Enum>({
    required String title,
    required Map<T, String> options,
    required String keyPrefix,
    required T selected,
    required ValueChanged<T> onSelected,
  }) => SettingsSection(
    title: title,
    child: KSegmentedChoice<T>(
      options: options,
      optionKeys: {
        for (final v in options.keys) v: Key('settings-$keyPrefix-${v.name}'),
      },
      selected: selected,
      settingsStyle: true,
      onSelected: busy ? null : onSelected,
    ),
  );

  Widget _buildColorSection(
    BuildContext context,
    AppLocalizations l10n,
    Brightness brightness,
  ) => SettingsSection(
    title: l10n.settingsColorThemeTitle,
    child: _choiceGrid(context, compact ? 2 : 3, [
      for (final style in ColorStyleView.values)
        KChoice(
          key: Key('settings-palette-${style.name}'),
          label: colorStyleLabel(style, l10n: l10n),
          selected: projection.colorStyle == style,
          onPressed: busy ? null : () => onColorStyle(style),
          preview: PaletteChoicePreview(
            compact: compact,
            colors: keevaColors(
              brightness: brightness,
              highContrast: MediaQuery.highContrastOf(context),
              style: KColorStyle.values.byName(style.name),
            ),
          ),
        ),
    ]),
  );

  Widget _iconBadge(KIconPack pack, IdentityGlyph g, Color fill, Color ink) =>
      DecoratedBox(
        decoration: kCornerDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(KRadius.tag),
        ),
        child: SizedBox.square(
          dimension: KIconSize.lg,
          child: Center(
            child: IdentityGlyphIcon(
              g,
              pack: pack,
              color: ink,
              size: KIconSize.md,
            ),
          ),
        ),
      );

  Widget _buildIconPackSection(
    BuildContext context,
    AppLocalizations l10n,
    KUi ui,
  ) {
    final c = ui.colors;
    return SettingsSection(
      title: l10n.settingsIconPackTitle,
      child: _choiceGrid(context, 2, [
        for (final pack in IconPackView.values)
          () {
            final (style, label) = iconPackOption(pack, l10n);
            return KChoice(
              key: Key('settings-pack-${pack.name}'),
              label: label,
              selected: projection.iconPack == pack,
              preview: Wrap(
                spacing: KSpace.xs,
                runSpacing: KSpace.xs,
                children: [
                  _iconBadge(style, IdentityGlyph.vault, c.blueC, c.onBlueC),
                  _iconBadge(style, IdentityGlyph.lock, c.tealC, c.onTealC),
                  _iconBadge(style, IdentityGlyph.star, c.orangeC, c.onOrangeC),
                ],
              ),
              onPressed: busy ? null : () => onIconPack(pack),
            );
          }(),
      ]),
    );
  }
}
