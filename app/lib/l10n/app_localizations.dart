import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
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
/// import 'l10n/app_localizations.dart';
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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
  ];

  /// Language option that follows the device language
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get localeOptionSystem;

  /// Title of the settings section that picks the app language
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// Snackbar shown when persisting the language preference failed
  ///
  /// In en, this message translates to:
  /// **'Could not save the language. Please try again.'**
  String get settingsLanguageSaveFailed;

  /// Chip label on a choice row that opens the option menu
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get settingsChoiceChange;

  /// Tooltip of the choice row in settings
  ///
  /// In en, this message translates to:
  /// **'Choose {label}'**
  String settingsChoiceTooltip(String label);

  /// Fallback subtitle of a choice row when the stored value is not one of the options
  ///
  /// In en, this message translates to:
  /// **'Current: {value}'**
  String settingsChoiceCurrent(String value);

  /// No description provided for @activityPickerBarrierLabel.
  ///
  /// In en, this message translates to:
  /// **'Close activity picker'**
  String get activityPickerBarrierLabel;

  /// No description provided for @activityPickerCloseTooltip.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get activityPickerCloseTooltip;

  /// No description provided for @activityPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No activities found'**
  String get activityPickerEmpty;

  /// No description provided for @activityPickerFooterHint.
  ///
  /// In en, this message translates to:
  /// **'The selection fills the edit field and applies after saving. Internal entries may need extra launch arguments.'**
  String get activityPickerFooterHint;

  /// No description provided for @activityPickerNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching activities'**
  String get activityPickerNoMatch;

  /// No description provided for @activityPickerRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get activityPickerRetry;

  /// No description provided for @activityPickerScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read activities: {error}'**
  String activityPickerScanFailed(String error);

  /// No description provided for @activityPickerScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning activities…'**
  String get activityPickerScanning;

  /// No description provided for @activityPickerSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Activity'**
  String get activityPickerSearchHint;

  /// No description provided for @activityPickerTagAlias.
  ///
  /// In en, this message translates to:
  /// **'Alias'**
  String get activityPickerTagAlias;

  /// No description provided for @activityPickerTagDefault.
  ///
  /// In en, this message translates to:
  /// **'Default entry'**
  String get activityPickerTagDefault;

  /// No description provided for @activityPickerTagDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get activityPickerTagDisabled;

  /// No description provided for @activityPickerTagInternal.
  ///
  /// In en, this message translates to:
  /// **'Internal entry'**
  String get activityPickerTagInternal;

  /// No description provided for @activityPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose launch Activity'**
  String get activityPickerTitle;

  /// No description provided for @compatCurrentTarget.
  ///
  /// In en, this message translates to:
  /// **'Current target'**
  String get compatCurrentTarget;

  /// No description provided for @compatDeployKhronos.
  ///
  /// In en, this message translates to:
  /// **'Spoof system validation layer (khronos_validation)'**
  String get compatDeployKhronos;

  /// No description provided for @compatDeployOriginal.
  ///
  /// In en, this message translates to:
  /// **'Original name'**
  String get compatDeployOriginal;

  /// No description provided for @compatDeployParasite.
  ///
  /// In en, this message translates to:
  /// **'Parasite name (recommended)'**
  String get compatDeployParasite;

  /// No description provided for @compatDeployRandom.
  ///
  /// In en, this message translates to:
  /// **'Random suffix (changes on every attach)'**
  String get compatDeployRandom;

  /// No description provided for @compatDeployedFile.
  ///
  /// In en, this message translates to:
  /// **'Deployed file'**
  String get compatDeployedFile;

  /// No description provided for @compatDeploymentTitle.
  ///
  /// In en, this message translates to:
  /// **'Deployed file name'**
  String get compatDeploymentTitle;

  /// No description provided for @compatEngineCaptureGeneric.
  ///
  /// In en, this message translates to:
  /// **'Engine injection and layer initialization observed'**
  String get compatEngineCaptureGeneric;

  /// No description provided for @compatEngineCaptureTitle.
  ///
  /// In en, this message translates to:
  /// **'Engine capture layer'**
  String get compatEngineCaptureTitle;

  /// No description provided for @compatEngineCaptureWithApi.
  ///
  /// In en, this message translates to:
  /// **'Engine injection and layer initialization observed ({api})'**
  String compatEngineCaptureWithApi(String api);

  /// No description provided for @compatExtensionUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'The current capture layer has not confirmed this extension'**
  String get compatExtensionUnconfirmed;

  /// No description provided for @compatHookAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto (recommended)'**
  String get compatHookAuto;

  /// No description provided for @compatHookFallback.
  ///
  /// In en, this message translates to:
  /// **'Entry falls back to PLT / dlsym'**
  String get compatHookFallback;

  /// No description provided for @compatHookInline.
  ///
  /// In en, this message translates to:
  /// **'Regular inline hook succeeded'**
  String get compatHookInline;

  /// No description provided for @compatHookLegacy.
  ///
  /// In en, this message translates to:
  /// **'Do not use short-entry repair'**
  String get compatHookLegacy;

  /// No description provided for @compatHookPolicyTitle.
  ///
  /// In en, this message translates to:
  /// **'Vulkan hook policy'**
  String get compatHookPolicyTitle;

  /// No description provided for @compatHookShort.
  ///
  /// In en, this message translates to:
  /// **'Short-entry hook succeeded'**
  String get compatHookShort;

  /// No description provided for @compatHookStatusTitle.
  ///
  /// In en, this message translates to:
  /// **'Hook runtime status'**
  String get compatHookStatusTitle;

  /// No description provided for @compatHookUnknown.
  ///
  /// In en, this message translates to:
  /// **'No record for the current process'**
  String get compatHookUnknown;

  /// No description provided for @compatLockedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Detach before changing them'**
  String get compatLockedSubtitle;

  /// No description provided for @compatLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Compatibility settings locked'**
  String get compatLockedTitle;

  /// No description provided for @compatNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get compatNone;

  /// No description provided for @compatNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed yet'**
  String get compatNotConfirmed;

  /// No description provided for @compatNotRunning.
  ///
  /// In en, this message translates to:
  /// **'Not running'**
  String get compatNotRunning;

  /// No description provided for @compatPendingWarning.
  ///
  /// In en, this message translates to:
  /// **'Compatibility settings changed; they apply after re-attaching and launching.'**
  String get compatPendingWarning;

  /// No description provided for @compatRuntimeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get compatRuntimeAuto;

  /// No description provided for @compatRuntimePolicy.
  ///
  /// In en, this message translates to:
  /// **'Effective runtime policy'**
  String get compatRuntimePolicy;

  /// No description provided for @compatRuntimeUnknown.
  ///
  /// In en, this message translates to:
  /// **'No record yet'**
  String get compatRuntimeUnknown;

  /// No description provided for @compatSectionDescription.
  ///
  /// In en, this message translates to:
  /// **'Settings are saved per target app and apply after re-attaching and launching'**
  String get compatSectionDescription;

  /// No description provided for @compatSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Target app compatibility'**
  String get compatSectionTitle;

  /// No description provided for @compatShortHookUnsupportedDescription.
  ///
  /// In en, this message translates to:
  /// **'The current capture layer does not support this setting; the bundled extension is required'**
  String get compatShortHookUnsupportedDescription;

  /// No description provided for @compatShortHookUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Short-entry hook extension not confirmed'**
  String get compatShortHookUnsupportedTitle;

  /// No description provided for @compatTargetProcess.
  ///
  /// In en, this message translates to:
  /// **'Target process'**
  String get compatTargetProcess;

  /// No description provided for @compatFridaSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Frida compatibility'**
  String get compatFridaSectionTitle;

  /// No description provided for @compatFridaSectionDescription.
  ///
  /// In en, this message translates to:
  /// **'Settings are saved per target app and apply after re-attaching and launching'**
  String get compatFridaSectionDescription;

  /// No description provided for @compatFridaRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename Frida threads'**
  String get compatFridaRenameTitle;

  /// No description provided for @compatFridaRenameOn.
  ///
  /// In en, this message translates to:
  /// **'On (recommended)'**
  String get compatFridaRenameOn;

  /// No description provided for @compatFridaRenameOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get compatFridaRenameOff;

  /// No description provided for @compatFridaUnhookTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove Frida\'s libc hooks after load (0 = off)'**
  String get compatFridaUnhookTitle;

  /// No description provided for @compatFridaUnhookInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a number of seconds from 0 to 600'**
  String get compatFridaUnhookInvalid;

  /// No description provided for @compatFridaPreloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Preload a target library before the gadget'**
  String get compatFridaPreloadTitle;

  /// No description provided for @compatFridaPreloadHint.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get compatFridaPreloadHint;

  /// No description provided for @compatFridaPreloadInvalid.
  ///
  /// In en, this message translates to:
  /// **'Library basename only: letters, digits, . _ -, up to 128 characters'**
  String get compatFridaPreloadInvalid;

  /// No description provided for @compatFridaUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This module version does not support these settings; update the module'**
  String get compatFridaUnsupported;

  /// No description provided for @launchActivityLabel.
  ///
  /// In en, this message translates to:
  /// **'Launch Activity'**
  String get launchActivityLabel;

  /// No description provided for @launchCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get launchCancel;

  /// No description provided for @launchDefaultUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not resolve the default launch entry'**
  String get launchDefaultUnavailable;

  /// No description provided for @launchDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get launchDiscard;

  /// No description provided for @launchExtraArgsLabel.
  ///
  /// In en, this message translates to:
  /// **'Extra launch arguments'**
  String get launchExtraArgsLabel;

  /// No description provided for @launchLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the launch entry: {error}'**
  String launchLoadFailed(String error);

  /// No description provided for @launchPickActivityTooltip.
  ///
  /// In en, this message translates to:
  /// **'Choose launch Activity'**
  String get launchPickActivityTooltip;

  /// No description provided for @launchResolving.
  ///
  /// In en, this message translates to:
  /// **'Resolving…'**
  String get launchResolving;

  /// No description provided for @launchRestoreDefault.
  ///
  /// In en, this message translates to:
  /// **'Restore default'**
  String get launchRestoreDefault;

  /// No description provided for @launchRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get launchRetry;

  /// No description provided for @launchSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get launchSave;

  /// No description provided for @launchSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save: {error}'**
  String launchSaveFailed(String error);

  /// No description provided for @launchSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get launchSaving;

  /// No description provided for @launchUnsavedContent.
  ///
  /// In en, this message translates to:
  /// **'Save your changes to continue, or discard them.'**
  String get launchUnsavedContent;

  /// No description provided for @launchUnsavedTitle.
  ///
  /// In en, this message translates to:
  /// **'Launch configuration not saved'**
  String get launchUnsavedTitle;

  /// No description provided for @launchUseExtraArgs.
  ///
  /// In en, this message translates to:
  /// **'Use extra launch arguments'**
  String get launchUseExtraArgs;

  /// No description provided for @launchWrongPackage.
  ///
  /// In en, this message translates to:
  /// **'The launch entry returned a different app'**
  String get launchWrongPackage;

  /// No description provided for @moduleApiMismatch.
  ///
  /// In en, this message translates to:
  /// **'App and module must both be upgraded to API 4 (current API {api})'**
  String moduleApiMismatch(String api);

  /// No description provided for @moduleControlStateMissing.
  ///
  /// In en, this message translates to:
  /// **'Control state is missing armed / targets'**
  String get moduleControlStateMissing;

  /// No description provided for @moduleExtraArgsSingleLine.
  ///
  /// In en, this message translates to:
  /// **'Extra launch arguments must be on a single line'**
  String get moduleExtraArgsSingleLine;

  /// No description provided for @moduleNoOutput.
  ///
  /// In en, this message translates to:
  /// **'no output'**
  String get moduleNoOutput;

  /// No description provided for @moduleParseFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to parse status: {error}'**
  String moduleParseFailed(String error);

  /// No description provided for @modulePhaseBooting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for system restart'**
  String get modulePhaseBooting;

  /// No description provided for @modulePhaseCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get modulePhaseCancelled;

  /// No description provided for @modulePhaseDone.
  ///
  /// In en, this message translates to:
  /// **'Repair complete'**
  String get modulePhaseDone;

  /// No description provided for @modulePhaseError.
  ///
  /// In en, this message translates to:
  /// **'Repair failed'**
  String get modulePhaseError;

  /// No description provided for @modulePhaseExtracting.
  ///
  /// In en, this message translates to:
  /// **'Extracting install package'**
  String get modulePhaseExtracting;

  /// No description provided for @modulePhaseInstalling.
  ///
  /// In en, this message translates to:
  /// **'Reinstalling'**
  String get modulePhaseInstalling;

  /// No description provided for @modulePhasePreparing.
  ///
  /// In en, this message translates to:
  /// **'Prechecking'**
  String get modulePhasePreparing;

  /// No description provided for @modulePhaseSpoofing.
  ///
  /// In en, this message translates to:
  /// **'Restoring install source'**
  String get modulePhaseSpoofing;

  /// No description provided for @modulePhaseStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping target app'**
  String get modulePhaseStopping;

  /// No description provided for @modulePhaseVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying install directory'**
  String get modulePhaseVerifying;

  /// No description provided for @moduleStatusUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Cannot read module status: {error}'**
  String moduleStatusUnreadable(String error);

  /// No description provided for @previewAppDemo.
  ///
  /// In en, this message translates to:
  /// **'Demo app'**
  String get previewAppDemo;

  /// No description provided for @previewAppEndfield.
  ///
  /// In en, this message translates to:
  /// **'Endfield'**
  String get previewAppEndfield;

  /// No description provided for @previewAppNte.
  ///
  /// In en, this message translates to:
  /// **'NTE'**
  String get previewAppNte;

  /// No description provided for @previewBanner.
  ///
  /// In en, this message translates to:
  /// **'Simulated preview'**
  String get previewBanner;

  /// No description provided for @previewDiagnosticsDone.
  ///
  /// In en, this message translates to:
  /// **'Simulated operation complete; no device files were read or written.'**
  String get previewDiagnosticsDone;

  /// No description provided for @previewLogNotice.
  ///
  /// In en, this message translates to:
  /// **'[UI PREVIEW] The following are simulated log lines; no connection to the root agent.'**
  String get previewLogNotice;

  /// No description provided for @previewSimulatedBuildId.
  ///
  /// In en, this message translates to:
  /// **'Simulated Build ID'**
  String get previewSimulatedBuildId;

  /// No description provided for @previewSimulatedData.
  ///
  /// In en, this message translates to:
  /// **'Simulated data'**
  String get previewSimulatedData;

  /// No description provided for @previewSimulatedDone.
  ///
  /// In en, this message translates to:
  /// **'Simulated operation complete'**
  String get previewSimulatedDone;

  /// No description provided for @previewSimulatedGpu.
  ///
  /// In en, this message translates to:
  /// **'Simulated Adreno GPU / driver'**
  String get previewSimulatedGpu;

  /// No description provided for @previewSimulatedKernel.
  ///
  /// In en, this message translates to:
  /// **'Simulated kernel'**
  String get previewSimulatedKernel;

  /// No description provided for @previewSimulatedValue.
  ///
  /// In en, this message translates to:
  /// **'{value} (simulated)'**
  String previewSimulatedValue(String value);

  /// No description provided for @wallpaperBlurLabel.
  ///
  /// In en, this message translates to:
  /// **'Background blur'**
  String get wallpaperBlurLabel;

  /// No description provided for @wallpaperCardTransparencyLabel.
  ///
  /// In en, this message translates to:
  /// **'Message card transparency'**
  String get wallpaperCardTransparencyLabel;

  /// No description provided for @wallpaperChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose background'**
  String get wallpaperChooseTitle;

  /// No description provided for @wallpaperEnableLabel.
  ///
  /// In en, this message translates to:
  /// **'Enable background image'**
  String get wallpaperEnableLabel;

  /// No description provided for @wallpaperFailedSnack.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper operation failed; check the image and try again'**
  String get wallpaperFailedSnack;

  /// No description provided for @wallpaperOpacityLabel.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper opacity'**
  String get wallpaperOpacityLabel;

  /// No description provided for @wallpaperResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore default background'**
  String get wallpaperResetTitle;

  /// No description provided for @wallpaperSlidersDisabledHint.
  ///
  /// In en, this message translates to:
  /// **'Enable the background image to adjust these'**
  String get wallpaperSlidersDisabledHint;

  /// No description provided for @aboutAgentResponded.
  ///
  /// In en, this message translates to:
  /// **'Responded'**
  String get aboutAgentResponded;

  /// No description provided for @aboutArmed.
  ///
  /// In en, this message translates to:
  /// **'Armed'**
  String get aboutArmed;

  /// No description provided for @aboutBuildRecordInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid build record format'**
  String get aboutBuildRecordInvalid;

  /// No description provided for @aboutBuildRecordInvalidSize.
  ///
  /// In en, this message translates to:
  /// **'Invalid build record size'**
  String get aboutBuildRecordInvalidSize;

  /// No description provided for @aboutBuildRecordMissing.
  ///
  /// In en, this message translates to:
  /// **'Unknown (no build record)'**
  String get aboutBuildRecordMissing;

  /// No description provided for @aboutBuildRecordUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Build record unreadable'**
  String get aboutBuildRecordUnreadable;

  /// No description provided for @aboutBytesGiB.
  ///
  /// In en, this message translates to:
  /// **'{gib} GiB ({bytes} bytes)'**
  String aboutBytesGiB(String bytes, String gib);

  /// No description provided for @aboutDeployedConsistent.
  ///
  /// In en, this message translates to:
  /// **'All deployed SO files match the module SO'**
  String get aboutDeployedConsistent;

  /// No description provided for @aboutDeployedMismatch.
  ///
  /// In en, this message translates to:
  /// **'Mismatch: {packages}'**
  String aboutDeployedMismatch(String packages);

  /// No description provided for @aboutErrorAppEnvironment.
  ///
  /// In en, this message translates to:
  /// **'App / phone environment'**
  String get aboutErrorAppEnvironment;

  /// No description provided for @aboutErrorDevice.
  ///
  /// In en, this message translates to:
  /// **'Device {device}'**
  String aboutErrorDevice(String device);

  /// No description provided for @aboutErrorModule.
  ///
  /// In en, this message translates to:
  /// **'Module'**
  String get aboutErrorModule;

  /// No description provided for @aboutFieldAgentConnection.
  ///
  /// In en, this message translates to:
  /// **'Agent connection'**
  String get aboutFieldAgentConnection;

  /// No description provided for @aboutFieldAgentEnabled.
  ///
  /// In en, this message translates to:
  /// **'Agent on boot'**
  String get aboutFieldAgentEnabled;

  /// No description provided for @aboutFieldAgentRunning.
  ///
  /// In en, this message translates to:
  /// **'Agent running'**
  String get aboutFieldAgentRunning;

  /// No description provided for @aboutFieldApi3Features.
  ///
  /// In en, this message translates to:
  /// **'API 3 extended features'**
  String get aboutFieldApi3Features;

  /// No description provided for @aboutFieldAppVersion.
  ///
  /// In en, this message translates to:
  /// **'App version'**
  String get aboutFieldAppVersion;

  /// No description provided for @aboutFieldArmed.
  ///
  /// In en, this message translates to:
  /// **'Arm state'**
  String get aboutFieldArmed;

  /// No description provided for @aboutFieldBrandManufacturer.
  ///
  /// In en, this message translates to:
  /// **'Brand / manufacturer'**
  String get aboutFieldBrandManufacturer;

  /// No description provided for @aboutFieldBuildHost.
  ///
  /// In en, this message translates to:
  /// **'Build host'**
  String get aboutFieldBuildHost;

  /// No description provided for @aboutFieldBuildNumber.
  ///
  /// In en, this message translates to:
  /// **'Build number'**
  String get aboutFieldBuildNumber;

  /// No description provided for @aboutFieldBuildTime.
  ///
  /// In en, this message translates to:
  /// **'Build time (UTC)'**
  String get aboutFieldBuildTime;

  /// No description provided for @aboutFieldBuildType.
  ///
  /// In en, this message translates to:
  /// **'Build type'**
  String get aboutFieldBuildType;

  /// No description provided for @aboutFieldConfigDir.
  ///
  /// In en, this message translates to:
  /// **'Config directory'**
  String get aboutFieldConfigDir;

  /// No description provided for @aboutFieldCpuCores.
  ///
  /// In en, this message translates to:
  /// **'CPU cores (available to app)'**
  String get aboutFieldCpuCores;

  /// No description provided for @aboutFieldCurrentTarget.
  ///
  /// In en, this message translates to:
  /// **'Current target'**
  String get aboutFieldCurrentTarget;

  /// No description provided for @aboutFieldDartBuild.
  ///
  /// In en, this message translates to:
  /// **'Dart build version'**
  String get aboutFieldDartBuild;

  /// No description provided for @aboutFieldDeploymentConsistency.
  ///
  /// In en, this message translates to:
  /// **'Deployed SO consistency'**
  String get aboutFieldDeploymentConsistency;

  /// No description provided for @aboutFieldDynamicDeps.
  ///
  /// In en, this message translates to:
  /// **'Dynamic dependencies'**
  String get aboutFieldDynamicDeps;

  /// No description provided for @aboutFieldEglImplementation.
  ///
  /// In en, this message translates to:
  /// **'EGL implementation'**
  String get aboutFieldEglImplementation;

  /// No description provided for @aboutFieldExportChannel.
  ///
  /// In en, this message translates to:
  /// **'Export notification channel'**
  String get aboutFieldExportChannel;

  /// No description provided for @aboutFieldExportDir.
  ///
  /// In en, this message translates to:
  /// **'Export directory'**
  String get aboutFieldExportDir;

  /// No description provided for @aboutFieldExportStorageAvailable.
  ///
  /// In en, this message translates to:
  /// **'Export storage available'**
  String get aboutFieldExportStorageAvailable;

  /// No description provided for @aboutFieldExportStorageTotal.
  ///
  /// In en, this message translates to:
  /// **'Export storage total'**
  String get aboutFieldExportStorageTotal;

  /// No description provided for @aboutFieldFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get aboutFieldFileName;

  /// No description provided for @aboutFieldFlutterBuild.
  ///
  /// In en, this message translates to:
  /// **'Flutter build version'**
  String get aboutFieldFlutterBuild;

  /// No description provided for @aboutFieldGlobalNotifications.
  ///
  /// In en, this message translates to:
  /// **'Global notifications'**
  String get aboutFieldGlobalNotifications;

  /// No description provided for @aboutFieldGpuDriver.
  ///
  /// In en, this message translates to:
  /// **'GPU / OpenGL driver (system reporting)'**
  String get aboutFieldGpuDriver;

  /// No description provided for @aboutFieldGpuSource.
  ///
  /// In en, this message translates to:
  /// **'GPU information source'**
  String get aboutFieldGpuSource;

  /// No description provided for @aboutFieldHasDebugInfo.
  ///
  /// In en, this message translates to:
  /// **'Contains debug symbols'**
  String get aboutFieldHasDebugInfo;

  /// No description provided for @aboutFieldKernel.
  ///
  /// In en, this message translates to:
  /// **'Kernel'**
  String get aboutFieldKernel;

  /// No description provided for @aboutFieldLogDir.
  ///
  /// In en, this message translates to:
  /// **'Log directory'**
  String get aboutFieldLogDir;

  /// No description provided for @aboutFieldMemoryTotal.
  ///
  /// In en, this message translates to:
  /// **'Total memory'**
  String get aboutFieldMemoryTotal;

  /// No description provided for @aboutFieldModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get aboutFieldModel;

  /// No description provided for @aboutFieldModuleApi.
  ///
  /// In en, this message translates to:
  /// **'Module API'**
  String get aboutFieldModuleApi;

  /// No description provided for @aboutFieldModuleAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get aboutFieldModuleAuthor;

  /// No description provided for @aboutFieldModuleDir.
  ///
  /// In en, this message translates to:
  /// **'Module directory'**
  String get aboutFieldModuleDir;

  /// No description provided for @aboutFieldModuleName.
  ///
  /// In en, this message translates to:
  /// **'Module name'**
  String get aboutFieldModuleName;

  /// No description provided for @aboutFieldModuleVersion.
  ///
  /// In en, this message translates to:
  /// **'Module version'**
  String get aboutFieldModuleVersion;

  /// No description provided for @aboutFieldModuleVersionCode.
  ///
  /// In en, this message translates to:
  /// **'Module versionCode'**
  String get aboutFieldModuleVersionCode;

  /// No description provided for @aboutFieldName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get aboutFieldName;

  /// No description provided for @aboutFieldNotificationPermission.
  ///
  /// In en, this message translates to:
  /// **'Notification permission'**
  String get aboutFieldNotificationPermission;

  /// No description provided for @aboutFieldOverlayChannel.
  ///
  /// In en, this message translates to:
  /// **'Overlay notification channel'**
  String get aboutFieldOverlayChannel;

  /// No description provided for @aboutFieldOverlayError.
  ///
  /// In en, this message translates to:
  /// **'Overlay error'**
  String get aboutFieldOverlayError;

  /// No description provided for @aboutFieldOverlayGranted.
  ///
  /// In en, this message translates to:
  /// **'Overlay permission (system)'**
  String get aboutFieldOverlayGranted;

  /// No description provided for @aboutFieldOverlayRunning.
  ///
  /// In en, this message translates to:
  /// **'Overlay actually running'**
  String get aboutFieldOverlayRunning;

  /// No description provided for @aboutFieldPackageName.
  ///
  /// In en, this message translates to:
  /// **'Package name'**
  String get aboutFieldPackageName;

  /// No description provided for @aboutFieldPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get aboutFieldPath;

  /// No description provided for @aboutFieldPropTrigger.
  ///
  /// In en, this message translates to:
  /// **'Prop trigger support'**
  String get aboutFieldPropTrigger;

  /// No description provided for @aboutFieldProvenance.
  ///
  /// In en, this message translates to:
  /// **'Build provenance check'**
  String get aboutFieldProvenance;

  /// No description provided for @aboutFieldRenderdicCommit.
  ///
  /// In en, this message translates to:
  /// **'RenderDic commit'**
  String get aboutFieldRenderdicCommit;

  /// No description provided for @aboutFieldRenderdocVersion.
  ///
  /// In en, this message translates to:
  /// **'RenderDoc base version'**
  String get aboutFieldRenderdocVersion;

  /// No description provided for @aboutFieldRunMode.
  ///
  /// In en, this message translates to:
  /// **'Run mode'**
  String get aboutFieldRunMode;

  /// No description provided for @aboutFieldSecurityPatch.
  ///
  /// In en, this message translates to:
  /// **'Security patch'**
  String get aboutFieldSecurityPatch;

  /// No description provided for @aboutFieldSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get aboutFieldSize;

  /// No description provided for @aboutFieldSoBuildTime.
  ///
  /// In en, this message translates to:
  /// **'SO build time (UTC)'**
  String get aboutFieldSoBuildTime;

  /// No description provided for @aboutFieldSocManufacturer.
  ///
  /// In en, this message translates to:
  /// **'SoC manufacturer'**
  String get aboutFieldSocManufacturer;

  /// No description provided for @aboutFieldSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get aboutFieldSource;

  /// No description provided for @aboutFieldSourceCommit.
  ///
  /// In en, this message translates to:
  /// **'Source commit'**
  String get aboutFieldSourceCommit;

  /// No description provided for @aboutFieldSourceDirty.
  ///
  /// In en, this message translates to:
  /// **'Source modified at build time'**
  String get aboutFieldSourceDirty;

  /// No description provided for @aboutFieldSupportedAbis.
  ///
  /// In en, this message translates to:
  /// **'Supported ABIs'**
  String get aboutFieldSupportedAbis;

  /// No description provided for @aboutFieldSupportedApi.
  ///
  /// In en, this message translates to:
  /// **'App minimum API'**
  String get aboutFieldSupportedApi;

  /// No description provided for @aboutFieldSystemBuildNumber.
  ///
  /// In en, this message translates to:
  /// **'System build number'**
  String get aboutFieldSystemBuildNumber;

  /// No description provided for @aboutFieldUptime.
  ///
  /// In en, this message translates to:
  /// **'Uptime'**
  String get aboutFieldUptime;

  /// No description provided for @aboutFieldVulkanImplementation.
  ///
  /// In en, this message translates to:
  /// **'Vulkan implementation'**
  String get aboutFieldVulkanImplementation;

  /// No description provided for @aboutFieldVulkanSource.
  ///
  /// In en, this message translates to:
  /// **'Vulkan information source'**
  String get aboutFieldVulkanSource;

  /// No description provided for @aboutFieldVulkanVersion.
  ///
  /// In en, this message translates to:
  /// **'Vulkan version (system-declared)'**
  String get aboutFieldVulkanVersion;

  /// No description provided for @aboutGroupApplication.
  ///
  /// In en, this message translates to:
  /// **'Application'**
  String get aboutGroupApplication;

  /// No description provided for @aboutGroupBuildEnv.
  ///
  /// In en, this message translates to:
  /// **'SO build environment'**
  String get aboutGroupBuildEnv;

  /// No description provided for @aboutGroupDevice.
  ///
  /// In en, this message translates to:
  /// **'Phone environment'**
  String get aboutGroupDevice;

  /// No description provided for @aboutGroupGraphics.
  ///
  /// In en, this message translates to:
  /// **'Graphics and runtime status'**
  String get aboutGroupGraphics;

  /// No description provided for @aboutGroupModule.
  ///
  /// In en, this message translates to:
  /// **'Module'**
  String get aboutGroupModule;

  /// No description provided for @aboutGroupRenderDic.
  ///
  /// In en, this message translates to:
  /// **'RenderDic / SO'**
  String get aboutGroupRenderDic;

  /// No description provided for @aboutHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} hours'**
  String aboutHours(String hours);

  /// No description provided for @aboutListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get aboutListSeparator;

  /// No description provided for @aboutModuleInfoFormatInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid module about information format'**
  String get aboutModuleInfoFormatInvalid;

  /// No description provided for @aboutModuleUpgradeRequired.
  ///
  /// In en, this message translates to:
  /// **'Module upgrade required'**
  String get aboutModuleUpgradeRequired;

  /// No description provided for @aboutNeverCollected.
  ///
  /// In en, this message translates to:
  /// **'Not collected yet'**
  String get aboutNeverCollected;

  /// No description provided for @aboutNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get aboutNo;

  /// No description provided for @aboutNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get aboutNone;

  /// No description provided for @aboutNotArmed.
  ///
  /// In en, this message translates to:
  /// **'Not armed'**
  String get aboutNotArmed;

  /// No description provided for @aboutNotDeployed.
  ///
  /// In en, this message translates to:
  /// **'Not deployed'**
  String get aboutNotDeployed;

  /// No description provided for @aboutPageCollecting.
  ///
  /// In en, this message translates to:
  /// **'Collecting module information; basic information is already available.'**
  String get aboutPageCollecting;

  /// No description provided for @aboutPageCopied.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic summary copied'**
  String get aboutPageCopied;

  /// No description provided for @aboutPageCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy diagnostic summary'**
  String get aboutPageCopy;

  /// No description provided for @aboutPageDiagnosticsDesc.
  ///
  /// In en, this message translates to:
  /// **'Copy the current information snapshot, or export a complete diagnostic package with configuration and logs.'**
  String get aboutPageDiagnosticsDesc;

  /// No description provided for @aboutPageDiagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get aboutPageDiagnosticsTitle;

  /// No description provided for @aboutPageDiagnosticsWritten.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic package written: {path}'**
  String aboutPageDiagnosticsWritten(String path);

  /// No description provided for @aboutPageExport.
  ///
  /// In en, this message translates to:
  /// **'Export diagnostic package'**
  String get aboutPageExport;

  /// No description provided for @aboutPageExportDestination.
  ///
  /// In en, this message translates to:
  /// **'The diagnostic package is saved to Download/rdoc_diag_*.txt.'**
  String get aboutPageExportDestination;

  /// No description provided for @aboutPageExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String aboutPageExportFailed(String error);

  /// No description provided for @aboutPageExportNeedsModule.
  ///
  /// In en, this message translates to:
  /// **'A complete diagnostic export needs a reachable API 3 module.'**
  String get aboutPageExportNeedsModule;

  /// No description provided for @aboutPageExporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get aboutPageExporting;

  /// No description provided for @aboutPageGroupBuildDetails.
  ///
  /// In en, this message translates to:
  /// **'Detailed build parameters'**
  String get aboutPageGroupBuildDetails;

  /// No description provided for @aboutPageLicenseNote.
  ///
  /// In en, this message translates to:
  /// **'RenderDic is based on RenderDoc (MIT license). Thanks to Baldur Karlsson and all contributors.'**
  String get aboutPageLicenseNote;

  /// No description provided for @aboutPageLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open source licenses (offline)'**
  String get aboutPageLicenses;

  /// No description provided for @aboutPageLicensesFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read licenses: {error}'**
  String aboutPageLicensesFailed(String error);

  /// No description provided for @aboutPageNotUpdated.
  ///
  /// In en, this message translates to:
  /// **'Device information has not been updated yet'**
  String get aboutPageNotUpdated;

  /// No description provided for @aboutPageOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open project URL: {error}'**
  String aboutPageOpenFailed(String error);

  /// No description provided for @aboutPageParasiteProject.
  ///
  /// In en, this message translates to:
  /// **'Parasite project'**
  String get aboutPageParasiteProject;

  /// No description provided for @aboutPageProjectLicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Project and licenses'**
  String get aboutPageProjectLicensesTitle;

  /// No description provided for @aboutPageRefreshTooltip.
  ///
  /// In en, this message translates to:
  /// **'Refresh info'**
  String get aboutPageRefreshTooltip;

  /// No description provided for @aboutPageRenderdicProject.
  ///
  /// In en, this message translates to:
  /// **'RenderDic project'**
  String get aboutPageRenderdicProject;

  /// No description provided for @aboutPageRenderdocWebsite.
  ///
  /// In en, this message translates to:
  /// **'RenderDoc website'**
  String get aboutPageRenderdocWebsite;

  /// No description provided for @aboutPageSectionAppModule.
  ///
  /// In en, this message translates to:
  /// **'App and module'**
  String get aboutPageSectionAppModule;

  /// No description provided for @aboutPageSectionAppModuleDesc.
  ///
  /// In en, this message translates to:
  /// **'Versions, build, and capture layer information'**
  String get aboutPageSectionAppModuleDesc;

  /// No description provided for @aboutPageSectionDevice.
  ///
  /// In en, this message translates to:
  /// **'Device and runtime environment'**
  String get aboutPageSectionDevice;

  /// No description provided for @aboutPageSectionDeviceDesc.
  ///
  /// In en, this message translates to:
  /// **'Hardware, graphics drivers, and permission state'**
  String get aboutPageSectionDeviceDesc;

  /// No description provided for @aboutPageSupportDesc.
  ///
  /// In en, this message translates to:
  /// **'Troubleshooting, project source, and license information'**
  String get aboutPageSupportDesc;

  /// No description provided for @aboutPageSupportTitle.
  ///
  /// In en, this message translates to:
  /// **'Support and open source'**
  String get aboutPageSupportTitle;

  /// No description provided for @aboutPageTagline.
  ///
  /// In en, this message translates to:
  /// **'Capture, preview, and export RenderDoc frames on Android.'**
  String get aboutPageTagline;

  /// No description provided for @aboutPageTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutPageTitle;

  /// No description provided for @aboutPageUpdatedAt.
  ///
  /// In en, this message translates to:
  /// **'Information updated {time}'**
  String aboutPageUpdatedAt(String time);

  /// No description provided for @aboutPageUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating; the current content is still available.'**
  String get aboutPageUpdating;

  /// No description provided for @aboutPageVersionBuild.
  ///
  /// In en, this message translates to:
  /// **'Version {version} · Build {build}'**
  String aboutPageVersionBuild(String build, String version);

  /// No description provided for @aboutProvenanceMatchedRecord.
  ///
  /// In en, this message translates to:
  /// **'Build record matched to the current SO hash'**
  String get aboutProvenanceMatchedRecord;

  /// No description provided for @aboutProvenanceMismatch.
  ///
  /// In en, this message translates to:
  /// **'Mismatch (record does not belong to the current SO)'**
  String get aboutProvenanceMismatch;

  /// No description provided for @aboutProvenanceUnverifiable.
  ///
  /// In en, this message translates to:
  /// **'Unverifiable (SO hash unavailable)'**
  String get aboutProvenanceUnverifiable;

  /// No description provided for @aboutProvenanceVerified.
  ///
  /// In en, this message translates to:
  /// **'Matched SHA-256'**
  String get aboutProvenanceVerified;

  /// No description provided for @aboutSizeMiB.
  ///
  /// In en, this message translates to:
  /// **'{mib} MiB ({bytes} bytes)'**
  String aboutSizeMiB(String bytes, String mib);

  /// No description provided for @aboutSummaryCollected.
  ///
  /// In en, this message translates to:
  /// **'Collected: {time}'**
  String aboutSummaryCollected(String time);

  /// No description provided for @aboutSummaryErrorsSection.
  ///
  /// In en, this message translates to:
  /// **'Collection errors'**
  String get aboutSummaryErrorsSection;

  /// No description provided for @aboutSummaryRow.
  ///
  /// In en, this message translates to:
  /// **'{label}: {value}'**
  String aboutSummaryRow(String label, String value);

  /// No description provided for @aboutSummaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Parasite diagnostic summary'**
  String get aboutSummaryTitle;

  /// No description provided for @aboutSupported.
  ///
  /// In en, this message translates to:
  /// **'Supported'**
  String get aboutSupported;

  /// No description provided for @aboutUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get aboutUnavailable;

  /// No description provided for @aboutUnknownAgentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unknown (agent unavailable)'**
  String get aboutUnknownAgentUnavailable;

  /// No description provided for @aboutUnknownDeployedHash.
  ///
  /// In en, this message translates to:
  /// **'Unknown (deployment hash unavailable)'**
  String get aboutUnknownDeployedHash;

  /// No description provided for @aboutUnknownNotProvided.
  ///
  /// In en, this message translates to:
  /// **'Unknown (not provided)'**
  String get aboutUnknownNotProvided;

  /// No description provided for @aboutUnknownUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unknown (unavailable)'**
  String get aboutUnknownUnavailable;

  /// No description provided for @aboutYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get aboutYes;

  /// No description provided for @capturesCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get capturesCancel;

  /// No description provided for @capturesCancelExport.
  ///
  /// In en, this message translates to:
  /// **'Cancel export'**
  String get capturesCancelExport;

  /// No description provided for @capturesCopyDirectoryPath.
  ///
  /// In en, this message translates to:
  /// **'Copy folder path'**
  String get capturesCopyDirectoryPath;

  /// No description provided for @capturesCountUnit.
  ///
  /// In en, this message translates to:
  /// **'captures'**
  String get capturesCountUnit;

  /// No description provided for @capturesDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get capturesDelete;

  /// No description provided for @capturesDeleteAll.
  ///
  /// In en, this message translates to:
  /// **'Delete all'**
  String get capturesDeleteAll;

  /// No description provided for @capturesDeleteAllBody.
  ///
  /// In en, this message translates to:
  /// **'All .rdc files in the target app folder and the collection folder will be deleted. This cannot be undone.'**
  String get capturesDeleteAllBody;

  /// No description provided for @capturesDeleteAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete all captures?'**
  String get capturesDeleteAllTitle;

  /// No description provided for @capturesDeleteOneBody.
  ///
  /// In en, this message translates to:
  /// **'“{name}” will be deleted. This cannot be undone.'**
  String capturesDeleteOneBody(String name);

  /// No description provided for @capturesDeleteOneTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this capture?'**
  String get capturesDeleteOneTitle;

  /// No description provided for @capturesDeleteRecordTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete record {name}'**
  String capturesDeleteRecordTooltip(String name);

  /// No description provided for @capturesDeleteSelectedBody.
  ///
  /// In en, this message translates to:
  /// **'The selected .rdc files will be deleted. This cannot be undone.'**
  String get capturesDeleteSelectedBody;

  /// No description provided for @capturesDeleteSelectedTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete selected captures ({count})?'**
  String capturesDeleteSelectedTitle(String count);

  /// No description provided for @capturesDeleteTooltip.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}'**
  String capturesDeleteTooltip(String name);

  /// No description provided for @capturesDeletedCount.
  ///
  /// In en, this message translates to:
  /// **'Deleted: {count}'**
  String capturesDeletedCount(String count);

  /// No description provided for @capturesDeletedWithFailures.
  ///
  /// In en, this message translates to:
  /// **'Deleted {count}, failed: {names}'**
  String capturesDeletedWithFailures(String count, String names);

  /// No description provided for @capturesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No captures yet'**
  String get capturesEmpty;

  /// No description provided for @capturesEnlargePreview.
  ///
  /// In en, this message translates to:
  /// **'Enlarge preview: {name}'**
  String capturesEnlargePreview(String name);

  /// No description provided for @capturesExportCancelledForName.
  ///
  /// In en, this message translates to:
  /// **'{name} (save cancelled)'**
  String capturesExportCancelledForName(String name);

  /// No description provided for @capturesExportListSeparator.
  ///
  /// In en, this message translates to:
  /// **'; '**
  String get capturesExportListSeparator;

  /// No description provided for @capturesExportNoneSubmitted.
  ///
  /// In en, this message translates to:
  /// **'No export jobs were submitted'**
  String get capturesExportNoneSubmitted;

  /// No description provided for @capturesExportQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued export jobs: {count}'**
  String capturesExportQueued(String count);

  /// No description provided for @capturesExportRecordDeleted.
  ///
  /// In en, this message translates to:
  /// **'Record deleted (the exported file remains)'**
  String get capturesExportRecordDeleted;

  /// No description provided for @capturesExportStarted.
  ///
  /// In en, this message translates to:
  /// **'Export job started'**
  String get capturesExportStarted;

  /// No description provided for @capturesExportToDownload.
  ///
  /// In en, this message translates to:
  /// **'Export to Download'**
  String get capturesExportToDownload;

  /// No description provided for @capturesFileManagerOpened.
  ///
  /// In en, this message translates to:
  /// **'File manager opened'**
  String get capturesFileManagerOpened;

  /// No description provided for @capturesJobStateCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get capturesJobStateCancelled;

  /// No description provided for @capturesJobStateCopying.
  ///
  /// In en, this message translates to:
  /// **'Reading capture'**
  String get capturesJobStateCopying;

  /// No description provided for @capturesJobStateDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get capturesJobStateDone;

  /// No description provided for @capturesJobStateError.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get capturesJobStateError;

  /// No description provided for @capturesJobStatePublishing.
  ///
  /// In en, this message translates to:
  /// **'Writing to Download'**
  String get capturesJobStatePublishing;

  /// No description provided for @capturesJobStateQueued.
  ///
  /// In en, this message translates to:
  /// **'Preparing export'**
  String get capturesJobStateQueued;

  /// No description provided for @capturesMoreActionsTooltip.
  ///
  /// In en, this message translates to:
  /// **'More actions for {name}'**
  String capturesMoreActionsTooltip(String name);

  /// No description provided for @capturesNameListSeparator.
  ///
  /// In en, this message translates to:
  /// **', '**
  String get capturesNameListSeparator;

  /// No description provided for @capturesNoSearchResults.
  ///
  /// In en, this message translates to:
  /// **'No captures match “{query}”'**
  String capturesNoSearchResults(String query);

  /// No description provided for @capturesNotificationsOffBanner.
  ///
  /// In en, this message translates to:
  /// **'Export notifications are off · Open settings (jobs still run)'**
  String get capturesNotificationsOffBanner;

  /// No description provided for @capturesOpDeleteAll.
  ///
  /// In en, this message translates to:
  /// **'Delete all captures'**
  String get capturesOpDeleteAll;

  /// No description provided for @capturesOpDeleteItems.
  ///
  /// In en, this message translates to:
  /// **'Delete captures: {count}'**
  String capturesOpDeleteItems(String count);

  /// No description provided for @capturesOpDeleteRecord.
  ///
  /// In en, this message translates to:
  /// **'Delete export record {name}'**
  String capturesOpDeleteRecord(String name);

  /// No description provided for @capturesOpExportFile.
  ///
  /// In en, this message translates to:
  /// **'Export {name}'**
  String capturesOpExportFile(String name);

  /// No description provided for @capturesOpExportItems.
  ///
  /// In en, this message translates to:
  /// **'Export captures: {count}'**
  String capturesOpExportItems(String count);

  /// No description provided for @capturesOpOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open the folder containing {name}'**
  String capturesOpOpenFolder(String name);

  /// No description provided for @capturesOpShareFile.
  ///
  /// In en, this message translates to:
  /// **'Share {name}'**
  String capturesOpShareFile(String name);

  /// No description provided for @capturesOpShareItems.
  ///
  /// In en, this message translates to:
  /// **'Share captures: {count}'**
  String capturesOpShareItems(String count);

  /// No description provided for @capturesOpenDirectoryFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the folder'**
  String get capturesOpenDirectoryFailed;

  /// No description provided for @capturesOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open containing folder'**
  String get capturesOpenFolder;

  /// No description provided for @capturesRetryExport.
  ///
  /// In en, this message translates to:
  /// **'Retry export'**
  String get capturesRetryExport;

  /// No description provided for @capturesRetryFileMissing.
  ///
  /// In en, this message translates to:
  /// **'The original file was replaced or deleted; select the file again'**
  String get capturesRetryFileMissing;

  /// No description provided for @capturesRetryNoMatch.
  ///
  /// In en, this message translates to:
  /// **'This history entry cannot be matched uniquely; select the file again in the captures list'**
  String get capturesRetryNoMatch;

  /// No description provided for @capturesSaveCancelled.
  ///
  /// In en, this message translates to:
  /// **'Save cancelled'**
  String get capturesSaveCancelled;

  /// No description provided for @capturesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, app, or package'**
  String get capturesSearchHint;

  /// No description provided for @capturesShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get capturesShare;

  /// No description provided for @capturesShareRdc.
  ///
  /// In en, this message translates to:
  /// **'Share RDC'**
  String get capturesShareRdc;

  /// No description provided for @capturesShareStarted.
  ///
  /// In en, this message translates to:
  /// **'System share sheet opened'**
  String get capturesShareStarted;

  /// No description provided for @capturesSourceLine.
  ///
  /// In en, this message translates to:
  /// **'Source: {source} · {origin}\n{file}'**
  String capturesSourceLine(String file, String origin, String source);

  /// No description provided for @capturesSyncDone.
  ///
  /// In en, this message translates to:
  /// **'Background sync finished'**
  String get capturesSyncDone;

  /// No description provided for @capturesSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Background sync failed; the capture list is unchanged, refresh to retry'**
  String get capturesSyncFailed;

  /// No description provided for @capturesSyncFailedShort.
  ///
  /// In en, this message translates to:
  /// **'Background sync failed; refresh to retry'**
  String get capturesSyncFailedShort;

  /// No description provided for @capturesSyncFailedWithError.
  ///
  /// In en, this message translates to:
  /// **'Background sync failed: {error}'**
  String capturesSyncFailedWithError(String error);

  /// No description provided for @capturesSyncNotSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Background sync was not submitted; the capture list is unchanged'**
  String get capturesSyncNotSubmitted;

  /// No description provided for @capturesSyncPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing background sync…'**
  String get capturesSyncPreparing;

  /// No description provided for @capturesSyncProgressUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Sync progress is temporarily unavailable; the capture list is unchanged'**
  String get capturesSyncProgressUnavailable;

  /// No description provided for @capturesSyncQueued.
  ///
  /// In en, this message translates to:
  /// **'Background sync queued; the capture list is still usable'**
  String get capturesSyncQueued;

  /// No description provided for @capturesSyncResultUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Sync result is temporarily unavailable; the capture list is unchanged, refresh to check'**
  String get capturesSyncResultUnavailable;

  /// No description provided for @capturesSyncRunning.
  ///
  /// In en, this message translates to:
  /// **'Syncing in background'**
  String get capturesSyncRunning;

  /// No description provided for @capturesSyncRunningProgress.
  ///
  /// In en, this message translates to:
  /// **'Syncing in background · {count} processed'**
  String capturesSyncRunningProgress(String count);

  /// No description provided for @capturesSyncStillRunning.
  ///
  /// In en, this message translates to:
  /// **'Background sync is still running; refresh to check, the capture list is unchanged'**
  String get capturesSyncStillRunning;

  /// No description provided for @capturesSyncStillRunningShort.
  ///
  /// In en, this message translates to:
  /// **'Background sync is still running; the capture list is unchanged'**
  String get capturesSyncStillRunningShort;

  /// No description provided for @capturesUnknownSource.
  ///
  /// In en, this message translates to:
  /// **'Unknown source'**
  String get capturesUnknownSource;

  /// No description provided for @logAutoScroll.
  ///
  /// In en, this message translates to:
  /// **'Auto-scroll to end'**
  String get logAutoScroll;

  /// No description provided for @logClearLog.
  ///
  /// In en, this message translates to:
  /// **'Clear log'**
  String get logClearLog;

  /// No description provided for @logClearOutput.
  ///
  /// In en, this message translates to:
  /// **'Clear output'**
  String get logClearOutput;

  /// No description provided for @logLastResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Latest operation result'**
  String get logLastResultTitle;

  /// No description provided for @logLayerLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Layer log'**
  String get logLayerLogTitle;

  /// No description provided for @logLineCount.
  ///
  /// In en, this message translates to:
  /// **'Lines: {count}'**
  String logLineCount(String count);

  /// No description provided for @logNoResult.
  ///
  /// In en, this message translates to:
  /// **'No operation results yet'**
  String get logNoResult;

  /// No description provided for @logOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Log folder'**
  String get logOpenFolder;

  /// No description provided for @logReadingHint.
  ///
  /// In en, this message translates to:
  /// **'Reading the layer log (logcat tag renderdoc, root required)…'**
  String get logReadingHint;

  /// No description provided for @logSectionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Operation results and layer logs'**
  String get logSectionSubtitle;

  /// No description provided for @logSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Logs & output'**
  String get logSectionTitle;

  /// No description provided for @logStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get logStart;

  /// No description provided for @logStartHint.
  ///
  /// In en, this message translates to:
  /// **'Tap “Start” to read the layer log (logcat tag renderdoc, root required)'**
  String get logStartHint;

  /// No description provided for @logStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get logStop;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsAboutDescription.
  ///
  /// In en, this message translates to:
  /// **'App and module info, diagnostics'**
  String get settingsAboutDescription;

  /// No description provided for @settingsAgent.
  ///
  /// In en, this message translates to:
  /// **'Start root agent on boot'**
  String get settingsAgent;

  /// No description provided for @settingsAgentDescription.
  ///
  /// In en, this message translates to:
  /// **'Starts automatically on later boots; turning this off does not stop the running agent'**
  String get settingsAgentDescription;

  /// No description provided for @settingsFrida.
  ///
  /// In en, this message translates to:
  /// **'Deploy Frida on attach'**
  String get settingsFrida;

  /// No description provided for @settingsFridaDescription.
  ///
  /// In en, this message translates to:
  /// **'Also deploys the anti-detection Frida gadget with the capture layer; file names and port re-roll on every attach (read the live port from the status card)'**
  String get settingsFridaDescription;

  /// No description provided for @settingsFridaMissingPayload.
  ///
  /// In en, this message translates to:
  /// **'Frida payload not packaged in this module build (run scripts/fetch_frida_gadget.py and repack)'**
  String get settingsFridaMissingPayload;

  /// No description provided for @settingsFridaPortRoll.
  ///
  /// In en, this message translates to:
  /// **'Random Frida port on each attach'**
  String get settingsFridaPortRoll;

  /// No description provided for @settingsFridaPortRollDescription.
  ///
  /// In en, this message translates to:
  /// **'Picks a port in 27000-27999 on every attach; off pins 27042'**
  String get settingsFridaPortRollDescription;

  /// No description provided for @settingsFridaSection.
  ///
  /// In en, this message translates to:
  /// **'Frida'**
  String get settingsFridaSection;

  /// No description provided for @settingsAppInfoSection.
  ///
  /// In en, this message translates to:
  /// **'App info'**
  String get settingsAppInfoSection;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsAttachBehavior.
  ///
  /// In en, this message translates to:
  /// **'Attach behavior'**
  String get settingsAttachBehavior;

  /// No description provided for @settingsBackgroundNotifications.
  ///
  /// In en, this message translates to:
  /// **'Background & notifications'**
  String get settingsBackgroundNotifications;

  /// No description provided for @settingsByteUnit.
  ///
  /// In en, this message translates to:
  /// **'bytes'**
  String get settingsByteUnit;

  /// No description provided for @settingsCaptureFrames.
  ///
  /// In en, this message translates to:
  /// **'Consecutive capture frames'**
  String get settingsCaptureFrames;

  /// No description provided for @settingsCaptureFramesDescription.
  ///
  /// In en, this message translates to:
  /// **'Frames captured consecutively after a capture request. Default: 1'**
  String get settingsCaptureFramesDescription;

  /// No description provided for @settingsCaptureFramesValue.
  ///
  /// In en, this message translates to:
  /// **'Frames: {count}'**
  String settingsCaptureFramesValue(String count);

  /// No description provided for @settingsCaptureNotification.
  ///
  /// In en, this message translates to:
  /// **'Capture completed notification'**
  String get settingsCaptureNotification;

  /// No description provided for @settingsCaptureNotificationOff.
  ///
  /// In en, this message translates to:
  /// **'Off · Tap to open system notification settings'**
  String get settingsCaptureNotificationOff;

  /// No description provided for @settingsCaptureNotificationOn.
  ///
  /// In en, this message translates to:
  /// **'One notification per RDC, with file name and thumbnail'**
  String get settingsCaptureNotificationOn;

  /// No description provided for @settingsCaptureSection.
  ///
  /// In en, this message translates to:
  /// **'Capture'**
  String get settingsCaptureSection;

  /// No description provided for @settingsDayUnit.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get settingsDayUnit;

  /// No description provided for @settingsDecreaseCaptureFrames.
  ///
  /// In en, this message translates to:
  /// **'Decrease consecutive capture frames'**
  String get settingsDecreaseCaptureFrames;

  /// No description provided for @settingsDeployedTo.
  ///
  /// In en, this message translates to:
  /// **'Actually deployed · {target}'**
  String settingsDeployedTo(String target);

  /// No description provided for @settingsDeploymentInfo.
  ///
  /// In en, this message translates to:
  /// **'Current deployment'**
  String get settingsDeploymentInfo;

  /// No description provided for @settingsEffectiveTriggerMode.
  ///
  /// In en, this message translates to:
  /// **'Effective trigger method'**
  String get settingsEffectiveTriggerMode;

  /// No description provided for @settingsEffectiveTriggerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{mode} · property capture unavailable; the bundled extension is required'**
  String settingsEffectiveTriggerUnavailable(String mode);

  /// No description provided for @settingsEntryValidationPassed.
  ///
  /// In en, this message translates to:
  /// **'Entry validation passed; protocol awaits handshake verification'**
  String get settingsEntryValidationPassed;

  /// No description provided for @settingsForceDebuggable.
  ///
  /// In en, this message translates to:
  /// **'Set debug property'**
  String get settingsForceDebuggable;

  /// No description provided for @settingsForceDebuggableDescription.
  ///
  /// In en, this message translates to:
  /// **'Sets ro.force.debuggable=1 on attach; when off, the property is left untouched'**
  String get settingsForceDebuggableDescription;

  /// No description provided for @settingsIncreaseCaptureFrames.
  ///
  /// In en, this message translates to:
  /// **'Increase consecutive capture frames'**
  String get settingsIncreaseCaptureFrames;

  /// No description provided for @settingsLayerLogCleanup.
  ///
  /// In en, this message translates to:
  /// **'Layer log cleanup'**
  String get settingsLayerLogCleanup;

  /// No description provided for @settingsLayerLogCleanupDescription.
  ///
  /// In en, this message translates to:
  /// **'Layer session logs older than the retention are cleaned up on detach and on boot; 0 = never clean up, and each game folder always keeps the newest log'**
  String get settingsLayerLogCleanupDescription;

  /// No description provided for @settingsLayerLogKeep.
  ///
  /// In en, this message translates to:
  /// **'Layer log retention (days)'**
  String get settingsLayerLogKeep;

  /// No description provided for @settingsLayerScanFailed.
  ///
  /// In en, this message translates to:
  /// **'Scan failed; try again: {error}'**
  String settingsLayerScanFailed(String error);

  /// No description provided for @settingsLayerSection.
  ///
  /// In en, this message translates to:
  /// **'Capture layer management'**
  String get settingsLayerSection;

  /// No description provided for @settingsLayerSource.
  ///
  /// In en, this message translates to:
  /// **'Capture layer source'**
  String get settingsLayerSource;

  /// No description provided for @settingsLayerSourceBundled.
  ///
  /// In en, this message translates to:
  /// **'Bundled · fork, shipped with the app'**
  String get settingsLayerSourceBundled;

  /// No description provided for @settingsLayerSourceExtended.
  ///
  /// In en, this message translates to:
  /// **'External extended · RenderDocCmd'**
  String get settingsLayerSourceExtended;

  /// No description provided for @settingsLayerSourceLocked.
  ///
  /// In en, this message translates to:
  /// **'Source is locked'**
  String get settingsLayerSourceLocked;

  /// No description provided for @settingsLayerSourceLockedDescription.
  ///
  /// In en, this message translates to:
  /// **'Detach all targets and disconnect first'**
  String get settingsLayerSourceLockedDescription;

  /// No description provided for @settingsModuleStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Module state unavailable: confirm root and the module on the “Control” page first'**
  String get settingsModuleStateUnavailable;

  /// No description provided for @settingsNoUsableSo.
  ///
  /// In en, this message translates to:
  /// **'No usable SO found'**
  String get settingsNoUsableSo;

  /// No description provided for @settingsNotSelected.
  ///
  /// In en, this message translates to:
  /// **'Not selected'**
  String get settingsNotSelected;

  /// No description provided for @settingsNotSupportedSocket.
  ///
  /// In en, this message translates to:
  /// **'Not supported (uses socket)'**
  String get settingsNotSupportedSocket;

  /// No description provided for @settingsOpAgent.
  ///
  /// In en, this message translates to:
  /// **'Boot agent = {value}'**
  String settingsOpAgent(String value);

  /// No description provided for @settingsOpSaveCompatibility.
  ///
  /// In en, this message translates to:
  /// **'Save compatibility settings'**
  String get settingsOpSaveCompatibility;

  /// No description provided for @settingsOpSwitchLayerSource.
  ///
  /// In en, this message translates to:
  /// **'Switch capture layer source'**
  String get settingsOpSwitchLayerSource;

  /// No description provided for @settingsOpTriggerMode.
  ///
  /// In en, this message translates to:
  /// **'Trigger method = {value}'**
  String settingsOpTriggerMode(String value);

  /// No description provided for @settingsOverlayDefault.
  ///
  /// In en, this message translates to:
  /// **'Default (shown)'**
  String get settingsOverlayDefault;

  /// No description provided for @settingsOverlayForceShow.
  ///
  /// In en, this message translates to:
  /// **'Always show'**
  String get settingsOverlayForceShow;

  /// No description provided for @settingsOverlayHidden.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get settingsOverlayHidden;

  /// No description provided for @settingsOverlayText.
  ///
  /// In en, this message translates to:
  /// **'In-layer text'**
  String get settingsOverlayText;

  /// No description provided for @settingsOverlayUnavailable.
  ///
  /// In en, this message translates to:
  /// **'In-layer text switch unavailable'**
  String get settingsOverlayUnavailable;

  /// No description provided for @settingsOverlayUnavailableDescription.
  ///
  /// In en, this message translates to:
  /// **'The current capture layer needs the bundled extension; the existing setting was kept'**
  String get settingsOverlayUnavailableDescription;

  /// No description provided for @settingsPropTriggerSupport.
  ///
  /// In en, this message translates to:
  /// **'Property trigger support'**
  String get settingsPropTriggerSupport;

  /// No description provided for @settingsRenderDocSection.
  ///
  /// In en, this message translates to:
  /// **'RenderDoc'**
  String get settingsRenderDocSection;

  /// No description provided for @settingsRescanExternal.
  ///
  /// In en, this message translates to:
  /// **'Rescan external source'**
  String get settingsRescanExternal;

  /// No description provided for @settingsRescanExternalDescription.
  ///
  /// In en, this message translates to:
  /// **'Re-resolved before every injection; an old copy is never used instead. Protocol 9 is verified on connect.'**
  String get settingsRescanExternalDescription;

  /// No description provided for @settingsRescanHint.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get settingsRescanHint;

  /// No description provided for @settingsScanRenderDocCmd.
  ///
  /// In en, this message translates to:
  /// **'Scan RenderDocCmd'**
  String get settingsScanRenderDocCmd;

  /// No description provided for @settingsScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning…'**
  String get settingsScanning;

  /// No description provided for @settingsSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get settingsSelect;

  /// No description provided for @settingsSelectedRenderDocCmd.
  ///
  /// In en, this message translates to:
  /// **'Selected RenderDocCmd'**
  String get settingsSelectedRenderDocCmd;

  /// No description provided for @settingsSelectedSo.
  ///
  /// In en, this message translates to:
  /// **'Selected SO'**
  String get settingsSelectedSo;

  /// No description provided for @settingsSettingsGate.
  ///
  /// In en, this message translates to:
  /// **'Write GPU debug settings'**
  String get settingsSettingsGate;

  /// No description provided for @settingsSettingsGateDescription.
  ///
  /// In en, this message translates to:
  /// **'Writes gpu_debug_* settings on attach; when off, nothing is written on attach'**
  String get settingsSettingsGateDescription;

  /// No description provided for @settingsSupported.
  ///
  /// In en, this message translates to:
  /// **'Supported'**
  String get settingsSupported;

  /// No description provided for @settingsSystemNotificationSettings.
  ///
  /// In en, this message translates to:
  /// **'System notification settings'**
  String get settingsSystemNotificationSettings;

  /// No description provided for @settingsSystemNotificationSettingsDescription.
  ///
  /// In en, this message translates to:
  /// **'Manage notification permission and channels'**
  String get settingsSystemNotificationSettingsDescription;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme mode'**
  String get settingsThemeMode;

  /// No description provided for @settingsThemeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the theme. Please try again.'**
  String get settingsThemeSaveFailed;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get settingsThemeSystem;

  /// No description provided for @settingsTriggerAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto (prefer socket, fall back to property)'**
  String get settingsTriggerAuto;

  /// No description provided for @settingsTriggerMode.
  ///
  /// In en, this message translates to:
  /// **'Trigger method'**
  String get settingsTriggerMode;

  /// No description provided for @settingsTriggerProp.
  ///
  /// In en, this message translates to:
  /// **'Property (debug.rdoc.capturenow)'**
  String get settingsTriggerProp;

  /// No description provided for @settingsTriggerSocket.
  ///
  /// In en, this message translates to:
  /// **'socket (rdoc-trigger in the module)'**
  String get settingsTriggerSocket;

  /// No description provided for @settingsTriggerWait.
  ///
  /// In en, this message translates to:
  /// **'Write wait timeout'**
  String get settingsTriggerWait;

  /// No description provided for @appActionsSection.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get appActionsSection;

  /// No description provided for @appCaptureFileMissing.
  ///
  /// In en, this message translates to:
  /// **'That frame has been deleted or cannot be read right now'**
  String get appCaptureFileMissing;

  /// No description provided for @appChooseApp.
  ///
  /// In en, this message translates to:
  /// **'Choose app'**
  String get appChooseApp;

  /// No description provided for @appClosePreview.
  ///
  /// In en, this message translates to:
  /// **'Close preview'**
  String get appClosePreview;

  /// No description provided for @appDefaultShown.
  ///
  /// In en, this message translates to:
  /// **'Default (shown)'**
  String get appDefaultShown;

  /// No description provided for @appDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get appDelete;

  /// No description provided for @appDetailControlPort.
  ///
  /// In en, this message translates to:
  /// **'Target control port'**
  String get appDetailControlPort;

  /// No description provided for @appDetailInstallFs.
  ///
  /// In en, this message translates to:
  /// **'Install filesystem'**
  String get appDetailInstallFs;

  /// No description provided for @appDetailInstaller.
  ///
  /// In en, this message translates to:
  /// **'Installer'**
  String get appDetailInstaller;

  /// No description provided for @appDetailLayerFile.
  ///
  /// In en, this message translates to:
  /// **'Layer file'**
  String get appDetailLayerFile;

  /// No description provided for @appDetailLayerSha.
  ///
  /// In en, this message translates to:
  /// **'Layer SHA256'**
  String get appDetailLayerSha;

  /// No description provided for @appDetailPairip.
  ///
  /// In en, this message translates to:
  /// **'PairIP check'**
  String get appDetailPairip;

  /// No description provided for @appDetailPropTrigger.
  ///
  /// In en, this message translates to:
  /// **'Property trigger'**
  String get appDetailPropTrigger;

  /// No description provided for @appDetailTargetLibDir.
  ///
  /// In en, this message translates to:
  /// **'Target lib directory'**
  String get appDetailTargetLibDir;

  /// No description provided for @appDisarmBeforeSwitch.
  ///
  /// In en, this message translates to:
  /// **'Disarm before switching targets'**
  String get appDisarmBeforeSwitch;

  /// No description provided for @appExitSelection.
  ///
  /// In en, this message translates to:
  /// **'Exit selection'**
  String get appExitSelection;

  /// No description provided for @appExportToDownload.
  ///
  /// In en, this message translates to:
  /// **'Export to Download'**
  String get appExportToDownload;

  /// No description provided for @appLastValidStatus.
  ///
  /// In en, this message translates to:
  /// **'Last valid status: {time}'**
  String appLastValidStatus(String time);

  /// No description provided for @appLaunchApp.
  ///
  /// In en, this message translates to:
  /// **'Launch app'**
  String get appLaunchApp;

  /// No description provided for @appLaunchConfigSection.
  ///
  /// In en, this message translates to:
  /// **'Launch configuration'**
  String get appLaunchConfigSection;

  /// No description provided for @appLoadAppsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the app list: {error}'**
  String appLoadAppsFailed(String error);

  /// No description provided for @appModuleBusy.
  ///
  /// In en, this message translates to:
  /// **'The module is running another operation'**
  String get appModuleBusy;

  /// No description provided for @appNoMatchingApps.
  ///
  /// In en, this message translates to:
  /// **'No matching apps'**
  String get appNoMatchingApps;

  /// No description provided for @appNoTargetChosen.
  ///
  /// In en, this message translates to:
  /// **'No target selected yet'**
  String get appNoTargetChosen;

  /// No description provided for @appOpLaunchTarget.
  ///
  /// In en, this message translates to:
  /// **'Launch target'**
  String get appOpLaunchTarget;

  /// No description provided for @appOpSaveLaunchActivity.
  ///
  /// In en, this message translates to:
  /// **'Save launch Activity'**
  String get appOpSaveLaunchActivity;

  /// No description provided for @appOpSetTarget.
  ///
  /// In en, this message translates to:
  /// **'Set target {pkg}'**
  String appOpSetTarget(String pkg);

  /// No description provided for @appOverlayToggle.
  ///
  /// In en, this message translates to:
  /// **'Overlay'**
  String get appOverlayToggle;

  /// No description provided for @appProgressWithRequest.
  ///
  /// In en, this message translates to:
  /// **'{message} ({requestId})'**
  String appProgressWithRequest(String message, String requestId);

  /// No description provided for @appPropTriggerUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This layer does not support property-triggered capture (debug.rdoc.capturenow); captures automatically fall back to the socket method. To enable property triggering, put the new layer .so into the module tools/ directory and arm again.'**
  String get appPropTriggerUnsupported;

  /// No description provided for @appRefreshStatus.
  ///
  /// In en, this message translates to:
  /// **'Refresh status'**
  String get appRefreshStatus;

  /// No description provided for @appSearchAppsHint.
  ///
  /// In en, this message translates to:
  /// **'Search app name or package'**
  String get appSearchAppsHint;

  /// No description provided for @appSelectAllToggle.
  ///
  /// In en, this message translates to:
  /// **'Select all / clear all'**
  String get appSelectAllToggle;

  /// No description provided for @appSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String appSelectedCount(String count);

  /// No description provided for @appShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get appShare;

  /// No description provided for @appStatusDetails.
  ///
  /// In en, this message translates to:
  /// **'Status details'**
  String get appStatusDetails;

  /// No description provided for @appTabArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Captures'**
  String get appTabArtifacts;

  /// No description provided for @appTabControl.
  ///
  /// In en, this message translates to:
  /// **'Control'**
  String get appTabControl;

  /// No description provided for @appTabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get appTabSettings;

  /// No description provided for @commonBusyRetry.
  ///
  /// In en, this message translates to:
  /// **'Another operation is running. Try again after it finishes.'**
  String get commonBusyRetry;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonExecError.
  ///
  /// In en, this message translates to:
  /// **'Unexpected error: {error}'**
  String commonExecError(String error);

  /// No description provided for @commonInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress…'**
  String get commonInProgress;

  /// No description provided for @commonNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get commonNo;

  /// No description provided for @commonNoOutputExitCode.
  ///
  /// In en, this message translates to:
  /// **'No output, exit code {code}'**
  String commonNoOutputExitCode(String code);

  /// No description provided for @commonRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed: {error}'**
  String commonRefreshFailed(String error);

  /// No description provided for @commonUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get commonUnknown;

  /// No description provided for @commonYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get commonYes;

  /// No description provided for @controlArm.
  ///
  /// In en, this message translates to:
  /// **'Arm'**
  String get controlArm;

  /// No description provided for @controlArmed.
  ///
  /// In en, this message translates to:
  /// **'Armed'**
  String get controlArmed;

  /// No description provided for @controlArming.
  ///
  /// In en, this message translates to:
  /// **'Arming…'**
  String get controlArming;

  /// No description provided for @controlCapture.
  ///
  /// In en, this message translates to:
  /// **'Capture'**
  String get controlCapture;

  /// No description provided for @controlCaptureFrames.
  ///
  /// In en, this message translates to:
  /// **'Capture frames: {frames}'**
  String controlCaptureFrames(String frames);

  /// No description provided for @controlChipCaptures.
  ///
  /// In en, this message translates to:
  /// **'Captures: {count}'**
  String controlChipCaptures(String count);

  /// No description provided for @controlChipModule.
  ///
  /// In en, this message translates to:
  /// **'Module {version}'**
  String controlChipModule(String version);

  /// No description provided for @controlChipFrida.
  ///
  /// In en, this message translates to:
  /// **'Frida {port}'**
  String controlChipFrida(String port);

  /// No description provided for @controlChipTrigger.
  ///
  /// In en, this message translates to:
  /// **'Trigger: {mode}'**
  String controlChipTrigger(String mode);

  /// No description provided for @controlDisarm.
  ///
  /// In en, this message translates to:
  /// **'Disarm'**
  String get controlDisarm;

  /// No description provided for @controlDisarming.
  ///
  /// In en, this message translates to:
  /// **'Disarming…'**
  String get controlDisarming;

  /// No description provided for @controlNoTargetSelected.
  ///
  /// In en, this message translates to:
  /// **'No target app selected'**
  String get controlNoTargetSelected;

  /// No description provided for @controlNotArmed.
  ///
  /// In en, this message translates to:
  /// **'Not armed'**
  String get controlNotArmed;

  /// No description provided for @controlOverlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Overlay operation failed: {error}'**
  String controlOverlayFailed(String error);

  /// No description provided for @controlOverlayNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Overlay did not start, check the overlay permission'**
  String get controlOverlayNotStarted;

  /// No description provided for @controlOverlayNotStopped.
  ///
  /// In en, this message translates to:
  /// **'Overlay has not stopped yet, try again'**
  String get controlOverlayNotStopped;

  /// No description provided for @controlOverlayStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Overlay did not start: {error}'**
  String controlOverlayStartFailed(String error);

  /// No description provided for @controlOverlayStarted.
  ///
  /// In en, this message translates to:
  /// **'Overlay started: drag the bubble, tap it for the action panel'**
  String get controlOverlayStarted;

  /// No description provided for @controlOverlayStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting overlay…'**
  String get controlOverlayStarting;

  /// No description provided for @controlOverlayStopped.
  ///
  /// In en, this message translates to:
  /// **'Overlay stopped'**
  String get controlOverlayStopped;

  /// No description provided for @controlOverlayStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping overlay…'**
  String get controlOverlayStopping;

  /// No description provided for @controlStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Status unknown'**
  String get controlStatusUnknown;

  /// No description provided for @controlTargetNoneOrUninstalled.
  ///
  /// In en, this message translates to:
  /// **'No target installed or selected'**
  String get controlTargetNoneOrUninstalled;

  /// No description provided for @controlTargetNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Target not installed'**
  String get controlTargetNotInstalled;

  /// No description provided for @controlTargetRunning.
  ///
  /// In en, this message translates to:
  /// **'Target running · pid {pid}'**
  String controlTargetRunning(String pid);

  /// No description provided for @controlTargetStopped.
  ///
  /// In en, this message translates to:
  /// **'Target not running'**
  String get controlTargetStopped;

  /// No description provided for @repairBannerText.
  ///
  /// In en, this message translates to:
  /// **'Incremental install detected: the target lib directory is not writable, so arming cannot complete'**
  String get repairBannerText;

  /// No description provided for @repairBusyHint.
  ///
  /// In en, this message translates to:
  /// **'Arming and capturing are unavailable during a repair; tap Arm manually when it finishes.'**
  String get repairBusyHint;

  /// No description provided for @repairConfirmIntro.
  ///
  /// In en, this message translates to:
  /// **'The target uses a Play streamed install ({fs}); the app lib directory is not writable and arming would fail.\n\nHow to fix: reinstall the currently installed APK in full — app data is kept and nothing needs downloading again, but about twice the APK size is needed as temporary free space.'**
  String repairConfirmIntro(String fs);

  /// No description provided for @repairConfirmKeepPower.
  ///
  /// In en, this message translates to:
  /// **'Keep the device powered once it starts and do not force a restart before it finishes.'**
  String get repairConfirmKeepPower;

  /// No description provided for @repairConfirmPairipKnown.
  ///
  /// In en, this message translates to:
  /// **'This app has PairIP launch verification'**
  String get repairConfirmPairipKnown;

  /// No description provided for @repairConfirmPairipUnknown.
  ///
  /// In en, this message translates to:
  /// **'The PairIP status of this app is unknown'**
  String get repairConfirmPairipUnknown;

  /// No description provided for @repairConfirmSpoofWarning.
  ///
  /// In en, this message translates to:
  /// **'{pairip}: the reinstall may rewrite the install source, which then has to be restored; the system UI goes black for about 30–60 seconds and this app is closed — reopen it when the repair finishes.'**
  String repairConfirmSpoofWarning(String pairip);

  /// No description provided for @repairConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Incremental install detected'**
  String get repairConfirmTitle;

  /// No description provided for @repairDetectedRunning.
  ///
  /// In en, this message translates to:
  /// **'Install repair already in progress: {phase}'**
  String repairDetectedRunning(String phase);

  /// No description provided for @repairErrorSuffix.
  ///
  /// In en, this message translates to:
  /// **' ({error})'**
  String repairErrorSuffix(String error);

  /// No description provided for @repairFailed.
  ///
  /// In en, this message translates to:
  /// **'Install repair failed: {error}'**
  String repairFailed(String error);

  /// No description provided for @repairIncrementalHint.
  ///
  /// In en, this message translates to:
  /// **'Incremental install detected: tap Repair install below to fix it automatically.'**
  String get repairIncrementalHint;

  /// No description provided for @repairInstallAction.
  ///
  /// In en, this message translates to:
  /// **'Repair install'**
  String get repairInstallAction;

  /// No description provided for @repairNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Install repair did not run\n{message}'**
  String repairNotStarted(String message);

  /// No description provided for @repairPrecheckRunning.
  ///
  /// In en, this message translates to:
  /// **'Install repair: pre-check…'**
  String get repairPrecheckRunning;

  /// No description provided for @repairProgress.
  ///
  /// In en, this message translates to:
  /// **'Install repair: {phase}'**
  String repairProgress(String phase);

  /// No description provided for @repairProgressPercent.
  ///
  /// In en, this message translates to:
  /// **'Install repair: {phase}{percent}'**
  String repairProgressPercent(String percent, String phase);

  /// No description provided for @repairProgressWithPercent.
  ///
  /// In en, this message translates to:
  /// **'Install repair: {phase} {percent}%'**
  String repairProgressWithPercent(String percent, String phase);

  /// No description provided for @repairStart.
  ///
  /// In en, this message translates to:
  /// **'Start repair'**
  String get repairStart;

  /// No description provided for @repairStarted.
  ///
  /// In en, this message translates to:
  /// **'Install repair started: packages {apks}, {sizeMb} MB total'**
  String repairStarted(String apks, String sizeMb);

  /// No description provided for @repairStartedSpoofNote.
  ///
  /// In en, this message translates to:
  /// **'; if the install source is rewritten, it will be restored automatically, and the system UI will be black for about half a minute'**
  String get repairStartedSpoofNote;

  /// No description provided for @repairTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Install repair timed out: check the device and retry, or inspect repair status from the CLI'**
  String get repairTimedOut;

  /// No description provided for @previewSimulatedPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Simulated preview'**
  String get previewSimulatedPlaceholder;

  /// No description provided for @commonSecondsUnit.
  ///
  /// In en, this message translates to:
  /// **'sec'**
  String get commonSecondsUnit;

  /// No description provided for @settingsNumberConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm {label}'**
  String settingsNumberConfirm(String label);

  /// No description provided for @settingsNumberUnsaved.
  ///
  /// In en, this message translates to:
  /// **'Not saved'**
  String get settingsNumberUnsaved;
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
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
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
