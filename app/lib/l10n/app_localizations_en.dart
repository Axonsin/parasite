// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get localeOptionSystem => 'Follow system';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageSaveFailed =>
      'Could not save the language. Please try again.';

  @override
  String get settingsChoiceChange => 'Change';

  @override
  String settingsChoiceTooltip(String label) {
    return 'Choose $label';
  }

  @override
  String settingsChoiceCurrent(String value) {
    return 'Current: $value';
  }

  @override
  String get activityPickerBarrierLabel => 'Close activity picker';

  @override
  String get activityPickerCloseTooltip => 'Close';

  @override
  String get activityPickerEmpty => 'No activities found';

  @override
  String get activityPickerFooterHint =>
      'The selection fills the edit field and applies after saving. Internal entries may need extra launch arguments.';

  @override
  String get activityPickerNoMatch => 'No matching activities';

  @override
  String get activityPickerRetry => 'Retry';

  @override
  String activityPickerScanFailed(String error) {
    return 'Could not read activities: $error';
  }

  @override
  String get activityPickerScanning => 'Scanning activities…';

  @override
  String get activityPickerSearchHint => 'Search Activity';

  @override
  String get activityPickerTagAlias => 'Alias';

  @override
  String get activityPickerTagDefault => 'Default entry';

  @override
  String get activityPickerTagDisabled => 'Disabled';

  @override
  String get activityPickerTagInternal => 'Internal entry';

  @override
  String get activityPickerTitle => 'Choose launch Activity';

  @override
  String get compatCurrentTarget => 'Current target';

  @override
  String get compatDeployKhronos =>
      'Spoof system validation layer (khronos_validation)';

  @override
  String get compatDeployOriginal => 'Original name';

  @override
  String get compatDeployParasite => 'Parasite name (recommended)';

  @override
  String get compatDeployRandom => 'Random suffix (changes on every attach)';

  @override
  String get compatDeployedFile => 'Deployed file';

  @override
  String get compatDeploymentTitle => 'Deployed file name';

  @override
  String get compatEngineCaptureGeneric =>
      'Engine injection and layer initialization observed';

  @override
  String get compatEngineCaptureTitle => 'Engine capture layer';

  @override
  String compatEngineCaptureWithApi(String api) {
    return 'Engine injection and layer initialization observed ($api)';
  }

  @override
  String get compatExtensionUnconfirmed =>
      'The current capture layer has not confirmed this extension';

  @override
  String get compatHookAuto => 'Auto (recommended)';

  @override
  String get compatHookFallback => 'Entry falls back to PLT / dlsym';

  @override
  String get compatHookInline => 'Regular inline hook succeeded';

  @override
  String get compatHookLegacy => 'Do not use short-entry repair';

  @override
  String get compatHookPolicyTitle => 'Vulkan hook policy';

  @override
  String get compatHookShort => 'Short-entry hook succeeded';

  @override
  String get compatHookStatusTitle => 'Hook runtime status';

  @override
  String get compatHookUnknown => 'No record for the current process';

  @override
  String get compatLockedSubtitle => 'Detach before changing them';

  @override
  String get compatLockedTitle => 'Compatibility settings locked';

  @override
  String get compatNone => 'None';

  @override
  String get compatNotConfirmed => 'Not confirmed yet';

  @override
  String get compatNotRunning => 'Not running';

  @override
  String get compatPendingWarning =>
      'Compatibility settings changed; they apply after re-attaching and launching.';

  @override
  String get compatRuntimeAuto => 'Auto';

  @override
  String get compatRuntimePolicy => 'Effective runtime policy';

  @override
  String get compatRuntimeUnknown => 'No record yet';

  @override
  String get compatSectionDescription =>
      'Settings are saved per target app and apply after re-attaching and launching';

  @override
  String get compatSectionTitle => 'Target app compatibility';

  @override
  String get compatShortHookUnsupportedDescription =>
      'The current capture layer does not support this setting; the bundled extension is required';

  @override
  String get compatShortHookUnsupportedTitle =>
      'Short-entry hook extension not confirmed';

  @override
  String get compatTargetProcess => 'Target process';

  @override
  String get compatFridaSectionTitle => 'Frida compatibility';

  @override
  String get compatFridaSectionDescription =>
      'Settings are saved per target app and apply after re-attaching and launching';

  @override
  String get compatFridaRenameTitle => 'Rename Frida threads';

  @override
  String get compatFridaRenameOn => 'On (recommended)';

  @override
  String get compatFridaRenameOff => 'Off';

  @override
  String get compatFridaUnhookTitle =>
      'Remove Frida\'s libc hooks after load (0 = off)';

  @override
  String get compatFridaUnhookInvalid =>
      'Enter a number of seconds from 0 to 600';

  @override
  String get compatFridaPreloadTitle =>
      'Preload a target library before the gadget';

  @override
  String get compatFridaPreloadHint => 'none';

  @override
  String get compatFridaPreloadInvalid =>
      'Library basename only: letters, digits, . _ -, up to 128 characters';

  @override
  String get compatFridaUnsupported =>
      'This module version does not support these settings; update the module';

  @override
  String get launchActivityLabel => 'Launch Activity';

  @override
  String get launchCancel => 'Cancel';

  @override
  String get launchDefaultUnavailable =>
      'Could not resolve the default launch entry';

  @override
  String get launchDiscard => 'Discard';

  @override
  String get launchExtraArgsLabel => 'Extra launch arguments';

  @override
  String launchLoadFailed(String error) {
    return 'Could not read the launch entry: $error';
  }

  @override
  String get launchPickActivityTooltip => 'Choose launch Activity';

  @override
  String get launchResolving => 'Resolving…';

  @override
  String get launchRestoreDefault => 'Restore default';

  @override
  String get launchRetry => 'Retry';

  @override
  String get launchSave => 'Save';

  @override
  String launchSaveFailed(String error) {
    return 'Could not save: $error';
  }

  @override
  String get launchSaving => 'Saving…';

  @override
  String get launchUnsavedContent =>
      'Save your changes to continue, or discard them.';

  @override
  String get launchUnsavedTitle => 'Launch configuration not saved';

  @override
  String get launchUseExtraArgs => 'Use extra launch arguments';

  @override
  String get launchWrongPackage => 'The launch entry returned a different app';

  @override
  String moduleApiMismatch(String api) {
    return 'App and module must both be upgraded to API 4 (current API $api)';
  }

  @override
  String get moduleControlStateMissing =>
      'Control state is missing armed / targets';

  @override
  String get moduleExtraArgsSingleLine =>
      'Extra launch arguments must be on a single line';

  @override
  String get moduleNoOutput => 'no output';

  @override
  String moduleParseFailed(String error) {
    return 'Failed to parse status: $error';
  }

  @override
  String get modulePhaseBooting => 'Waiting for system restart';

  @override
  String get modulePhaseCancelled => 'Cancelled';

  @override
  String get modulePhaseDone => 'Repair complete';

  @override
  String get modulePhaseError => 'Repair failed';

  @override
  String get modulePhaseExtracting => 'Extracting install package';

  @override
  String get modulePhaseInstalling => 'Reinstalling';

  @override
  String get modulePhasePreparing => 'Prechecking';

  @override
  String get modulePhaseSpoofing => 'Restoring install source';

  @override
  String get modulePhaseStopping => 'Stopping target app';

  @override
  String get modulePhaseVerifying => 'Verifying install directory';

  @override
  String moduleStatusUnreadable(String error) {
    return 'Cannot read module status: $error';
  }

  @override
  String get previewAppDemo => 'Demo app';

  @override
  String get previewAppEndfield => 'Endfield';

  @override
  String get previewAppNte => 'NTE';

  @override
  String get previewBanner => 'Simulated preview';

  @override
  String get previewDiagnosticsDone =>
      'Simulated operation complete; no device files were read or written.';

  @override
  String get previewLogNotice =>
      '[UI PREVIEW] The following are simulated log lines; no connection to the root agent.';

  @override
  String get previewSimulatedBuildId => 'Simulated Build ID';

  @override
  String get previewSimulatedData => 'Simulated data';

  @override
  String get previewSimulatedDone => 'Simulated operation complete';

  @override
  String get previewSimulatedGpu => 'Simulated Adreno GPU / driver';

  @override
  String get previewSimulatedKernel => 'Simulated kernel';

  @override
  String previewSimulatedValue(String value) {
    return '$value (simulated)';
  }

  @override
  String get wallpaperBlurLabel => 'Background blur';

  @override
  String get wallpaperCardTransparencyLabel => 'Message card transparency';

  @override
  String get wallpaperChooseTitle => 'Choose background';

  @override
  String get wallpaperEnableLabel => 'Enable background image';

  @override
  String get wallpaperFailedSnack =>
      'Wallpaper operation failed; check the image and try again';

  @override
  String get wallpaperOpacityLabel => 'Wallpaper opacity';

  @override
  String get wallpaperResetTitle => 'Restore default background';

  @override
  String get wallpaperSlidersDisabledHint =>
      'Enable the background image to adjust these';

  @override
  String get aboutAgentResponded => 'Responded';

  @override
  String get aboutArmed => 'Armed';

  @override
  String get aboutBuildRecordInvalid => 'Invalid build record format';

  @override
  String get aboutBuildRecordInvalidSize => 'Invalid build record size';

  @override
  String get aboutBuildRecordMissing => 'Unknown (no build record)';

  @override
  String get aboutBuildRecordUnreadable => 'Build record unreadable';

  @override
  String aboutBytesGiB(String bytes, String gib) {
    return '$gib GiB ($bytes bytes)';
  }

  @override
  String get aboutDeployedConsistent =>
      'All deployed SO files match the module SO';

  @override
  String aboutDeployedMismatch(String packages) {
    return 'Mismatch: $packages';
  }

  @override
  String get aboutErrorAppEnvironment => 'App / phone environment';

  @override
  String aboutErrorDevice(String device) {
    return 'Device $device';
  }

  @override
  String get aboutErrorModule => 'Module';

  @override
  String get aboutFieldAgentConnection => 'Agent connection';

  @override
  String get aboutFieldAgentEnabled => 'Agent on boot';

  @override
  String get aboutFieldAgentRunning => 'Agent running';

  @override
  String get aboutFieldApi3Features => 'API 3 extended features';

  @override
  String get aboutFieldAppVersion => 'App version';

  @override
  String get aboutFieldArmed => 'Arm state';

  @override
  String get aboutFieldBrandManufacturer => 'Brand / manufacturer';

  @override
  String get aboutFieldBuildHost => 'Build host';

  @override
  String get aboutFieldBuildNumber => 'Build number';

  @override
  String get aboutFieldBuildTime => 'Build time (UTC)';

  @override
  String get aboutFieldBuildType => 'Build type';

  @override
  String get aboutFieldConfigDir => 'Config directory';

  @override
  String get aboutFieldCpuCores => 'CPU cores (available to app)';

  @override
  String get aboutFieldCurrentTarget => 'Current target';

  @override
  String get aboutFieldDartBuild => 'Dart build version';

  @override
  String get aboutFieldDeploymentConsistency => 'Deployed SO consistency';

  @override
  String get aboutFieldDynamicDeps => 'Dynamic dependencies';

  @override
  String get aboutFieldEglImplementation => 'EGL implementation';

  @override
  String get aboutFieldExportChannel => 'Export notification channel';

  @override
  String get aboutFieldExportDir => 'Export directory';

  @override
  String get aboutFieldExportStorageAvailable => 'Export storage available';

  @override
  String get aboutFieldExportStorageTotal => 'Export storage total';

  @override
  String get aboutFieldFileName => 'File name';

  @override
  String get aboutFieldFlutterBuild => 'Flutter build version';

  @override
  String get aboutFieldGlobalNotifications => 'Global notifications';

  @override
  String get aboutFieldGpuDriver => 'GPU / OpenGL driver (system reporting)';

  @override
  String get aboutFieldGpuSource => 'GPU information source';

  @override
  String get aboutFieldHasDebugInfo => 'Contains debug symbols';

  @override
  String get aboutFieldKernel => 'Kernel';

  @override
  String get aboutFieldLogDir => 'Log directory';

  @override
  String get aboutFieldMemoryTotal => 'Total memory';

  @override
  String get aboutFieldModel => 'Model';

  @override
  String get aboutFieldModuleApi => 'Module API';

  @override
  String get aboutFieldModuleAuthor => 'Author';

  @override
  String get aboutFieldModuleDir => 'Module directory';

  @override
  String get aboutFieldModuleName => 'Module name';

  @override
  String get aboutFieldModuleVersion => 'Module version';

  @override
  String get aboutFieldModuleVersionCode => 'Module versionCode';

  @override
  String get aboutFieldName => 'Name';

  @override
  String get aboutFieldNotificationPermission => 'Notification permission';

  @override
  String get aboutFieldOverlayChannel => 'Overlay notification channel';

  @override
  String get aboutFieldOverlayError => 'Overlay error';

  @override
  String get aboutFieldOverlayGranted => 'Overlay permission (system)';

  @override
  String get aboutFieldOverlayRunning => 'Overlay actually running';

  @override
  String get aboutFieldPackageName => 'Package name';

  @override
  String get aboutFieldPath => 'Path';

  @override
  String get aboutFieldPropTrigger => 'Prop trigger support';

  @override
  String get aboutFieldProvenance => 'Build provenance check';

  @override
  String get aboutFieldRenderdicCommit => 'RenderDic commit';

  @override
  String get aboutFieldRenderdocVersion => 'RenderDoc base version';

  @override
  String get aboutFieldRunMode => 'Run mode';

  @override
  String get aboutFieldSecurityPatch => 'Security patch';

  @override
  String get aboutFieldSize => 'Size';

  @override
  String get aboutFieldSoBuildTime => 'SO build time (UTC)';

  @override
  String get aboutFieldSocManufacturer => 'SoC manufacturer';

  @override
  String get aboutFieldSource => 'Source';

  @override
  String get aboutFieldSourceCommit => 'Source commit';

  @override
  String get aboutFieldSourceDirty => 'Source modified at build time';

  @override
  String get aboutFieldSupportedAbis => 'Supported ABIs';

  @override
  String get aboutFieldSupportedApi => 'App minimum API';

  @override
  String get aboutFieldSystemBuildNumber => 'System build number';

  @override
  String get aboutFieldUptime => 'Uptime';

  @override
  String get aboutFieldVulkanImplementation => 'Vulkan implementation';

  @override
  String get aboutFieldVulkanSource => 'Vulkan information source';

  @override
  String get aboutFieldVulkanVersion => 'Vulkan version (system-declared)';

  @override
  String get aboutGroupApplication => 'Application';

  @override
  String get aboutGroupBuildEnv => 'SO build environment';

  @override
  String get aboutGroupDevice => 'Phone environment';

  @override
  String get aboutGroupGraphics => 'Graphics and runtime status';

  @override
  String get aboutGroupModule => 'Module';

  @override
  String get aboutGroupRenderDic => 'RenderDic / SO';

  @override
  String aboutHours(String hours) {
    return '$hours hours';
  }

  @override
  String get aboutListSeparator => ', ';

  @override
  String get aboutModuleInfoFormatInvalid =>
      'Invalid module about information format';

  @override
  String get aboutModuleUpgradeRequired => 'Module upgrade required';

  @override
  String get aboutNeverCollected => 'Not collected yet';

  @override
  String get aboutNo => 'No';

  @override
  String get aboutNone => 'None';

  @override
  String get aboutNotArmed => 'Not armed';

  @override
  String get aboutNotDeployed => 'Not deployed';

  @override
  String get aboutPageCollecting =>
      'Collecting module information; basic information is already available.';

  @override
  String get aboutPageCopied => 'Diagnostic summary copied';

  @override
  String get aboutPageCopy => 'Copy diagnostic summary';

  @override
  String get aboutPageDiagnosticsDesc =>
      'Copy the current information snapshot, or export a complete diagnostic package with configuration and logs.';

  @override
  String get aboutPageDiagnosticsTitle => 'Diagnostics';

  @override
  String aboutPageDiagnosticsWritten(String path) {
    return 'Diagnostic package written: $path';
  }

  @override
  String get aboutPageExport => 'Export diagnostic package';

  @override
  String get aboutPageExportDestination =>
      'The diagnostic package is saved to Download/rdoc_diag_*.txt.';

  @override
  String aboutPageExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get aboutPageExportNeedsModule =>
      'A complete diagnostic export needs a reachable API 3 module.';

  @override
  String get aboutPageExporting => 'Exporting…';

  @override
  String get aboutPageGroupBuildDetails => 'Detailed build parameters';

  @override
  String get aboutPageLicenseNote =>
      'RenderDic is based on RenderDoc (MIT license). Thanks to Baldur Karlsson and all contributors.';

  @override
  String get aboutPageLicenses => 'Open source licenses (offline)';

  @override
  String aboutPageLicensesFailed(String error) {
    return 'Could not read licenses: $error';
  }

  @override
  String get aboutPageNotUpdated =>
      'Device information has not been updated yet';

  @override
  String aboutPageOpenFailed(String error) {
    return 'Could not open project URL: $error';
  }

  @override
  String get aboutPageParasiteProject => 'Parasite project';

  @override
  String get aboutPageProjectLicensesTitle => 'Project and licenses';

  @override
  String get aboutPageRefreshTooltip => 'Refresh info';

  @override
  String get aboutPageRenderdicProject => 'RenderDic project';

  @override
  String get aboutPageRenderdocWebsite => 'RenderDoc website';

  @override
  String get aboutPageSectionAppModule => 'App and module';

  @override
  String get aboutPageSectionAppModuleDesc =>
      'Versions, build, and capture layer information';

  @override
  String get aboutPageSectionDevice => 'Device and runtime environment';

  @override
  String get aboutPageSectionDeviceDesc =>
      'Hardware, graphics drivers, and permission state';

  @override
  String get aboutPageSupportDesc =>
      'Troubleshooting, project source, and license information';

  @override
  String get aboutPageSupportTitle => 'Support and open source';

  @override
  String get aboutPageTagline =>
      'Capture, preview, and export RenderDoc frames on Android.';

  @override
  String get aboutPageTitle => 'About';

  @override
  String aboutPageUpdatedAt(String time) {
    return 'Information updated $time';
  }

  @override
  String get aboutPageUpdating =>
      'Updating; the current content is still available.';

  @override
  String aboutPageVersionBuild(String build, String version) {
    return 'Version $version · Build $build';
  }

  @override
  String get aboutProvenanceMatchedRecord =>
      'Build record matched to the current SO hash';

  @override
  String get aboutProvenanceMismatch =>
      'Mismatch (record does not belong to the current SO)';

  @override
  String get aboutProvenanceUnverifiable =>
      'Unverifiable (SO hash unavailable)';

  @override
  String get aboutProvenanceVerified => 'Matched SHA-256';

  @override
  String aboutSizeMiB(String bytes, String mib) {
    return '$mib MiB ($bytes bytes)';
  }

  @override
  String aboutSummaryCollected(String time) {
    return 'Collected: $time';
  }

  @override
  String get aboutSummaryErrorsSection => 'Collection errors';

  @override
  String aboutSummaryRow(String label, String value) {
    return '$label: $value';
  }

  @override
  String get aboutSummaryTitle => 'Parasite diagnostic summary';

  @override
  String get aboutSupported => 'Supported';

  @override
  String get aboutUnavailable => 'Unavailable';

  @override
  String get aboutUnknownAgentUnavailable => 'Unknown (agent unavailable)';

  @override
  String get aboutUnknownDeployedHash =>
      'Unknown (deployment hash unavailable)';

  @override
  String get aboutUnknownNotProvided => 'Unknown (not provided)';

  @override
  String get aboutUnknownUnavailable => 'Unknown (unavailable)';

  @override
  String get aboutYes => 'Yes';

  @override
  String get capturesCancel => 'Cancel';

  @override
  String get capturesCancelExport => 'Cancel export';

  @override
  String get capturesCopyDirectoryPath => 'Copy folder path';

  @override
  String get capturesCountUnit => 'captures';

  @override
  String get capturesDelete => 'Delete';

  @override
  String get capturesDeleteAll => 'Delete all';

  @override
  String get capturesDeleteAllBody =>
      'All .rdc files in the target app folder and the collection folder will be deleted. This cannot be undone.';

  @override
  String get capturesDeleteAllTitle => 'Delete all captures?';

  @override
  String capturesDeleteOneBody(String name) {
    return '“$name” will be deleted. This cannot be undone.';
  }

  @override
  String get capturesDeleteOneTitle => 'Delete this capture?';

  @override
  String capturesDeleteRecordTooltip(String name) {
    return 'Delete record $name';
  }

  @override
  String get capturesDeleteSelectedBody =>
      'The selected .rdc files will be deleted. This cannot be undone.';

  @override
  String capturesDeleteSelectedTitle(String count) {
    return 'Delete selected captures ($count)?';
  }

  @override
  String capturesDeleteTooltip(String name) {
    return 'Delete $name';
  }

  @override
  String capturesDeletedCount(String count) {
    return 'Deleted: $count';
  }

  @override
  String capturesDeletedWithFailures(String count, String names) {
    return 'Deleted $count, failed: $names';
  }

  @override
  String get capturesEmpty => 'No captures yet';

  @override
  String capturesEnlargePreview(String name) {
    return 'Enlarge preview: $name';
  }

  @override
  String capturesExportCancelledForName(String name) {
    return '$name (save cancelled)';
  }

  @override
  String get capturesExportListSeparator => '; ';

  @override
  String get capturesExportNoneSubmitted => 'No export jobs were submitted';

  @override
  String capturesExportQueued(String count) {
    return 'Queued export jobs: $count';
  }

  @override
  String get capturesExportRecordDeleted =>
      'Record deleted (the exported file remains)';

  @override
  String get capturesExportStarted => 'Export job started';

  @override
  String get capturesExportToDownload => 'Export to Download';

  @override
  String get capturesFileManagerOpened => 'File manager opened';

  @override
  String get capturesJobStateCancelled => 'Cancelled';

  @override
  String get capturesJobStateCopying => 'Reading capture';

  @override
  String get capturesJobStateDone => 'Done';

  @override
  String get capturesJobStateError => 'Failed';

  @override
  String get capturesJobStatePublishing => 'Writing to Download';

  @override
  String get capturesJobStateQueued => 'Preparing export';

  @override
  String capturesMoreActionsTooltip(String name) {
    return 'More actions for $name';
  }

  @override
  String get capturesNameListSeparator => ', ';

  @override
  String capturesNoSearchResults(String query) {
    return 'No captures match “$query”';
  }

  @override
  String get capturesNotificationsOffBanner =>
      'Export notifications are off · Open settings (jobs still run)';

  @override
  String get capturesOpDeleteAll => 'Delete all captures';

  @override
  String capturesOpDeleteItems(String count) {
    return 'Delete captures: $count';
  }

  @override
  String capturesOpDeleteRecord(String name) {
    return 'Delete export record $name';
  }

  @override
  String capturesOpExportFile(String name) {
    return 'Export $name';
  }

  @override
  String capturesOpExportItems(String count) {
    return 'Export captures: $count';
  }

  @override
  String capturesOpOpenFolder(String name) {
    return 'Open the folder containing $name';
  }

  @override
  String capturesOpShareFile(String name) {
    return 'Share $name';
  }

  @override
  String capturesOpShareItems(String count) {
    return 'Share captures: $count';
  }

  @override
  String get capturesOpenDirectoryFailed => 'Could not open the folder';

  @override
  String get capturesOpenFolder => 'Open containing folder';

  @override
  String get capturesRetryExport => 'Retry export';

  @override
  String get capturesRetryFileMissing =>
      'The original file was replaced or deleted; select the file again';

  @override
  String get capturesRetryNoMatch =>
      'This history entry cannot be matched uniquely; select the file again in the captures list';

  @override
  String get capturesSaveCancelled => 'Save cancelled';

  @override
  String get capturesSearchHint => 'Search name, app, or package';

  @override
  String get capturesShare => 'Share';

  @override
  String get capturesShareRdc => 'Share RDC';

  @override
  String get capturesShareStarted => 'System share sheet opened';

  @override
  String capturesSourceLine(String file, String origin, String source) {
    return 'Source: $source · $origin\n$file';
  }

  @override
  String get capturesSyncDone => 'Background sync finished';

  @override
  String get capturesSyncFailed =>
      'Background sync failed; the capture list is unchanged, refresh to retry';

  @override
  String get capturesSyncFailedShort =>
      'Background sync failed; refresh to retry';

  @override
  String capturesSyncFailedWithError(String error) {
    return 'Background sync failed: $error';
  }

  @override
  String get capturesSyncNotSubmitted =>
      'Background sync was not submitted; the capture list is unchanged';

  @override
  String get capturesSyncPreparing => 'Preparing background sync…';

  @override
  String get capturesSyncProgressUnavailable =>
      'Sync progress is temporarily unavailable; the capture list is unchanged';

  @override
  String get capturesSyncQueued =>
      'Background sync queued; the capture list is still usable';

  @override
  String get capturesSyncResultUnavailable =>
      'Sync result is temporarily unavailable; the capture list is unchanged, refresh to check';

  @override
  String get capturesSyncRunning => 'Syncing in background';

  @override
  String capturesSyncRunningProgress(String count) {
    return 'Syncing in background · $count processed';
  }

  @override
  String get capturesSyncStillRunning =>
      'Background sync is still running; refresh to check, the capture list is unchanged';

  @override
  String get capturesSyncStillRunningShort =>
      'Background sync is still running; the capture list is unchanged';

  @override
  String get capturesUnknownSource => 'Unknown source';

  @override
  String get logAutoScroll => 'Auto-scroll to end';

  @override
  String get logClearLog => 'Clear log';

  @override
  String get logClearOutput => 'Clear output';

  @override
  String get logLastResultTitle => 'Latest operation result';

  @override
  String get logLayerLogTitle => 'Layer log';

  @override
  String logLineCount(String count) {
    return 'Lines: $count';
  }

  @override
  String get logNoResult => 'No operation results yet';

  @override
  String get logOpenFolder => 'Log folder';

  @override
  String get logReadingHint =>
      'Reading the layer log (logcat tag renderdoc, root required)…';

  @override
  String get logSectionSubtitle => 'Operation results and layer logs';

  @override
  String get logSectionTitle => 'Logs & output';

  @override
  String get logStart => 'Start';

  @override
  String get logStartHint =>
      'Tap “Start” to read the layer log (logcat tag renderdoc, root required)';

  @override
  String get logStop => 'Stop';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsAboutDescription => 'App and module info, diagnostics';

  @override
  String get settingsAgent => 'Start root agent on boot';

  @override
  String get settingsAgentDescription =>
      'Starts automatically on later boots; turning this off does not stop the running agent';

  @override
  String get settingsFrida => 'Deploy Frida on attach';

  @override
  String get settingsFridaDescription =>
      'Also deploys the anti-detection Frida gadget with the capture layer; file names and port re-roll on every attach (read the live port from the status card)';

  @override
  String get settingsFridaMissingPayload =>
      'Frida payload not packaged in this module build (run scripts/fetch_frida_gadget.py and repack)';

  @override
  String get settingsFridaPortRoll => 'Random Frida port on each attach';

  @override
  String get settingsFridaPortRollDescription =>
      'Picks a port in 27000-27999 on every attach; off pins 27042';

  @override
  String get settingsFridaSection => 'Frida';

  @override
  String get settingsAppInfoSection => 'App info';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsAttachBehavior => 'Attach behavior';

  @override
  String get settingsBackgroundNotifications => 'Background & notifications';

  @override
  String get settingsByteUnit => 'bytes';

  @override
  String get settingsCaptureFrames => 'Consecutive capture frames';

  @override
  String get settingsCaptureFramesDescription =>
      'Frames captured consecutively after a capture request. Default: 1';

  @override
  String settingsCaptureFramesValue(String count) {
    return 'Frames: $count';
  }

  @override
  String get settingsCaptureNotification => 'Capture completed notification';

  @override
  String get settingsCaptureNotificationOff =>
      'Off · Tap to open system notification settings';

  @override
  String get settingsCaptureNotificationOn =>
      'One notification per RDC, with file name and thumbnail';

  @override
  String get settingsCaptureSection => 'Capture';

  @override
  String get settingsDayUnit => 'days';

  @override
  String get settingsDecreaseCaptureFrames =>
      'Decrease consecutive capture frames';

  @override
  String settingsDeployedTo(String target) {
    return 'Actually deployed · $target';
  }

  @override
  String get settingsDeploymentInfo => 'Current deployment';

  @override
  String get settingsEffectiveTriggerMode => 'Effective trigger method';

  @override
  String settingsEffectiveTriggerUnavailable(String mode) {
    return '$mode · property capture unavailable; the bundled extension is required';
  }

  @override
  String get settingsEntryValidationPassed =>
      'Entry validation passed; protocol awaits handshake verification';

  @override
  String get settingsForceDebuggable => 'Set debug property';

  @override
  String get settingsForceDebuggableDescription =>
      'Sets ro.force.debuggable=1 on attach; when off, the property is left untouched';

  @override
  String get settingsIncreaseCaptureFrames =>
      'Increase consecutive capture frames';

  @override
  String get settingsLayerLogCleanup => 'Layer log cleanup';

  @override
  String get settingsLayerLogCleanupDescription =>
      'Layer session logs older than the retention are cleaned up on detach and on boot; 0 = never clean up, and each game folder always keeps the newest log';

  @override
  String get settingsLayerLogKeep => 'Layer log retention (days)';

  @override
  String settingsLayerScanFailed(String error) {
    return 'Scan failed; try again: $error';
  }

  @override
  String get settingsLayerSection => 'Capture layer management';

  @override
  String get settingsLayerSource => 'Capture layer source';

  @override
  String get settingsLayerSourceBundled =>
      'Bundled · fork, shipped with the app';

  @override
  String get settingsLayerSourceExtended => 'External extended · RenderDocCmd';

  @override
  String get settingsLayerSourceLocked => 'Source is locked';

  @override
  String get settingsLayerSourceLockedDescription =>
      'Detach all targets and disconnect first';

  @override
  String get settingsModuleStateUnavailable =>
      'Module state unavailable: confirm root and the module on the “Control” page first';

  @override
  String get settingsNoUsableSo => 'No usable SO found';

  @override
  String get settingsNotSelected => 'Not selected';

  @override
  String get settingsNotSupportedSocket => 'Not supported (uses socket)';

  @override
  String settingsOpAgent(String value) {
    return 'Boot agent = $value';
  }

  @override
  String get settingsOpSaveCompatibility => 'Save compatibility settings';

  @override
  String get settingsOpSwitchLayerSource => 'Switch capture layer source';

  @override
  String settingsOpTriggerMode(String value) {
    return 'Trigger method = $value';
  }

  @override
  String get settingsOverlayDefault => 'Default (shown)';

  @override
  String get settingsOverlayForceShow => 'Always show';

  @override
  String get settingsOverlayHidden => 'Hide';

  @override
  String get settingsOverlayText => 'In-layer text';

  @override
  String get settingsOverlayUnavailable => 'In-layer text switch unavailable';

  @override
  String get settingsOverlayUnavailableDescription =>
      'The current capture layer needs the bundled extension; the existing setting was kept';

  @override
  String get settingsPropTriggerSupport => 'Property trigger support';

  @override
  String get settingsRenderDocSection => 'RenderDoc';

  @override
  String get settingsRescanExternal => 'Rescan external source';

  @override
  String get settingsRescanExternalDescription =>
      'Re-resolved before every injection; an old copy is never used instead. Protocol 9 is verified on connect.';

  @override
  String get settingsRescanHint => 'Scan again';

  @override
  String get settingsScanRenderDocCmd => 'Scan RenderDocCmd';

  @override
  String get settingsScanning => 'Scanning…';

  @override
  String get settingsSelect => 'Select';

  @override
  String get settingsSelectedRenderDocCmd => 'Selected RenderDocCmd';

  @override
  String get settingsSelectedSo => 'Selected SO';

  @override
  String get settingsSettingsGate => 'Write GPU debug settings';

  @override
  String get settingsSettingsGateDescription =>
      'Writes gpu_debug_* settings on attach; when off, nothing is written on attach';

  @override
  String get settingsSupported => 'Supported';

  @override
  String get settingsSystemNotificationSettings =>
      'System notification settings';

  @override
  String get settingsSystemNotificationSettingsDescription =>
      'Manage notification permission and channels';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeMode => 'Theme mode';

  @override
  String get settingsThemeSaveFailed =>
      'Could not save the theme. Please try again.';

  @override
  String get settingsThemeSystem => 'Follow system';

  @override
  String get settingsTriggerAuto =>
      'Auto (prefer socket, fall back to property)';

  @override
  String get settingsTriggerMode => 'Trigger method';

  @override
  String get settingsTriggerProp => 'Property (debug.rdoc.capturenow)';

  @override
  String get settingsTriggerSocket => 'socket (rdoc-trigger in the module)';

  @override
  String get settingsTriggerWait => 'Write wait timeout';

  @override
  String get appActionsSection => 'Actions';

  @override
  String get appCaptureFileMissing =>
      'That frame has been deleted or cannot be read right now';

  @override
  String get appChooseApp => 'Choose app';

  @override
  String get appClosePreview => 'Close preview';

  @override
  String get appDefaultShown => 'Default (shown)';

  @override
  String get appDelete => 'Delete';

  @override
  String get appDetailControlPort => 'Target control port';

  @override
  String get appDetailInstallFs => 'Install filesystem';

  @override
  String get appDetailInstaller => 'Installer';

  @override
  String get appDetailLayerFile => 'Layer file';

  @override
  String get appDetailLayerSha => 'Layer SHA256';

  @override
  String get appDetailPairip => 'PairIP check';

  @override
  String get appDetailPropTrigger => 'Property trigger';

  @override
  String get appDetailTargetLibDir => 'Target lib directory';

  @override
  String get appDisarmBeforeSwitch => 'Disarm before switching targets';

  @override
  String get appExitSelection => 'Exit selection';

  @override
  String get appExportToDownload => 'Export to Download';

  @override
  String appLastValidStatus(String time) {
    return 'Last valid status: $time';
  }

  @override
  String get appLaunchApp => 'Launch app';

  @override
  String get appLaunchConfigSection => 'Launch configuration';

  @override
  String appLoadAppsFailed(String error) {
    return 'Could not read the app list: $error';
  }

  @override
  String get appModuleBusy => 'The module is running another operation';

  @override
  String get appNoMatchingApps => 'No matching apps';

  @override
  String get appNoTargetChosen => 'No target selected yet';

  @override
  String get appOpLaunchTarget => 'Launch target';

  @override
  String get appOpSaveLaunchActivity => 'Save launch Activity';

  @override
  String appOpSetTarget(String pkg) {
    return 'Set target $pkg';
  }

  @override
  String get appOverlayToggle => 'Overlay';

  @override
  String appProgressWithRequest(String message, String requestId) {
    return '$message ($requestId)';
  }

  @override
  String get appPropTriggerUnsupported =>
      'This layer does not support property-triggered capture (debug.rdoc.capturenow); captures automatically fall back to the socket method. To enable property triggering, put the new layer .so into the module tools/ directory and arm again.';

  @override
  String get appRefreshStatus => 'Refresh status';

  @override
  String get appSearchAppsHint => 'Search app name or package';

  @override
  String get appSelectAllToggle => 'Select all / clear all';

  @override
  String appSelectedCount(String count) {
    return '$count selected';
  }

  @override
  String get appShare => 'Share';

  @override
  String get appStatusDetails => 'Status details';

  @override
  String get appTabArtifacts => 'Captures';

  @override
  String get appTabControl => 'Control';

  @override
  String get appTabSettings => 'Settings';

  @override
  String get commonBusyRetry =>
      'Another operation is running. Try again after it finishes.';

  @override
  String get commonCancel => 'Cancel';

  @override
  String commonExecError(String error) {
    return 'Unexpected error: $error';
  }

  @override
  String get commonInProgress => 'In progress…';

  @override
  String get commonNo => 'No';

  @override
  String commonNoOutputExitCode(String code) {
    return 'No output, exit code $code';
  }

  @override
  String commonRefreshFailed(String error) {
    return 'Refresh failed: $error';
  }

  @override
  String get commonUnknown => 'Unknown';

  @override
  String get commonYes => 'Yes';

  @override
  String get controlArm => 'Arm';

  @override
  String get controlArmed => 'Armed';

  @override
  String get controlArming => 'Arming…';

  @override
  String get controlCapture => 'Capture';

  @override
  String controlCaptureFrames(String frames) {
    return 'Capture frames: $frames';
  }

  @override
  String controlChipCaptures(String count) {
    return 'Captures: $count';
  }

  @override
  String controlChipModule(String version) {
    return 'Module $version';
  }

  @override
  String controlChipFrida(String port) {
    return 'Frida $port';
  }

  @override
  String controlChipTrigger(String mode) {
    return 'Trigger: $mode';
  }

  @override
  String get controlDisarm => 'Disarm';

  @override
  String get controlDisarming => 'Disarming…';

  @override
  String get controlNoTargetSelected => 'No target app selected';

  @override
  String get controlNotArmed => 'Not armed';

  @override
  String controlOverlayFailed(String error) {
    return 'Overlay operation failed: $error';
  }

  @override
  String get controlOverlayNotStarted =>
      'Overlay did not start, check the overlay permission';

  @override
  String get controlOverlayNotStopped =>
      'Overlay has not stopped yet, try again';

  @override
  String controlOverlayStartFailed(String error) {
    return 'Overlay did not start: $error';
  }

  @override
  String get controlOverlayStarted =>
      'Overlay started: drag the bubble, tap it for the action panel';

  @override
  String get controlOverlayStarting => 'Starting overlay…';

  @override
  String get controlOverlayStopped => 'Overlay stopped';

  @override
  String get controlOverlayStopping => 'Stopping overlay…';

  @override
  String get controlStatusUnknown => 'Status unknown';

  @override
  String get controlTargetNoneOrUninstalled =>
      'No target installed or selected';

  @override
  String get controlTargetNotInstalled => 'Target not installed';

  @override
  String controlTargetRunning(String pid) {
    return 'Target running · pid $pid';
  }

  @override
  String get controlTargetStopped => 'Target not running';

  @override
  String get repairBannerText =>
      'Incremental install detected: the target lib directory is not writable, so arming cannot complete';

  @override
  String get repairBusyHint =>
      'Arming and capturing are unavailable during a repair; tap Arm manually when it finishes.';

  @override
  String repairConfirmIntro(String fs) {
    return 'The target uses a Play streamed install ($fs); the app lib directory is not writable and arming would fail.\n\nHow to fix: reinstall the currently installed APK in full — app data is kept and nothing needs downloading again, but about twice the APK size is needed as temporary free space.';
  }

  @override
  String get repairConfirmKeepPower =>
      'Keep the device powered once it starts and do not force a restart before it finishes.';

  @override
  String get repairConfirmPairipKnown =>
      'This app has PairIP launch verification';

  @override
  String get repairConfirmPairipUnknown =>
      'The PairIP status of this app is unknown';

  @override
  String repairConfirmSpoofWarning(String pairip) {
    return '$pairip: the reinstall may rewrite the install source, which then has to be restored; the system UI goes black for about 30–60 seconds and this app is closed — reopen it when the repair finishes.';
  }

  @override
  String get repairConfirmTitle => 'Incremental install detected';

  @override
  String repairDetectedRunning(String phase) {
    return 'Install repair already in progress: $phase';
  }

  @override
  String repairErrorSuffix(String error) {
    return ' ($error)';
  }

  @override
  String repairFailed(String error) {
    return 'Install repair failed: $error';
  }

  @override
  String get repairIncrementalHint =>
      'Incremental install detected: tap Repair install below to fix it automatically.';

  @override
  String get repairInstallAction => 'Repair install';

  @override
  String repairNotStarted(String message) {
    return 'Install repair did not run\n$message';
  }

  @override
  String get repairPrecheckRunning => 'Install repair: pre-check…';

  @override
  String repairProgress(String phase) {
    return 'Install repair: $phase';
  }

  @override
  String repairProgressPercent(String percent, String phase) {
    return 'Install repair: $phase$percent';
  }

  @override
  String repairProgressWithPercent(String percent, String phase) {
    return 'Install repair: $phase $percent%';
  }

  @override
  String get repairStart => 'Start repair';

  @override
  String repairStarted(String apks, String sizeMb) {
    return 'Install repair started: packages $apks, $sizeMb MB total';
  }

  @override
  String get repairStartedSpoofNote =>
      '; if the install source is rewritten, it will be restored automatically, and the system UI will be black for about half a minute';

  @override
  String get repairTimedOut =>
      'Install repair timed out: check the device and retry, or inspect repair status from the CLI';

  @override
  String get previewSimulatedPlaceholder => 'Simulated preview';

  @override
  String get commonSecondsUnit => 'sec';

  @override
  String settingsNumberConfirm(String label) {
    return 'Confirm $label';
  }

  @override
  String get settingsNumberUnsaved => 'Not saved';
}
