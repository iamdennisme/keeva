import 'package:keeva/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

const kTestLocalizationsDelegates = AppLocalizations.localizationsDelegates;
const kTestSupportedLocales = AppLocalizations.supportedLocales;
const kTestLocaleZh = Locale('zh');
const kTestLocaleEn = Locale('en');

MaterialApp localizedMaterialApp({
  Key? key,
  GlobalKey<NavigatorState>? navigatorKey,
  List<NavigatorObserver> navigatorObservers = const [],
  Locale locale = kTestLocaleZh,
  ThemeData? theme,
  ThemeData? darkTheme,
  ThemeMode? themeMode,
  Duration themeAnimationDuration = Duration.zero,
  TransitionBuilder? builder,
  String title = 'Keeva',
  Widget? home,
  bool debugShowCheckedModeBanner = false,
}) => MaterialApp(
  key: key,
  navigatorKey: navigatorKey,
  navigatorObservers: navigatorObservers,
  localizationsDelegates: kTestLocalizationsDelegates,
  supportedLocales: kTestSupportedLocales,
  locale: locale,
  theme: theme,
  darkTheme: darkTheme,
  themeMode: themeMode,
  themeAnimationDuration: themeAnimationDuration,
  builder: builder,
  title: title,
  home: home,
  debugShowCheckedModeBanner: debugShowCheckedModeBanner,
);
