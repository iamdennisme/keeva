import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Keeva'**
  String get appTitle;

  /// No description provided for @settingsWindowTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsWindowTitle;

  /// No description provided for @settingsLanguageSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageSectionTitle;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageZhHans.
  ///
  /// In en, this message translates to:
  /// **'简体中文'**
  String get settingsLanguageZhHans;

  /// No description provided for @settingsLanguageEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEn;

  /// No description provided for @settingsAppearanceModeTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearanceModeTitle;

  /// No description provided for @settingsAppearanceModeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsAppearanceModeSystem;

  /// No description provided for @settingsAppearanceModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsAppearanceModeLight;

  /// No description provided for @settingsAppearanceModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsAppearanceModeDark;

  /// No description provided for @settingsSurfaceMaterialTitle.
  ///
  /// In en, this message translates to:
  /// **'Interface material'**
  String get settingsSurfaceMaterialTitle;

  /// No description provided for @settingsSurfaceMaterialLiquid.
  ///
  /// In en, this message translates to:
  /// **'Liquid glass'**
  String get settingsSurfaceMaterialLiquid;

  /// No description provided for @settingsSurfaceMaterialStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get settingsSurfaceMaterialStandard;

  /// No description provided for @settingsIconPackTitle.
  ///
  /// In en, this message translates to:
  /// **'Icon style'**
  String get settingsIconPackTitle;

  /// No description provided for @settingsIconPackSolar.
  ///
  /// In en, this message translates to:
  /// **'Solar Duotone'**
  String get settingsIconPackSolar;

  /// No description provided for @settingsIconPackPhosphor.
  ///
  /// In en, this message translates to:
  /// **'Phosphor Duotone'**
  String get settingsIconPackPhosphor;

  /// No description provided for @settingsIconPackMingcute.
  ///
  /// In en, this message translates to:
  /// **'Mingcute Solid'**
  String get settingsIconPackMingcute;

  /// No description provided for @settingsIconPackHugeicons.
  ///
  /// In en, this message translates to:
  /// **'Minimal Stroke'**
  String get settingsIconPackHugeicons;

  /// No description provided for @settingsColorThemeTitle.
  ///
  /// In en, this message translates to:
  /// **'Color theme'**
  String get settingsColorThemeTitle;

  /// No description provided for @settingsColorOcean.
  ///
  /// In en, this message translates to:
  /// **'Ocean'**
  String get settingsColorOcean;

  /// No description provided for @settingsColorViolet.
  ///
  /// In en, this message translates to:
  /// **'Violet'**
  String get settingsColorViolet;

  /// No description provided for @settingsColorEmerald.
  ///
  /// In en, this message translates to:
  /// **'Emerald'**
  String get settingsColorEmerald;

  /// No description provided for @settingsColorTerracotta.
  ///
  /// In en, this message translates to:
  /// **'Terracotta'**
  String get settingsColorTerracotta;

  /// No description provided for @settingsColorAmber.
  ///
  /// In en, this message translates to:
  /// **'Amber'**
  String get settingsColorAmber;

  /// No description provided for @settingsColorBerry.
  ///
  /// In en, this message translates to:
  /// **'Berry'**
  String get settingsColorBerry;

  /// No description provided for @settingsHighContrastNotice.
  ///
  /// In en, this message translates to:
  /// **'Using system high contrast'**
  String get settingsHighContrastNotice;

  /// No description provided for @settingsLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes and close?'**
  String get settingsLeaveTitle;

  /// No description provided for @settingsLeaveDetail.
  ///
  /// In en, this message translates to:
  /// **'Unable to save right now. Unsaved changes will be lost.'**
  String get settingsLeaveDetail;

  /// No description provided for @settingsLeaveCancel.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get settingsLeaveCancel;

  /// No description provided for @settingsLeaveDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard and close'**
  String get settingsLeaveDiscard;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
