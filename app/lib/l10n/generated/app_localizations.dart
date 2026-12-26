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

  /// No description provided for @commonRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get commonRetry;

  /// No description provided for @commonSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @commonDeleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get commonDeleting;

  /// No description provided for @commonRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get commonRemove;

  /// No description provided for @commonOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get commonOpen;

  /// No description provided for @commonNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get commonNew;

  /// No description provided for @commonAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get commonAdd;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get commonNext;

  /// No description provided for @commonChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get commonChange;

  /// No description provided for @commonClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// No description provided for @commonRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get commonRefresh;

  /// No description provided for @commonEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get commonEdit;

  /// No description provided for @commonRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get commonRestore;

  /// No description provided for @commonCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get commonCopy;

  /// No description provided for @commonUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get commonUpdating;

  /// No description provided for @commonLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get commonLocal;

  /// No description provided for @commonLocalFileEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Local file…'**
  String get commonLocalFileEllipsis;

  /// No description provided for @commonReauthorize.
  ///
  /// In en, this message translates to:
  /// **'Reauthorize'**
  String get commonReauthorize;

  /// No description provided for @commonRelocate.
  ///
  /// In en, this message translates to:
  /// **'Relocate'**
  String get commonRelocate;

  /// No description provided for @commonOpenOfflineCache.
  ///
  /// In en, this message translates to:
  /// **'Open read-only offline cache'**
  String get commonOpenOfflineCache;

  /// No description provided for @commonUnnamedVault.
  ///
  /// In en, this message translates to:
  /// **'Untitled vault'**
  String get commonUnnamedVault;

  /// No description provided for @commonUnnamedFile.
  ///
  /// In en, this message translates to:
  /// **'Untitled file'**
  String get commonUnnamedFile;

  /// No description provided for @commonUnnamedEntry.
  ///
  /// In en, this message translates to:
  /// **'Untitled entry'**
  String get commonUnnamedEntry;

  /// No description provided for @commonCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get commonCurrent;

  /// No description provided for @commonReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read-only'**
  String get commonReadOnly;

  /// No description provided for @commonUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get commonUnavailable;

  /// No description provided for @commonDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get commonDetails;

  /// No description provided for @commonMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get commonMove;

  /// No description provided for @commonRevealFile.
  ///
  /// In en, this message translates to:
  /// **'Show file'**
  String get commonRevealFile;

  /// No description provided for @commonExportEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Export…'**
  String get commonExportEllipsis;

  /// No description provided for @commonShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get commonShow;

  /// No description provided for @commonHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get commonHide;

  /// No description provided for @commonSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get commonSkip;

  /// No description provided for @commonLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get commonLater;

  /// No description provided for @commonAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get commonAllow;

  /// No description provided for @commonDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get commonDeny;

  /// No description provided for @commonRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get commonRevoke;

  /// No description provided for @commonReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get commonReplace;

  /// No description provided for @commonBind.
  ///
  /// In en, this message translates to:
  /// **'Bind'**
  String get commonBind;

  /// No description provided for @commonLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get commonLogin;

  /// No description provided for @commonDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get commonDiscard;

  /// No description provided for @uiButtonBusy.
  ///
  /// In en, this message translates to:
  /// **'{label}, processing'**
  String uiButtonBusy(String label);

  /// No description provided for @uiChoiceSubtitleA11y.
  ///
  /// In en, this message translates to:
  /// **'{label}, {subtitle}'**
  String uiChoiceSubtitleA11y(String label, String subtitle);

  /// No description provided for @uiSelectValueA11y.
  ///
  /// In en, this message translates to:
  /// **'{title}, {value}'**
  String uiSelectValueA11y(String title, String value);

  /// No description provided for @uiWindowMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get uiWindowMinimize;

  /// No description provided for @uiWindowMaximize.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get uiWindowMaximize;

  /// No description provided for @uiWindowRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get uiWindowRestore;

  /// No description provided for @uiWindowClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get uiWindowClose;

  /// No description provided for @uiNavItemCountA11y.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{label}, {count} entry} other{{label}, {count} entries}}'**
  String uiNavItemCountA11y(String label, int count);

  /// No description provided for @uiRemotePathLabel.
  ///
  /// In en, this message translates to:
  /// **'Remote path'**
  String get uiRemotePathLabel;

  /// No description provided for @uiRemoteFolderOnlyItemA11y.
  ///
  /// In en, this message translates to:
  /// **'{name}, folders only'**
  String uiRemoteFolderOnlyItemA11y(String name);

  /// No description provided for @uiRemoteFolderOnly.
  ///
  /// In en, this message translates to:
  /// **'Folders only'**
  String get uiRemoteFolderOnly;

  /// No description provided for @uiRemoteEmptyFolders.
  ///
  /// In en, this message translates to:
  /// **'No subfolders in this folder'**
  String get uiRemoteEmptyFolders;

  /// No description provided for @uiRemoteEmptyVaults.
  ///
  /// In en, this message translates to:
  /// **'No vaults in this folder'**
  String get uiRemoteEmptyVaults;

  /// No description provided for @uiRemoteCreateHere.
  ///
  /// In en, this message translates to:
  /// **'Create vault here'**
  String get uiRemoteCreateHere;

  /// No description provided for @uiRemoteLoadingFolder.
  ///
  /// In en, this message translates to:
  /// **'Loading remote folder…'**
  String get uiRemoteLoadingFolder;

  /// No description provided for @uiRemoteFieldLabelA11y.
  ///
  /// In en, this message translates to:
  /// **'{label}: {value}'**
  String uiRemoteFieldLabelA11y(String label, String value);

  /// No description provided for @uiStrengthVeryWeak.
  ///
  /// In en, this message translates to:
  /// **'Very weak'**
  String get uiStrengthVeryWeak;

  /// No description provided for @uiStrengthWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get uiStrengthWeak;

  /// No description provided for @uiStrengthFair.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get uiStrengthFair;

  /// No description provided for @uiStrengthStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get uiStrengthStrong;

  /// No description provided for @uiStrengthVeryStrong.
  ///
  /// In en, this message translates to:
  /// **'Very strong'**
  String get uiStrengthVeryStrong;

  /// No description provided for @uiStrengthLabel.
  ///
  /// In en, this message translates to:
  /// **'Password strength'**
  String get uiStrengthLabel;

  /// No description provided for @uiToastClearInSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{Clears in {seconds} second} other{Clears in {seconds} seconds}}'**
  String uiToastClearInSeconds(int seconds);

  /// No description provided for @uiToastClose.
  ///
  /// In en, this message translates to:
  /// **'Dismiss notice'**
  String get uiToastClose;

  /// No description provided for @uiTotpRemainingSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{{seconds} second remaining} other{{seconds} seconds remaining}}'**
  String uiTotpRemainingSeconds(int seconds);

  /// No description provided for @hostCloseSavingTitle.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get hostCloseSavingTitle;

  /// No description provided for @hostCloseSavingDetail.
  ///
  /// In en, this message translates to:
  /// **'Do not force quit until finished'**
  String get hostCloseSavingDetail;

  /// No description provided for @hostCloseWindowSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save changes before closing this window?'**
  String get hostCloseWindowSaveTitle;

  /// No description provided for @hostCloseWindowSaveAction.
  ///
  /// In en, this message translates to:
  /// **'Save and close'**
  String get hostCloseWindowSaveAction;

  /// No description provided for @hostCloseWindowDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes and close window?'**
  String get hostCloseWindowDiscardTitle;

  /// No description provided for @hostCloseWindowDiscardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard and close'**
  String get hostCloseWindowDiscardAction;

  /// No description provided for @hostCloseProcessSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save changes before quitting?'**
  String get hostCloseProcessSaveTitle;

  /// No description provided for @hostCloseProcessSaveAction.
  ///
  /// In en, this message translates to:
  /// **'Save and quit'**
  String get hostCloseProcessSaveAction;

  /// No description provided for @hostCloseProcessDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes and quit?'**
  String get hostCloseProcessDiscardTitle;

  /// No description provided for @hostCloseProcessDiscardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard and quit'**
  String get hostCloseProcessDiscardAction;

  /// No description provided for @hostCloseSaveDetail.
  ///
  /// In en, this message translates to:
  /// **'Save your changes first, or discard unsaved edits.'**
  String get hostCloseSaveDetail;

  /// No description provided for @hostCloseDiscardDetail.
  ///
  /// In en, this message translates to:
  /// **'Unable to save right now. Unsaved changes will be lost.'**
  String get hostCloseDiscardDetail;

  /// No description provided for @hostRevealInFinder.
  ///
  /// In en, this message translates to:
  /// **'Reveal in Finder'**
  String get hostRevealInFinder;

  /// No description provided for @hostRevealInExplorer.
  ///
  /// In en, this message translates to:
  /// **'Show in File Explorer'**
  String get hostRevealInExplorer;

  /// No description provided for @hostRevealInFileManager.
  ///
  /// In en, this message translates to:
  /// **'Show in File Manager'**
  String get hostRevealInFileManager;

  /// No description provided for @menuOpenMain.
  ///
  /// In en, this message translates to:
  /// **'Open Main Window'**
  String get menuOpenMain;

  /// No description provided for @menuGenerator.
  ///
  /// In en, this message translates to:
  /// **'Generate Password'**
  String get menuGenerator;

  /// No description provided for @menuLock.
  ///
  /// In en, this message translates to:
  /// **'Lock Vault'**
  String get menuLock;

  /// No description provided for @menuAppSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings…'**
  String get menuAppSettings;

  /// No description provided for @menuQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit Keeva'**
  String get menuQuit;

  /// No description provided for @menuNewVault.
  ///
  /// In en, this message translates to:
  /// **'New Vault'**
  String get menuNewVault;

  /// No description provided for @menuOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Open Vault…'**
  String get menuOpenVault;

  /// No description provided for @menuCloseWindow.
  ///
  /// In en, this message translates to:
  /// **'Close Window'**
  String get menuCloseWindow;

  /// No description provided for @menuNewEntry.
  ///
  /// In en, this message translates to:
  /// **'New Entry'**
  String get menuNewEntry;

  /// No description provided for @menuEditEntry.
  ///
  /// In en, this message translates to:
  /// **'Edit Entry'**
  String get menuEditEntry;

  /// No description provided for @menuRecycleEntry.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin'**
  String get menuRecycleEntry;

  /// No description provided for @menuSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get menuSave;

  /// No description provided for @menuVaultSettings.
  ///
  /// In en, this message translates to:
  /// **'Vault Settings…'**
  String get menuVaultSettings;

  /// No description provided for @menuImportVault.
  ///
  /// In en, this message translates to:
  /// **'Import…'**
  String get menuImportVault;

  /// No description provided for @menuExportVault.
  ///
  /// In en, this message translates to:
  /// **'Export…'**
  String get menuExportVault;

  /// No description provided for @menuSearch.
  ///
  /// In en, this message translates to:
  /// **'Search Vault'**
  String get menuSearch;

  /// No description provided for @menuToggleSidebar.
  ///
  /// In en, this message translates to:
  /// **'Toggle Sidebar'**
  String get menuToggleSidebar;

  /// No description provided for @menuUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get menuUndo;

  /// No description provided for @menuRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get menuRedo;

  /// No description provided for @menuCut.
  ///
  /// In en, this message translates to:
  /// **'Cut'**
  String get menuCut;

  /// No description provided for @menuCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get menuCopy;

  /// No description provided for @menuPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get menuPaste;

  /// No description provided for @menuDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get menuDelete;

  /// No description provided for @menuSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get menuSelectAll;

  /// No description provided for @menuUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to update application menu'**
  String get menuUpdateFailed;

  /// No description provided for @fieldTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get fieldTitle;

  /// No description provided for @fieldUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get fieldUsername;

  /// No description provided for @fieldPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get fieldPassword;

  /// No description provided for @fieldUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get fieldUrl;

  /// No description provided for @fieldNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get fieldNotes;

  /// No description provided for @fieldCardholder.
  ///
  /// In en, this message translates to:
  /// **'Cardholder'**
  String get fieldCardholder;

  /// No description provided for @fieldCardNumber.
  ///
  /// In en, this message translates to:
  /// **'Card number'**
  String get fieldCardNumber;

  /// No description provided for @fieldExpiryDate.
  ///
  /// In en, this message translates to:
  /// **'Expiry date'**
  String get fieldExpiryDate;

  /// No description provided for @fieldSecurityCode.
  ///
  /// In en, this message translates to:
  /// **'Security code'**
  String get fieldSecurityCode;

  /// No description provided for @fieldFullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get fieldFullName;

  /// No description provided for @fieldIdNumber.
  ///
  /// In en, this message translates to:
  /// **'ID number'**
  String get fieldIdNumber;

  /// No description provided for @fieldBirthDate.
  ///
  /// In en, this message translates to:
  /// **'Birth date'**
  String get fieldBirthDate;

  /// No description provided for @fieldHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get fieldHost;

  /// No description provided for @fieldPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get fieldPort;

  /// No description provided for @fieldPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private key'**
  String get fieldPrivateKey;

  /// No description provided for @fieldSectionHeading.
  ///
  /// In en, this message translates to:
  /// **'Fields'**
  String get fieldSectionHeading;

  /// No description provided for @fieldAttachmentSlowSave.
  ///
  /// In en, this message translates to:
  /// **'{size} · Large attachment, saving may be slow'**
  String fieldAttachmentSlowSave(String size);

  /// No description provided for @fieldSaveBlockExternalDraft.
  ///
  /// In en, this message translates to:
  /// **'The vault was modified by another app. Your current draft was not overwritten.'**
  String get fieldSaveBlockExternalDraft;

  /// No description provided for @fieldSaveBlockConflictDraft.
  ///
  /// In en, this message translates to:
  /// **'Vault version conflict. Your current draft was not overwritten.'**
  String get fieldSaveBlockConflictDraft;

  /// No description provided for @fieldSaveBlockUncertainDraft.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the last save succeeded. Your draft is preserved.'**
  String get fieldSaveBlockUncertainDraft;

  /// No description provided for @fieldSaveBlockExternal.
  ///
  /// In en, this message translates to:
  /// **'The vault was modified by another app.'**
  String get fieldSaveBlockExternal;

  /// No description provided for @fieldSaveBlockConflict.
  ///
  /// In en, this message translates to:
  /// **'Vault version conflict.'**
  String get fieldSaveBlockConflict;

  /// No description provided for @fieldSaveBlockUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the last save succeeded.'**
  String get fieldSaveBlockUncertain;

  /// No description provided for @fieldSaveBlockDraftHint.
  ///
  /// In en, this message translates to:
  /// **'{message} Copy your edits first; reloading discards this draft.'**
  String fieldSaveBlockDraftHint(String message);

  /// No description provided for @fieldSaveBlockReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get fieldSaveBlockReload;

  /// No description provided for @fieldSaveBlockLoadLatest.
  ///
  /// In en, this message translates to:
  /// **'Load latest'**
  String get fieldSaveBlockLoadLatest;

  /// No description provided for @fieldSaveBlockDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard changes'**
  String get fieldSaveBlockDiscard;

  /// No description provided for @totpIssuer.
  ///
  /// In en, this message translates to:
  /// **'Issuer'**
  String get totpIssuer;

  /// No description provided for @totpConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Configuration'**
  String get totpConfiguration;

  /// No description provided for @totpConfigurationValue.
  ///
  /// In en, this message translates to:
  /// **'{digits} digits · {period} s'**
  String totpConfigurationValue(int digits, int period);

  /// No description provided for @totpRemainingShort.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{{seconds} s left} other{{seconds} s left}}'**
  String totpRemainingShort(int seconds);

  /// No description provided for @totpWaitingRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refreshing…'**
  String get totpWaitingRefresh;

  /// No description provided for @accessClipboardGeneratedPassword.
  ///
  /// In en, this message translates to:
  /// **'Generated password'**
  String get accessClipboardGeneratedPassword;

  /// No description provided for @accessClipboardTotp.
  ///
  /// In en, this message translates to:
  /// **'Verification code'**
  String get accessClipboardTotp;

  /// No description provided for @accessClipboardCustomField.
  ///
  /// In en, this message translates to:
  /// **'“{name}”'**
  String accessClipboardCustomField(String name);

  /// No description provided for @accessClipboardCopiedHistory.
  ///
  /// In en, this message translates to:
  /// **'Copied previous version · {label}'**
  String accessClipboardCopiedHistory(String label);

  /// No description provided for @accessClipboardCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied {label}'**
  String accessClipboardCopied(String label);

  /// No description provided for @accessLost.
  ///
  /// In en, this message translates to:
  /// **'This vault is no longer accessible'**
  String get accessLost;

  /// No description provided for @accessErrorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Incorrect master password or key file. Check both and retry; if correct, verify the file was not modified.'**
  String get accessErrorWrongPassword;

  /// No description provided for @accessErrorNotKdbx.
  ///
  /// In en, this message translates to:
  /// **'The selected file is not a readable vault'**
  String get accessErrorNotKdbx;

  /// No description provided for @accessErrorUnsupportedVersion.
  ///
  /// In en, this message translates to:
  /// **'Only KDBX 4.0 and 4.1 are supported'**
  String get accessErrorUnsupportedVersion;

  /// No description provided for @accessErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The vault exceeds the size limit'**
  String get accessErrorTooLarge;

  /// No description provided for @accessErrorPasswordTooLong.
  ///
  /// In en, this message translates to:
  /// **'The master password exceeds the length limit'**
  String get accessErrorPasswordTooLong;

  /// No description provided for @accessErrorResourceLimit.
  ///
  /// In en, this message translates to:
  /// **'File size or encryption parameters exceed supported limits. Adjust and retry.'**
  String get accessErrorResourceLimit;

  /// No description provided for @accessErrorCorrupted.
  ///
  /// In en, this message translates to:
  /// **'The vault file is corrupted and cannot be read. Try opening a backup.'**
  String get accessErrorCorrupted;

  /// No description provided for @accessErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Vault file not found. Check its location and retry.'**
  String get accessErrorNotFound;

  /// No description provided for @accessErrorPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied reading this vault. Check file permissions and retry.'**
  String get accessErrorPermissionDenied;

  /// No description provided for @accessErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Operation in progress. Please try again shortly.'**
  String get accessErrorBusy;

  /// No description provided for @accessErrorStaleSession.
  ///
  /// In en, this message translates to:
  /// **'The vault is locked. Please unlock again.'**
  String get accessErrorStaleSession;

  /// No description provided for @accessErrorNoSuchItem.
  ///
  /// In en, this message translates to:
  /// **'Entry does not exist'**
  String get accessErrorNoSuchItem;

  /// No description provided for @accessErrorInvalidWebsite.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL. Check the format and retry.'**
  String get accessErrorInvalidWebsite;

  /// No description provided for @accessErrorInvalidKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Invalid key file format. Choose another file.'**
  String get accessErrorInvalidKeyFile;

  /// No description provided for @accessErrorEmptyPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter the master password'**
  String get accessErrorEmptyPassword;

  /// No description provided for @accessErrorAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'A file with this name already exists. Choose a different name.'**
  String get accessErrorAlreadyExists;

  /// No description provided for @accessErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Saving is not supported at this location'**
  String get accessErrorUnsupported;

  /// No description provided for @accessErrorOutcomeUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm creation. Check the destination folder.'**
  String get accessErrorOutcomeUncertain;

  /// No description provided for @accessErrorIo.
  ///
  /// In en, this message translates to:
  /// **'Failed to read the vault. Check the file and retry.'**
  String get accessErrorIo;

  /// No description provided for @accessKeyFileErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Key file not found. Check its location and choose again.'**
  String get accessKeyFileErrorNotFound;

  /// No description provided for @accessKeyFileErrorPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied reading the key file. Check permissions or choose another file.'**
  String get accessKeyFileErrorPermissionDenied;

  /// No description provided for @accessKeyFileErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Key file is too large. Confirm you selected the right file.'**
  String get accessKeyFileErrorTooLarge;

  /// No description provided for @accessKeyFileErrorReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to read the key file. Choose another file.'**
  String get accessKeyFileErrorReadFailed;

  /// No description provided for @accessCreateKeyFileSaved.
  ///
  /// In en, this message translates to:
  /// **'Key file “{name}” was saved and will not be deleted automatically'**
  String accessCreateKeyFileSaved(String name);

  /// No description provided for @accessCreateKeyFileUncertain.
  ///
  /// In en, this message translates to:
  /// **'Key file “{name}” may have been created. Check the destination folder.'**
  String accessCreateKeyFileUncertain(String name);

  /// No description provided for @accessLockReasonIdle.
  ///
  /// In en, this message translates to:
  /// **'Locked automatically due to inactivity'**
  String get accessLockReasonIdle;

  /// No description provided for @accessLockReasonScreenLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked automatically when screen locked'**
  String get accessLockReasonScreenLocked;

  /// No description provided for @accessLockReasonSleep.
  ///
  /// In en, this message translates to:
  /// **'Locked automatically on sleep'**
  String get accessLockReasonSleep;

  /// No description provided for @accessUnavailablePermissionHeading.
  ///
  /// In en, this message translates to:
  /// **'File access required'**
  String get accessUnavailablePermissionHeading;

  /// No description provided for @accessUnavailablePermissionDesc.
  ///
  /// In en, this message translates to:
  /// **'Keeva does not have permission to read this vault'**
  String get accessUnavailablePermissionDesc;

  /// No description provided for @accessUnavailableNotFoundHeading.
  ///
  /// In en, this message translates to:
  /// **'Vault file not found'**
  String get accessUnavailableNotFoundHeading;

  /// No description provided for @accessUnavailableNotFoundDesc.
  ///
  /// In en, this message translates to:
  /// **'The original file may have been moved or deleted'**
  String get accessUnavailableNotFoundDesc;

  /// No description provided for @accessUnavailableAuthExpiredHeading.
  ///
  /// In en, this message translates to:
  /// **'Reauthorization required'**
  String get accessUnavailableAuthExpiredHeading;

  /// No description provided for @accessUnavailableAuthExpiredDesc.
  ///
  /// In en, this message translates to:
  /// **'Connection authorization expired. Please reauthorize.'**
  String get accessUnavailableAuthExpiredDesc;

  /// No description provided for @accessUnavailableNetworkHeading.
  ///
  /// In en, this message translates to:
  /// **'Unable to reach remote server'**
  String get accessUnavailableNetworkHeading;

  /// No description provided for @accessUnavailableNetworkDesc.
  ///
  /// In en, this message translates to:
  /// **'Check your network connection and retry'**
  String get accessUnavailableNetworkDesc;

  /// No description provided for @accessUnavailableUnreadableHeading.
  ///
  /// In en, this message translates to:
  /// **'Unable to read vault'**
  String get accessUnavailableUnreadableHeading;

  /// No description provided for @accessUnavailableUnreadableDesc.
  ///
  /// In en, this message translates to:
  /// **'Check the file location or connection status'**
  String get accessUnavailableUnreadableDesc;

  /// No description provided for @accessUnavailableAuthExpiredSource.
  ///
  /// In en, this message translates to:
  /// **'{source} authorization expired'**
  String accessUnavailableAuthExpiredSource(String source);

  /// No description provided for @accessUnavailableOriginalPath.
  ///
  /// In en, this message translates to:
  /// **'{description}\nOriginal path: {path}'**
  String accessUnavailableOriginalPath(String description, String path);

  /// No description provided for @accessIssueRequiresPassword.
  ///
  /// In en, this message translates to:
  /// **'Verification succeeded, but the vault could not be opened. Unlock with your master password.'**
  String get accessIssueRequiresPassword;

  /// No description provided for @accessIssueDifferentFile.
  ///
  /// In en, this message translates to:
  /// **'The selected file does not match the original vault'**
  String get accessIssueDifferentFile;

  /// No description provided for @accessIssueSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to update the recent vaults list'**
  String get accessIssueSaveFailed;

  /// No description provided for @accessQuickUnlockInvalidated.
  ///
  /// In en, this message translates to:
  /// **'Quick unlock expired. Unlock with your master password and enable it again.'**
  String get accessQuickUnlockInvalidated;

  /// No description provided for @accessQuickUnlockUnavailableNamed.
  ///
  /// In en, this message translates to:
  /// **'{name} is temporarily unavailable. Unlock with your master password.'**
  String accessQuickUnlockUnavailableNamed(String name);

  /// No description provided for @accessQuickUnlockLabelDefault.
  ///
  /// In en, this message translates to:
  /// **'Quick unlock'**
  String get accessQuickUnlockLabelDefault;

  /// No description provided for @accessBiometricFaceIdAndroid.
  ///
  /// In en, this message translates to:
  /// **'Face unlock'**
  String get accessBiometricFaceIdAndroid;

  /// No description provided for @accessBiometricFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get accessBiometricFingerprint;

  /// No description provided for @accessBiometricDevice.
  ///
  /// In en, this message translates to:
  /// **'Device authentication'**
  String get accessBiometricDevice;

  /// No description provided for @accessQuickUnlockAction.
  ///
  /// In en, this message translates to:
  /// **'Unlock with {name}'**
  String accessQuickUnlockAction(String name);

  /// No description provided for @accessQuickUnlockSwitchNamed.
  ///
  /// In en, this message translates to:
  /// **'Use {name}'**
  String accessQuickUnlockSwitchNamed(String name);

  /// No description provided for @accessQuickUnlockUnavailableGeneric.
  ///
  /// In en, this message translates to:
  /// **'Biometrics are currently unavailable'**
  String get accessQuickUnlockUnavailableGeneric;

  /// No description provided for @accessQuickUnlockUnavailableBiometric.
  ///
  /// In en, this message translates to:
  /// **'{name} is currently unavailable'**
  String accessQuickUnlockUnavailableBiometric(String name);

  /// No description provided for @accessQuickUnlockEnableNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'Unlock with your master password first'**
  String get accessQuickUnlockEnableNotAvailable;

  /// No description provided for @accessQuickUnlockEnableBusy.
  ///
  /// In en, this message translates to:
  /// **'Updating quick unlock. Please wait.'**
  String get accessQuickUnlockEnableBusy;

  /// No description provided for @accessQuickUnlockEnableInvalidated.
  ///
  /// In en, this message translates to:
  /// **'Quick unlock expired. Enable it again.'**
  String get accessQuickUnlockEnableInvalidated;

  /// No description provided for @accessQuickUnlockEnableFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to enable quick unlock. Please try again later.'**
  String get accessQuickUnlockEnableFailed;

  /// No description provided for @accessQuickUnlockDisableFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to disable quick unlock. Please try again later.'**
  String get accessQuickUnlockDisableFailed;

  /// No description provided for @accessPickOriginalFile.
  ///
  /// In en, this message translates to:
  /// **'Choose original file…'**
  String get accessPickOriginalFile;

  /// No description provided for @accessChooseAnotherVault.
  ///
  /// In en, this message translates to:
  /// **'Choose another vault…'**
  String get accessChooseAnotherVault;

  /// No description provided for @remoteErrorInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTPS URL'**
  String get remoteErrorInvalidUrl;

  /// No description provided for @remoteErrorInsecureTransport.
  ///
  /// In en, this message translates to:
  /// **'Only HTTPS URLs are supported'**
  String get remoteErrorInsecureTransport;

  /// No description provided for @remoteErrorAuthExpired.
  ///
  /// In en, this message translates to:
  /// **'Connection authorization expired. Please reauthorize.'**
  String get remoteErrorAuthExpired;

  /// No description provided for @remoteErrorNetworkUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect. Check your network and retry.'**
  String get remoteErrorNetworkUnavailable;

  /// No description provided for @remoteErrorDropboxNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Dropbox authorization is not configured in this build'**
  String get remoteErrorDropboxNotConfigured;

  /// No description provided for @remoteErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Connection is in use. Try again shortly.'**
  String get remoteErrorBusy;

  /// No description provided for @remoteErrorTlsFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to establish a secure connection. Check the server certificate.'**
  String get remoteErrorTlsFailed;

  /// No description provided for @remoteErrorInvalidPath.
  ///
  /// In en, this message translates to:
  /// **'Invalid remote path'**
  String get remoteErrorInvalidPath;

  /// No description provided for @remoteErrorInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'Received an unreadable response from the server'**
  String get remoteErrorInvalidResponse;

  /// No description provided for @remoteErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Remote data exceeds the size limit'**
  String get remoteErrorTooLarge;

  /// No description provided for @remoteErrorInvalidConnection.
  ///
  /// In en, this message translates to:
  /// **'Invalid connection details. Check and retry.'**
  String get remoteErrorInvalidConnection;

  /// No description provided for @remoteErrorNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Operation has not started. Please retry.'**
  String get remoteErrorNotStarted;

  /// No description provided for @remoteErrorKeychain.
  ///
  /// In en, this message translates to:
  /// **'Unable to save or read connection credentials'**
  String get remoteErrorKeychain;

  /// No description provided for @remoteErrorStorage.
  ///
  /// In en, this message translates to:
  /// **'Unable to save or read connection settings'**
  String get remoteErrorStorage;

  /// No description provided for @remoteErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Remote file not found'**
  String get remoteErrorNotFound;

  /// No description provided for @remoteErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This operation is not supported for this connection'**
  String get remoteErrorUnsupported;

  /// No description provided for @relocateErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'Original vault file not found'**
  String get relocateErrorNotFound;

  /// No description provided for @relocateErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Save or finish pending changes, or lock the vault, before moving.'**
  String get relocateErrorBusy;

  /// No description provided for @relocateErrorInstallDirectory.
  ///
  /// In en, this message translates to:
  /// **'Cannot move a vault into the app installation directory'**
  String get relocateErrorInstallDirectory;

  /// No description provided for @relocateErrorNotWritable.
  ///
  /// In en, this message translates to:
  /// **'Destination directory is not writable. Choose another location.'**
  String get relocateErrorNotWritable;

  /// No description provided for @relocateErrorSameLocation.
  ///
  /// In en, this message translates to:
  /// **'Destination is the same as the current location'**
  String get relocateErrorSameLocation;

  /// No description provided for @relocateErrorInvalidPath.
  ///
  /// In en, this message translates to:
  /// **'Invalid destination path'**
  String get relocateErrorInvalidPath;

  /// No description provided for @relocateErrorWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to write destination file. Original file was unchanged.'**
  String get relocateErrorWriteFailed;

  /// No description provided for @relocateErrorVerifyFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to verify the copied file. Original file was kept.'**
  String get relocateErrorVerifyFailed;

  /// No description provided for @relocateErrorHeaderInvalid.
  ///
  /// In en, this message translates to:
  /// **'Could not parse the vault header. Original file was kept.'**
  String get relocateErrorHeaderInvalid;

  /// No description provided for @relocateErrorStorageFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update the vault index. Original file was kept.'**
  String get relocateErrorStorageFailed;

  /// No description provided for @relocateErrorRemote.
  ///
  /// In en, this message translates to:
  /// **'Cloud storage read/write failed. Check network or authorization and retry.'**
  String get relocateErrorRemote;

  /// No description provided for @shellGeneratorClose.
  ///
  /// In en, this message translates to:
  /// **'Close password generator'**
  String get shellGeneratorClose;

  /// No description provided for @shellCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed. Please retry.'**
  String get shellCopyFailed;

  /// No description provided for @shellAttachmentSaved.
  ///
  /// In en, this message translates to:
  /// **'Attachment saved'**
  String get shellAttachmentSaved;

  /// No description provided for @shellAttachmentPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Permission denied saving to this location. Check permissions or choose another folder.'**
  String get shellAttachmentPermissionDenied;

  /// No description provided for @shellAttachmentNotFound.
  ///
  /// In en, this message translates to:
  /// **'Destination or attachment not found. Please retry.'**
  String get shellAttachmentNotFound;

  /// No description provided for @shellAttachmentTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Attachment exceeds the destination size limit. Choose another location.'**
  String get shellAttachmentTooLarge;

  /// No description provided for @shellAttachmentSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save attachment. Check the destination and retry.'**
  String get shellAttachmentSaveFailed;

  /// No description provided for @shellWebsiteOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to open URL. Check the URL format or default browser settings.'**
  String get shellWebsiteOpenFailed;

  /// No description provided for @shellClipboardCleared.
  ///
  /// In en, this message translates to:
  /// **'Clipboard cleared'**
  String get shellClipboardCleared;

  /// No description provided for @shellRecentSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to update the recent vaults list. Your current vault is unaffected.'**
  String get shellRecentSaveFailed;

  /// No description provided for @unlockOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Open vault…'**
  String get unlockOpenVault;

  /// No description provided for @unlockNewVault.
  ///
  /// In en, this message translates to:
  /// **'New vault'**
  String get unlockNewVault;

  /// No description provided for @unlockChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get unlockChecking;

  /// No description provided for @unlockUnlocking.
  ///
  /// In en, this message translates to:
  /// **'Unlocking…'**
  String get unlockUnlocking;

  /// No description provided for @unlockAction.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlockAction;

  /// No description provided for @unlockMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get unlockMasterPassword;

  /// No description provided for @unlockHideMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Hide master password'**
  String get unlockHideMasterPassword;

  /// No description provided for @unlockShowMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Show master password'**
  String get unlockShowMasterPassword;

  /// No description provided for @unlockKeyFileOptional.
  ///
  /// In en, this message translates to:
  /// **'Key file (optional)'**
  String get unlockKeyFileOptional;

  /// No description provided for @unlockChooseKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Choose key file'**
  String get unlockChooseKeyFile;

  /// No description provided for @unlockReplaceKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Change key file · {name}'**
  String unlockReplaceKeyFile(String name);

  /// No description provided for @unlockClearKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Remove key file'**
  String get unlockClearKeyFile;

  /// No description provided for @createDefaultKeyFileName.
  ///
  /// In en, this message translates to:
  /// **'keyfile.keyx'**
  String get createDefaultKeyFileName;

  /// No description provided for @createDirInstallError.
  ///
  /// In en, this message translates to:
  /// **'Cannot write to this folder (app installation directory)'**
  String get createDirInstallError;

  /// No description provided for @createDirInvalidError.
  ///
  /// In en, this message translates to:
  /// **'Cannot write to this folder'**
  String get createDirInvalidError;

  /// No description provided for @createExistingKeyReadError.
  ///
  /// In en, this message translates to:
  /// **'Unable to read key file'**
  String get createExistingKeyReadError;

  /// No description provided for @createNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a name'**
  String get createNameRequired;

  /// No description provided for @createPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'Master passwords do not match'**
  String get createPasswordMismatch;

  /// No description provided for @createAbandonTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard new vault?'**
  String get createAbandonTitle;

  /// No description provided for @createAbandonDetail.
  ///
  /// In en, this message translates to:
  /// **'Your entered details will be lost'**
  String get createAbandonDetail;

  /// No description provided for @createAbandonCancel.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get createAbandonCancel;

  /// No description provided for @createStepKeyFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Key file'**
  String get createStepKeyFileTitle;

  /// No description provided for @createTitle.
  ///
  /// In en, this message translates to:
  /// **'New vault'**
  String get createTitle;

  /// No description provided for @createDismissError.
  ///
  /// In en, this message translates to:
  /// **'Dismiss error'**
  String get createDismissError;

  /// No description provided for @createSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Creating…'**
  String get createSubmitting;

  /// No description provided for @createSubmit.
  ///
  /// In en, this message translates to:
  /// **'Create vault'**
  String get createSubmit;

  /// No description provided for @createConfirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm master password'**
  String get createConfirmPassword;

  /// No description provided for @createShowConfirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Show confirm master password'**
  String get createShowConfirmPassword;

  /// No description provided for @createHideConfirmPassword.
  ///
  /// In en, this message translates to:
  /// **'Hide confirm master password'**
  String get createHideConfirmPassword;

  /// No description provided for @createNoFolderSelected.
  ///
  /// In en, this message translates to:
  /// **'No folder selected yet'**
  String get createNoFolderSelected;

  /// No description provided for @createSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get createSaveTo;

  /// No description provided for @createChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder…'**
  String get createChooseFolder;

  /// No description provided for @createCheckingFolder.
  ///
  /// In en, this message translates to:
  /// **'Checking folder…'**
  String get createCheckingFolder;

  /// No description provided for @createAddStorage.
  ///
  /// In en, this message translates to:
  /// **'Add storage'**
  String get createAddStorage;

  /// No description provided for @createLocalWithPath.
  ///
  /// In en, this message translates to:
  /// **'Local · {path}'**
  String createLocalWithPath(String path);

  /// No description provided for @createNoFolder.
  ///
  /// In en, this message translates to:
  /// **'No folder selected'**
  String get createNoFolder;

  /// No description provided for @createSameDirHint.
  ///
  /// In en, this message translates to:
  /// **'Recommend storing separately from the vault'**
  String get createSameDirHint;

  /// No description provided for @createNoKeyFileSelected.
  ///
  /// In en, this message translates to:
  /// **'No key file selected'**
  String get createNoKeyFileSelected;

  /// No description provided for @createChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose file…'**
  String get createChooseFile;

  /// No description provided for @createKeyModeNone.
  ///
  /// In en, this message translates to:
  /// **'Do not use a key file'**
  String get createKeyModeNone;

  /// No description provided for @createKeyModeGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate a new key file'**
  String get createKeyModeGenerate;

  /// No description provided for @createKeyModeGenerateSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Creates {name} (stored locally only)'**
  String createKeyModeGenerateSubtitle(String name);

  /// No description provided for @createKeyModeExisting.
  ///
  /// In en, this message translates to:
  /// **'Use an existing key file'**
  String get createKeyModeExisting;

  /// No description provided for @remoteConnectionMissing.
  ///
  /// In en, this message translates to:
  /// **'This connection was deleted or does not exist. Go back and select another.'**
  String get remoteConnectionMissing;

  /// No description provided for @remoteBusyReauthDropbox.
  ///
  /// In en, this message translates to:
  /// **'Reauthorizing Dropbox…'**
  String get remoteBusyReauthDropbox;

  /// No description provided for @remoteBusyOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Opening remote vault…'**
  String get remoteBusyOpenVault;

  /// No description provided for @remoteConnectingLabel.
  ///
  /// In en, this message translates to:
  /// **'Connecting to {label}…'**
  String remoteConnectingLabel(String label);

  /// No description provided for @remoteStorageActions.
  ///
  /// In en, this message translates to:
  /// **'Storage actions'**
  String get remoteStorageActions;

  /// No description provided for @remoteBrowseFolders.
  ///
  /// In en, this message translates to:
  /// **'Browse folders'**
  String get remoteBrowseFolders;

  /// No description provided for @remoteBrowseVaults.
  ///
  /// In en, this message translates to:
  /// **'Browse vaults'**
  String get remoteBrowseVaults;

  /// No description provided for @remoteDeleteStorage.
  ///
  /// In en, this message translates to:
  /// **'Delete storage'**
  String get remoteDeleteStorage;

  /// No description provided for @remoteStorageActionFor.
  ///
  /// In en, this message translates to:
  /// **'Storage actions · {name}'**
  String remoteStorageActionFor(String name);

  /// No description provided for @remoteAuthExpiredChip.
  ///
  /// In en, this message translates to:
  /// **'Reauth required'**
  String get remoteAuthExpiredChip;

  /// No description provided for @remoteReauthLabel.
  ///
  /// In en, this message translates to:
  /// **'Reauthorizing {name}…'**
  String remoteReauthLabel(String name);

  /// No description provided for @remoteDropboxDisabledTip.
  ///
  /// In en, this message translates to:
  /// **'Dropbox App Key is not configured. Go to Settings → Advanced to configure it.'**
  String get remoteDropboxDisabledTip;

  /// No description provided for @remoteDropboxDisabledTipLabel.
  ///
  /// In en, this message translates to:
  /// **'View Dropbox configuration notice'**
  String get remoteDropboxDisabledTipLabel;

  /// No description provided for @remoteDropboxUnconfigured.
  ///
  /// In en, this message translates to:
  /// **'Dropbox (App Key not configured)'**
  String get remoteDropboxUnconfigured;

  /// No description provided for @remoteCloudStorage.
  ///
  /// In en, this message translates to:
  /// **'Cloud storage'**
  String get remoteCloudStorage;

  /// No description provided for @remoteDropboxAppKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Configure Dropbox App Key first'**
  String get remoteDropboxAppKeyRequired;

  /// No description provided for @remoteConfigure.
  ///
  /// In en, this message translates to:
  /// **'Configure'**
  String get remoteConfigure;

  /// No description provided for @remoteTitlePickFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose storage location'**
  String get remoteTitlePickFolder;

  /// No description provided for @remoteTitleOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Open vault'**
  String get remoteTitleOpenVault;

  /// No description provided for @remoteTitleWebdavAdd.
  ///
  /// In en, this message translates to:
  /// **'Add WebDAV'**
  String get remoteTitleWebdavAdd;

  /// No description provided for @remoteTitleChooseVault.
  ///
  /// In en, this message translates to:
  /// **'Choose vault'**
  String get remoteTitleChooseVault;

  /// No description provided for @remoteBackToBrowser.
  ///
  /// In en, this message translates to:
  /// **'Back to vault picker'**
  String get remoteBackToBrowser;

  /// No description provided for @remoteBackToStorage.
  ///
  /// In en, this message translates to:
  /// **'Back to storage'**
  String get remoteBackToStorage;

  /// No description provided for @remoteSwitchStorage.
  ///
  /// In en, this message translates to:
  /// **'Switch storage'**
  String get remoteSwitchStorage;

  /// No description provided for @remoteCloseAddStorage.
  ///
  /// In en, this message translates to:
  /// **'Close add storage'**
  String get remoteCloseAddStorage;

  /// No description provided for @remoteClosePickFolder.
  ///
  /// In en, this message translates to:
  /// **'Close storage location picker'**
  String get remoteClosePickFolder;

  /// No description provided for @remoteCloseOpenVault.
  ///
  /// In en, this message translates to:
  /// **'Close open vault'**
  String get remoteCloseOpenVault;

  /// No description provided for @remoteUseThisFolder.
  ///
  /// In en, this message translates to:
  /// **'Use this folder'**
  String get remoteUseThisFolder;

  /// No description provided for @remoteStorageAdded.
  ///
  /// In en, this message translates to:
  /// **'Storage added'**
  String get remoteStorageAdded;

  /// No description provided for @remoteDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete storage?'**
  String get remoteDeleteConfirmTitle;

  /// No description provided for @remoteDeleteConfirmDetail.
  ///
  /// In en, this message translates to:
  /// **'Removes it from Keeva only. Cloud files are not deleted.'**
  String get remoteDeleteConfirmDetail;

  /// No description provided for @remoteDeleteConfirmAffected.
  ///
  /// In en, this message translates to:
  /// **'These vaults will also be removed from your list. Cloud files are unaffected.'**
  String get remoteDeleteConfirmAffected;

  /// No description provided for @remoteWebdavName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get remoteWebdavName;

  /// No description provided for @remoteWebdavNameError.
  ///
  /// In en, this message translates to:
  /// **'Check the name'**
  String get remoteWebdavNameError;

  /// No description provided for @remoteWebdavUrl.
  ///
  /// In en, this message translates to:
  /// **'HTTPS URL'**
  String get remoteWebdavUrl;

  /// No description provided for @remoteWebdavCredentialsError.
  ///
  /// In en, this message translates to:
  /// **'Check username and password'**
  String get remoteWebdavCredentialsError;

  /// No description provided for @remoteWebdavCredentialsFormatError.
  ///
  /// In en, this message translates to:
  /// **'Check username and password format'**
  String get remoteWebdavCredentialsFormatError;

  /// No description provided for @remoteWebdavShowPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get remoteWebdavShowPassword;

  /// No description provided for @remoteWebdavHidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get remoteWebdavHidePassword;

  /// No description provided for @remoteWebdavUpdatingAuth.
  ///
  /// In en, this message translates to:
  /// **'Updating WebDAV authorization…'**
  String get remoteWebdavUpdatingAuth;

  /// No description provided for @remoteWebdavConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to WebDAV…'**
  String get remoteWebdavConnecting;

  /// No description provided for @remoteWebdavUpdateAuth.
  ///
  /// In en, this message translates to:
  /// **'Update authorization'**
  String get remoteWebdavUpdateAuth;

  /// No description provided for @remoteDropboxStatusCustom.
  ///
  /// In en, this message translates to:
  /// **'Current: Custom'**
  String get remoteDropboxStatusCustom;

  /// No description provided for @remoteDropboxStatusBuiltin.
  ///
  /// In en, this message translates to:
  /// **'Current: Built-in'**
  String get remoteDropboxStatusBuiltin;

  /// No description provided for @remoteDropboxStatusUnconfigured.
  ///
  /// In en, this message translates to:
  /// **'Current: Not configured'**
  String get remoteDropboxStatusUnconfigured;

  /// No description provided for @remoteDropboxStatusUnconfiguredLong.
  ///
  /// In en, this message translates to:
  /// **'Current: Not configured (Dropbox unavailable)'**
  String get remoteDropboxStatusUnconfiguredLong;

  /// No description provided for @remoteDropboxConfigure.
  ///
  /// In en, this message translates to:
  /// **'Configure…'**
  String get remoteDropboxConfigure;

  /// No description provided for @remoteDropboxCloseDialog.
  ///
  /// In en, this message translates to:
  /// **'Close Dropbox App Key settings'**
  String get remoteDropboxCloseDialog;

  /// No description provided for @remoteDropboxRedirectCopied.
  ///
  /// In en, this message translates to:
  /// **'Redirect URI copied'**
  String get remoteDropboxRedirectCopied;

  /// No description provided for @remoteDropboxRedirectCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to copy redirect URI. Select and copy it manually.'**
  String get remoteDropboxRedirectCopyFailed;

  /// No description provided for @remoteDropboxKeyRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an App Key'**
  String get remoteDropboxKeyRequired;

  /// No description provided for @remoteDropboxResetDone.
  ///
  /// In en, this message translates to:
  /// **'Restored default App Key'**
  String get remoteDropboxResetDone;

  /// No description provided for @remoteDropboxClearedDone.
  ///
  /// In en, this message translates to:
  /// **'Cleared custom App Key'**
  String get remoteDropboxClearedDone;

  /// No description provided for @remoteDropboxSavedDone.
  ///
  /// In en, this message translates to:
  /// **'Saved Dropbox App Key'**
  String get remoteDropboxSavedDone;

  /// No description provided for @remoteDropboxSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save. Please try again later.'**
  String get remoteDropboxSaveFailed;

  /// No description provided for @remoteDropboxKeyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid App Key format. Do not include spaces.'**
  String get remoteDropboxKeyInvalid;

  /// No description provided for @remoteDropboxLockFirst.
  ///
  /// In en, this message translates to:
  /// **'Lock the active Dropbox vault first'**
  String get remoteDropboxLockFirst;

  /// No description provided for @remoteDropboxResetDefault.
  ///
  /// In en, this message translates to:
  /// **'Restore default'**
  String get remoteDropboxResetDefault;

  /// No description provided for @remoteDropboxClearCustom.
  ///
  /// In en, this message translates to:
  /// **'Clear custom'**
  String get remoteDropboxClearCustom;

  /// No description provided for @remoteDropboxRedirectLabel.
  ///
  /// In en, this message translates to:
  /// **'Redirect URI'**
  String get remoteDropboxRedirectLabel;

  /// No description provided for @remoteDropboxRedirectCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy redirect URI'**
  String get remoteDropboxRedirectCopy;

  /// No description provided for @remoteDropboxRedirectHelper.
  ///
  /// In en, this message translates to:
  /// **'Add this URI as an OAuth redirect URI in the Dropbox Developer Console'**
  String get remoteDropboxRedirectHelper;

  /// No description provided for @remoteDropboxLockFirstDetail.
  ///
  /// In en, this message translates to:
  /// **'Lock the active Dropbox vault before editing'**
  String get remoteDropboxLockFirstDetail;

  /// No description provided for @remoteDropboxChangeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to change Dropbox App Key right now. Try again later.'**
  String get remoteDropboxChangeUnavailable;

  /// No description provided for @remoteDropboxChangeUnavailableShort.
  ///
  /// In en, this message translates to:
  /// **'Dropbox App Key cannot be changed right now'**
  String get remoteDropboxChangeUnavailableShort;

  /// No description provided for @remoteDropboxCustomKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom App Key'**
  String get remoteDropboxCustomKeyLabel;

  /// No description provided for @autofillPairingTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow a new Chrome extension connection?'**
  String get autofillPairingTitle;

  /// No description provided for @autofillPairingSubject.
  ///
  /// In en, this message translates to:
  /// **'Extension ID: {id}'**
  String autofillPairingSubject(String id);

  /// No description provided for @autofillPairingDetail.
  ///
  /// In en, this message translates to:
  /// **'Only allow this if you just clicked the Chrome extension. Once allowed, it can autofill while unlocked.'**
  String get autofillPairingDetail;

  /// No description provided for @autofillPairingFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to process Chrome extension authorization. Please retry.'**
  String get autofillPairingFailed;

  /// No description provided for @autofillPasskeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Passkey'**
  String get autofillPasskeyTitle;

  /// No description provided for @autofillPasskeyExpired.
  ///
  /// In en, this message translates to:
  /// **'Passkey request expired and was reloaded'**
  String get autofillPasskeyExpired;

  /// No description provided for @autofillPasskeyAssertFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to complete passkey verification. Please retry.'**
  String get autofillPasskeyAssertFailed;

  /// No description provided for @autofillPasskeyPrepareFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to prepare passkey request. Please retry.'**
  String get autofillPasskeyPrepareFailed;

  /// No description provided for @autofillPasskeySavedNoCallback.
  ///
  /// In en, this message translates to:
  /// **'Passkey saved to your vault, but could not return to the app or site. Check whether it succeeded.'**
  String get autofillPasskeySavedNoCallback;

  /// No description provided for @autofillPasskeySaveFailedNoCallback.
  ///
  /// In en, this message translates to:
  /// **'Failed to save passkey. No registration result was returned to the site.'**
  String get autofillPasskeySaveFailedNoCallback;

  /// No description provided for @autofillPasskeySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save passkey. Please retry.'**
  String get autofillPasskeySaveFailed;

  /// No description provided for @autofillConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm autofill?'**
  String get autofillConfirmTitle;

  /// No description provided for @autofillConfirmDetail.
  ///
  /// In en, this message translates to:
  /// **'Fill this entry into {target}'**
  String autofillConfirmDetail(String target);

  /// No description provided for @autofillConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get autofillConfirmAction;

  /// No description provided for @autofillMatchExpired.
  ///
  /// In en, this message translates to:
  /// **'Matches expired and were refreshed'**
  String get autofillMatchExpired;

  /// No description provided for @autofillMissingFields.
  ///
  /// In en, this message translates to:
  /// **'This entry is missing fields required by this form. Complete them in Keeva first.'**
  String get autofillMissingFields;

  /// No description provided for @autofillFillFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to complete autofill. Please retry.'**
  String get autofillFillFailed;

  /// No description provided for @autofillCurrentApp.
  ///
  /// In en, this message translates to:
  /// **'Current app'**
  String get autofillCurrentApp;

  /// No description provided for @autofillMatchApp.
  ///
  /// In en, this message translates to:
  /// **'App match'**
  String get autofillMatchApp;

  /// No description provided for @autofillMatchHost.
  ///
  /// In en, this message translates to:
  /// **'Exact match'**
  String get autofillMatchHost;

  /// No description provided for @autofillMatchSite.
  ///
  /// In en, this message translates to:
  /// **'Same domain'**
  String get autofillMatchSite;

  /// No description provided for @autofillMatchManual.
  ///
  /// In en, this message translates to:
  /// **'Manual search'**
  String get autofillMatchManual;

  /// No description provided for @autofillMatchWithTotp.
  ///
  /// In en, this message translates to:
  /// **'{level} · Has code'**
  String autofillMatchWithTotp(String level);

  /// No description provided for @autofillUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock Keeva'**
  String get autofillUnlockTitle;

  /// No description provided for @autofillOpenMainToCreate.
  ///
  /// In en, this message translates to:
  /// **'Open Keeva to create a new vault first'**
  String get autofillOpenMainToCreate;

  /// No description provided for @autofillSelectEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose entry'**
  String get autofillSelectEntryTitle;

  /// No description provided for @autofillRequestSource.
  ///
  /// In en, this message translates to:
  /// **'Requested by'**
  String get autofillRequestSource;

  /// No description provided for @autofillMatchedEntries.
  ///
  /// In en, this message translates to:
  /// **'Matching entries'**
  String get autofillMatchedEntries;

  /// No description provided for @autofillSearchResults.
  ///
  /// In en, this message translates to:
  /// **'Search results'**
  String get autofillSearchResults;

  /// No description provided for @autofillSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search entries'**
  String get autofillSearchHint;

  /// No description provided for @autofillClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get autofillClearSearch;

  /// No description provided for @autofillNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching entries'**
  String get autofillNoMatches;

  /// No description provided for @autofillNoSearchResults.
  ///
  /// In en, this message translates to:
  /// **'No entries matching “{keyword}”'**
  String autofillNoSearchResults(String keyword);

  /// No description provided for @autofillNoMatchesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'No matching entries. Enter a keyword to search.'**
  String get autofillNoMatchesSearchHint;

  /// No description provided for @autofillSettingsUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to update autofill settings'**
  String get autofillSettingsUpdateFailed;

  /// No description provided for @autofillRevokeTitle.
  ///
  /// In en, this message translates to:
  /// **'Revoke browser authorization?'**
  String get autofillRevokeTitle;

  /// No description provided for @autofillRevokeDetail.
  ///
  /// In en, this message translates to:
  /// **'You will need to authorize it again after revoking'**
  String get autofillRevokeDetail;

  /// No description provided for @autofillRevokeAction.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get autofillRevokeAction;

  /// No description provided for @autofillServiceStopped.
  ///
  /// In en, this message translates to:
  /// **'Service not running'**
  String get autofillServiceStopped;

  /// No description provided for @autofillChromeExtensionTitle.
  ///
  /// In en, this message translates to:
  /// **'Chrome extension'**
  String get autofillChromeExtensionTitle;

  /// No description provided for @autofillBrowserTitle.
  ///
  /// In en, this message translates to:
  /// **'Browser autofill'**
  String get autofillBrowserTitle;

  /// No description provided for @autofillAuthorizedBrowsersTitle.
  ///
  /// In en, this message translates to:
  /// **'Authorized browsers'**
  String get autofillAuthorizedBrowsersTitle;

  /// No description provided for @autofillRefreshing.
  ///
  /// In en, this message translates to:
  /// **'Refreshing…'**
  String get autofillRefreshing;

  /// No description provided for @autofillNoAuthorizedExtensions.
  ///
  /// In en, this message translates to:
  /// **'No authorized extensions'**
  String get autofillNoAuthorizedExtensions;

  /// No description provided for @autofillIssueSecureStore.
  ///
  /// In en, this message translates to:
  /// **'Unable to access system secure storage'**
  String get autofillIssueSecureStore;

  /// No description provided for @autofillIssueStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Autofill service failed to start'**
  String get autofillIssueStartFailed;

  /// No description provided for @autofillIssueConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to connect to autofill service'**
  String get autofillIssueConnectFailed;

  /// No description provided for @autofillAndroidOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to open. Enable it in system settings.'**
  String get autofillAndroidOpenFailed;

  /// No description provided for @autofillAndroidChromeOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to open Chrome settings. Enable “Autofill using another service” in Chrome.'**
  String get autofillAndroidChromeOpenFailed;

  /// No description provided for @autofillAndroidChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get autofillAndroidChecking;

  /// No description provided for @autofillAndroidUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to read status'**
  String get autofillAndroidUnavailable;

  /// No description provided for @autofillAndroidEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get autofillAndroidEnabled;

  /// No description provided for @autofillAndroidDisabled.
  ///
  /// In en, this message translates to:
  /// **'Not enabled'**
  String get autofillAndroidDisabled;

  /// No description provided for @autofillAndroidSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'System autofill'**
  String get autofillAndroidSectionTitle;

  /// No description provided for @autofillAndroidSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Responds only to system autofill requests'**
  String get autofillAndroidSubtitle;

  /// No description provided for @autofillAndroidOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open system settings'**
  String get autofillAndroidOpenSettings;

  /// No description provided for @autofillAndroidChromeEnabled.
  ///
  /// In en, this message translates to:
  /// **'Chrome third-party autofill enabled'**
  String get autofillAndroidChromeEnabled;

  /// No description provided for @autofillAndroidChromeDisabled.
  ///
  /// In en, this message translates to:
  /// **'Chrome third-party autofill not enabled'**
  String get autofillAndroidChromeDisabled;

  /// No description provided for @autofillAndroidChromeEnabledDesc.
  ///
  /// In en, this message translates to:
  /// **'Native third-party autofill is enabled in Chrome'**
  String get autofillAndroidChromeEnabledDesc;

  /// No description provided for @autofillAndroidChromeDisabledDesc.
  ///
  /// In en, this message translates to:
  /// **'Enable “Autofill using another service” in Chrome settings and restart Chrome'**
  String get autofillAndroidChromeDisabledDesc;

  /// No description provided for @autofillAndroidOpenChromeSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Chrome settings'**
  String get autofillAndroidOpenChromeSettings;

  /// No description provided for @autofillExtensionRowLabel.
  ///
  /// In en, this message translates to:
  /// **'Chrome extension · {id}'**
  String autofillExtensionRowLabel(String id);

  /// No description provided for @passkeyBlockReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Vault is read-only'**
  String get passkeyBlockReadOnly;

  /// No description provided for @passkeyBlockSaveBlocked.
  ///
  /// In en, this message translates to:
  /// **'Unfinished changes exist'**
  String get passkeyBlockSaveBlocked;

  /// No description provided for @passkeyBlockExcluded.
  ///
  /// In en, this message translates to:
  /// **'A passkey already exists for this site'**
  String get passkeyBlockExcluded;

  /// No description provided for @passkeyErrorLocked.
  ///
  /// In en, this message translates to:
  /// **'Vault is locked'**
  String get passkeyErrorLocked;

  /// No description provided for @passkeyErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This passkey request is not supported'**
  String get passkeyErrorUnsupported;

  /// No description provided for @passkeyErrorUnsupportedAlgorithm.
  ///
  /// In en, this message translates to:
  /// **'This site\'s algorithm is not supported'**
  String get passkeyErrorUnsupportedAlgorithm;

  /// No description provided for @passkeyErrorNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching passkey'**
  String get passkeyErrorNoMatch;

  /// No description provided for @passkeyErrorExpired.
  ///
  /// In en, this message translates to:
  /// **'Request expired. Please retry.'**
  String get passkeyErrorExpired;

  /// No description provided for @passkeyErrorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed'**
  String get passkeyErrorSaveFailed;

  /// No description provided for @passkeyErrorReadbackUncertain.
  ///
  /// In en, this message translates to:
  /// **'Save status unconfirmed'**
  String get passkeyErrorReadbackUncertain;

  /// No description provided for @passkeyErrorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to complete request right now'**
  String get passkeyErrorUnavailable;

  /// No description provided for @passkeyUnverifiedSourceWithPackage.
  ///
  /// In en, this message translates to:
  /// **'Unverified source · {package}'**
  String passkeyUnverifiedSourceWithPackage(String package);

  /// No description provided for @passkeyUnverifiedSource.
  ///
  /// In en, this message translates to:
  /// **'Unverified source'**
  String get passkeyUnverifiedSource;

  /// No description provided for @passkeyChooseAccount.
  ///
  /// In en, this message translates to:
  /// **'Choose account'**
  String get passkeyChooseAccount;

  /// No description provided for @passkeySaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save passkey'**
  String get passkeySaveTitle;

  /// No description provided for @passkeyPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get passkeyPreparing;

  /// No description provided for @passkeySaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get passkeySaving;

  /// No description provided for @passkeyCannotSave.
  ///
  /// In en, this message translates to:
  /// **'Cannot save right now'**
  String get passkeyCannotSave;

  /// No description provided for @passkeyExistingEntries.
  ///
  /// In en, this message translates to:
  /// **'Existing entries'**
  String get passkeyExistingEntries;

  /// No description provided for @passkeyCandidateHasKeyA11y.
  ///
  /// In en, this message translates to:
  /// **'{title}, has passkey'**
  String passkeyCandidateHasKeyA11y(String title);

  /// No description provided for @passkeyHasKeyChip.
  ///
  /// In en, this message translates to:
  /// **'Has key'**
  String get passkeyHasKeyChip;

  /// No description provided for @passkeyNewEntry.
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get passkeyNewEntry;

  /// No description provided for @passkeyCollapseEditInfo.
  ///
  /// In en, this message translates to:
  /// **'Collapse details'**
  String get passkeyCollapseEditInfo;

  /// No description provided for @passkeyExpandEditInfo.
  ///
  /// In en, this message translates to:
  /// **'Expand details'**
  String get passkeyExpandEditInfo;

  /// No description provided for @passkeyEditInfo.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get passkeyEditInfo;

  /// No description provided for @passkeyOverwriteTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace passkey?'**
  String get passkeyOverwriteTitle;

  /// No description provided for @passkeyOverwriteDetail.
  ///
  /// In en, this message translates to:
  /// **'The previous passkey will remain in history.'**
  String get passkeyOverwriteDetail;

  /// No description provided for @settingsPreferenceSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save this setting. Previous value restored. Try again later.'**
  String get settingsPreferenceSaveFailed;

  /// No description provided for @settingsOpenVaultFirst.
  ///
  /// In en, this message translates to:
  /// **'Open and unlock a vault first'**
  String get settingsOpenVaultFirst;

  /// No description provided for @settingsCloseTitle.
  ///
  /// In en, this message translates to:
  /// **'Close settings'**
  String get settingsCloseTitle;

  /// No description provided for @settingsBackTitle.
  ///
  /// In en, this message translates to:
  /// **'Back to settings'**
  String get settingsBackTitle;

  /// No description provided for @settingsCategoriesLabel.
  ///
  /// In en, this message translates to:
  /// **'Settings categories'**
  String get settingsCategoriesLabel;

  /// No description provided for @settingsGroupPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsGroupPreferences;

  /// No description provided for @settingsGroupData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get settingsGroupData;

  /// No description provided for @settingsGroupCurrentVault.
  ///
  /// In en, this message translates to:
  /// **'Current vault · {name}'**
  String settingsGroupCurrentVault(String name);

  /// No description provided for @settingsGroupSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsGroupSystem;

  /// No description provided for @settingsCategoryAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsCategoryAppearance;

  /// No description provided for @settingsCategorySecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsCategorySecurity;

  /// No description provided for @settingsCategoryAutofill.
  ///
  /// In en, this message translates to:
  /// **'Autofill'**
  String get settingsCategoryAutofill;

  /// No description provided for @settingsCategoryVaults.
  ///
  /// In en, this message translates to:
  /// **'Vaults'**
  String get settingsCategoryVaults;

  /// No description provided for @settingsCategoryStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get settingsCategoryStorage;

  /// No description provided for @settingsCategoryAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get settingsCategoryAdvanced;

  /// No description provided for @settingsCategoryAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsCategoryAbout;

  /// No description provided for @settingsCategoryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsCategoryGeneral;

  /// No description provided for @settingsCategoryCredentials.
  ///
  /// In en, this message translates to:
  /// **'Password & key'**
  String get settingsCategoryCredentials;

  /// No description provided for @settingsCategoryTransfer.
  ///
  /// In en, this message translates to:
  /// **'Import & export'**
  String get settingsCategoryTransfer;

  /// No description provided for @settingsMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, one{{minutes} minute} other{{minutes} minutes}}'**
  String settingsMinutes(int minutes);

  /// No description provided for @settingsSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{{seconds} second} other{{seconds} seconds}}'**
  String settingsSeconds(int seconds);

  /// No description provided for @settingsUnlockLandingAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get settingsUnlockLandingAll;

  /// No description provided for @settingsUnlockLandingTotp.
  ///
  /// In en, this message translates to:
  /// **'Codes'**
  String get settingsUnlockLandingTotp;

  /// No description provided for @settingsUnlockLandingLastSection.
  ///
  /// In en, this message translates to:
  /// **'Last section'**
  String get settingsUnlockLandingLastSection;

  /// No description provided for @settingsSummarySecurityWithQuick.
  ///
  /// In en, this message translates to:
  /// **'Quick unlock · Idle {idle} · Clipboard {clipboard}'**
  String settingsSummarySecurityWithQuick(String idle, String clipboard);

  /// No description provided for @settingsSummarySecurity.
  ///
  /// In en, this message translates to:
  /// **'Idle {idle} · Clipboard {clipboard}'**
  String settingsSummarySecurity(String idle, String clipboard);

  /// No description provided for @settingsSummaryAutofill.
  ///
  /// In en, this message translates to:
  /// **'System autofill and passkeys'**
  String get settingsSummaryAutofill;

  /// No description provided for @settingsSummaryVaultCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No vaults} one{{count} vault} other{{count} vaults}}'**
  String settingsSummaryVaultCount(int count);

  /// No description provided for @settingsSummaryStorageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No cloud storage} one{{count} cloud storage} other{{count} cloud storages}}'**
  String settingsSummaryStorageCount(int count);

  /// No description provided for @settingsSummaryHistoryMax.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Keep {count} history version} other{Keep {count} history versions}}'**
  String settingsSummaryHistoryMax(int count);

  /// No description provided for @settingsSummaryHistoryEnabled.
  ///
  /// In en, this message translates to:
  /// **'Keep history versions'**
  String get settingsSummaryHistoryEnabled;

  /// No description provided for @settingsSummaryHistoryDisabled.
  ///
  /// In en, this message translates to:
  /// **'History disabled'**
  String get settingsSummaryHistoryDisabled;

  /// No description provided for @settingsSummaryCredsWithKey.
  ///
  /// In en, this message translates to:
  /// **'Master password · Key file'**
  String get settingsSummaryCredsWithKey;

  /// No description provided for @settingsSummaryDiagnosticsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Logging on'**
  String get settingsSummaryDiagnosticsEnabled;

  /// No description provided for @settingsSummaryDiagnosticsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Logging off'**
  String get settingsSummaryDiagnosticsDisabled;

  /// No description provided for @settingsSummaryDiagnosticsHasLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs available'**
  String get settingsSummaryDiagnosticsHasLogs;

  /// No description provided for @settingsSummaryDiagnosticsReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read log status'**
  String get settingsSummaryDiagnosticsReadFailed;

  /// No description provided for @settingsSectionQuickUnlock.
  ///
  /// In en, this message translates to:
  /// **'Quick unlock'**
  String get settingsSectionQuickUnlock;

  /// No description provided for @settingsSectionAutoLock.
  ///
  /// In en, this message translates to:
  /// **'Auto-lock'**
  String get settingsSectionAutoLock;

  /// No description provided for @settingsSectionClipboard.
  ///
  /// In en, this message translates to:
  /// **'Clipboard'**
  String get settingsSectionClipboard;

  /// No description provided for @settingsSectionStartup.
  ///
  /// In en, this message translates to:
  /// **'Startup'**
  String get settingsSectionStartup;

  /// No description provided for @settingsUnlockLandingTitle.
  ///
  /// In en, this message translates to:
  /// **'Default view after unlock'**
  String get settingsUnlockLandingTitle;

  /// No description provided for @settingsQuickUnlockChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking quick unlock status…'**
  String get settingsQuickUnlockChecking;

  /// No description provided for @settingsQuickUnlockBiometricPaused.
  ///
  /// In en, this message translates to:
  /// **'{name} · Biometrics temporarily unavailable'**
  String settingsQuickUnlockBiometricPaused(String name);

  /// No description provided for @settingsQuickUnlockUnlockWithPassword.
  ///
  /// In en, this message translates to:
  /// **'Unlock “{name}” with your master password first'**
  String settingsQuickUnlockUnlockWithPassword(String name);

  /// No description provided for @settingsQuickUnlockCannotModify.
  ///
  /// In en, this message translates to:
  /// **'{name} · Quick unlock cannot be changed right now'**
  String settingsQuickUnlockCannotModify(String name);

  /// No description provided for @settingsIdleLockTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock when idle'**
  String get settingsIdleLockTitle;

  /// No description provided for @settingsLockOnScreen.
  ///
  /// In en, this message translates to:
  /// **'Lock when screen locks'**
  String get settingsLockOnScreen;

  /// No description provided for @settingsLockOnScreenOrSleep.
  ///
  /// In en, this message translates to:
  /// **'Lock on screen lock or sleep'**
  String get settingsLockOnScreenOrSleep;

  /// No description provided for @settingsClipboardAutoClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear clipboard automatically'**
  String get settingsClipboardAutoClearTitle;

  /// No description provided for @settingsStorageReauthFailed.
  ///
  /// In en, this message translates to:
  /// **'Reauthorization failed. Try again later.'**
  String get settingsStorageReauthFailed;

  /// No description provided for @settingsVaultCloseDetail.
  ///
  /// In en, this message translates to:
  /// **'Close vault details'**
  String get settingsVaultCloseDetail;

  /// No description provided for @settingsVaultRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove vault?'**
  String get settingsVaultRemoveTitle;

  /// No description provided for @settingsVaultRemoveLocalDetail.
  ///
  /// In en, this message translates to:
  /// **'Removes from list only. Local file is not deleted.'**
  String get settingsVaultRemoveLocalDetail;

  /// No description provided for @settingsVaultRemoveRemoteDetail.
  ///
  /// In en, this message translates to:
  /// **'Removes from list only. Cloud file is unaffected.'**
  String get settingsVaultRemoveRemoteDetail;

  /// No description provided for @settingsVaultActionFor.
  ///
  /// In en, this message translates to:
  /// **'Vault actions · {name}'**
  String settingsVaultActionFor(String name);

  /// No description provided for @diagnosticsToggleFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to update logging switch. Try again later.'**
  String get diagnosticsToggleFailed;

  /// No description provided for @diagnosticsNoLogs.
  ///
  /// In en, this message translates to:
  /// **'No logs to export'**
  String get diagnosticsNoLogs;

  /// No description provided for @diagnosticsBusy.
  ///
  /// In en, this message translates to:
  /// **'Processing logs. Try again later.'**
  String get diagnosticsBusy;

  /// No description provided for @diagnosticsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics service is unavailable. Restart the app and retry.'**
  String get diagnosticsUnavailable;

  /// No description provided for @diagnosticsPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Read/write permission denied. Check log folder or destination permissions.'**
  String get diagnosticsPermissionDenied;

  /// No description provided for @diagnosticsExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to export diagnostic logs. Try again later.'**
  String get diagnosticsExportFailed;

  /// No description provided for @diagnosticsExported.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs exported'**
  String get diagnosticsExported;

  /// No description provided for @diagnosticsExportUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm export succeeded. Check the destination file.'**
  String get diagnosticsExportUncertain;

  /// No description provided for @diagnosticsClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear diagnostic logs?'**
  String get diagnosticsClearTitle;

  /// No description provided for @diagnosticsClearDetailRecording.
  ///
  /// In en, this message translates to:
  /// **'Deletes all local logs permanently. Logging is currently on, so new logs will be created.'**
  String get diagnosticsClearDetailRecording;

  /// No description provided for @diagnosticsClearDetail.
  ///
  /// In en, this message translates to:
  /// **'Deletes all local logs permanently.'**
  String get diagnosticsClearDetail;

  /// No description provided for @diagnosticsClearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear logs'**
  String get diagnosticsClearAction;

  /// No description provided for @diagnosticsCleared.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs cleared'**
  String get diagnosticsCleared;

  /// No description provided for @diagnosticsClearPartial.
  ///
  /// In en, this message translates to:
  /// **'Could not clear all diagnostic logs. Some files may remain. Try again later.'**
  String get diagnosticsClearPartial;

  /// No description provided for @diagnosticsClearing.
  ///
  /// In en, this message translates to:
  /// **'Clearing…'**
  String get diagnosticsClearing;

  /// No description provided for @diagnosticsNoLogsStatus.
  ///
  /// In en, this message translates to:
  /// **'No logs'**
  String get diagnosticsNoLogsStatus;

  /// No description provided for @diagnosticsStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to read log status'**
  String get diagnosticsStatusFailed;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsFooter.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs are stored locally and exclude passwords and file paths.'**
  String get diagnosticsFooter;

  /// No description provided for @diagnosticsRecording.
  ///
  /// In en, this message translates to:
  /// **'Record logs'**
  String get diagnosticsRecording;

  /// No description provided for @diagnosticsStatusFailedHint.
  ///
  /// In en, this message translates to:
  /// **'Check local storage status and retry'**
  String get diagnosticsStatusFailedHint;

  /// No description provided for @updateInstall.
  ///
  /// In en, this message translates to:
  /// **'Install update'**
  String get updateInstall;

  /// No description provided for @updateInstallAndRestart.
  ///
  /// In en, this message translates to:
  /// **'Install and restart'**
  String get updateInstallAndRestart;

  /// No description provided for @updateErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network connection failed'**
  String get updateErrorNetwork;

  /// No description provided for @updateErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Connection timed out'**
  String get updateErrorTimeout;

  /// No description provided for @updateErrorSignatureInvalid.
  ///
  /// In en, this message translates to:
  /// **'Signature verification failed'**
  String get updateErrorSignatureInvalid;

  /// No description provided for @updateErrorKeyNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'Update public key is not configured'**
  String get updateErrorKeyNotConfigured;

  /// No description provided for @updateErrorManifestInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid update manifest'**
  String get updateErrorManifestInvalid;

  /// No description provided for @updateErrorArtifactMissing.
  ///
  /// In en, this message translates to:
  /// **'No installer available for this platform'**
  String get updateErrorArtifactMissing;

  /// No description provided for @updateErrorDownloadTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Installer exceeds the size limit'**
  String get updateErrorDownloadTooLarge;

  /// No description provided for @updateErrorChecksumMismatch.
  ///
  /// In en, this message translates to:
  /// **'File checksum verification failed'**
  String get updateErrorChecksumMismatch;

  /// No description provided for @updateErrorCancelled.
  ///
  /// In en, this message translates to:
  /// **'Download cancelled'**
  String get updateErrorCancelled;

  /// No description provided for @updateErrorHostNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Untrusted update host'**
  String get updateErrorHostNotAllowed;

  /// No description provided for @updateErrorInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to launch installer'**
  String get updateErrorInstallFailed;

  /// No description provided for @updateErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Automatic updates are not supported on this platform'**
  String get updateErrorUnsupported;

  /// No description provided for @updateErrorIo.
  ///
  /// In en, this message translates to:
  /// **'Failed to read or write update files'**
  String get updateErrorIo;

  /// No description provided for @updateErrorCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to check for updates'**
  String get updateErrorCheckFailed;

  /// No description provided for @updateActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Update action failed'**
  String get updateActionFailed;

  /// No description provided for @updateSaveSettingFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to save setting'**
  String get updateSaveSettingFailed;

  /// No description provided for @updateVersionUpToDate.
  ///
  /// In en, this message translates to:
  /// **'{version} · Up to date'**
  String updateVersionUpToDate(String version);

  /// No description provided for @updateVersionChecking.
  ///
  /// In en, this message translates to:
  /// **'{version} · Checking…'**
  String updateVersionChecking(String version);

  /// No description provided for @updateCheckButton.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get updateCheckButton;

  /// No description provided for @updateAutoCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Check for updates automatically'**
  String get updateAutoCheckTitle;

  /// No description provided for @updateCheckingLabel.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates'**
  String get updateCheckingLabel;

  /// No description provided for @updateNewVersion.
  ///
  /// In en, this message translates to:
  /// **'New version v{version}'**
  String updateNewVersion(String version);

  /// No description provided for @updateAvailableFallback.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get updateAvailableFallback;

  /// No description provided for @updateNowButton.
  ///
  /// In en, this message translates to:
  /// **'Update now'**
  String get updateNowButton;

  /// No description provided for @updateVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying…'**
  String get updateVerifying;

  /// No description provided for @updateVerifyingLabel.
  ///
  /// In en, this message translates to:
  /// **'Verifying'**
  String get updateVerifyingLabel;

  /// No description provided for @updateReadyVersion.
  ///
  /// In en, this message translates to:
  /// **'v{version} ready'**
  String updateReadyVersion(String version);

  /// No description provided for @updateReadyFallback.
  ///
  /// In en, this message translates to:
  /// **'Update ready'**
  String get updateReadyFallback;

  /// No description provided for @updateInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get updateInstalling;

  /// No description provided for @updateInstallingLabel.
  ///
  /// In en, this message translates to:
  /// **'Installing'**
  String get updateInstallingLabel;

  /// No description provided for @updateFallbackOpenedTitle.
  ///
  /// In en, this message translates to:
  /// **'Download page opened'**
  String get updateFallbackOpenedTitle;

  /// No description provided for @updateFallbackOpenedBody.
  ///
  /// In en, this message translates to:
  /// **'Finish downloading in your browser'**
  String get updateFallbackOpenedBody;

  /// No description provided for @updateRecheckButton.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get updateRecheckButton;

  /// No description provided for @updatePermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Install permission required'**
  String get updatePermissionTitle;

  /// No description provided for @updatePermissionBody.
  ///
  /// In en, this message translates to:
  /// **'Allow installing unknown apps in system settings'**
  String get updatePermissionBody;

  /// No description provided for @updateCheckFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Check failed'**
  String get updateCheckFailedTitle;

  /// No description provided for @updateDownloadingVersion.
  ///
  /// In en, this message translates to:
  /// **'Downloading v{version}'**
  String updateDownloadingVersion(String version);

  /// No description provided for @updateDownloadingFallback.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get updateDownloadingFallback;

  /// No description provided for @updateDownloadProgressLabel.
  ///
  /// In en, this message translates to:
  /// **'Download progress'**
  String get updateDownloadProgressLabel;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get commonConfirm;

  /// No description provided for @commonCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get commonCreate;

  /// No description provided for @commonChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get commonChoose;

  /// No description provided for @commonChooseEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get commonChooseEllipsis;

  /// No description provided for @commonPleaseWait.
  ///
  /// In en, this message translates to:
  /// **'Please wait'**
  String get commonPleaseWait;

  /// No description provided for @commonOperationFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Action failed. Please try again later.'**
  String get commonOperationFailedRetry;

  /// No description provided for @commonCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get commonCopied;

  /// No description provided for @commonUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get commonUnknown;

  /// No description provided for @commonTimeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown time'**
  String get commonTimeUnknown;

  /// No description provided for @commonUntitledParen.
  ///
  /// In en, this message translates to:
  /// **'(Untitled)'**
  String get commonUntitledParen;

  /// No description provided for @commonVaultRoot.
  ///
  /// In en, this message translates to:
  /// **'Vault root'**
  String get commonVaultRoot;

  /// No description provided for @commonUnnamedGroup.
  ///
  /// In en, this message translates to:
  /// **'Untitled group'**
  String get commonUnnamedGroup;

  /// No description provided for @commonGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get commonGroup;

  /// No description provided for @commonGroups.
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get commonGroups;

  /// No description provided for @commonTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get commonTags;

  /// No description provided for @commonAttachments.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get commonAttachments;

  /// No description provided for @commonHistoryVersions.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get commonHistoryVersions;

  /// No description provided for @commonSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed'**
  String get commonSaveFailed;

  /// No description provided for @commonActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed'**
  String get commonActionFailed;

  /// No description provided for @commonRetrySave.
  ///
  /// In en, this message translates to:
  /// **'Retry save'**
  String get commonRetrySave;

  /// No description provided for @commonSavingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get commonSavingEllipsis;

  /// No description provided for @commonPreparingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get commonPreparingEllipsis;

  /// No description provided for @commonOperation.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get commonOperation;

  /// No description provided for @commonCustomField.
  ///
  /// In en, this message translates to:
  /// **'Custom field'**
  String get commonCustomField;

  /// No description provided for @commonFieldName.
  ///
  /// In en, this message translates to:
  /// **'Field name'**
  String get commonFieldName;

  /// No description provided for @commonNoChanges.
  ///
  /// In en, this message translates to:
  /// **'No changes'**
  String get commonNoChanges;

  /// No description provided for @commonKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get commonKeepEditing;

  /// No description provided for @commonAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get commonAll;

  /// No description provided for @commonFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get commonFavorites;

  /// No description provided for @commonFavorited.
  ///
  /// In en, this message translates to:
  /// **'Favorited'**
  String get commonFavorited;

  /// No description provided for @commonRecycleBin.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin'**
  String get commonRecycleBin;

  /// No description provided for @commonTotp.
  ///
  /// In en, this message translates to:
  /// **'One-time codes'**
  String get commonTotp;

  /// No description provided for @commonPasskey.
  ///
  /// In en, this message translates to:
  /// **'Passkey'**
  String get commonPasskey;

  /// No description provided for @commonNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get commonNotSet;

  /// No description provided for @commonAlreadySet.
  ///
  /// In en, this message translates to:
  /// **'Set'**
  String get commonAlreadySet;

  /// No description provided for @commonKeepUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Keep current'**
  String get commonKeepUnchanged;

  /// No description provided for @commonOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get commonOffline;

  /// No description provided for @commonOfflineCacheReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Offline cache · Read-only'**
  String get commonOfflineCacheReadOnly;

  /// No description provided for @commonKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Key file'**
  String get commonKeyFile;

  /// No description provided for @commonCurrentMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Current master password'**
  String get commonCurrentMasterPassword;

  /// No description provided for @commonNewMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'New master password'**
  String get commonNewMasterPassword;

  /// No description provided for @commonSaveBlockedReload.
  ///
  /// In en, this message translates to:
  /// **'There is an unresolved save conflict. Reload the vault first.'**
  String get commonSaveBlockedReload;

  /// No description provided for @commonSaveUnsupportedLocation.
  ///
  /// In en, this message translates to:
  /// **'Saving is not supported at this location'**
  String get commonSaveUnsupportedLocation;

  /// No description provided for @commonUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get commonUndo;

  /// No description provided for @commonRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get commonRedo;

  /// No description provided for @commonLock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get commonLock;

  /// No description provided for @commonSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get commonSettings;

  /// No description provided for @commonSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get commonSearch;

  /// No description provided for @commonView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get commonView;

  /// No description provided for @commonExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get commonExport;

  /// No description provided for @commonImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get commonImport;

  /// No description provided for @commonRemoveWithName.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String commonRemoveWithName(String name);

  /// No description provided for @commonShowField.
  ///
  /// In en, this message translates to:
  /// **'Show {label}'**
  String commonShowField(String label);

  /// No description provided for @commonHideField.
  ///
  /// In en, this message translates to:
  /// **'Hide {label}'**
  String commonHideField(String label);

  /// No description provided for @commonCopyField.
  ///
  /// In en, this message translates to:
  /// **'Copy {label}'**
  String commonCopyField(String label);

  /// No description provided for @draftIssueStale.
  ///
  /// In en, this message translates to:
  /// **'This draft has expired. Reopen the entry.'**
  String get draftIssueStale;

  /// No description provided for @draftIssueBusy.
  ///
  /// In en, this message translates to:
  /// **'Saving draft. Please try again shortly.'**
  String get draftIssueBusy;

  /// No description provided for @draftIssueUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cannot edit this vault right now. Check if it is read-only or locked.'**
  String get draftIssueUnavailable;

  /// No description provided for @draftIssueAlreadyOpen.
  ///
  /// In en, this message translates to:
  /// **'Another draft is already open. Save or discard it first.'**
  String get draftIssueAlreadyOpen;

  /// No description provided for @draftIssueInvalidField.
  ///
  /// In en, this message translates to:
  /// **'Invalid field value. Check and try again.'**
  String get draftIssueInvalidField;

  /// No description provided for @draftIssueDuplicateField.
  ///
  /// In en, this message translates to:
  /// **'A field with this name already exists.'**
  String get draftIssueDuplicateField;

  /// No description provided for @draftIssueInvalidGroup.
  ///
  /// In en, this message translates to:
  /// **'This group is unavailable. Choose another.'**
  String get draftIssueInvalidGroup;

  /// No description provided for @draftIssueInvalidTag.
  ///
  /// In en, this message translates to:
  /// **'Invalid tag name. Check and try again.'**
  String get draftIssueInvalidTag;

  /// No description provided for @draftIssueInvalidTotp.
  ///
  /// In en, this message translates to:
  /// **'Invalid verification code configuration. Check the secret or URL.'**
  String get draftIssueInvalidTotp;

  /// No description provided for @draftIssueReplaceAttachment.
  ///
  /// In en, this message translates to:
  /// **'An attachment with this name already exists. Choose whether to replace it.'**
  String get draftIssueReplaceAttachment;

  /// No description provided for @draftIssueAttachmentExpired.
  ///
  /// In en, this message translates to:
  /// **'The selected attachment expired. Choose it again.'**
  String get draftIssueAttachmentExpired;

  /// No description provided for @draftIssueTitleRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter an entry title'**
  String get draftIssueTitleRequired;

  /// No description provided for @draftIssueTemplateWouldRemoveFields.
  ///
  /// In en, this message translates to:
  /// **'Changing the entry type will remove filled fields.'**
  String get draftIssueTemplateWouldRemoveFields;

  /// No description provided for @draftIssueLimit.
  ///
  /// In en, this message translates to:
  /// **'Draft exceeds the size limit. Shorten the content and try again.'**
  String get draftIssueLimit;

  /// No description provided for @draftIssueProtectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not protect this change. Try again.'**
  String get draftIssueProtectionFailed;

  /// No description provided for @draftSaveIssueBusy.
  ///
  /// In en, this message translates to:
  /// **'Saving. Please wait.'**
  String get draftSaveIssueBusy;

  /// No description provided for @draftSaveIssueUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cannot save this vault right now. Check its status and try again.'**
  String get draftSaveIssueUnavailable;

  /// No description provided for @draftSaveIssueExpired.
  ///
  /// In en, this message translates to:
  /// **'This action has expired. Try again.'**
  String get draftSaveIssueExpired;

  /// No description provided for @draftSaveIssueNoChanges.
  ///
  /// In en, this message translates to:
  /// **'No changes to save'**
  String get draftSaveIssueNoChanges;

  /// No description provided for @draftSaveIssueConflict.
  ///
  /// In en, this message translates to:
  /// **'Vault version conflict. Changes were not saved. Reload the vault.'**
  String get draftSaveIssueConflict;

  /// No description provided for @draftSaveIssueExternalModification.
  ///
  /// In en, this message translates to:
  /// **'The vault was modified by another app. Changes were not saved.'**
  String get draftSaveIssueExternalModification;

  /// No description provided for @draftSaveIssueNotFound.
  ///
  /// In en, this message translates to:
  /// **'Vault file not found. Changes were not saved. Verify its location.'**
  String get draftSaveIssueNotFound;

  /// No description provided for @draftSaveIssueAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'A file with this name already exists here. Choose another name.'**
  String get draftSaveIssueAlreadyExists;

  /// No description provided for @draftSaveIssuePermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'No permission to save this file. Check permissions and try again.'**
  String get draftSaveIssuePermissionDenied;

  /// No description provided for @draftSaveIssueLimit.
  ///
  /// In en, this message translates to:
  /// **'Changes exceed the size limit. Shorten the content and try again.'**
  String get draftSaveIssueLimit;

  /// No description provided for @draftSaveIssueCandidate.
  ///
  /// In en, this message translates to:
  /// **'Could not build the data to save. Changes were not saved. Check your input.'**
  String get draftSaveIssueCandidate;

  /// No description provided for @draftSaveIssueWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Write failed. Changes were not saved. Check disk space or connection.'**
  String get draftSaveIssueWriteFailed;

  /// No description provided for @draftSaveIssueReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the vault file. Check its status and try again.'**
  String get draftSaveIssueReadFailed;

  /// No description provided for @draftSaveIssueReadbackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the last save succeeded. Check the save result.'**
  String get draftSaveIssueReadbackUnavailable;

  /// No description provided for @draftSaveIssueOutcomeUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the last save succeeded. Reload to verify.'**
  String get draftSaveIssueOutcomeUncertain;

  /// No description provided for @draftSaveIssueInvalidLibraryName.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid vault name'**
  String get draftSaveIssueInvalidLibraryName;

  /// No description provided for @draftSaveIssueInvalidHistoryLimit.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid history limit'**
  String get draftSaveIssueInvalidHistoryLimit;

  /// No description provided for @draftSaveIssueConfirmationRequired.
  ///
  /// In en, this message translates to:
  /// **'Confirm deleting old history versions'**
  String get draftSaveIssueConfirmationRequired;

  /// No description provided for @draftSaveIssueEmptyCredential.
  ///
  /// In en, this message translates to:
  /// **'Enter a new master password'**
  String get draftSaveIssueEmptyCredential;

  /// No description provided for @draftSaveIssueCurrentCredentialRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your current master password'**
  String get draftSaveIssueCurrentCredentialRequired;

  /// No description provided for @draftSaveIssueCredentialTooLong.
  ///
  /// In en, this message translates to:
  /// **'Master password exceeds the length limit. Shorten it and try again.'**
  String get draftSaveIssueCredentialTooLong;

  /// No description provided for @draftSaveIssueCredentialConfirmationMismatch.
  ///
  /// In en, this message translates to:
  /// **'The new master passwords do not match. Try again.'**
  String get draftSaveIssueCredentialConfirmationMismatch;

  /// No description provided for @draftSaveIssueCurrentCredentialRejected.
  ///
  /// In en, this message translates to:
  /// **'Current master password is incorrect. Try again.'**
  String get draftSaveIssueCurrentCredentialRejected;

  /// No description provided for @draftSaveIssueCredentialKeyFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the key file. Choose another file.'**
  String get draftSaveIssueCredentialKeyFileFailed;

  /// No description provided for @draftSaveIssueCredentialSameFile.
  ///
  /// In en, this message translates to:
  /// **'The vault file cannot be used as a key file. Choose another file.'**
  String get draftSaveIssueCredentialSameFile;

  /// No description provided for @draftAttachmentErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'The selected file no longer exists'**
  String get draftAttachmentErrorNotFound;

  /// No description provided for @draftAttachmentErrorPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'No permission to read this attachment'**
  String get draftAttachmentErrorPermissionDenied;

  /// No description provided for @draftAttachmentErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Attachment exceeds the size limit'**
  String get draftAttachmentErrorTooLarge;

  /// No description provided for @draftAttachmentErrorGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not read the attachment. Choose another file.'**
  String get draftAttachmentErrorGeneric;

  /// No description provided for @draftCannotAddField.
  ///
  /// In en, this message translates to:
  /// **'Could not add field'**
  String get draftCannotAddField;

  /// No description provided for @workspaceDraftResumeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore the previous unsaved draft. Review the entry before editing.'**
  String get workspaceDraftResumeFailed;

  /// No description provided for @workspaceRecycleSearchUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Search is not available in the Recycle Bin'**
  String get workspaceRecycleSearchUnsupported;

  /// No description provided for @workspaceRestoredTo.
  ///
  /// In en, this message translates to:
  /// **'Restored to \"{destination}\"'**
  String workspaceRestoredTo(String destination);

  /// No description provided for @workspaceRememberScopeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save browsing position. Entries are unaffected.'**
  String get workspaceRememberScopeFailed;

  /// No description provided for @workspaceReloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Reload vault?'**
  String get workspaceReloadTitle;

  /// No description provided for @workspaceReloadDetail.
  ///
  /// In en, this message translates to:
  /// **'Reloading the vault will discard unsaved changes.'**
  String get workspaceReloadDetail;

  /// No description provided for @workspaceLockConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock vault?'**
  String get workspaceLockConfirmTitle;

  /// No description provided for @workspaceLockConfirmDetail.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes will be discarded when locked.'**
  String get workspaceLockConfirmDetail;

  /// No description provided for @workspaceLockConfirmAction.
  ///
  /// In en, this message translates to:
  /// **'Discard and lock'**
  String get workspaceLockConfirmAction;

  /// No description provided for @workspaceCloseReaderMedia.
  ///
  /// In en, this message translates to:
  /// **'Close reader panel'**
  String get workspaceCloseReaderMedia;

  /// No description provided for @workspaceUndoProgress.
  ///
  /// In en, this message translates to:
  /// **'Undoing…'**
  String get workspaceUndoProgress;

  /// No description provided for @workspaceRedoProgress.
  ///
  /// In en, this message translates to:
  /// **'Redoing…'**
  String get workspaceRedoProgress;

  /// No description provided for @workspaceCloseGenerator.
  ///
  /// In en, this message translates to:
  /// **'Close password generator'**
  String get workspaceCloseGenerator;

  /// No description provided for @workspaceCancelOperation.
  ///
  /// In en, this message translates to:
  /// **'Cancel action'**
  String get workspaceCancelOperation;

  /// No description provided for @workspaceCloseTotpSetup.
  ///
  /// In en, this message translates to:
  /// **'Close add verification code'**
  String get workspaceCloseTotpSetup;

  /// No description provided for @workspaceCloseTagFilter.
  ///
  /// In en, this message translates to:
  /// **'Close tag filter'**
  String get workspaceCloseTagFilter;

  /// No description provided for @workspaceNavMenuLabel.
  ///
  /// In en, this message translates to:
  /// **'Navigation menu'**
  String get workspaceNavMenuLabel;

  /// No description provided for @structureIssueWriteRestricted.
  ///
  /// In en, this message translates to:
  /// **'This vault is read-only and cannot be edited'**
  String get structureIssueWriteRestricted;

  /// No description provided for @structureIssueInvalidName.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid group name (cannot be empty or exceed the length limit)'**
  String get structureIssueInvalidName;

  /// No description provided for @structureIssueEmpty.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin is empty'**
  String get structureIssueEmpty;

  /// No description provided for @structureIssueLimit.
  ///
  /// In en, this message translates to:
  /// **'This action exceeds the vault capacity limit. Reduce items and try again.'**
  String get structureIssueLimit;

  /// No description provided for @structureIssueChooseDestination.
  ///
  /// In en, this message translates to:
  /// **'Choose a valid destination group'**
  String get structureIssueChooseDestination;

  /// No description provided for @structureIssueExpired.
  ///
  /// In en, this message translates to:
  /// **'This action has expired'**
  String get structureIssueExpired;

  /// No description provided for @structureCountGroups.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} group} other{{count} groups}}'**
  String structureCountGroups(int count);

  /// No description provided for @structureCountEntries.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} entry} other{{count} entries}}'**
  String structureCountEntries(int count);

  /// No description provided for @structureCountGroupsAndEntries.
  ///
  /// In en, this message translates to:
  /// **'{groups} and {entries}'**
  String structureCountGroupsAndEntries(String groups, String entries);

  /// No description provided for @structureConfirmEmptyAll.
  ///
  /// In en, this message translates to:
  /// **'This will permanently empty everything in the Recycle Bin and cannot be undone.'**
  String get structureConfirmEmptyAll;

  /// No description provided for @structureConfirmEmptyTarget.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete {target} (including history and attachments) from the Recycle Bin and cannot be undone.'**
  String structureConfirmEmptyTarget(String target);

  /// No description provided for @structureConfirmDeleteThis.
  ///
  /// In en, this message translates to:
  /// **'This item will be permanently deleted and cannot be undone.'**
  String get structureConfirmDeleteThis;

  /// No description provided for @structureConfirmDeleteTargetWithEntries.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete {target} (including history and attachments) and cannot be undone.'**
  String structureConfirmDeleteTargetWithEntries(String target);

  /// No description provided for @structureConfirmDeleteTarget.
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete {target} and cannot be undone.'**
  String structureConfirmDeleteTarget(String target);

  /// No description provided for @structureConfirmTrashSimple.
  ///
  /// In en, this message translates to:
  /// **'You can restore it from the Recycle Bin.'**
  String get structureConfirmTrashSimple;

  /// No description provided for @structureConfirmTrashTarget.
  ///
  /// In en, this message translates to:
  /// **'This will move {target} to the Recycle Bin. You can restore it anytime.'**
  String structureConfirmTrashTarget(String target);

  /// No description provided for @structurePickRestoreLocation.
  ///
  /// In en, this message translates to:
  /// **'Choose restore location'**
  String get structurePickRestoreLocation;

  /// No description provided for @structureMoveGroup.
  ///
  /// In en, this message translates to:
  /// **'Move group'**
  String get structureMoveGroup;

  /// No description provided for @structureMoveEntry.
  ///
  /// In en, this message translates to:
  /// **'Move entry'**
  String get structureMoveEntry;

  /// No description provided for @structureRestoreHere.
  ///
  /// In en, this message translates to:
  /// **'Restore here'**
  String get structureRestoreHere;

  /// No description provided for @structureMoveHere.
  ///
  /// In en, this message translates to:
  /// **'Move here'**
  String get structureMoveHere;

  /// No description provided for @structureDestinationInvalid.
  ///
  /// In en, this message translates to:
  /// **'This group cannot be used as the destination'**
  String get structureDestinationInvalid;

  /// No description provided for @structureParentGroup.
  ///
  /// In en, this message translates to:
  /// **'Parent folder'**
  String get structureParentGroup;

  /// No description provided for @structureGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get structureGroupName;

  /// No description provided for @structureConfirmEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Empty Recycle Bin?'**
  String get structureConfirmEmptyTitle;

  /// No description provided for @structureConfirmDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently?'**
  String get structureConfirmDeleteTitle;

  /// No description provided for @structureConfirmTrashTitle.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin?'**
  String get structureConfirmTrashTitle;

  /// No description provided for @structureActionEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty Recycle Bin'**
  String get structureActionEmpty;

  /// No description provided for @structureActionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get structureActionDelete;

  /// No description provided for @structureActionTrash.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin'**
  String get structureActionTrash;

  /// No description provided for @structureActionEmptyEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Empty Recycle Bin…'**
  String get structureActionEmptyEllipsis;

  /// No description provided for @structureActionDeleteEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently…'**
  String get structureActionDeleteEllipsis;

  /// No description provided for @structureActionTrashEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Move to Recycle Bin…'**
  String get structureActionTrashEllipsis;

  /// No description provided for @structureBusyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Emptying Recycle Bin…'**
  String get structureBusyEmpty;

  /// No description provided for @structureBusyTrash.
  ///
  /// In en, this message translates to:
  /// **'Moving to Recycle Bin…'**
  String get structureBusyTrash;

  /// No description provided for @structureBusyRestore.
  ///
  /// In en, this message translates to:
  /// **'Restoring…'**
  String get structureBusyRestore;

  /// No description provided for @structureBusyMove.
  ///
  /// In en, this message translates to:
  /// **'Moving…'**
  String get structureBusyMove;

  /// No description provided for @structureBusyLoadingGroups.
  ///
  /// In en, this message translates to:
  /// **'Loading groups…'**
  String get structureBusyLoadingGroups;

  /// No description provided for @structureRetryLoadGroups.
  ///
  /// In en, this message translates to:
  /// **'Retry loading groups'**
  String get structureRetryLoadGroups;

  /// No description provided for @structureSuccessCreateGroup.
  ///
  /// In en, this message translates to:
  /// **'Group created'**
  String get structureSuccessCreateGroup;

  /// No description provided for @structureSuccessRenameGroup.
  ///
  /// In en, this message translates to:
  /// **'Group renamed'**
  String get structureSuccessRenameGroup;

  /// No description provided for @structureSuccessMove.
  ///
  /// In en, this message translates to:
  /// **'Moved'**
  String get structureSuccessMove;

  /// No description provided for @structureSuccessTrash.
  ///
  /// In en, this message translates to:
  /// **'Moved to Recycle Bin'**
  String get structureSuccessTrash;

  /// No description provided for @structureSuccessDelete.
  ///
  /// In en, this message translates to:
  /// **'Deleted permanently'**
  String get structureSuccessDelete;

  /// No description provided for @structureSuccessRestore.
  ///
  /// In en, this message translates to:
  /// **'Restored'**
  String get structureSuccessRestore;

  /// No description provided for @structureSuccessEmpty.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin emptied'**
  String get structureSuccessEmpty;

  /// No description provided for @structureSuccessUndo.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get structureSuccessUndo;

  /// No description provided for @structureSuccessRedo.
  ///
  /// In en, this message translates to:
  /// **'Redone'**
  String get structureSuccessRedo;

  /// No description provided for @structureEntryActions.
  ///
  /// In en, this message translates to:
  /// **'Entry actions'**
  String get structureEntryActions;

  /// No description provided for @structureGroupActions.
  ///
  /// In en, this message translates to:
  /// **'Group actions'**
  String get structureGroupActions;

  /// No description provided for @structureMoveToGroup.
  ///
  /// In en, this message translates to:
  /// **'Move to group'**
  String get structureMoveToGroup;

  /// No description provided for @structureMoveEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Move…'**
  String get structureMoveEllipsis;

  /// No description provided for @structureNewSubgroup.
  ///
  /// In en, this message translates to:
  /// **'New subgroup'**
  String get structureNewSubgroup;

  /// No description provided for @structureNewSubgroupEllipsis.
  ///
  /// In en, this message translates to:
  /// **'New subgroup…'**
  String get structureNewSubgroupEllipsis;

  /// No description provided for @structureRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get structureRename;

  /// No description provided for @structureRenameEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Rename…'**
  String get structureRenameEllipsis;

  /// No description provided for @structureRenameGroup.
  ///
  /// In en, this message translates to:
  /// **'Rename group'**
  String get structureRenameGroup;

  /// No description provided for @draftTemplateLogin.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get draftTemplateLogin;

  /// No description provided for @draftTemplateSecureNote.
  ///
  /// In en, this message translates to:
  /// **'Secure Note'**
  String get draftTemplateSecureNote;

  /// No description provided for @draftTemplateBankCard.
  ///
  /// In en, this message translates to:
  /// **'Bank Card'**
  String get draftTemplateBankCard;

  /// No description provided for @draftTemplateIdentity.
  ///
  /// In en, this message translates to:
  /// **'Identity'**
  String get draftTemplateIdentity;

  /// No description provided for @draftTemplateServer.
  ///
  /// In en, this message translates to:
  /// **'Server / SSH'**
  String get draftTemplateServer;

  /// No description provided for @draftProtectField.
  ///
  /// In en, this message translates to:
  /// **'Protect this field'**
  String get draftProtectField;

  /// No description provided for @draftUnprotectField.
  ///
  /// In en, this message translates to:
  /// **'Remove protection'**
  String get draftUnprotectField;

  /// No description provided for @draftProtectFieldA11y.
  ///
  /// In en, this message translates to:
  /// **'Protect {label} (hidden by default)'**
  String draftProtectFieldA11y(String label);

  /// No description provided for @draftFieldMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions for {label}'**
  String draftFieldMoreActions(String label);

  /// No description provided for @draftAddField.
  ///
  /// In en, this message translates to:
  /// **'Add field'**
  String get draftAddField;

  /// No description provided for @draftEmptyFieldsHint.
  ///
  /// In en, this message translates to:
  /// **'No fields yet. Click \"Add field\" to add one.'**
  String get draftEmptyFieldsHint;

  /// No description provided for @draftGroupA11y.
  ///
  /// In en, this message translates to:
  /// **'Group, {group}'**
  String draftGroupA11y(String group);

  /// No description provided for @draftChooseTemplateTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose entry type'**
  String get draftChooseTemplateTitle;

  /// No description provided for @draftSaveHintCustomDirty.
  ///
  /// In en, this message translates to:
  /// **'Add or cancel the custom field first'**
  String get draftSaveHintCustomDirty;

  /// No description provided for @draftSaveHintCustomOpen.
  ///
  /// In en, this message translates to:
  /// **'Close the custom field panel first'**
  String get draftSaveHintCustomOpen;

  /// No description provided for @draftSaveHintUnsubmitted.
  ///
  /// In en, this message translates to:
  /// **'Resolve unconfirmed input before saving'**
  String get draftSaveHintUnsubmitted;

  /// No description provided for @draftDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get draftDiscardTitle;

  /// No description provided for @draftDiscardDetail.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes will be lost.'**
  String get draftDiscardDetail;

  /// No description provided for @draftDiscardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard changes'**
  String get draftDiscardAction;

  /// No description provided for @draftReplaceAttachmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace attachment?'**
  String get draftReplaceAttachmentTitle;

  /// No description provided for @draftReplaceAttachmentDetail.
  ///
  /// In en, this message translates to:
  /// **'{name}\nThe existing attachment will be overwritten when saved.'**
  String draftReplaceAttachmentDetail(String name);

  /// No description provided for @draftReplaceAttachmentAction.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get draftReplaceAttachmentAction;

  /// No description provided for @draftChangeTemplateTitle.
  ///
  /// In en, this message translates to:
  /// **'Change entry type?'**
  String get draftChangeTemplateTitle;

  /// No description provided for @draftChangeTemplateDetail.
  ///
  /// In en, this message translates to:
  /// **'Changing to \"{template}\" will remove filled fields: {fields}'**
  String draftChangeTemplateDetail(String template, String fields);

  /// No description provided for @draftChangeTemplateAction.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get draftChangeTemplateAction;

  /// No description provided for @draftRemovePasskeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove passkey?'**
  String get draftRemovePasskeyTitle;

  /// No description provided for @draftRemovePasskeyDetail.
  ///
  /// In en, this message translates to:
  /// **'The previous passkey will remain in history.'**
  String get draftRemovePasskeyDetail;

  /// No description provided for @draftRemoveTotpTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove verification code?'**
  String get draftRemoveTotpTitle;

  /// No description provided for @draftRemoveTotpDetail.
  ///
  /// In en, this message translates to:
  /// **'The verification code will be removed when saved.'**
  String get draftRemoveTotpDetail;

  /// No description provided for @draftRemoveAttachmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove attachment?'**
  String get draftRemoveAttachmentTitle;

  /// No description provided for @draftRemoveAttachmentDetail.
  ///
  /// In en, this message translates to:
  /// **'“{name}” will be removed when saved.'**
  String draftRemoveAttachmentDetail(String name);

  /// No description provided for @draftFieldRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get draftFieldRemoved;

  /// No description provided for @draftRemovePasskeyA11y.
  ///
  /// In en, this message translates to:
  /// **'Remove passkey'**
  String get draftRemovePasskeyA11y;

  /// No description provided for @draftSetTotp.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get draftSetTotp;

  /// No description provided for @draftRemoveTotpA11y.
  ///
  /// In en, this message translates to:
  /// **'Remove verification code'**
  String get draftRemoveTotpA11y;

  /// No description provided for @draftAttachmentCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} attachment} other{{count} attachments}}'**
  String draftAttachmentCount(int count);

  /// No description provided for @draftAddAttachment.
  ///
  /// In en, this message translates to:
  /// **'Add attachment'**
  String get draftAddAttachment;

  /// No description provided for @draftAttachmentPendingOverwrite.
  ///
  /// In en, this message translates to:
  /// **'{size} · Will overwrite'**
  String draftAttachmentPendingOverwrite(String size);

  /// No description provided for @draftTagsA11y.
  ///
  /// In en, this message translates to:
  /// **'Tags, {tags}'**
  String draftTagsA11y(String tags);

  /// No description provided for @draftNoTags.
  ///
  /// In en, this message translates to:
  /// **'No tags'**
  String get draftNoTags;

  /// No description provided for @draftTagSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get draftTagSeparator;

  /// No description provided for @draftNewTag.
  ///
  /// In en, this message translates to:
  /// **'New tag'**
  String get draftNewTag;

  /// No description provided for @draftEmptyTagsHint.
  ///
  /// In en, this message translates to:
  /// **'No tags yet. Click \"New tag\" above to add one.'**
  String get draftEmptyTagsHint;

  /// No description provided for @draftSelectGroup.
  ///
  /// In en, this message translates to:
  /// **'Select group'**
  String get draftSelectGroup;

  /// No description provided for @draftGroupSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get draftGroupSectionTitle;

  /// No description provided for @draftLoadGroupsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load groups. Try again.'**
  String get draftLoadGroupsFailed;

  /// No description provided for @listLoadError.
  ///
  /// In en, this message translates to:
  /// **'Failed to load entries: {error}'**
  String listLoadError(String error);

  /// No description provided for @listSearchEmptyTotp.
  ///
  /// In en, this message translates to:
  /// **'No matching verification codes found'**
  String get listSearchEmptyTotp;

  /// No description provided for @listSearchEmptyPasskey.
  ///
  /// In en, this message translates to:
  /// **'No matching passkeys found'**
  String get listSearchEmptyPasskey;

  /// No description provided for @listSearchEmptyInScope.
  ///
  /// In en, this message translates to:
  /// **'No entries matching \"{query}\" in \"{scope}\"'**
  String listSearchEmptyInScope(String scope, String query);

  /// No description provided for @listEmptyFavorites.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get listEmptyFavorites;

  /// No description provided for @listEmptyTotp.
  ///
  /// In en, this message translates to:
  /// **'No verification codes yet'**
  String get listEmptyTotp;

  /// No description provided for @listEmptyTotpReadOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'This vault is read-only. New entries cannot be added.'**
  String get listEmptyTotpReadOnlyHint;

  /// No description provided for @listAddTotp.
  ///
  /// In en, this message translates to:
  /// **'Add verification code'**
  String get listAddTotp;

  /// No description provided for @listEmptyPasskey.
  ///
  /// In en, this message translates to:
  /// **'No passkeys yet'**
  String get listEmptyPasskey;

  /// No description provided for @listEmptyRecycle.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin is empty'**
  String get listEmptyRecycle;

  /// No description provided for @listEmptyGroup.
  ///
  /// In en, this message translates to:
  /// **'This group is empty'**
  String get listEmptyGroup;

  /// No description provided for @listEmptyEntries.
  ///
  /// In en, this message translates to:
  /// **'No entries yet'**
  String get listEmptyEntries;

  /// No description provided for @listClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get listClearSearch;

  /// No description provided for @listNewEntry.
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get listNewEntry;

  /// No description provided for @listOpenMenu.
  ///
  /// In en, this message translates to:
  /// **'Open menu'**
  String get listOpenMenu;

  /// No description provided for @listExpandSidebar.
  ///
  /// In en, this message translates to:
  /// **'Expand sidebar'**
  String get listExpandSidebar;

  /// No description provided for @listCollapseSidebar.
  ///
  /// In en, this message translates to:
  /// **'Collapse sidebar'**
  String get listCollapseSidebar;

  /// No description provided for @listOfflineCacheDetail.
  ///
  /// In en, this message translates to:
  /// **'Offline cache (read-only)\nUnable to reach remote. Editing is unavailable.'**
  String get listOfflineCacheDetail;

  /// No description provided for @listOfflineRetryConnection.
  ///
  /// In en, this message translates to:
  /// **'Retry connection'**
  String get listOfflineRetryConnection;

  /// No description provided for @listOfflinePillA11y.
  ///
  /// In en, this message translates to:
  /// **'Offline read-only. View details or retry connection'**
  String get listOfflinePillA11y;

  /// No description provided for @listRecycleBreadcrumb.
  ///
  /// In en, this message translates to:
  /// **'Recycle Bin ›'**
  String get listRecycleBreadcrumb;

  /// No description provided for @listSortByTitle.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get listSortByTitle;

  /// No description provided for @listSortOrderCreated.
  ///
  /// In en, this message translates to:
  /// **'Created date'**
  String get listSortOrderCreated;

  /// No description provided for @listSortOrderModified.
  ///
  /// In en, this message translates to:
  /// **'Modified date'**
  String get listSortOrderModified;

  /// No description provided for @listSortDescending.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get listSortDescending;

  /// No description provided for @listSortAscending.
  ///
  /// In en, this message translates to:
  /// **'Ascending'**
  String get listSortAscending;

  /// No description provided for @listSortDescendingBadge.
  ///
  /// In en, this message translates to:
  /// **'Descending ↓'**
  String get listSortDescendingBadge;

  /// No description provided for @listSortAscendingBadge.
  ///
  /// In en, this message translates to:
  /// **'Ascending ↑'**
  String get listSortAscendingBadge;

  /// No description provided for @listSortA11y.
  ///
  /// In en, this message translates to:
  /// **'Sort: {order}, {direction}'**
  String listSortA11y(String order, String direction);

  /// No description provided for @listTagResultCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} item} other{{count} items}}'**
  String listTagResultCount(int count);

  /// No description provided for @listClearTagFilterA11y.
  ///
  /// In en, this message translates to:
  /// **'Clear tag filter: {tag}'**
  String listClearTagFilterA11y(String tag);

  /// No description provided for @listSearchTotpHint.
  ///
  /// In en, this message translates to:
  /// **'Search verification codes'**
  String get listSearchTotpHint;

  /// No description provided for @listSearchPasskeyHint.
  ///
  /// In en, this message translates to:
  /// **'Search passkeys'**
  String get listSearchPasskeyHint;

  /// No description provided for @listSearchEntriesHint.
  ///
  /// In en, this message translates to:
  /// **'Search entries'**
  String get listSearchEntriesHint;

  /// No description provided for @listItemHasPasskey.
  ///
  /// In en, this message translates to:
  /// **'Has passkey'**
  String get listItemHasPasskey;

  /// No description provided for @navNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get navNewGroup;

  /// No description provided for @navCollapseGroups.
  ///
  /// In en, this message translates to:
  /// **'Collapse groups'**
  String get navCollapseGroups;

  /// No description provided for @navExpandGroups.
  ///
  /// In en, this message translates to:
  /// **'Expand groups'**
  String get navExpandGroups;

  /// No description provided for @navTotpShort.
  ///
  /// In en, this message translates to:
  /// **'2FA'**
  String get navTotpShort;

  /// No description provided for @navGeneratorShort.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get navGeneratorShort;

  /// No description provided for @navItemEntryCountA11y.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{label}, {count} entry} other{{label}, {count} entries}}'**
  String navItemEntryCountA11y(String label, int count);

  /// No description provided for @navCollapseItemA11y.
  ///
  /// In en, this message translates to:
  /// **'Collapse {label}'**
  String navCollapseItemA11y(String label);

  /// No description provided for @navExpandItemA11y.
  ///
  /// In en, this message translates to:
  /// **'Expand {label}'**
  String navExpandItemA11y(String label);

  /// No description provided for @navClearTagFilter.
  ///
  /// In en, this message translates to:
  /// **'Clear tag filter'**
  String get navClearTagFilter;

  /// No description provided for @navTagFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter by tag'**
  String get navTagFilterTitle;

  /// No description provided for @navNoTags.
  ///
  /// In en, this message translates to:
  /// **'No tags'**
  String get navNoTags;

  /// No description provided for @navSwitchVaultA11y.
  ///
  /// In en, this message translates to:
  /// **'Switch vault · {name}'**
  String navSwitchVaultA11y(String name);

  /// No description provided for @navVaultFallback.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get navVaultFallback;

  /// No description provided for @navFileReadOnlyPermission.
  ///
  /// In en, this message translates to:
  /// **'This file is read-only'**
  String get navFileReadOnlyPermission;

  /// No description provided for @navVaultReadOnlyA11y.
  ///
  /// In en, this message translates to:
  /// **'{name}, read-only'**
  String navVaultReadOnlyA11y(String name);

  /// No description provided for @navCloseVaultInfo.
  ///
  /// In en, this message translates to:
  /// **'Close vault info'**
  String get navCloseVaultInfo;

  /// No description provided for @navVaultInfo.
  ///
  /// In en, this message translates to:
  /// **'Vault info'**
  String get navVaultInfo;

  /// No description provided for @readerUnfavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get readerUnfavorite;

  /// No description provided for @readerFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get readerFavorite;

  /// No description provided for @readerTotpOnlyHint.
  ///
  /// In en, this message translates to:
  /// **'Contains only a verification code. Click \"Edit\" anytime to add a password and URL.'**
  String get readerTotpOnlyHint;

  /// No description provided for @readerModifiedDate.
  ///
  /// In en, this message translates to:
  /// **'Modified · {date}'**
  String readerModifiedDate(String date);

  /// No description provided for @readerLoadEntryError.
  ///
  /// In en, this message translates to:
  /// **'Unable to read entry: {error}'**
  String readerLoadEntryError(String error);

  /// No description provided for @readerNoSelection.
  ///
  /// In en, this message translates to:
  /// **'No entry selected'**
  String get readerNoSelection;

  /// No description provided for @readerRevealUrlFirst.
  ///
  /// In en, this message translates to:
  /// **'Reveal URL first'**
  String get readerRevealUrlFirst;

  /// No description provided for @readerOpenUrl.
  ///
  /// In en, this message translates to:
  /// **'Open URL'**
  String get readerOpenUrl;

  /// No description provided for @readerCollapseNotes.
  ///
  /// In en, this message translates to:
  /// **'Collapse notes'**
  String get readerCollapseNotes;

  /// No description provided for @readerExpandNotes.
  ///
  /// In en, this message translates to:
  /// **'Expand notes'**
  String get readerExpandNotes;

  /// No description provided for @readerHiddenValueA11y.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get readerHiddenValueA11y;

  /// No description provided for @readerHistoryCountA11y.
  ///
  /// In en, this message translates to:
  /// **'History, {count}'**
  String readerHistoryCountA11y(String count);

  /// No description provided for @readerHistoryVersionCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} version} other{{count} versions}}'**
  String readerHistoryVersionCount(int count);

  /// No description provided for @historyBackToVersions.
  ///
  /// In en, this message translates to:
  /// **'Back to versions'**
  String get historyBackToVersions;

  /// No description provided for @historyVersionActionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Version actions'**
  String get historyVersionActionsTitle;

  /// No description provided for @historyDeleteVersionEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Delete this version permanently…'**
  String get historyDeleteVersionEllipsis;

  /// No description provided for @historyActionsA11y.
  ///
  /// In en, this message translates to:
  /// **'History version actions'**
  String get historyActionsA11y;

  /// No description provided for @historyVersionPurgedToast.
  ///
  /// In en, this message translates to:
  /// **'The version you were viewing was pruned'**
  String get historyVersionPurgedToast;

  /// No description provided for @historyVersionDeletedToast.
  ///
  /// In en, this message translates to:
  /// **'History version deleted'**
  String get historyVersionDeletedToast;

  /// No description provided for @historyVersionDeleteFailedToast.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete history version. Try again later.'**
  String get historyVersionDeleteFailedToast;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No history versions'**
  String get historyEmpty;

  /// No description provided for @historyDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete this version?'**
  String get historyDeleteConfirmTitle;

  /// No description provided for @historyDeleteConfirmDetail.
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone.'**
  String get historyDeleteConfirmDetail;

  /// No description provided for @historyCollapseTitle.
  ///
  /// In en, this message translates to:
  /// **'Collapse title'**
  String get historyCollapseTitle;

  /// No description provided for @historyExpandTitle.
  ///
  /// In en, this message translates to:
  /// **'Show full title'**
  String get historyExpandTitle;

  /// No description provided for @historyVersionRowA11y.
  ///
  /// In en, this message translates to:
  /// **'{date}, {count}'**
  String historyVersionRowA11y(String date, String count);

  /// No description provided for @mediaAttachmentLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading attachment…'**
  String get mediaAttachmentLoading;

  /// No description provided for @mediaImageLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading image…'**
  String get mediaImageLoading;

  /// No description provided for @mediaImageDecodeError.
  ///
  /// In en, this message translates to:
  /// **'Cannot display this image. The file may be damaged or unsupported.'**
  String get mediaImageDecodeError;

  /// No description provided for @mediaAttachmentReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read attachment. Try again.'**
  String get mediaAttachmentReadFailed;

  /// No description provided for @mediaAttachmentPreviewUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Preview is not supported for this attachment format. Save it locally to view.'**
  String get mediaAttachmentPreviewUnsupported;

  /// No description provided for @mediaSaveToDevice.
  ///
  /// In en, this message translates to:
  /// **'Save to device'**
  String get mediaSaveToDevice;

  /// No description provided for @mediaPreviewAttachmentA11y.
  ///
  /// In en, this message translates to:
  /// **'Preview {name}'**
  String mediaPreviewAttachmentA11y(String name);

  /// No description provided for @mediaSaveAttachmentA11y.
  ///
  /// In en, this message translates to:
  /// **'Save \"{name}\" to device'**
  String mediaSaveAttachmentA11y(String name);

  /// No description provided for @mediaAttachmentExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save attachment. Try again.'**
  String get mediaAttachmentExportFailed;

  /// No description provided for @credentialsCloseChangePassword.
  ///
  /// In en, this message translates to:
  /// **'Close change master password'**
  String get credentialsCloseChangePassword;

  /// No description provided for @credentialsCloseKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Close key file settings'**
  String get credentialsCloseKeyFile;

  /// No description provided for @credentialsSaveStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unable to confirm whether changes were saved right now'**
  String get credentialsSaveStatusUnknown;

  /// No description provided for @credentialsSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Credentials'**
  String get credentialsSectionTitle;

  /// No description provided for @credentialsChangeEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Change…'**
  String get credentialsChangeEllipsis;

  /// No description provided for @credentialsSetupEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Set up…'**
  String get credentialsSetupEllipsis;

  /// No description provided for @credentialsInvalidationHint.
  ///
  /// In en, this message translates to:
  /// **'After changing the master password or key file, the old credentials stop working immediately.'**
  String get credentialsInvalidationHint;

  /// No description provided for @credentialsKeyFileGenerationUncertain.
  ///
  /// In en, this message translates to:
  /// **'Unable to confirm whether the key file was generated. Check the destination.'**
  String get credentialsKeyFileGenerationUncertain;

  /// No description provided for @credentialsKeyFileReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the key file. Choose another file.'**
  String get credentialsKeyFileReadFailed;

  /// No description provided for @credentialsConfirmUpdate.
  ///
  /// In en, this message translates to:
  /// **'Confirm update'**
  String get credentialsConfirmUpdate;

  /// No description provided for @credentialsPolicyReplaceExisting.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get credentialsPolicyReplaceExisting;

  /// No description provided for @credentialsPolicyChooseExisting.
  ///
  /// In en, this message translates to:
  /// **'Choose existing file'**
  String get credentialsPolicyChooseExisting;

  /// No description provided for @credentialsPolicyGenerateNew.
  ///
  /// In en, this message translates to:
  /// **'Generate new file'**
  String get credentialsPolicyGenerateNew;

  /// No description provided for @credentialsChangePasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Change master password'**
  String get credentialsChangePasswordTitle;

  /// No description provided for @credentialsSetupKeyFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up key file'**
  String get credentialsSetupKeyFileTitle;

  /// No description provided for @credentialsSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get credentialsSaveChanges;

  /// No description provided for @credentialsConfirmNewPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm new master password'**
  String get credentialsConfirmNewPassword;

  /// No description provided for @credentialsUpdatedToast.
  ///
  /// In en, this message translates to:
  /// **'Password and key file updated'**
  String get credentialsUpdatedToast;

  /// No description provided for @credentialsConfirmBackupNote.
  ///
  /// In en, this message translates to:
  /// **'. Be sure to back up the new key file separately.'**
  String get credentialsConfirmBackupNote;

  /// No description provided for @credentialsConfirmTitleBoth.
  ///
  /// In en, this message translates to:
  /// **'Update master password and key file?'**
  String get credentialsConfirmTitleBoth;

  /// No description provided for @credentialsConfirmTitlePassword.
  ///
  /// In en, this message translates to:
  /// **'Update master password?'**
  String get credentialsConfirmTitlePassword;

  /// No description provided for @credentialsConfirmTitleReplaceKey.
  ///
  /// In en, this message translates to:
  /// **'Replace key file?'**
  String get credentialsConfirmTitleReplaceKey;

  /// No description provided for @credentialsConfirmTitleAddKey.
  ///
  /// In en, this message translates to:
  /// **'Add key file?'**
  String get credentialsConfirmTitleAddKey;

  /// No description provided for @credentialsConfirmTitleUpdateKey.
  ///
  /// In en, this message translates to:
  /// **'Update key file?'**
  String get credentialsConfirmTitleUpdateKey;

  /// No description provided for @credentialsConfirmDetailBoth.
  ///
  /// In en, this message translates to:
  /// **'After saving, you will need both the new master password and key file to unlock. Old credentials will stop working'**
  String get credentialsConfirmDetailBoth;

  /// No description provided for @credentialsConfirmDetailNewKey.
  ///
  /// In en, this message translates to:
  /// **'After saving, you will need both your current master password and the new key file to unlock. Old credentials will stop working'**
  String get credentialsConfirmDetailNewKey;

  /// No description provided for @credentialsConfirmTitlePasswordAndRemoveKey.
  ///
  /// In en, this message translates to:
  /// **'Update master password and remove key file?'**
  String get credentialsConfirmTitlePasswordAndRemoveKey;

  /// No description provided for @credentialsConfirmTitleRemoveKey.
  ///
  /// In en, this message translates to:
  /// **'Remove key file?'**
  String get credentialsConfirmTitleRemoveKey;

  /// No description provided for @credentialsConfirmDetailPasswordOnly.
  ///
  /// In en, this message translates to:
  /// **'After saving, you will only need the new master password to unlock. Old credentials will stop working'**
  String get credentialsConfirmDetailPasswordOnly;

  /// No description provided for @credentialsConfirmDetailCurrentOnly.
  ///
  /// In en, this message translates to:
  /// **'After saving, you will only need your current master password to unlock. Old credentials will stop working'**
  String get credentialsConfirmDetailCurrentOnly;

  /// No description provided for @credentialsConfirmDetailPasswordSimple.
  ///
  /// In en, this message translates to:
  /// **'After saving, you will need the new master password to unlock. The old password will stop working.'**
  String get credentialsConfirmDetailPasswordSimple;

  /// No description provided for @credentialsKeyFileA11y.
  ///
  /// In en, this message translates to:
  /// **'Key file, {label}'**
  String credentialsKeyFileA11y(String label);

  /// No description provided for @credentialsRegenerateFile.
  ///
  /// In en, this message translates to:
  /// **'Regenerate · {name}'**
  String credentialsRegenerateFile(String name);

  /// No description provided for @credentialsReplaceFile.
  ///
  /// In en, this message translates to:
  /// **'Replace · {name}'**
  String credentialsReplaceFile(String name);

  /// No description provided for @credentialsGenerateNote.
  ///
  /// In en, this message translates to:
  /// **'Canceling will not delete this file. Store it separately from your vault. Previously generated files are not deleted automatically.'**
  String get credentialsGenerateNote;

  /// No description provided for @credentialsCheckSaveResult.
  ///
  /// In en, this message translates to:
  /// **'Check save result'**
  String get credentialsCheckSaveResult;

  /// No description provided for @libraryPruneTitle.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete old versions?'**
  String get libraryPruneTitle;

  /// No description provided for @libraryPruneDetail.
  ///
  /// In en, this message translates to:
  /// **'{removedVersions, plural, one{This will delete {removedVersions} old version} other{This will delete {removedVersions} old versions}} across {affectedEntries, plural, one{{affectedEntries} entry} other{{affectedEntries} entries}}. This cannot be undone.'**
  String libraryPruneDetail(int affectedEntries, int removedVersions);

  /// No description provided for @libraryPruneAction.
  ///
  /// In en, this message translates to:
  /// **'Delete old versions'**
  String get libraryPruneAction;

  /// No description provided for @librarySettingsSavedToast.
  ///
  /// In en, this message translates to:
  /// **'Vault settings saved'**
  String get librarySettingsSavedToast;

  /// No description provided for @libraryReloadDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes and reload?'**
  String get libraryReloadDiscardTitle;

  /// No description provided for @libraryReloadDiscardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard and reload'**
  String get libraryReloadDiscardAction;

  /// No description provided for @libraryReadOnlyNotice.
  ///
  /// In en, this message translates to:
  /// **'This vault is read-only. Settings and password cannot be changed.'**
  String get libraryReadOnlyNotice;

  /// No description provided for @librarySaveBlockExternal.
  ///
  /// In en, this message translates to:
  /// **'This vault was modified by another app and cannot be saved. Reload the latest version.'**
  String get librarySaveBlockExternal;

  /// No description provided for @librarySaveBlockConflict.
  ///
  /// In en, this message translates to:
  /// **'Vault version conflict. Reload the latest version before saving.'**
  String get librarySaveBlockConflict;

  /// No description provided for @librarySaveBlockUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the last save succeeded. Reload to verify before saving.'**
  String get librarySaveBlockUncertain;

  /// No description provided for @libraryPendingCredentialsReadback.
  ///
  /// In en, this message translates to:
  /// **'The last master password and key file update has not been confirmed yet.'**
  String get libraryPendingCredentialsReadback;

  /// No description provided for @libraryGoCheck.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get libraryGoCheck;

  /// No description provided for @libraryInvalidHistoryLimitHint.
  ///
  /// In en, this message translates to:
  /// **'Enter valid history limits (positive integer for count, positive number for size, or leave blank for unlimited).'**
  String get libraryInvalidHistoryLimitHint;

  /// No description provided for @libraryUnlimitedHint.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get libraryUnlimitedHint;

  /// No description provided for @libraryNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get libraryNameLabel;

  /// No description provided for @libraryNameUnsetHint.
  ///
  /// In en, this message translates to:
  /// **'No name set'**
  String get libraryNameUnsetHint;

  /// No description provided for @libraryRecycleWarning.
  ///
  /// In en, this message translates to:
  /// **'When Recycle Bin is off, deleted entries are permanently removed and cannot be recovered.'**
  String get libraryRecycleWarning;

  /// No description provided for @libraryKeepHistory.
  ///
  /// In en, this message translates to:
  /// **'Keep history'**
  String get libraryKeepHistory;

  /// No description provided for @libraryHistoryMaxCount.
  ///
  /// In en, this message translates to:
  /// **'Max versions'**
  String get libraryHistoryMaxCount;

  /// No description provided for @libraryHistoryCountUnit.
  ///
  /// In en, this message translates to:
  /// **'versions'**
  String get libraryHistoryCountUnit;

  /// No description provided for @libraryHistorySizeLimit.
  ///
  /// In en, this message translates to:
  /// **'Max size'**
  String get libraryHistorySizeLimit;

  /// No description provided for @transferCloseCsvConfirm.
  ///
  /// In en, this message translates to:
  /// **'Close CSV export confirmation'**
  String get transferCloseCsvConfirm;

  /// No description provided for @transferKeyFileOptional.
  ///
  /// In en, this message translates to:
  /// **'Key file (optional)'**
  String get transferKeyFileOptional;

  /// No description provided for @transferHideMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Hide master password'**
  String get transferHideMasterPassword;

  /// No description provided for @transferShowMasterPassword.
  ///
  /// In en, this message translates to:
  /// **'Show master password'**
  String get transferShowMasterPassword;

  /// No description provided for @transferReplaceKeyFileWithName.
  ///
  /// In en, this message translates to:
  /// **'Replace key file · {name}'**
  String transferReplaceKeyFileWithName(String name);

  /// No description provided for @transferChooseKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Choose key file'**
  String get transferChooseKeyFile;

  /// No description provided for @transferRemoveKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Remove key file'**
  String get transferRemoveKeyFile;

  /// No description provided for @transferUnlockFile.
  ///
  /// In en, this message translates to:
  /// **'Unlock file'**
  String get transferUnlockFile;

  /// No description provided for @transferSummaryFormat.
  ///
  /// In en, this message translates to:
  /// **'File format'**
  String get transferSummaryFormat;

  /// No description provided for @transferSummaryTargetGroup.
  ///
  /// In en, this message translates to:
  /// **'Destination group'**
  String get transferSummaryTargetGroup;

  /// No description provided for @transferSummaryEntries.
  ///
  /// In en, this message translates to:
  /// **'Entries'**
  String get transferSummaryEntries;

  /// No description provided for @transferSummarySkippedDetail.
  ///
  /// In en, this message translates to:
  /// **'Skipped (missing required fields or unreadable)'**
  String get transferSummarySkippedDetail;

  /// No description provided for @transferSummarySkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get transferSummarySkipped;

  /// No description provided for @transferConfirmImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get transferConfirmImport;

  /// No description provided for @transferExportPlainCsv.
  ///
  /// In en, this message translates to:
  /// **'Export plain CSV'**
  String get transferExportPlainCsv;

  /// No description provided for @transferExportPlainCsvTitle.
  ///
  /// In en, this message translates to:
  /// **'Export plain CSV?'**
  String get transferExportPlainCsvTitle;

  /// No description provided for @transferExportPlainCsvWarning.
  ///
  /// In en, this message translates to:
  /// **'Passwords will be saved as plain text. Recycle Bin, attachments, and history are excluded.'**
  String get transferExportPlainCsvWarning;

  /// No description provided for @transferHideCurrentPassword.
  ///
  /// In en, this message translates to:
  /// **'Hide current master password'**
  String get transferHideCurrentPassword;

  /// No description provided for @transferShowCurrentPassword.
  ///
  /// In en, this message translates to:
  /// **'Show current master password'**
  String get transferShowCurrentPassword;

  /// No description provided for @transferErrorUnrecognizedFormat.
  ///
  /// In en, this message translates to:
  /// **'Unrecognized file format. Choose a supported CSV, JSON, or KDBX file.'**
  String get transferErrorUnrecognizedFormat;

  /// No description provided for @transferErrorEmptySource.
  ///
  /// In en, this message translates to:
  /// **'The selected file contains no entries to import.'**
  String get transferErrorEmptySource;

  /// No description provided for @transferErrorEncryptedJson.
  ///
  /// In en, this message translates to:
  /// **'Encrypted Bitwarden JSON is not supported. Export an unencrypted file and try again.'**
  String get transferErrorEncryptedJson;

  /// No description provided for @transferErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The selected file exceeds the size limit. Split or reduce it and try again.'**
  String get transferErrorTooLarge;

  /// No description provided for @transferErrorTooManyItems.
  ///
  /// In en, this message translates to:
  /// **'Entry or group count exceeds the limit. Import in batches.'**
  String get transferErrorTooManyItems;

  /// No description provided for @transferErrorCorrupted.
  ///
  /// In en, this message translates to:
  /// **'The file is corrupted and cannot be read. Try a backup file.'**
  String get transferErrorCorrupted;

  /// No description provided for @transferErrorNotUtf8.
  ///
  /// In en, this message translates to:
  /// **'Unsupported text encoding. Re-save as UTF-8 and try again.'**
  String get transferErrorNotUtf8;

  /// No description provided for @transferErrorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Master password or key file is incorrect. Check and try again.'**
  String get transferErrorWrongPassword;

  /// No description provided for @transferErrorInvalidKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Invalid key file format. Choose another file.'**
  String get transferErrorInvalidKeyFile;

  /// No description provided for @transferErrorUnsupportedVersion.
  ///
  /// In en, this message translates to:
  /// **'Only KDBX 4.0 and 4.1 are supported'**
  String get transferErrorUnsupportedVersion;

  /// No description provided for @transferErrorResourceLimit.
  ///
  /// In en, this message translates to:
  /// **'The file is too large or its encryption settings exceed supported limits.'**
  String get transferErrorResourceLimit;

  /// No description provided for @transferErrorEncodeFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to generate export file. Try again later.'**
  String get transferErrorEncodeFailed;

  /// No description provided for @transferFileErrorInvalidReference.
  ///
  /// In en, this message translates to:
  /// **'File permission expired. Choose the file again.'**
  String get transferFileErrorInvalidReference;

  /// No description provided for @transferFileErrorNotFound.
  ///
  /// In en, this message translates to:
  /// **'The selected file could not be found. Check its location.'**
  String get transferFileErrorNotFound;

  /// No description provided for @transferFileErrorPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'No permission to access this file. Check permissions and try again.'**
  String get transferFileErrorPermissionDenied;

  /// No description provided for @transferFileErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The selected file exceeds the size limit'**
  String get transferFileErrorTooLarge;

  /// No description provided for @transferFileErrorAlreadyExists.
  ///
  /// In en, this message translates to:
  /// **'File already exists. Choose another name.'**
  String get transferFileErrorAlreadyExists;

  /// No description provided for @transferFileErrorOutcomeUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm whether the file was written. Check the destination.'**
  String get transferFileErrorOutcomeUncertain;

  /// No description provided for @transferFileErrorIo.
  ///
  /// In en, this message translates to:
  /// **'Failed to read or write file. Check its status and try again.'**
  String get transferFileErrorIo;

  /// No description provided for @transferFileErrorUnexpected.
  ///
  /// In en, this message translates to:
  /// **'File operation failed. Try again later.'**
  String get transferFileErrorUnexpected;

  /// No description provided for @transferApiErrorStale.
  ///
  /// In en, this message translates to:
  /// **'Vault is locked. Unlock it again.'**
  String get transferApiErrorStale;

  /// No description provided for @transferApiErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Another operation is in progress. Please wait.'**
  String get transferApiErrorBusy;

  /// No description provided for @transferApiErrorReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Cannot import into a read-only vault'**
  String get transferApiErrorReadOnly;

  /// No description provided for @transferApiErrorNotReady.
  ///
  /// In en, this message translates to:
  /// **'Import is not ready yet. Choose the file again.'**
  String get transferApiErrorNotReady;

  /// No description provided for @transferApiErrorWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Master password is incorrect. Try again.'**
  String get transferApiErrorWrongPassword;

  /// No description provided for @transferApiErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This action is not supported at this location'**
  String get transferApiErrorUnsupported;

  /// No description provided for @transferSourceGeneric.
  ///
  /// In en, this message translates to:
  /// **'Generic'**
  String get transferSourceGeneric;

  /// No description provided for @transferImportSuccess.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Imported {count} entry to \"{group}\"} other{Imported {count} entries to \"{group}\"}}'**
  String transferImportSuccess(int count, String group);

  /// No description provided for @transferExportKdbxSuccess.
  ///
  /// In en, this message translates to:
  /// **'Encrypted KDBX copy exported'**
  String get transferExportKdbxSuccess;

  /// No description provided for @transferExportCsvSuccess.
  ///
  /// In en, this message translates to:
  /// **'Plain CSV exported'**
  String get transferExportCsvSuccess;

  /// No description provided for @transferImportUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Import is unavailable right now. Try again later.'**
  String get transferImportUnavailable;

  /// No description provided for @transferImportingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get transferImportingEllipsis;

  /// No description provided for @transferLocalFile.
  ///
  /// In en, this message translates to:
  /// **'Local file'**
  String get transferLocalFile;

  /// No description provided for @transferEncryptedKdbxCopy.
  ///
  /// In en, this message translates to:
  /// **'Encrypted KDBX copy'**
  String get transferEncryptedKdbxCopy;

  /// No description provided for @transferPlainCsv.
  ///
  /// In en, this message translates to:
  /// **'Plain CSV'**
  String get transferPlainCsv;

  /// No description provided for @transferExportingEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get transferExportingEllipsis;

  /// No description provided for @generatorExcludedInvalid.
  ///
  /// In en, this message translates to:
  /// **'Excluded characters must be ASCII and at most {max}'**
  String generatorExcludedInvalid(int max);

  /// No description provided for @generatorEmptyCharacterClass.
  ///
  /// In en, this message translates to:
  /// **'Exclusion rules removed every character from a selected set. Remove some exclusions or turn that set off.'**
  String get generatorEmptyCharacterClass;

  /// No description provided for @generatorInvalidOptions.
  ///
  /// In en, this message translates to:
  /// **'Keep at least one character set and a valid length'**
  String get generatorInvalidOptions;

  /// No description provided for @generatorStaleSession.
  ///
  /// In en, this message translates to:
  /// **'Generator session expired. Reopen it.'**
  String get generatorStaleSession;

  /// No description provided for @generatorVaultLocked.
  ///
  /// In en, this message translates to:
  /// **'Vault is locked. Unlock it again.'**
  String get generatorVaultLocked;

  /// No description provided for @generatorCandidateExpired.
  ///
  /// In en, this message translates to:
  /// **'Candidate password expired. Generate a new one.'**
  String get generatorCandidateExpired;

  /// No description provided for @generatorRandomUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Generation failed. Try again.'**
  String get generatorRandomUnavailable;

  /// No description provided for @generatorCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Copy failed. Try again.'**
  String get generatorCopyFailed;

  /// No description provided for @generatorUsePassword.
  ///
  /// In en, this message translates to:
  /// **'Use password'**
  String get generatorUsePassword;

  /// No description provided for @generatorModeRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get generatorModeRandom;

  /// No description provided for @generatorModePhrase.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get generatorModePhrase;

  /// No description provided for @generatorCopyCandidate.
  ///
  /// In en, this message translates to:
  /// **'Copy candidate password'**
  String get generatorCopyCandidate;

  /// No description provided for @generatorCandidateTitle.
  ///
  /// In en, this message translates to:
  /// **'Candidate password'**
  String get generatorCandidateTitle;

  /// No description provided for @generatorRegenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get generatorRegenerate;

  /// No description provided for @generatorClassUppercase.
  ///
  /// In en, this message translates to:
  /// **'Uppercase letters'**
  String get generatorClassUppercase;

  /// No description provided for @generatorClassLowercase.
  ///
  /// In en, this message translates to:
  /// **'Lowercase letters'**
  String get generatorClassLowercase;

  /// No description provided for @generatorClassDigits.
  ///
  /// In en, this message translates to:
  /// **'Digits'**
  String get generatorClassDigits;

  /// No description provided for @generatorClassSymbols.
  ///
  /// In en, this message translates to:
  /// **'Symbols'**
  String get generatorClassSymbols;

  /// No description provided for @generatorLengthCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} character} other{{count} characters}}'**
  String generatorLengthCount(int count);

  /// No description provided for @generatorExcludeSimilarPlusCount.
  ///
  /// In en, this message translates to:
  /// **'Similar + {count}'**
  String generatorExcludeSimilarPlusCount(int count);

  /// No description provided for @generatorExcludeSimilarShort.
  ///
  /// In en, this message translates to:
  /// **'Similar'**
  String get generatorExcludeSimilarShort;

  /// No description provided for @generatorExcludeCustomCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} char} other{{count} chars}}'**
  String generatorExcludeCustomCount(int count);

  /// No description provided for @generatorIncludeChars.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get generatorIncludeChars;

  /// No description provided for @generatorExcludeCharsA11y.
  ///
  /// In en, this message translates to:
  /// **'Exclude characters, {summary}'**
  String generatorExcludeCharsA11y(String summary);

  /// No description provided for @generatorExcludeChars.
  ///
  /// In en, this message translates to:
  /// **'Exclude'**
  String get generatorExcludeChars;

  /// No description provided for @generatorPasswordLength.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get generatorPasswordLength;

  /// No description provided for @generatorExcludeSimilarTitle.
  ///
  /// In en, this message translates to:
  /// **'Exclude similar characters'**
  String get generatorExcludeSimilarTitle;

  /// No description provided for @generatorExcludeCustomLabel.
  ///
  /// In en, this message translates to:
  /// **'Exclude specific characters'**
  String get generatorExcludeCustomLabel;

  /// No description provided for @generatorExcludeCustomHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. @#%'**
  String get generatorExcludeCustomHint;

  /// No description provided for @generatorSeparatorHyphen.
  ///
  /// In en, this message translates to:
  /// **'Hyphen -'**
  String get generatorSeparatorHyphen;

  /// No description provided for @generatorSeparatorDot.
  ///
  /// In en, this message translates to:
  /// **'Dot .'**
  String get generatorSeparatorDot;

  /// No description provided for @generatorSeparatorSpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get generatorSeparatorSpace;

  /// No description provided for @generatorWordCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} word} other{{count} words}}'**
  String generatorWordCount(int count);

  /// No description provided for @generatorWordsTitle.
  ///
  /// In en, this message translates to:
  /// **'Word count'**
  String get generatorWordsTitle;

  /// No description provided for @generatorSeparatorTitle.
  ///
  /// In en, this message translates to:
  /// **'Separator'**
  String get generatorSeparatorTitle;

  /// No description provided for @updateActionFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Update action failed. Please try again later.'**
  String get updateActionFailedRetry;

  /// No description provided for @updateDownloadingPercent.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent}%'**
  String updateDownloadingPercent(int percent);

  /// No description provided for @updateReadyShort.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get updateReadyShort;

  /// No description provided for @updateClickForDetails.
  ///
  /// In en, this message translates to:
  /// **'Click to view details'**
  String get updateClickForDetails;

  /// No description provided for @updateDialogFallbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Software update'**
  String get updateDialogFallbackTitle;

  /// No description provided for @updateReleaseNotesTitle.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get updateReleaseNotesTitle;

  /// No description provided for @updateReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Click the button below to finish installing'**
  String get updateReadyBody;

  /// No description provided for @vaultInfoSourceLabel.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get vaultInfoSourceLabel;

  /// No description provided for @vaultInfoFileLabel.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get vaultInfoFileLabel;

  /// No description provided for @vaultInfoForgetRecent.
  ///
  /// In en, this message translates to:
  /// **'Remove from recent'**
  String get vaultInfoForgetRecent;

  /// No description provided for @vaultPickerChooseVault.
  ///
  /// In en, this message translates to:
  /// **'Choose vault'**
  String get vaultPickerChooseVault;

  /// No description provided for @vaultPickerRecentTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get vaultPickerRecentTitle;

  /// No description provided for @vaultPickerRecentCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} vault} other{{count} vaults}}'**
  String vaultPickerRecentCount(int count);

  /// No description provided for @vaultPickerInfoA11y.
  ///
  /// In en, this message translates to:
  /// **'Vault info for {name}'**
  String vaultPickerInfoA11y(String name);

  /// No description provided for @vaultPickerRecentGroupA11y.
  ///
  /// In en, this message translates to:
  /// **'Recent vaults'**
  String get vaultPickerRecentGroupA11y;

  /// No description provided for @vaultRelocateCloseLabel.
  ///
  /// In en, this message translates to:
  /// **'Close move vault'**
  String get vaultRelocateCloseLabel;

  /// No description provided for @vaultRelocateFailed.
  ///
  /// In en, this message translates to:
  /// **'Move failed. Original file was not modified.'**
  String get vaultRelocateFailed;

  /// No description provided for @vaultRelocateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Vault moved. The original file was kept as a backup.'**
  String get vaultRelocateSuccess;

  /// No description provided for @vaultRelocateTitle.
  ///
  /// In en, this message translates to:
  /// **'Move vault'**
  String get vaultRelocateTitle;

  /// No description provided for @vaultRelocateDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose a new location. The original file will be kept as a backup.'**
  String get vaultRelocateDescription;

  /// No description provided for @vaultRelocateAddStorage.
  ///
  /// In en, this message translates to:
  /// **'Add storage'**
  String get vaultRelocateAddStorage;

  /// No description provided for @webPasskeySavedToast.
  ///
  /// In en, this message translates to:
  /// **'Passkey saved'**
  String get webPasskeySavedToast;

  /// No description provided for @webPasskeyOperationFailed.
  ///
  /// In en, this message translates to:
  /// **'Action failed. Try again.'**
  String get webPasskeyOperationFailed;

  /// No description provided for @webPasskeyCheckVault.
  ///
  /// In en, this message translates to:
  /// **'Check your vault'**
  String get webPasskeyCheckVault;

  /// No description provided for @webTotpBindTitle.
  ///
  /// In en, this message translates to:
  /// **'Bind web verification code'**
  String get webTotpBindTitle;

  /// No description provided for @webTotpCannotBindTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to bind verification code'**
  String get webTotpCannotBindTitle;

  /// No description provided for @webTotpCrossSiteBanner.
  ///
  /// In en, this message translates to:
  /// **'This QR code comes from a cross-site embedded page ({origin}). Confirm the source is trusted before binding.'**
  String webTotpCrossSiteBanner(String origin);

  /// No description provided for @webTotpSaveAndFill.
  ///
  /// In en, this message translates to:
  /// **'Save and fill'**
  String get webTotpSaveAndFill;

  /// No description provided for @webTotpReadbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Save result pending'**
  String get webTotpReadbackTitle;

  /// No description provided for @webTotpCheckLater.
  ///
  /// In en, this message translates to:
  /// **'Check later'**
  String get webTotpCheckLater;

  /// No description provided for @webTotpSavedAndFilled.
  ///
  /// In en, this message translates to:
  /// **'Saved and filled verification code'**
  String get webTotpSavedAndFilled;

  /// No description provided for @webTotpSavedToVault.
  ///
  /// In en, this message translates to:
  /// **'Saved to vault'**
  String get webTotpSavedToVault;

  /// No description provided for @webTotpNotAutoFilledHint.
  ///
  /// In en, this message translates to:
  /// **'Not filled automatically. View or copy it in entry details.'**
  String get webTotpNotAutoFilledHint;

  /// No description provided for @webTotpViewInDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'View it in entry details'**
  String get webTotpViewInDetailsHint;

  /// No description provided for @webTotpErrorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Binding verification codes is not supported on this page'**
  String get webTotpErrorUnsupported;

  /// No description provided for @webTotpErrorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Verification code service is temporarily unavailable'**
  String get webTotpErrorUnavailable;

  /// No description provided for @webTotpErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Processing. Try again shortly.'**
  String get webTotpErrorBusy;

  /// No description provided for @webTotpErrorDenied.
  ///
  /// In en, this message translates to:
  /// **'No permission to bind verification code'**
  String get webTotpErrorDenied;

  /// No description provided for @webTotpErrorCancelled.
  ///
  /// In en, this message translates to:
  /// **'Binding cancelled'**
  String get webTotpErrorCancelled;

  /// No description provided for @webTotpErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Request timed out. Start binding again.'**
  String get webTotpErrorTimeout;

  /// No description provided for @webTotpErrorReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Vault is read-only and cannot be saved'**
  String get webTotpErrorReadOnly;

  /// No description provided for @webTotpErrorDraftActive.
  ///
  /// In en, this message translates to:
  /// **'An unsaved draft is open. Save or discard it first.'**
  String get webTotpErrorDraftActive;

  /// No description provided for @webTotpErrorInvalidImage.
  ///
  /// In en, this message translates to:
  /// **'Could not read this QR code image'**
  String get webTotpErrorInvalidImage;

  /// No description provided for @webTotpErrorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Image is too large. Resize it and try again.'**
  String get webTotpErrorTooLarge;

  /// No description provided for @webTotpErrorNoQrFound.
  ///
  /// In en, this message translates to:
  /// **'No QR code detected'**
  String get webTotpErrorNoQrFound;

  /// No description provided for @webTotpErrorNotOtpAuth.
  ///
  /// In en, this message translates to:
  /// **'Not a verification code QR code'**
  String get webTotpErrorNotOtpAuth;

  /// No description provided for @webTotpErrorUnsupportedHotp.
  ///
  /// In en, this message translates to:
  /// **'Counter-based codes (HOTP) are not supported yet'**
  String get webTotpErrorUnsupportedHotp;

  /// No description provided for @webTotpErrorMultipleQrCodes.
  ///
  /// In en, this message translates to:
  /// **'Multiple QR codes are not supported'**
  String get webTotpErrorMultipleQrCodes;

  /// No description provided for @webTotpErrorInvalidConfig.
  ///
  /// In en, this message translates to:
  /// **'Invalid verification code configuration'**
  String get webTotpErrorInvalidConfig;

  /// No description provided for @webTotpErrorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed. Changes were not saved.'**
  String get webTotpErrorSaveFailed;

  /// No description provided for @webTotpErrorReadbackUncertain.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm save result. Verification code was not filled.'**
  String get webTotpErrorReadbackUncertain;

  /// No description provided for @webTotpMatchHost.
  ///
  /// In en, this message translates to:
  /// **'Exact match'**
  String get webTotpMatchHost;

  /// No description provided for @webTotpMatchSite.
  ///
  /// In en, this message translates to:
  /// **'Same domain'**
  String get webTotpMatchSite;

  /// No description provided for @webTotpMatchManual.
  ///
  /// In en, this message translates to:
  /// **'Manual search'**
  String get webTotpMatchManual;

  /// No description provided for @webTotpFrameOriginLabel.
  ///
  /// In en, this message translates to:
  /// **'Embedded page origin'**
  String get webTotpFrameOriginLabel;

  /// No description provided for @webTotpNoMatchingEntries.
  ///
  /// In en, this message translates to:
  /// **'No matching entries'**
  String get webTotpNoMatchingEntries;

  /// No description provided for @webTotpChooseEntryToSave.
  ///
  /// In en, this message translates to:
  /// **'Choose entry to save'**
  String get webTotpChooseEntryToSave;

  /// No description provided for @webTotpOverwriteWarning.
  ///
  /// In en, this message translates to:
  /// **'This entry already has a verification code. Saving will overwrite it.'**
  String get webTotpOverwriteWarning;

  /// No description provided for @webTotpOverwriteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm overwriting existing code'**
  String get webTotpOverwriteConfirm;

  /// No description provided for @webTotpCrossSiteFrameWarning.
  ///
  /// In en, this message translates to:
  /// **'This QR code comes from an embedded page. Confirm the source is trusted.'**
  String get webTotpCrossSiteFrameWarning;

  /// No description provided for @webTotpMismatchWarning.
  ///
  /// In en, this message translates to:
  /// **'This entry does not match the current site. Confirm the target entry.'**
  String get webTotpMismatchWarning;

  /// No description provided for @webTotpTrustSourceConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm source is trusted'**
  String get webTotpTrustSourceConfirm;

  /// No description provided for @webTotpBindEntryConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm binding to this entry'**
  String get webTotpBindEntryConfirm;

  /// No description provided for @totpRefreshLabel.
  ///
  /// In en, this message translates to:
  /// **'Verification code · Refreshes every {period}s'**
  String totpRefreshLabel(int period);

  /// No description provided for @totpCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get totpCopyCode;

  /// No description provided for @totpCopiedClearInSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, one{Copied, clears in {seconds}s} other{Copied, clears in {seconds}s}}'**
  String totpCopiedClearInSeconds(int seconds);

  /// No description provided for @totpCodeOnly.
  ///
  /// In en, this message translates to:
  /// **'Verification code only'**
  String get totpCodeOnly;

  /// No description provided for @totpSetupErrorUnsupportedHotp.
  ///
  /// In en, this message translates to:
  /// **'HOTP verification codes are not supported'**
  String get totpSetupErrorUnsupportedHotp;

  /// No description provided for @totpSetupErrorReadClipboard.
  ///
  /// In en, this message translates to:
  /// **'Could not read image from clipboard. Copy it again and retry.'**
  String get totpSetupErrorReadClipboard;

  /// No description provided for @totpSetupErrorReadScreen.
  ///
  /// In en, this message translates to:
  /// **'Could not read captured screen image. Try again.'**
  String get totpSetupErrorReadScreen;

  /// No description provided for @totpSetupErrorReadCamera.
  ///
  /// In en, this message translates to:
  /// **'Could not read captured photo. Try again.'**
  String get totpSetupErrorReadCamera;

  /// No description provided for @totpSetupErrorReadPhoto.
  ///
  /// In en, this message translates to:
  /// **'Could not read selected album image. Try another image.'**
  String get totpSetupErrorReadPhoto;

  /// No description provided for @totpSetupErrorReadFile.
  ///
  /// In en, this message translates to:
  /// **'Could not read this image. Verify the file is valid and try again.'**
  String get totpSetupErrorReadFile;

  /// No description provided for @totpSetupErrorFormat.
  ///
  /// In en, this message translates to:
  /// **'Only PNG or JPEG is supported'**
  String get totpSetupErrorFormat;

  /// No description provided for @totpSetupErrorClipboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No image in clipboard'**
  String get totpSetupErrorClipboardEmpty;

  /// No description provided for @totpSetupErrorNoCamera.
  ///
  /// In en, this message translates to:
  /// **'No camera available on this device'**
  String get totpSetupErrorNoCamera;

  /// No description provided for @totpSetupErrorNoDisplay.
  ///
  /// In en, this message translates to:
  /// **'No display available'**
  String get totpSetupErrorNoDisplay;

  /// No description provided for @totpSetupErrorUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'This action is not supported on this platform'**
  String get totpSetupErrorUnsupportedPlatform;

  /// No description provided for @totpSetupErrorCameraPermission.
  ///
  /// In en, this message translates to:
  /// **'Camera permission not granted. Enable it in system settings.'**
  String get totpSetupErrorCameraPermission;

  /// No description provided for @totpSetupErrorWindowsScreen.
  ///
  /// In en, this message translates to:
  /// **'Could not capture screen. Make sure the window is not protected against screenshots.'**
  String get totpSetupErrorWindowsScreen;

  /// No description provided for @totpSetupErrorLinuxScreen.
  ///
  /// In en, this message translates to:
  /// **'Could not capture screen. Make sure screen capture is allowed.'**
  String get totpSetupErrorLinuxScreen;

  /// No description provided for @totpSetupErrorMacScreen.
  ///
  /// In en, this message translates to:
  /// **'Screen recording permission is required. Enable it in system settings.'**
  String get totpSetupErrorMacScreen;

  /// No description provided for @totpSetupErrorReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Vault is read-only. Verification code cannot be set.'**
  String get totpSetupErrorReadOnly;

  /// No description provided for @totpSetupErrorDraftExpired.
  ///
  /// In en, this message translates to:
  /// **'Draft expired. Close and try again.'**
  String get totpSetupErrorDraftExpired;

  /// No description provided for @totpSetupDropHint.
  ///
  /// In en, this message translates to:
  /// **'Drop QR code image or click to choose'**
  String get totpSetupDropHint;

  /// No description provided for @totpSetupSupportedFormats.
  ///
  /// In en, this message translates to:
  /// **'PNG or JPEG'**
  String get totpSetupSupportedFormats;

  /// No description provided for @totpSetupDropA11y.
  ///
  /// In en, this message translates to:
  /// **'Drop QR code image or click to choose, PNG or JPEG'**
  String get totpSetupDropA11y;

  /// No description provided for @totpSetupScanQr.
  ///
  /// In en, this message translates to:
  /// **'Scan QR code'**
  String get totpSetupScanQr;

  /// No description provided for @totpSetupPickAlbum.
  ///
  /// In en, this message translates to:
  /// **'Choose from photos'**
  String get totpSetupPickAlbum;

  /// No description provided for @totpSetupReadClipboard.
  ///
  /// In en, this message translates to:
  /// **'Read clipboard'**
  String get totpSetupReadClipboard;

  /// No description provided for @totpSetupManualInput.
  ///
  /// In en, this message translates to:
  /// **'Enter manually'**
  String get totpSetupManualInput;

  /// No description provided for @totpSetupReadClipboardMac.
  ///
  /// In en, this message translates to:
  /// **'Read clipboard (⌘V)'**
  String get totpSetupReadClipboardMac;

  /// No description provided for @totpSetupReadClipboardOther.
  ///
  /// In en, this message translates to:
  /// **'Read clipboard (Ctrl+V)'**
  String get totpSetupReadClipboardOther;

  /// No description provided for @totpSetupScanScreen.
  ///
  /// In en, this message translates to:
  /// **'Scan screen'**
  String get totpSetupScanScreen;

  /// No description provided for @totpSetupPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get totpSetupPreview;

  /// No description provided for @totpSetupOverwriteNotice.
  ///
  /// In en, this message translates to:
  /// **'Confirming will overwrite the current verification code when saved.'**
  String get totpSetupOverwriteNotice;

  /// No description provided for @totpSetupManualLabel.
  ///
  /// In en, this message translates to:
  /// **'Secret or setup URL'**
  String get totpSetupManualLabel;

  /// No description provided for @totpSetupManualHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a Base32 secret or otpauth:// URL'**
  String get totpSetupManualHint;

  /// No description provided for @totpSetupHideSecret.
  ///
  /// In en, this message translates to:
  /// **'Hide secret'**
  String get totpSetupHideSecret;

  /// No description provided for @totpSetupShowSecret.
  ///
  /// In en, this message translates to:
  /// **'Show secret'**
  String get totpSetupShowSecret;

  /// No description provided for @totpSetupReadingClipboard.
  ///
  /// In en, this message translates to:
  /// **'Reading clipboard…'**
  String get totpSetupReadingClipboard;

  /// No description provided for @totpSetupScanningScreen.
  ///
  /// In en, this message translates to:
  /// **'Scanning screen…'**
  String get totpSetupScanningScreen;

  /// No description provided for @totpSetupScanningQr.
  ///
  /// In en, this message translates to:
  /// **'Scanning QR code…'**
  String get totpSetupScanningQr;

  /// No description provided for @totpSetupReadingImage.
  ///
  /// In en, this message translates to:
  /// **'Reading image…'**
  String get totpSetupReadingImage;

  /// No description provided for @totpSetupCancelScan.
  ///
  /// In en, this message translates to:
  /// **'Cancel scan'**
  String get totpSetupCancelScan;

  /// No description provided for @totpSetupReselect.
  ///
  /// In en, this message translates to:
  /// **'Choose again'**
  String get totpSetupReselect;

  /// No description provided for @totpSetupReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace verification code'**
  String get totpSetupReplaceTitle;

  /// No description provided for @totpSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up verification code'**
  String get totpSetupTitle;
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
