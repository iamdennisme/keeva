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
