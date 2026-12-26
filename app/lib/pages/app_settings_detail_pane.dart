import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../theme/theme.dart';
import '../ui/glyphs.dart';
import '../ui/ui.dart';
import 'app_settings_navigation.dart';

class SettingsDetailHeader extends StatelessWidget {
  const SettingsDetailHeader({
    super.key,
    required this.compact,
    required this.showBack,
    required this.canLeaveRoute,
    required this.busy,
    required this.title,
    required this.titleKey,
    required this.titleFocusNode,
    required this.backFocusNode,
    required this.onBack,
    required this.onLeaveRoute,
    this.headerActions = const [],
    this.onPrepareLeaveRoute,
    this.onCancelLeavePointer,
  });

  final bool compact;
  final bool showBack;
  final bool canLeaveRoute;
  final bool busy;
  final String title;
  final Key titleKey;
  final FocusNode titleFocusNode;
  final FocusNode backFocusNode;
  final VoidCallback onBack;
  final VoidCallback onLeaveRoute;
  final List<Widget> headerActions;
  final VoidCallback? onPrepareLeaveRoute;
  final VoidCallback? onCancelLeavePointer;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final closeButton = (!compact && canLeaveRoute)
        ? buildSettingsReturnButton(
            label: l10n.settingsCloseTitle,
            glyph: Glyph.close,
            busy: busy,
            onLeaveRoute: onLeaveRoute,
            onPrepareLeaveRoute: onPrepareLeaveRoute,
            onCancelLeavePointer: onCancelLeavePointer,
          )
        : null;
    final Widget? trailing = headerActions.isEmpty && closeButton == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.sm,
            children: [...headerActions, ?closeButton],
          );
    return KPageHeader(
      compact: compact && showBack,
      title: title,
      titleKey: titleKey,
      titleFocusNode: titleFocusNode,
      leading: showBack
          ? KIconAction(
              key: const Key('settings-back'),
              label: l10n.settingsBackTitle,
              glyph: Glyph.back,
              style: KIconActionStyle.standard,
              focusNode: backFocusNode,
              onPressed: busy ? null : onBack,
            )
          : null,
      trailing: trailing,
    );
  }
}

Widget settingsOverlayPane({
  double? start,
  double? end,
  double? width,
  required bool visible,
  required Widget child,
}) => PositionedDirectional(
  start: start,
  end: end,
  top: 0,
  bottom: 0,
  width: width,
  child: Offstage(
    offstage: !visible,
    child: ExcludeFocus(excluding: !visible, child: child),
  ),
);

EdgeInsetsDirectional settingsDetailContentPadding(
  BuildContext context,
  bool compact,
) {
  final chrome = KWindowChrome.directionalPaddingOf(context);
  final inset = compact ? KSpace.compactSettingsInset : KSpace.settingsInset;
  return EdgeInsetsDirectional.fromSTEB(
    inset + (compact ? chrome.start : 0),
    KSpace.xs,
    inset + chrome.end,
    KSpace.lg + chrome.bottom,
  );
}

class SettingsDetailPane extends StatelessWidget {
  const SettingsDetailPane({
    super.key,
    required this.compact,
    required this.showBack,
    required this.canLeaveRoute,
    required this.busy,
    required this.selected,
    required this.titleFocusNode,
    required this.backFocusNode,
    required this.onBack,
    required this.onLeaveRoute,
    this.headerActions = const [],
    this.onPrepareLeaveRoute,
    this.onCancelLeavePointer,
    required this.contentPadding,
    this.applicationChild,
    this.libraryChild,
  });

  final bool compact;
  final bool showBack;
  final bool canLeaveRoute;
  final bool busy;
  final SettingsCategory selected;
  final FocusNode titleFocusNode;
  final FocusNode backFocusNode;
  final VoidCallback onBack;
  final VoidCallback onLeaveRoute;
  final List<Widget> headerActions;
  final VoidCallback? onPrepareLeaveRoute;
  final VoidCallback? onCancelLeavePointer;
  final EdgeInsetsDirectional contentPadding;
  final Widget? applicationChild;
  final Widget? libraryChild;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('en'));
    final ui = KUi.of(context);
    final chrome = KWindowChrome.directionalPaddingOf(context);
    final inset = compact ? KSpace.compactSettingsInset : KSpace.settingsInset;
    return ColoredBox(
      color: ui.liquid
          ? ui.colors.surface.withValues(alpha: ui.liquidTone.settingsDetail)
          : ui.colors.container,
      child: Stack(
        fit: StackFit.expand,
        children: [
          KWindowChrome.titlebarDragBand(context),
          Align(
            alignment: compact
                ? AlignmentDirectional.topStart
                : AlignmentDirectional.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.editorMax),
              child: KScrollUnderBar(
                headerPadding: EdgeInsetsDirectional.fromSTEB(
                  inset + (compact ? chrome.start : 0),
                  KWindowChrome.topBarSpacing(
                    context,
                    fallback: !compact && !ui.touch ? KSpace.rowGap : KSpace.xs,
                  ),
                  inset + chrome.end,
                  KSpace.sm,
                ),
                header: SettingsDetailHeader(
                  compact: compact,
                  showBack: showBack,
                  canLeaveRoute: canLeaveRoute,
                  busy: busy,
                  title: selected.localizedTitle(l10n),
                  titleKey: Key('settings-detail-${selected.name}'),
                  titleFocusNode: titleFocusNode,
                  backFocusNode: backFocusNode,
                  onBack: onBack,
                  onLeaveRoute: onLeaveRoute,
                  headerActions: headerActions,
                  onPrepareLeaveRoute: onPrepareLeaveRoute,
                  onCancelLeavePointer: onCancelLeavePointer,
                ),
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (applicationChild case final child?)
                      ListView(
                        key: PageStorageKey(
                          'settings-detail-scroll-${selected.name}',
                        ),
                        primary: false,
                        padding: contentPadding,
                        children: [child],
                      ),
                    ?libraryChild,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ui = KUi.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: ui.metrics.settingsRow),
      child: Padding(
        padding: ui.settingsRowPadding,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            text,
            style: ui.style(ui.type.body, color: ui.colors.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}
