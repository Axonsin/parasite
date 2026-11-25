// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get localeOptionSystem => '跟随系统';

  @override
  String get settingsLanguageTitle => '语言';

  @override
  String get settingsLanguageSaveFailed => '语言保存失败，请重试';

  @override
  String get settingsChoiceChange => '更改';

  @override
  String settingsChoiceTooltip(String label) {
    return '选择 $label';
  }

  @override
  String settingsChoiceCurrent(String value) {
    return '当前：$value';
  }

  @override
  String get activityPickerBarrierLabel => '关闭 Activity 选择';

  @override
  String get activityPickerCloseTooltip => '关闭';

  @override
  String get activityPickerEmpty => '未找到 Activity';

  @override
  String get activityPickerFooterHint => '选择后填入编辑框，保存后生效。内部入口可能需要额外启动参数。';

  @override
  String get activityPickerNoMatch => '没有匹配的 Activity';

  @override
  String get activityPickerRetry => '重试';

  @override
  String activityPickerScanFailed(String error) {
    return '读取 Activity 失败：$error';
  }

  @override
  String get activityPickerScanning => '正在扫描 Activity…';

  @override
  String get activityPickerSearchHint => '搜索 Activity';

  @override
  String get activityPickerTagAlias => '别名';

  @override
  String get activityPickerTagDefault => '默认入口';

  @override
  String get activityPickerTagDisabled => '已停用';

  @override
  String get activityPickerTagInternal => '内部入口';

  @override
  String get activityPickerTitle => '选择启动 Activity';

  @override
  String get compatCurrentTarget => '当前目标';

  @override
  String get compatDeployKhronos => '伪装系统校验层（khronos_validation）';

  @override
  String get compatDeployOriginal => '原始名称';

  @override
  String get compatDeployParasite => 'Parasite 名称（推荐）';

  @override
  String get compatDeployRandom => '随机后缀（每次附加更换）';

  @override
  String get compatDeployedFile => '已投送文件';

  @override
  String get compatDeploymentTitle => '投送文件名';

  @override
  String get compatEngineCaptureGeneric => '已观察到引擎注入及层初始化';

  @override
  String get compatEngineCaptureTitle => '引擎捕获层';

  @override
  String compatEngineCaptureWithApi(String api) {
    return '已观察到引擎注入及层初始化（$api）';
  }

  @override
  String get compatExtensionUnconfirmed => '当前捕获层未确认此扩展';

  @override
  String get compatHookAuto => '自动（推荐）';

  @override
  String get compatHookFallback => '存在入口回退到 PLT / dlsym';

  @override
  String get compatHookInline => '常规 inline hook 已成功';

  @override
  String get compatHookLegacy => '不使用短入口修复';

  @override
  String get compatHookPolicyTitle => 'Vulkan hook 策略';

  @override
  String get compatHookShort => '短入口 hook 已成功';

  @override
  String get compatHookStatusTitle => 'Hook 运行状态';

  @override
  String get compatHookUnknown => '尚无当前进程记录';

  @override
  String get compatLockedSubtitle => '请先解除附加再修改';

  @override
  String get compatLockedTitle => '兼容设置已锁定';

  @override
  String get compatNone => '无';

  @override
  String get compatNotConfirmed => '尚未确认';

  @override
  String get compatNotRunning => '未运行';

  @override
  String get compatPendingWarning => '兼容设置已修改，重新附加并启动后生效。';

  @override
  String get compatRuntimeAuto => '自动';

  @override
  String get compatRuntimePolicy => '实际运行策略';

  @override
  String get compatRuntimeUnknown => '尚无记录';

  @override
  String get compatSectionDescription => '设置按目标应用保存，重新附加并启动后生效';

  @override
  String get compatSectionTitle => '目标应用兼容';

  @override
  String get compatShortHookUnsupportedDescription =>
      '当前捕获层不支持此设置，需要 bundled 扩展';

  @override
  String get compatShortHookUnsupportedTitle => '短入口 Hook 扩展未确认';

  @override
  String get compatTargetProcess => '目标进程';

  @override
  String get compatFridaSectionTitle => 'Frida 兼容';

  @override
  String get compatFridaSectionDescription => '设置按目标应用保存，重新附加并启动后生效';

  @override
  String get compatFridaRenameTitle => '改名 Frida 线程';

  @override
  String get compatFridaRenameOn => '开启（推荐）';

  @override
  String get compatFridaRenameOff => '关闭';

  @override
  String get compatFridaUnhookTitle => '加载后清除 Frida 留在 libc 的 hook（0 为关闭）';

  @override
  String get compatFridaUnhookInvalid => '请输入 0-600 之间的秒数';

  @override
  String get compatFridaPreloadTitle => '加载 gadget 前预加载目标库';

  @override
  String get compatFridaPreloadHint => '不预加载';

  @override
  String get compatFridaPreloadInvalid => '只允许库文件名（字母、数字、. _ -），最长 128 个字符';

  @override
  String get compatFridaUnsupported => '当前模块不支持这些设置，请更新模块';

  @override
  String get launchActivityLabel => '启动 Activity';

  @override
  String get launchCancel => '取消';

  @override
  String get launchDefaultUnavailable => '无法解析默认启动入口';

  @override
  String get launchDiscard => '放弃';

  @override
  String get launchExtraArgsLabel => '额外启动参数';

  @override
  String launchLoadFailed(String error) {
    return '读取启动入口失败：$error';
  }

  @override
  String get launchPickActivityTooltip => '选择启动 Activity';

  @override
  String get launchResolving => '正在解析…';

  @override
  String get launchRestoreDefault => '恢复默认';

  @override
  String get launchRetry => '重试';

  @override
  String get launchSave => '保存';

  @override
  String launchSaveFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String get launchSaving => '保存中…';

  @override
  String get launchUnsavedContent => '保存修改后继续，或放弃本次修改。';

  @override
  String get launchUnsavedTitle => '启动配置尚未保存';

  @override
  String get launchUseExtraArgs => '使用额外启动参数';

  @override
  String get launchWrongPackage => '启动入口返回了错误的应用';

  @override
  String moduleApiMismatch(String api) {
    return '需要同步升级 App 和模块至 API 4（当前 API $api）';
  }

  @override
  String get moduleControlStateMissing => '控制状态缺少 armed / targets';

  @override
  String get moduleExtraArgsSingleLine => '额外启动参数请写在同一行';

  @override
  String get moduleNoOutput => '无输出';

  @override
  String moduleParseFailed(String error) {
    return '状态解析失败：$error';
  }

  @override
  String get modulePhaseBooting => '等待系统重启完成';

  @override
  String get modulePhaseCancelled => '已取消';

  @override
  String get modulePhaseDone => '修复完成';

  @override
  String get modulePhaseError => '修复失败';

  @override
  String get modulePhaseExtracting => '提取安装包';

  @override
  String get modulePhaseInstalling => '重新安装';

  @override
  String get modulePhasePreparing => '预检中';

  @override
  String get modulePhaseSpoofing => '恢复安装来源';

  @override
  String get modulePhaseStopping => '停止目标应用';

  @override
  String get modulePhaseVerifying => '校验安装目录';

  @override
  String moduleStatusUnreadable(String error) {
    return '读不到模块状态：$error';
  }

  @override
  String get previewAppDemo => '示例应用';

  @override
  String get previewAppEndfield => '终末地';

  @override
  String get previewAppNte => '异环';

  @override
  String get previewBanner => '模拟预览';

  @override
  String get previewDiagnosticsDone => '模拟操作完成；未读写设备文件。';

  @override
  String get previewLogNotice => '[UI PREVIEW] 以下为模拟日志，不连接 root agent。';

  @override
  String get previewSimulatedBuildId => '模拟 Build ID';

  @override
  String get previewSimulatedData => '模拟数据';

  @override
  String get previewSimulatedDone => '模拟操作完成';

  @override
  String get previewSimulatedGpu => '模拟 Adreno GPU / 驱动';

  @override
  String get previewSimulatedKernel => '模拟内核';

  @override
  String previewSimulatedValue(String value) {
    return '$value（模拟）';
  }

  @override
  String get wallpaperBlurLabel => '背景模糊度';

  @override
  String get wallpaperCardTransparencyLabel => '消息卡透明度';

  @override
  String get wallpaperChooseTitle => '选择背景';

  @override
  String get wallpaperEnableLabel => '启用背景图片';

  @override
  String get wallpaperFailedSnack => '壁纸操作失败，请检查图片后重试';

  @override
  String get wallpaperOpacityLabel => '壁纸显示强度';

  @override
  String get wallpaperResetTitle => '恢复默认背景';

  @override
  String get wallpaperSlidersDisabledHint => '启用背景图片后可调整以下参数';

  @override
  String get aboutAgentResponded => '已响应';

  @override
  String get aboutArmed => '已附加';

  @override
  String get aboutBuildRecordInvalid => '构建记录格式无效';

  @override
  String get aboutBuildRecordInvalidSize => '构建记录大小无效';

  @override
  String get aboutBuildRecordMissing => '未知（无构建记录）';

  @override
  String get aboutBuildRecordUnreadable => '构建记录无法读取';

  @override
  String aboutBytesGiB(String bytes, String gib) {
    return '$gib GiB（$bytes 字节）';
  }

  @override
  String get aboutDeployedConsistent => '所有已投送 SO 与模块 SO 一致';

  @override
  String aboutDeployedMismatch(String packages) {
    return '不一致：$packages';
  }

  @override
  String get aboutErrorAppEnvironment => 'App / 手机环境';

  @override
  String aboutErrorDevice(String device) {
    return '设备 $device';
  }

  @override
  String get aboutErrorModule => '模块';

  @override
  String get aboutFieldAgentConnection => '代理连接';

  @override
  String get aboutFieldAgentEnabled => '开机代理';

  @override
  String get aboutFieldAgentRunning => '代理运行';

  @override
  String get aboutFieldApi3Features => 'API 3 扩展功能';

  @override
  String get aboutFieldAppVersion => 'App 版本';

  @override
  String get aboutFieldArmed => '附加状态';

  @override
  String get aboutFieldBrandManufacturer => '品牌 / 制造商';

  @override
  String get aboutFieldBuildHost => '构建主机';

  @override
  String get aboutFieldBuildNumber => '构建号';

  @override
  String get aboutFieldBuildTime => '构建时间（UTC）';

  @override
  String get aboutFieldBuildType => '构建类型';

  @override
  String get aboutFieldConfigDir => '配置目录';

  @override
  String get aboutFieldCpuCores => 'CPU 核数（App 可用）';

  @override
  String get aboutFieldCurrentTarget => '当前目标';

  @override
  String get aboutFieldDartBuild => 'Dart 构建版本';

  @override
  String get aboutFieldDeploymentConsistency => '投送 SO 一致性';

  @override
  String get aboutFieldDynamicDeps => '动态依赖';

  @override
  String get aboutFieldEglImplementation => 'EGL 实现';

  @override
  String get aboutFieldExportChannel => '导出通知渠道';

  @override
  String get aboutFieldExportDir => '导出目录';

  @override
  String get aboutFieldExportStorageAvailable => '导出存储可用空间';

  @override
  String get aboutFieldExportStorageTotal => '导出存储总量';

  @override
  String get aboutFieldFileName => '文件名';

  @override
  String get aboutFieldFlutterBuild => 'Flutter 构建版本';

  @override
  String get aboutFieldGlobalNotifications => '全局通知';

  @override
  String get aboutFieldGpuDriver => 'GPU / OpenGL 驱动（系统报告）';

  @override
  String get aboutFieldGpuSource => 'GPU 信息来源';

  @override
  String get aboutFieldHasDebugInfo => '包含调试符号';

  @override
  String get aboutFieldKernel => '内核';

  @override
  String get aboutFieldLogDir => '日志目录';

  @override
  String get aboutFieldMemoryTotal => '内存总量';

  @override
  String get aboutFieldModel => '型号';

  @override
  String get aboutFieldModuleApi => '模块 API';

  @override
  String get aboutFieldModuleAuthor => '作者';

  @override
  String get aboutFieldModuleDir => '模块目录';

  @override
  String get aboutFieldModuleName => '模块名称';

  @override
  String get aboutFieldModuleVersion => '模块版本';

  @override
  String get aboutFieldModuleVersionCode => '模块 versionCode';

  @override
  String get aboutFieldName => '名称';

  @override
  String get aboutFieldNotificationPermission => '通知权限';

  @override
  String get aboutFieldOverlayChannel => '悬浮窗通知渠道';

  @override
  String get aboutFieldOverlayError => '悬浮窗错误';

  @override
  String get aboutFieldOverlayGranted => '悬浮窗系统授权';

  @override
  String get aboutFieldOverlayRunning => '悬浮窗实际运行';

  @override
  String get aboutFieldPackageName => '包名';

  @override
  String get aboutFieldPath => '路径';

  @override
  String get aboutFieldPropTrigger => '属性触发支持';

  @override
  String get aboutFieldProvenance => '构建来源校验';

  @override
  String get aboutFieldRenderdicCommit => 'RenderDic 提交';

  @override
  String get aboutFieldRenderdocVersion => 'RenderDoc 基础版本';

  @override
  String get aboutFieldRunMode => '运行模式';

  @override
  String get aboutFieldSecurityPatch => '安全补丁';

  @override
  String get aboutFieldSize => '大小';

  @override
  String get aboutFieldSoBuildTime => 'SO 构建时间（UTC）';

  @override
  String get aboutFieldSocManufacturer => 'SoC 制造商';

  @override
  String get aboutFieldSource => '来源';

  @override
  String get aboutFieldSourceCommit => '源码提交';

  @override
  String get aboutFieldSourceDirty => '构建时源码有修改';

  @override
  String get aboutFieldSupportedAbis => '支持的 ABI';

  @override
  String get aboutFieldSupportedApi => 'App 最低兼容 API';

  @override
  String get aboutFieldSystemBuildNumber => '系统构建号';

  @override
  String get aboutFieldUptime => '开机时长';

  @override
  String get aboutFieldVulkanImplementation => 'Vulkan 实现';

  @override
  String get aboutFieldVulkanSource => 'Vulkan 信息来源';

  @override
  String get aboutFieldVulkanVersion => 'Vulkan 版本（系统声明）';

  @override
  String get aboutGroupApplication => '应用信息';

  @override
  String get aboutGroupBuildEnv => 'SO 构建环境';

  @override
  String get aboutGroupDevice => '手机环境';

  @override
  String get aboutGroupGraphics => '图形与运行状态';

  @override
  String get aboutGroupModule => '模块信息';

  @override
  String get aboutGroupRenderDic => 'RenderDic / SO';

  @override
  String aboutHours(String hours) {
    return '$hours 小时';
  }

  @override
  String get aboutListSeparator => '、';

  @override
  String get aboutModuleInfoFormatInvalid => '模块关于信息格式无效';

  @override
  String get aboutModuleUpgradeRequired => '需要升级模块';

  @override
  String get aboutNeverCollected => '尚未采集';

  @override
  String get aboutNo => '否';

  @override
  String get aboutNone => '无';

  @override
  String get aboutNotArmed => '未附加';

  @override
  String get aboutNotDeployed => '未投送';

  @override
  String get aboutPageCollecting => '正在采集模块信息；基本信息已可查看。';

  @override
  String get aboutPageCopied => '已复制诊断摘要';

  @override
  String get aboutPageCopy => '复制诊断摘要';

  @override
  String get aboutPageDiagnosticsDesc => '复制当前信息快照，或导出包含配置与日志的完整诊断包。';

  @override
  String get aboutPageDiagnosticsTitle => '诊断';

  @override
  String aboutPageDiagnosticsWritten(String path) {
    return '诊断包已写入：$path';
  }

  @override
  String get aboutPageExport => '导出诊断包';

  @override
  String get aboutPageExportDestination => '诊断包将保存至 Download/rdoc_diag_*.txt。';

  @override
  String aboutPageExportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get aboutPageExportNeedsModule => '完整诊断导出需要可连接的 API 3 模块。';

  @override
  String get aboutPageExporting => '正在导出…';

  @override
  String get aboutPageGroupBuildDetails => '详细构建参数';

  @override
  String get aboutPageLicenseNote =>
      'RenderDic 基于 RenderDoc（MIT 许可），感谢 Baldur Karlsson 及各位贡献者。';

  @override
  String get aboutPageLicenses => '开源许可（离线）';

  @override
  String aboutPageLicensesFailed(String error) {
    return '无法读取许可：$error';
  }

  @override
  String get aboutPageNotUpdated => '设备信息尚未更新';

  @override
  String aboutPageOpenFailed(String error) {
    return '无法打开项目地址：$error';
  }

  @override
  String get aboutPageParasiteProject => 'Parasite 项目';

  @override
  String get aboutPageProjectLicensesTitle => '项目与许可';

  @override
  String get aboutPageRefreshTooltip => '刷新信息';

  @override
  String get aboutPageRenderdicProject => 'RenderDic 项目';

  @override
  String get aboutPageRenderdocWebsite => 'RenderDoc 官网';

  @override
  String get aboutPageSectionAppModule => '应用与模块';

  @override
  String get aboutPageSectionAppModuleDesc => '版本、构建与捕获层信息';

  @override
  String get aboutPageSectionDevice => '设备与运行环境';

  @override
  String get aboutPageSectionDeviceDesc => '硬件、图形驱动与权限状态';

  @override
  String get aboutPageSupportDesc => '问题排查、项目源码与许可信息';

  @override
  String get aboutPageSupportTitle => '支持与开源';

  @override
  String get aboutPageTagline => '在 Android 上捕获、预览并导出 RenderDoc 帧。';

  @override
  String get aboutPageTitle => '关于';

  @override
  String aboutPageUpdatedAt(String time) {
    return '信息更新于 $time';
  }

  @override
  String get aboutPageUpdating => '正在更新，当前内容仍可查看。';

  @override
  String aboutPageVersionBuild(String build, String version) {
    return '版本 $version · 构建 $build';
  }

  @override
  String get aboutProvenanceMatchedRecord => '与当前 SO 哈希匹配的构建记录';

  @override
  String get aboutProvenanceMismatch => '不匹配（记录不属于当前 SO）';

  @override
  String get aboutProvenanceUnverifiable => '无法核验（SO 哈希不可用）';

  @override
  String get aboutProvenanceVerified => '已匹配 SHA-256';

  @override
  String aboutSizeMiB(String bytes, String mib) {
    return '$mib MiB（$bytes 字节）';
  }

  @override
  String aboutSummaryCollected(String time) {
    return '采集时间：$time';
  }

  @override
  String get aboutSummaryErrorsSection => '采集异常';

  @override
  String aboutSummaryRow(String label, String value) {
    return '$label：$value';
  }

  @override
  String get aboutSummaryTitle => 'Parasite 诊断摘要';

  @override
  String get aboutSupported => '支持';

  @override
  String get aboutUnavailable => '不可用';

  @override
  String get aboutUnknownAgentUnavailable => '未知（代理不可用）';

  @override
  String get aboutUnknownDeployedHash => '未知（投送哈希不可用）';

  @override
  String get aboutUnknownNotProvided => '未知（未提供）';

  @override
  String get aboutUnknownUnavailable => '未知（读取不可用）';

  @override
  String get aboutYes => '是';

  @override
  String get capturesCancel => '取消';

  @override
  String get capturesCancelExport => '取消导出';

  @override
  String get capturesCopyDirectoryPath => '复制目录路径';

  @override
  String get capturesCountUnit => '个产物';

  @override
  String get capturesDelete => '删除';

  @override
  String get capturesDeleteAll => '全部删除';

  @override
  String get capturesDeleteAllBody => '目标应用目录与归集目录下的所有 .rdc 会被删除，不可恢复。';

  @override
  String get capturesDeleteAllTitle => '删除全部产物？';

  @override
  String capturesDeleteOneBody(String name) {
    return '「$name」会被删除，不可恢复。';
  }

  @override
  String get capturesDeleteOneTitle => '删除该截帧？';

  @override
  String capturesDeleteRecordTooltip(String name) {
    return '删除记录 $name';
  }

  @override
  String get capturesDeleteSelectedBody => '选中的 .rdc 文件会被删除，不可恢复。';

  @override
  String capturesDeleteSelectedTitle(String count) {
    return '删除 $count 项产物？';
  }

  @override
  String capturesDeleteTooltip(String name) {
    return '删除 $name';
  }

  @override
  String capturesDeletedCount(String count) {
    return '已删除 $count 项';
  }

  @override
  String capturesDeletedWithFailures(String count, String names) {
    return '已删除 $count 项，失败：$names';
  }

  @override
  String get capturesEmpty => '还没有截帧产物';

  @override
  String capturesEnlargePreview(String name) {
    return '放大预览 $name';
  }

  @override
  String capturesExportCancelledForName(String name) {
    return '$name（已取消保存）';
  }

  @override
  String get capturesExportListSeparator => '；';

  @override
  String get capturesExportNoneSubmitted => '没有提交任何导出任务';

  @override
  String capturesExportQueued(String count) {
    return '已排队 $count 个导出任务';
  }

  @override
  String get capturesExportRecordDeleted => '已删除记录（导出文件保留）';

  @override
  String get capturesExportStarted => '导出任务已启动';

  @override
  String get capturesExportToDownload => '导出到 Download';

  @override
  String get capturesFileManagerOpened => '已打开文件管理器';

  @override
  String get capturesJobStateCancelled => '已取消';

  @override
  String get capturesJobStateCopying => '读取产物';

  @override
  String get capturesJobStateDone => '已完成';

  @override
  String get capturesJobStateError => '失败';

  @override
  String get capturesJobStatePublishing => '写入 Download';

  @override
  String get capturesJobStateQueued => '准备导出';

  @override
  String capturesMoreActionsTooltip(String name) {
    return '更多操作 $name';
  }

  @override
  String get capturesNameListSeparator => '、';

  @override
  String capturesNoSearchResults(String query) {
    return '没有匹配「$query」的产物';
  }

  @override
  String get capturesNotificationsOffBanner => '导出通知未开启 · 去设置（任务仍可运行）';

  @override
  String get capturesOpDeleteAll => '删除全部产物';

  @override
  String capturesOpDeleteItems(String count) {
    return '删除 $count 项产物';
  }

  @override
  String capturesOpDeleteRecord(String name) {
    return '删除导出记录 $name';
  }

  @override
  String capturesOpExportFile(String name) {
    return '导出 $name';
  }

  @override
  String capturesOpExportItems(String count) {
    return '导出 $count 项产物';
  }

  @override
  String capturesOpOpenFolder(String name) {
    return '打开 $name 所在文件夹';
  }

  @override
  String capturesOpShareFile(String name) {
    return '分享 $name';
  }

  @override
  String capturesOpShareItems(String count) {
    return '分享 $count 项产物';
  }

  @override
  String get capturesOpenDirectoryFailed => '无法打开目录';

  @override
  String get capturesOpenFolder => '打开所在文件夹';

  @override
  String get capturesRetryExport => '重试导出';

  @override
  String get capturesRetryFileMissing => '原文件已替换或删除，请重新选择文件';

  @override
  String get capturesRetryNoMatch => '历史记录无法唯一匹配，请在产物列表重新选择文件';

  @override
  String get capturesSaveCancelled => '已取消保存';

  @override
  String get capturesSearchHint => '搜索名称、应用或包名';

  @override
  String get capturesShare => '分享';

  @override
  String get capturesShareRdc => '分享 RDC';

  @override
  String get capturesShareStarted => '已调起系统分享';

  @override
  String capturesSourceLine(String file, String origin, String source) {
    return '来源：$source · $origin\n$file';
  }

  @override
  String get capturesSyncDone => '后台同步完成';

  @override
  String get capturesSyncFailed => '后台同步失败，已保留产物列表，可重新刷新';

  @override
  String get capturesSyncFailedShort => '后台同步失败，可重新刷新';

  @override
  String capturesSyncFailedWithError(String error) {
    return '后台同步失败：$error';
  }

  @override
  String get capturesSyncNotSubmitted => '后台同步未提交，已保留产物列表';

  @override
  String get capturesSyncPreparing => '正在准备后台同步…';

  @override
  String get capturesSyncProgressUnavailable => '暂时读不到同步进度，已保留产物列表';

  @override
  String get capturesSyncQueued => '后台同步已排队，产物列表仍可使用';

  @override
  String get capturesSyncResultUnavailable => '暂时读不到同步结果，已保留产物列表，可刷新查询';

  @override
  String get capturesSyncRunning => '正在后台同步';

  @override
  String capturesSyncRunningProgress(String count) {
    return '正在后台同步 · 已处理 $count 项';
  }

  @override
  String get capturesSyncStillRunning => '后台同步仍在进行，可刷新查询，已保留产物列表';

  @override
  String get capturesSyncStillRunningShort => '后台同步仍在进行，已保留产物列表';

  @override
  String get capturesUnknownSource => '来源未知';

  @override
  String get logAutoScroll => '自动滚动到末尾';

  @override
  String get logClearLog => '清空日志';

  @override
  String get logClearOutput => '清空输出';

  @override
  String get logLastResultTitle => '最近操作结果';

  @override
  String get logLayerLogTitle => '层日志';

  @override
  String logLineCount(String count) {
    return '$count 行';
  }

  @override
  String get logNoResult => '暂无操作结果';

  @override
  String get logOpenFolder => '日志文件夹';

  @override
  String get logReadingHint => '正在读取层日志（logcat 的 renderdoc 标签，需要 root）…';

  @override
  String get logSectionSubtitle => '操作结果与层日志';

  @override
  String get logSectionTitle => '日志与输出';

  @override
  String get logStart => '开始';

  @override
  String get logStartHint => '点「开始」读取层日志（logcat 的 renderdoc 标签，需要 root）';

  @override
  String get logStop => '停止';

  @override
  String get settingsAbout => '关于';

  @override
  String get settingsAboutDescription => '应用、模块信息与诊断';

  @override
  String get settingsAgent => '开机启动 root 代理';

  @override
  String get settingsAgentDescription => '后续开机时自动启动；关闭不会停止当前正在运行的代理';

  @override
  String get settingsFrida => '附加时部署 Frida';

  @override
  String get settingsFridaDescription =>
      '随捕获层一起部署反检测 Frida Gadget；文件名与端口每次附加随机轮换，实时端口见状态卡';

  @override
  String get settingsFridaMissingPayload =>
      '当前模块包体未打包 Frida 载荷（请先运行 scripts/fetch_frida_gadget.py 重新打包）';

  @override
  String get settingsFridaPortRoll => '每次附加随机 Frida 端口';

  @override
  String get settingsFridaPortRollDescription =>
      '每次附加在 27000-27999 中随机选端口；关闭则固定 27042';

  @override
  String get settingsFridaSection => 'Frida';

  @override
  String get settingsAppInfoSection => '应用信息';

  @override
  String get settingsAppearance => '外观';

  @override
  String get settingsAttachBehavior => '附加行为';

  @override
  String get settingsBackgroundNotifications => '后台与通知';

  @override
  String get settingsByteUnit => '字节';

  @override
  String get settingsCaptureFrames => '连续捕获帧数';

  @override
  String get settingsCaptureFramesDescription => '发起截帧请求后连续截帧的帧数，默认 1 帧';

  @override
  String settingsCaptureFramesValue(String count) {
    return '$count 帧';
  }

  @override
  String get settingsCaptureNotification => '截帧完成通知';

  @override
  String get settingsCaptureNotificationOff => '未开启 · 点击前往系统通知设置';

  @override
  String get settingsCaptureNotificationOn => '每个 RDC 一条通知，包含文件名与缩略图';

  @override
  String get settingsCaptureSection => '截帧捕获';

  @override
  String get settingsDayUnit => '天';

  @override
  String get settingsDecreaseCaptureFrames => '减少连续捕获帧数';

  @override
  String settingsDeployedTo(String target) {
    return '实际已投送 · $target';
  }

  @override
  String get settingsDeploymentInfo => '当前投送信息';

  @override
  String get settingsEffectiveTriggerMode => '实际触发方式';

  @override
  String settingsEffectiveTriggerUnavailable(String mode) {
    return '$mode · 属性截帧不可用，需要 bundled 扩展';
  }

  @override
  String get settingsEntryValidationPassed => '入口校验通过；协议待握手验证';

  @override
  String get settingsForceDebuggable => '设置调试属性';

  @override
  String get settingsForceDebuggableDescription =>
      '附加时设 ro.force.debuggable=1；关闭后附加时不修改该属性';

  @override
  String get settingsIncreaseCaptureFrames => '增加连续捕获帧数';

  @override
  String get settingsLayerLogCleanup => '层日志清理';

  @override
  String get settingsLayerLogCleanupDescription =>
      '超过保留天数的层会话日志在解除附加与开机时清理；0 = 不清理，每个游戏目录始终保留最新一份';

  @override
  String get settingsLayerLogKeep => '层日志保留天数';

  @override
  String settingsLayerScanFailed(String error) {
    return '扫描失败，可重试：$error';
  }

  @override
  String get settingsLayerSection => '捕获层管理';

  @override
  String get settingsLayerSource => '捕获层来源';

  @override
  String get settingsLayerSourceBundled => '内置 bundled · fork，随包分发';

  @override
  String get settingsLayerSourceExtended => '外部 extended · RenderDocCmd';

  @override
  String get settingsLayerSourceLocked => '来源已锁定';

  @override
  String get settingsLayerSourceLockedDescription => '请先解除全部目标附加并断开连接';

  @override
  String get settingsModuleStateUnavailable => '读不到模块状态：先在「控制」页确认 root 与模块是否正常';

  @override
  String get settingsNoUsableSo => '未扫描到可使用的 SO';

  @override
  String get settingsNotSelected => '未选择';

  @override
  String get settingsNotSupportedSocket => '不支持（使用 socket）';

  @override
  String settingsOpAgent(String value) {
    return '开机代理 = $value';
  }

  @override
  String get settingsOpSaveCompatibility => '保存兼容设置';

  @override
  String get settingsOpSwitchLayerSource => '切换捕获层来源';

  @override
  String settingsOpTriggerMode(String value) {
    return '触发方式 = $value';
  }

  @override
  String get settingsOverlayDefault => '默认（显示）';

  @override
  String get settingsOverlayForceShow => '强制显示';

  @override
  String get settingsOverlayHidden => '隐藏';

  @override
  String get settingsOverlayText => '层内文字显示';

  @override
  String get settingsOverlayUnavailable => '层内文字开关不可用';

  @override
  String get settingsOverlayUnavailableDescription =>
      '当前捕获层需要 bundled 扩展，原设置已保留';

  @override
  String get settingsPropTriggerSupport => '属性触发支持';

  @override
  String get settingsRenderDocSection => 'RenderDoc';

  @override
  String get settingsRescanExternal => '重新扫描外部来源';

  @override
  String get settingsRescanExternalDescription =>
      '每次注入前重新获取，不使用旧副本替代。协议 9 在连接时验证。';

  @override
  String get settingsRescanHint => '请重新扫描';

  @override
  String get settingsScanRenderDocCmd => '扫描 RenderDocCmd';

  @override
  String get settingsScanning => '扫描中…';

  @override
  String get settingsSelect => '选择';

  @override
  String get settingsSelectedRenderDocCmd => '所选 RenderDocCmd';

  @override
  String get settingsSelectedSo => '所选 SO';

  @override
  String get settingsSettingsGate => '写入 GPU 调试设置';

  @override
  String get settingsSettingsGateDescription =>
      '附加时写入 gpu_debug_* settings；关闭后附加时不写入';

  @override
  String get settingsSupported => '支持';

  @override
  String get settingsSystemNotificationSettings => '系统通知设置';

  @override
  String get settingsSystemNotificationSettingsDescription => '管理通知权限与通知渠道';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeMode => '主题模式';

  @override
  String get settingsThemeSaveFailed => '主题保存失败，请重试';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get settingsTriggerAuto => '自动（优先 socket，失败时回退属性）';

  @override
  String get settingsTriggerMode => '触发方式';

  @override
  String get settingsTriggerProp => '属性（debug.rdc.capturenow）';

  @override
  String get settingsTriggerSocket => 'socket（模块里的 rdoc-trigger）';

  @override
  String get settingsTriggerWait => '写入等待时间上限';

  @override
  String get appActionsSection => '操作';

  @override
  String get appCaptureFileMissing => '该截帧文件已删除或暂时无法读取';

  @override
  String get appChooseApp => '选择应用';

  @override
  String get appClosePreview => '关闭预览';

  @override
  String get appDefaultShown => '默认（显示）';

  @override
  String get appDelete => '删除';

  @override
  String get appDetailControlPort => 'target control 端口';

  @override
  String get appDetailInstallFs => '安装文件系统';

  @override
  String get appDetailInstaller => '安装来源';

  @override
  String get appDetailLayerFile => '层文件';

  @override
  String get appDetailLayerSha => '层 SHA256';

  @override
  String get appDetailPairip => 'PairIP 校验';

  @override
  String get appDetailPropTrigger => '属性触发支持';

  @override
  String get appDetailTargetLibDir => '目标 lib 目录';

  @override
  String get appDisarmBeforeSwitch => '请先解除附加再切换目标';

  @override
  String get appExitSelection => '退出多选';

  @override
  String get appExportToDownload => '导出到 Download';

  @override
  String appLastValidStatus(String time) {
    return '最近有效状态：$time';
  }

  @override
  String get appLaunchApp => '启动应用';

  @override
  String get appLaunchConfigSection => '启动配置';

  @override
  String appLoadAppsFailed(String error) {
    return '读取应用列表失败：$error';
  }

  @override
  String get appModuleBusy => '模块正在执行其他操作';

  @override
  String get appNoMatchingApps => '没有匹配的应用';

  @override
  String get appNoTargetChosen => '尚未选择目标';

  @override
  String get appOpLaunchTarget => '启动目标';

  @override
  String get appOpSaveLaunchActivity => '保存启动 Activity';

  @override
  String appOpSetTarget(String pkg) {
    return '设置目标 $pkg';
  }

  @override
  String get appOverlayToggle => '悬浮窗';

  @override
  String appProgressWithRequest(String message, String requestId) {
    return '$message（$requestId）';
  }

  @override
  String get appPropTriggerUnsupported =>
      '当前层不支持属性触发（debug.rdoc.capturenow），截帧会自动回退到 socket 方式。要启用属性触发，把新的层 .so 放进模块 tools/ 后重新附加。';

  @override
  String get appRefreshStatus => '刷新状态';

  @override
  String get appSearchAppsHint => '搜索应用名或包名';

  @override
  String get appSelectAllToggle => '全选 / 取消全选';

  @override
  String appSelectedCount(String count) {
    return '已选 $count 项';
  }

  @override
  String get appShare => '分享';

  @override
  String get appStatusDetails => '状态明细';

  @override
  String get appTabArtifacts => '产物';

  @override
  String get appTabControl => '控制';

  @override
  String get appTabSettings => '设置';

  @override
  String get commonBusyRetry => '正在执行上一操作，完成后请重新操作';

  @override
  String get commonCancel => '取消';

  @override
  String commonExecError(String error) {
    return '执行异常：$error';
  }

  @override
  String get commonInProgress => '进行中…';

  @override
  String get commonNo => '否';

  @override
  String commonNoOutputExitCode(String code) {
    return '(无输出，退出码 $code)';
  }

  @override
  String commonRefreshFailed(String error) {
    return '刷新失败：$error';
  }

  @override
  String get commonUnknown => '未知';

  @override
  String get commonYes => '是';

  @override
  String get controlArm => '附加';

  @override
  String get controlArmed => '已附加';

  @override
  String get controlArming => '正在附加…';

  @override
  String get controlCapture => '截帧';

  @override
  String controlCaptureFrames(String frames) {
    return '截帧 $frames 帧';
  }

  @override
  String controlChipCaptures(String count) {
    return '产物 $count';
  }

  @override
  String controlChipModule(String version) {
    return '模块 $version';
  }

  @override
  String controlChipFrida(String port) {
    return 'Frida $port';
  }

  @override
  String controlChipTrigger(String mode) {
    return '触发 $mode';
  }

  @override
  String get controlDisarm => '解除';

  @override
  String get controlDisarming => '正在解除…';

  @override
  String get controlNoTargetSelected => '未选择目标应用';

  @override
  String get controlNotArmed => '未附加';

  @override
  String controlOverlayFailed(String error) {
    return '悬浮窗操作失败：$error';
  }

  @override
  String get controlOverlayNotStarted => '悬浮窗未启动，请检查悬浮窗授权';

  @override
  String get controlOverlayNotStopped => '悬浮窗尚未停止，请重试';

  @override
  String controlOverlayStartFailed(String error) {
    return '悬浮窗未启动：$error';
  }

  @override
  String get controlOverlayStarted => '悬浮窗已启动：小球可拖动，点开是操作面板';

  @override
  String get controlOverlayStarting => '正在启动悬浮窗…';

  @override
  String get controlOverlayStopped => '悬浮窗已停止';

  @override
  String get controlOverlayStopping => '正在停止悬浮窗…';

  @override
  String get controlStatusUnknown => '状态未知';

  @override
  String get controlTargetNoneOrUninstalled => '未安装或未选择目标';

  @override
  String get controlTargetNotInstalled => '目标未安装';

  @override
  String controlTargetRunning(String pid) {
    return '目标运行中 · pid $pid';
  }

  @override
  String get controlTargetStopped => '目标未运行';

  @override
  String get repairBannerText => '检测到增量安装：目标 lib 目录不可写，附加无法完成';

  @override
  String get repairBusyHint => '修复期间无法附加或截帧；完成后请手动点击「附加」';

  @override
  String repairConfirmIntro(String fs) {
    return '目标是 Play 流式安装（$fs），应用 lib 目录不可写，附加会失败。\n\n修复方式：把当前已安装的 APK 完整重装一遍——保留应用数据，无需重新下载，但需要约 2 倍安装包大小的临时空间。';
  }

  @override
  String get repairConfirmKeepPower => '开始后请保持设备通电，流程结束前不要强行重启。';

  @override
  String get repairConfirmPairipKnown => '该应用带 PairIP 启动校验';

  @override
  String get repairConfirmPairipUnknown => '该应用的 PairIP 状态未知';

  @override
  String repairConfirmSpoofWarning(String pairip) {
    return '$pairip：重装可能改写安装来源，届时需要恢复，期间系统界面会黑屏约 30–60 秒，本应用会被系统关闭，完成后重新打开即可。';
  }

  @override
  String get repairConfirmTitle => '检测到增量安装';

  @override
  String repairDetectedRunning(String phase) {
    return '检测到进行中的安装修复：$phase';
  }

  @override
  String repairErrorSuffix(String error) {
    return '（$error）';
  }

  @override
  String repairFailed(String error) {
    return '安装修复失败：$error';
  }

  @override
  String get repairIncrementalHint => '检测到增量安装：点下方「修复安装」自动处理。';

  @override
  String get repairInstallAction => '修复安装';

  @override
  String repairNotStarted(String message) {
    return '安装修复未执行\n$message';
  }

  @override
  String get repairPrecheckRunning => '安装修复：预检…';

  @override
  String repairProgress(String phase) {
    return '安装修复：$phase';
  }

  @override
  String repairProgressPercent(String percent, String phase) {
    return '安装修复：$phase$percent';
  }

  @override
  String repairProgressWithPercent(String percent, String phase) {
    return '安装修复：$phase $percent%';
  }

  @override
  String get repairStart => '开始修复';

  @override
  String repairStarted(String apks, String sizeMb) {
    return '安装修复已启动：$apks 个安装包，共 $sizeMb MB';
  }

  @override
  String get repairStartedSpoofNote => '；重装后如安装来源被改写将自动恢复，期间系统界面会黑屏约半分钟';

  @override
  String get repairTimedOut => '安装修复超时未完成：请检查设备状态后重试，或通过 CLI 查看 repair status';

  @override
  String get previewSimulatedPlaceholder => '模拟预览';

  @override
  String get commonSecondsUnit => '秒';

  @override
  String settingsNumberConfirm(String label) {
    return '确定$label';
  }

  @override
  String get settingsNumberUnsaved => '尚未保存';
}
