package com.rdcparasite.console

import android.content.Context
import java.util.Locale

/**
 * Every user-visible string the native Android layer owns: notifications, the floating overlay,
 * the status summary, and the error/prompt text the native bridge returns to Flutter.
 *
 * Not a message: agent stdout/stderr, JSON fields, file paths, logcat lines and protocol tokens
 * (`Presenting`, `PID`, `API 4`, `key=value`). Those stay exactly as the module prints them.
 *
 * Usage:
 *   NativeStrings.t(this, Msg.overlayButtonArm)              // this: Context
 *   NativeStrings.t(ctx, Msg.captureNotificationTitle, app)  // %1$s-style arguments
 *   NativeStrings.t(Msg.bridgeUnknown)                       // context taken from AppLocale
 *
 * The language comes from [AppLocale] (`en` / `zh` / `ja`, `system` resolved from the device
 * locales), so a language change re-reads it on the next call - call sites do not cache strings.
 */
enum class Msg {
    // ---------------------------------------------------------------- shared
    commonActivityClosed,
    commonOtherClient,

    // ---------------------------------------------------------------- ModuleChannel (bridge to Dart)
    moduleActivityClosedRetry,
    modulePickerBusy,
    moduleSaveDialogBusy,
    moduleThemeSaveFailed,
    moduleLanguageSaveFailed,
    moduleShareChooserTitle,
    moduleCaptureMissing,
    modulePathOutsideCapture,
    moduleNoParentFolder,
    moduleLogFolderMissing,
    moduleFolderUnresolved,
    moduleBrowseFailed,
    moduleBrowseFailedDetail,

    // ---------------------------------------------------------------- CaptureNotifications
    captureChannelName,
    captureChannelDescription,
    captureNotificationTitle,

    // ---------------------------------------------------------------- NotificationPermission
    notificationPermissionBusy,

    // ---------------------------------------------------------------- ThumbnailCache
    thumbnailMissingId,
    thumbnailEmpty,
    thumbnailSaveFailed,

    // ---------------------------------------------------------------- WallpaperStore
    wallpaperSaveSettingsFailed,
    wallpaperChooseFirst,
    wallpaperCreateFolderFailed,
    wallpaperReadFailed,
    wallpaperTooLarge,
    wallpaperInvalidFormat,
    wallpaperDecodeFailed,
    wallpaperWriteFailed,

    // ---------------------------------------------------------------- EnvironmentInfo
    environmentReadTimeout,
    environmentGraphicsSource,

    // ---------------------------------------------------------------- AgentClient
    agentArgsNewline,
    agentRealtimeNotReady,
    agentQueueTimeout,
    agentInterrupted,
    agentNeedsStatus,
    agentRealtimeDown,
    agentDeadline,
    agentSubmitFailed,
    agentBadResponse,
    agentTimeout,
    agentInterruptedAfterSubmit,

    // ---------------------------------------------------------------- RealtimeClient
    realtimeSubmitting,
    realtimeAccepted,
    realtimeSent,
    realtimeResultConfirmed,
    realtimeResultConfirmedPrefix,
    realtimeDeadline,
    realtimeSubmitFailed,
    realtimeBadResponse,
    realtimeUnconfirmed,
    realtimeInterrupted,
    realtimeFailure,

    // ---------------------------------------------------------------- CaptureExportService
    exportCannotDeleteActive,
    exportMissingCaptureId,
    exportNoSpace,
    exportChannelName,
    exportPreparing,
    exportNotificationTitle,
    exportProgressCopying,
    exportProgressPublishing,
    exportCancelled,
    exportReadFailed,
    exportPartSizeMismatch,
    exportCreateDownloadFailed,
    exportNeedSystemSaver,
    exportSizeMismatch,
    exportShaMismatch,
    exportVerifyFailed,

    // ---------------------------------------------------------------- OverlayBridge (status summary)
    bridgeTargetUnknown,
    bridgeFrozen,
    bridgeConnected,
    bridgeConnecting,
    bridgeBusy,
    bridgeStatusReadFailed,
    bridgeDisconnected,
    bridgeApiUnsupported,
    bridgeApiNotPresenting,
    bridgeWaitingApis,
    bridgeWaitingReport,
    bridgeSourceUnknown,
    bridgeArmedUnknown,
    bridgeArmed,
    bridgeDisarmed,
    bridgeUnknown,
    bridgeUpdatedAt,
    bridgeReadErrorKept,
    bridgeSummary,
    bridgeParseFailed,

    // ---------------------------------------------------------------- OverlayService (panel + notification)
    overlayChannelName,
    overlayChannelDescription,
    overlayNotificationTitle,
    overlayNotificationText,
    overlayStopAction,
    overlayNoConnection,
    overlayRefreshing,
    overlayPanelCreateFailed,
    overlayCapturingRetry,
    overlayBusyRetry,
    overlayDisarmNotice,
    overlayDisarmStarting,
    overlayDisarmCountdown,
    overlayDisarmNoticeFailed,
    overlayDisarmNow,
    overlayCommandSent,
    overlayCommandNoOutput,
    overlayCommandRunning,
    overlayCaptureBusy,
    overlayTargetFrozen,
    overlayRealtimeNotReady,
    overlayConnectFirst,
    overlaySelectingCapturing,
    overlaySelectingBusy,
    overlayTakeoverTitle,
    overlayTakeoverMessage,
    overlayWaitForProcess,
    overlayChooseProcessTitle,
    overlayDialogFailed,
    overlayPreviousBusy,
    overlayAlreadyConnected,
    overlayCandidateFrozen,
    overlayConnecting,
    overlayButtonArm,
    overlayButtonDisarm,
    overlayButtonLaunch,
    overlayButtonCapture,
    overlayButtonConnect,
    overlayButtonDisconnect,
    overlayButtonNextWindow,
    overlayButtonCollapse,
    overlayButtonHide,
    overlayButtonRefresh,
    overlayButtonTakeover,
    overlayButtonOtherProcess,
    overlayButtonCancel,
    overlayLabelConnect,
    overlayLabelCycle,
}

object NativeStrings {

    /** Resolves the language from [AppLocale]'s application context (see [AppLocale.load]). */
    fun t(key: Msg, vararg args: Any?): String = t(null, key, *args)

    /**
     * Formats [key] in the app language. Arguments replace `%1$s`, `%2$s`, ... placeholders in the
     * same order they are passed; a literal `%` in a translation is written `%%`.
     */
    fun t(context: Context?, key: Msg, vararg args: Any?): String {
        val format = when (AppLocale.resolved(context)) {
            "zh" -> zh(key)
            "ja" -> ja(key)
            else -> en(key)
        }
        return String.format(Locale.ROOT, format, *args)
    }

    // Missing translations do not compile: each table is an exhaustive `when (key)` over [Msg].

    private fun en(key: Msg): String = when (key) {
        Msg.commonActivityClosed -> "The activity was closed"
        Msg.commonOtherClient -> "another client"

        Msg.moduleActivityClosedRetry -> "The activity was closed; try again"
        Msg.modulePickerBusy -> "The image picker is already open"
        Msg.moduleSaveDialogBusy -> "The save dialog is already open"
        Msg.moduleThemeSaveFailed -> "Saving the theme failed"
        Msg.moduleLanguageSaveFailed -> "Saving the language failed"
        Msg.moduleShareChooserTitle -> "Share RDC"
        Msg.moduleCaptureMissing -> "The capture does not exist, was moved, or file access is restricted; copy the folder path and open it there"
        Msg.modulePathOutsideCapture -> "The path is outside the capture folder"
        Msg.moduleNoParentFolder -> "The folder has no parent directory"
        Msg.moduleLogFolderMissing -> "The log folder has not been created yet; open the layer log once first"
        Msg.moduleFolderUnresolved -> "Cannot locate the folder"
        Msg.moduleBrowseFailed -> "Cannot browse this folder; copy the path and open it in a file manager"
        Msg.moduleBrowseFailedDetail -> "Cannot browse this folder; copy the path and open it in a file manager: %1\$s"

        Msg.captureChannelName -> "Capture complete"
        Msg.captureChannelDescription -> "File names and thumbnails for completed captures"
        Msg.captureNotificationTitle -> "Capture complete: %1\$s"

        Msg.notificationPermissionBusy -> "A notification permission request is already in progress"

        Msg.thumbnailMissingId -> "Missing capture ID; refresh the list"
        Msg.thumbnailEmpty -> "The thumbnail is empty"
        Msg.thumbnailSaveFailed -> "Cannot save the thumbnail"

        Msg.wallpaperSaveSettingsFailed -> "Cannot save the wallpaper settings"
        Msg.wallpaperChooseFirst -> "Choose a background image first"
        Msg.wallpaperCreateFolderFailed -> "Cannot create the wallpaper folder"
        Msg.wallpaperReadFailed -> "Cannot read the background image"
        Msg.wallpaperTooLarge -> "The image is larger than 32 MB; choose a smaller one"
        Msg.wallpaperInvalidFormat -> "Choose a valid JPEG, PNG or WebP image"
        Msg.wallpaperDecodeFailed -> "Cannot decode the background image"
        Msg.wallpaperWriteFailed -> "Cannot save the background image"

        Msg.environmentReadTimeout -> "Read timed out"
        Msg.environmentGraphicsSource -> "Android system properties / PackageManager feature declarations"

        Msg.agentArgsNewline -> "Request arguments cannot contain line breaks"
        Msg.agentRealtimeNotReady -> "The realtime control service is not ready; nothing was submitted - refresh or try again shortly"
        Msg.agentQueueTimeout -> "Timed out waiting for the request queue; nothing was submitted"
        Msg.agentInterrupted -> "Waiting was interrupted; nothing was submitted"
        Msg.agentNeedsStatus -> "The previous operation is unconfirmed; refresh the status first - it will not be resent"
        Msg.agentRealtimeDown -> "The realtime control service is not running; refresh the status or reboot the device and try again"
        Msg.agentDeadline -> "The request deadline passed; nothing was submitted"
        Msg.agentSubmitFailed -> "Cannot submit the agent request"
        Msg.agentBadResponse -> "Malformed agent response"
        Msg.agentTimeout -> "The agent request timed out; the submitted operation may still be running. It was not retried automatically - refresh to confirm"
        Msg.agentInterruptedAfterSubmit -> "Waiting was interrupted; the submitted operation was not retried automatically"

        Msg.realtimeSubmitting -> "Submitting"
        Msg.realtimeAccepted -> "Request accepted"
        Msg.realtimeSent -> "Command sent"
        Msg.realtimeResultConfirmed -> "Result confirmed: %1\$s"
        Msg.realtimeResultConfirmedPrefix -> "Result confirmed"
        Msg.realtimeDeadline -> "The request expired; nothing was submitted"
        Msg.realtimeSubmitFailed -> "Cannot submit the realtime request"
        Msg.realtimeBadResponse -> "Malformed realtime response for request %1\$s"
        Msg.realtimeUnconfirmed -> "Realtime result unconfirmed (%1\$s); the operation may still be running and was not resent - refresh the status"
        Msg.realtimeInterrupted -> "Waiting interrupted (%1\$s); the submitted operation was not resent"
        Msg.realtimeFailure -> "%1\$s (request %2\$s)"

        Msg.exportCannotDeleteActive -> "The job is still running; cancel the export first"
        Msg.exportMissingCaptureId -> "Choose a file that has a capture ID"
        Msg.exportNoSpace -> "Not enough space: staging and exporting needs room for two copies"
        Msg.exportChannelName -> "RDC export"
        Msg.exportPreparing -> "Preparing export"
        Msg.exportNotificationTitle -> "Parasite export"
        Msg.exportProgressCopying -> "Reading capture %1\$s%%"
        Msg.exportProgressPublishing -> "Writing to Download %1\$s%%"
        Msg.exportCancelled -> "Cancelled"
        Msg.exportReadFailed -> "Reading the capture failed: %1\$s"
        Msg.exportPartSizeMismatch -> "Staged file size mismatch"
        Msg.exportCreateDownloadFailed -> "Cannot create the download file"
        Msg.exportNeedSystemSaver -> "The system file saver must pick a destination"
        Msg.exportSizeMismatch -> "Export size mismatch"
        Msg.exportShaMismatch -> "Export SHA-256 mismatch"
        Msg.exportVerifyFailed -> "Verification after writing failed"

        Msg.bridgeTargetUnknown -> "Target state unknown"
        Msg.bridgeFrozen -> "PID %1\$s is frozen by the system; bring it back to the foreground"
        Msg.bridgeConnected -> "Connected to PID %1\$s"
        Msg.bridgeConnecting -> "Connecting"
        Msg.bridgeBusy -> "The previous connection is held by %1\$s"
        Msg.bridgeStatusReadFailed -> "Cannot read the connection state"
        Msg.bridgeDisconnected -> "Not connected"
        Msg.bridgeApiUnsupported -> "Capture unsupported"
        Msg.bridgeApiNotPresenting -> "Not presenting"
        Msg.bridgeWaitingApis -> "Waiting for the API report"
        Msg.bridgeWaitingReport -> "Waiting for a report"
        Msg.bridgeSourceUnknown -> "Source unknown"
        Msg.bridgeArmedUnknown -> "Arm state unknown"
        Msg.bridgeArmed -> "Armed"
        Msg.bridgeDisarmed -> "Not armed"
        Msg.bridgeUnknown -> "Unknown"
        Msg.bridgeUpdatedAt -> "\nUpdated %1\$s"
        Msg.bridgeReadErrorKept -> " · Status read failed; showing the last known state: %1\$s"
        Msg.bridgeSummary -> "Capture layer %1\$s\n%2\$s  %3\$s\n%4\$s · Capturable windows %5\$s\n%6\$s\nCaptures %7\$s%8\$s"
        Msg.bridgeParseFailed -> "Cannot parse the state"

        Msg.overlayChannelName -> "Overlay"
        Msg.overlayChannelDescription -> "Parasite overlay is running"
        Msg.overlayNotificationTitle -> "Parasite overlay"
        Msg.overlayNotificationText -> "Tap to return to the app, or close the overlay here"
        Msg.overlayStopAction -> "Close overlay"
        Msg.overlayNoConnection -> "There is no target connection; auto-reconnect is now off"
        Msg.overlayRefreshing -> "Refreshing state…"
        Msg.overlayPanelCreateFailed -> "Cannot create the overlay panel: %1\$s"
        Msg.overlayCapturingRetry -> "A capture is running; try again when it finishes"
        Msg.overlayBusyRetry -> "The previous operation is still running; try again shortly"
        Msg.overlayDisarmNotice -> "The app will be stopped in 3 seconds"
        Msg.overlayDisarmStarting -> "Stopping the app and disarming in 3 seconds…"
        Msg.overlayDisarmCountdown -> "Stopping the app and disarming in %1\$s s…"
        Msg.overlayDisarmNoticeFailed -> "Disarm skipped: cannot show the exit notice - try again"
        Msg.overlayDisarmNow -> "0 s · Stopping the app and disarming…"
        Msg.overlayCommandSent -> "Command sent · PID %1\$s"
        Msg.overlayCommandNoOutput -> "%1\$s: no output"
        Msg.overlayCommandRunning -> "%1\$s …"
        Msg.overlayCaptureBusy -> "An operation is running; capture again after it finishes"
        Msg.overlayTargetFrozen -> "The target process is frozen; bring the target back to the foreground first"
        Msg.overlayRealtimeNotReady -> "The realtime control service is not ready; refresh or try again shortly"
        Msg.overlayConnectFirst -> "Connect to a capturable process first"
        Msg.overlaySelectingCapturing -> "A capture is running; choose again when it finishes"
        Msg.overlaySelectingBusy -> "An operation is running; choose the process again after it finishes"
        Msg.overlayTakeoverTitle -> "Take over the connection"
        Msg.overlayTakeoverMessage -> "The previous session found %1\$s using this process. Taking over disconnects it - continue?"
        Msg.overlayWaitForProcess -> "Waiting for the target process to start and open the RenderDoc socket"
        Msg.overlayChooseProcessTitle -> "Select a RenderDoc process (%1\$s)"
        Msg.overlayDialogFailed -> "Cannot show the chooser: %1\$s"
        Msg.overlayPreviousBusy -> "The previous operation is still running; choose again after it finishes"
        Msg.overlayAlreadyConnected -> "Already connected to this process"
        Msg.overlayCandidateFrozen -> "PID %1\$s is frozen; bring the target back to the foreground first"
        Msg.overlayConnecting -> "Connecting to PID %1\$s…"
        Msg.overlayButtonArm -> "Arm"
        Msg.overlayButtonDisarm -> "Disarm"
        Msg.overlayButtonLaunch -> "Launch"
        Msg.overlayButtonCapture -> "Capture"
        Msg.overlayButtonConnect -> "Connect"
        Msg.overlayButtonDisconnect -> "Disconnect"
        Msg.overlayButtonNextWindow -> "Next window"
        Msg.overlayButtonCollapse -> "Collapse"
        Msg.overlayButtonHide -> "Hide"
        Msg.overlayButtonRefresh -> "Refresh"
        Msg.overlayButtonTakeover -> "Take over"
        Msg.overlayButtonOtherProcess -> "Other process"
        Msg.overlayButtonCancel -> "Cancel"
        Msg.overlayLabelConnect -> "Connect"
        Msg.overlayLabelCycle -> "Cycle"
    }

    private fun zh(key: Msg): String = when (key) {
        Msg.commonActivityClosed -> "Activity 已清理"
        Msg.commonOtherClient -> "其他客户端"

        Msg.moduleActivityClosedRetry -> "Activity 已清理，请重试"
        Msg.modulePickerBusy -> "图片选择器已打开"
        Msg.moduleSaveDialogBusy -> "保存对话框已打开"
        Msg.moduleThemeSaveFailed -> "主题保存失败"
        Msg.moduleLanguageSaveFailed -> "语言保存失败"
        Msg.moduleShareChooserTitle -> "分享 RDC"
        Msg.moduleCaptureMissing -> "产物不存在、已移动或文件访问受系统限制，可复制目录路径后打开"
        Msg.modulePathOutsideCapture -> "路径不在产物目录内"
        Msg.moduleNoParentFolder -> "无上级目录"
        Msg.moduleLogFolderMissing -> "日志目录尚未生成，请先打开一次层日志"
        Msg.moduleFolderUnresolved -> "无法定位目录"
        Msg.moduleBrowseFailed -> "无法浏览该目录，可复制路径后在文件管理器中打开"
        Msg.moduleBrowseFailedDetail -> "无法浏览该目录，可复制路径后在文件管理器中打开：%1\$s"

        Msg.captureChannelName -> "截帧完成"
        Msg.captureChannelDescription -> "截帧完成后的文件名和缩略图"
        Msg.captureNotificationTitle -> "截帧 %1\$s 已完成"

        Msg.notificationPermissionBusy -> "通知权限请求正在进行"

        Msg.thumbnailMissingId -> "缺少捕获 ID，请刷新列表"
        Msg.thumbnailEmpty -> "缩略图为空"
        Msg.thumbnailSaveFailed -> "无法保存缩略图"

        Msg.wallpaperSaveSettingsFailed -> "无法保存壁纸设置"
        Msg.wallpaperChooseFirst -> "请先选择背景图片"
        Msg.wallpaperCreateFolderFailed -> "无法创建壁纸目录"
        Msg.wallpaperReadFailed -> "无法读取背景图片"
        Msg.wallpaperTooLarge -> "图片超过 32 MB，请选择较小的图片"
        Msg.wallpaperInvalidFormat -> "请选择有效的 JPEG、PNG 或 WebP 图片"
        Msg.wallpaperDecodeFailed -> "无法解码背景图片"
        Msg.wallpaperWriteFailed -> "无法保存背景图片"

        Msg.environmentReadTimeout -> "读取超时"
        Msg.environmentGraphicsSource -> "Android 系统属性 / PackageManager 功能声明"

        Msg.agentArgsNewline -> "请求参数不能含换行"
        Msg.agentRealtimeNotReady -> "实时控制服务暂未就绪；未提交操作，请刷新或稍后重试"
        Msg.agentQueueTimeout -> "等待请求队列超时，尚未提交操作"
        Msg.agentInterrupted -> "等待已中断，尚未提交操作"
        Msg.agentNeedsStatus -> "上次操作未确认，请先刷新状态；不会重发操作"
        Msg.agentRealtimeDown -> "实时控制服务未运行，请刷新状态或重启设备后再试"
        Msg.agentDeadline -> "请求截止时间已到，尚未提交操作"
        Msg.agentSubmitFailed -> "无法提交代理请求"
        Msg.agentBadResponse -> "代理响应格式错误"
        Msg.agentTimeout -> "代理请求超时；已提交操作可能仍在执行，未自动重试，请刷新状态确认"
        Msg.agentInterruptedAfterSubmit -> "等待已中断；已提交操作未自动重试"

        Msg.realtimeSubmitting -> "正在提交"
        Msg.realtimeAccepted -> "请求已受理"
        Msg.realtimeSent -> "命令已发送"
        Msg.realtimeResultConfirmed -> "结果已确认：%1\$s"
        Msg.realtimeResultConfirmedPrefix -> "结果已确认"
        Msg.realtimeDeadline -> "请求已过期，尚未提交操作"
        Msg.realtimeSubmitFailed -> "无法提交实时请求"
        Msg.realtimeBadResponse -> "实时响应格式错误，请求 %1\$s"
        Msg.realtimeUnconfirmed -> "实时请求结果未确认（%1\$s）；操作可能仍在执行，未重发，请刷新状态"
        Msg.realtimeInterrupted -> "等待中断（%1\$s）；已提交操作未重发"
        Msg.realtimeFailure -> "%1\$s（请求 %2\$s）"

        Msg.exportCannotDeleteActive -> "任务仍在进行，请先取消导出"
        Msg.exportMissingCaptureId -> "请选择带有捕获 ID 的文件"
        Msg.exportNoSpace -> "空间不足：需要暂存与导出两份产物"
        Msg.exportChannelName -> "RDC 导出"
        Msg.exportPreparing -> "准备导出"
        Msg.exportNotificationTitle -> "Parasite 导出"
        Msg.exportProgressCopying -> "读取产物 %1\$s%%"
        Msg.exportProgressPublishing -> "写入 Download %1\$s%%"
        Msg.exportCancelled -> "已取消"
        Msg.exportReadFailed -> "读取产物失败：%1\$s"
        Msg.exportPartSizeMismatch -> "暂存文件大小不一致"
        Msg.exportCreateDownloadFailed -> "无法创建下载文件"
        Msg.exportNeedSystemSaver -> "需要系统文件保存器选择目标"
        Msg.exportSizeMismatch -> "导出大小不一致"
        Msg.exportShaMismatch -> "导出 SHA-256 不一致"
        Msg.exportVerifyFailed -> "写入后校验失败"

        Msg.bridgeTargetUnknown -> "目标状态未知"
        Msg.bridgeFrozen -> "PID %1\$s 被系统冻结，请恢复前台"
        Msg.bridgeConnected -> "已连接 PID %1\$s"
        Msg.bridgeConnecting -> "连接中"
        Msg.bridgeBusy -> "上次连接被 %1\$s 占用"
        Msg.bridgeStatusReadFailed -> "连接状态读取失败"
        Msg.bridgeDisconnected -> "未连接"
        Msg.bridgeApiUnsupported -> "不支持捕获"
        Msg.bridgeApiNotPresenting -> "未 Present"
        Msg.bridgeWaitingApis -> "等待 API 上报"
        Msg.bridgeWaitingReport -> "等待上报"
        Msg.bridgeSourceUnknown -> "来源未知"
        Msg.bridgeArmedUnknown -> "附加状态未知"
        Msg.bridgeArmed -> "已附加"
        Msg.bridgeDisarmed -> "未附加"
        Msg.bridgeUnknown -> "未知"
        Msg.bridgeUpdatedAt -> "\n更新 %1\$s"
        Msg.bridgeReadErrorKept -> " · 通信读取失败，保留最近状态：%1\$s"
        Msg.bridgeSummary -> "捕获层 %1\$s\n%2\$s  %3\$s\n%4\$s · 可捕获窗口 %5\$s\n%6\$s\n产物 %7\$s%8\$s"
        Msg.bridgeParseFailed -> "状态解析失败"

        Msg.overlayChannelName -> "悬浮窗"
        Msg.overlayChannelDescription -> "Parasite 悬浮窗运行中"
        Msg.overlayNotificationTitle -> "Parasite 悬浮窗"
        Msg.overlayNotificationText -> "点通知回到应用，或在这里关闭悬浮窗"
        Msg.overlayStopAction -> "关闭悬浮窗"
        Msg.overlayNoConnection -> "当前没有目标连接，自动重连已关闭"
        Msg.overlayRefreshing -> "正在刷新状态…"
        Msg.overlayPanelCreateFailed -> "无法创建悬浮面板：%1\$s"
        Msg.overlayCapturingRetry -> "正在截帧，完成后请重新操作"
        Msg.overlayBusyRetry -> "正在执行上一操作，请稍后重新操作"
        Msg.overlayDisarmNotice -> "3 秒后将结束该应用进程"
        Msg.overlayDisarmStarting -> "3 秒后结束应用并解除附加…"
        Msg.overlayDisarmCountdown -> "%1\$s 秒后结束应用并解除附加…"
        Msg.overlayDisarmNoticeFailed -> "未执行解除：无法显示退出提示，请重试"
        Msg.overlayDisarmNow -> "0 秒 · 正在结束应用并解除附加…"
        Msg.overlayCommandSent -> "命令已发送 · PID %1\$s"
        Msg.overlayCommandNoOutput -> "%1\$s：无输出"
        Msg.overlayCommandRunning -> "%1\$s …"
        Msg.overlayCaptureBusy -> "正在执行操作，完成后请重新截帧"
        Msg.overlayTargetFrozen -> "目标进程被系统冻结，请先恢复目标前台"
        Msg.overlayRealtimeNotReady -> "实时控制服务暂未就绪，请刷新或稍后重试"
        Msg.overlayConnectFirst -> "请先连接可捕获的进程"
        Msg.overlaySelectingCapturing -> "正在截帧，完成后请重新选择"
        Msg.overlaySelectingBusy -> "正在执行操作，完成后请重新选择进程"
        Msg.overlayTakeoverTitle -> "接管连接"
        Msg.overlayTakeoverMessage -> "上次连接检测到 %1\$s 占用该进程。接管会断开它的连接，是否继续？"
        Msg.overlayWaitForProcess -> "等待目标进程启动并建立 RenderDoc socket"
        Msg.overlayChooseProcessTitle -> "选择 RenderDoc 进程 (%1\$s)"
        Msg.overlayDialogFailed -> "无法显示选择窗口：%1\$s"
        Msg.overlayPreviousBusy -> "正在执行上一操作，完成后请重新选择"
        Msg.overlayAlreadyConnected -> "已连接此进程"
        Msg.overlayCandidateFrozen -> "PID %1\$s 被系统冻结，请先恢复目标前台"
        Msg.overlayConnecting -> "正在连接 PID %1\$s…"
        Msg.overlayButtonArm -> "附加"
        Msg.overlayButtonDisarm -> "解除"
        Msg.overlayButtonLaunch -> "启动"
        Msg.overlayButtonCapture -> "截帧"
        Msg.overlayButtonConnect -> "连接/进程"
        Msg.overlayButtonDisconnect -> "断开"
        Msg.overlayButtonNextWindow -> "下一个窗口"
        Msg.overlayButtonCollapse -> "收起"
        Msg.overlayButtonHide -> "隐藏"
        Msg.overlayButtonRefresh -> "刷新"
        Msg.overlayButtonTakeover -> "接管"
        Msg.overlayButtonOtherProcess -> "选择其他进程"
        Msg.overlayButtonCancel -> "取消"
        Msg.overlayLabelConnect -> "连接"
        Msg.overlayLabelCycle -> "轮换"
    }

    private fun ja(key: Msg): String = when (key) {
        Msg.commonActivityClosed -> "Activity は終了しました"
        Msg.commonOtherClient -> "別のクライアント"

        Msg.moduleActivityClosedRetry -> "Activity は終了しました。もう一度お試しください"
        Msg.modulePickerBusy -> "画像選択画面を開いています"
        Msg.moduleSaveDialogBusy -> "保存ダイアログを開いています"
        Msg.moduleThemeSaveFailed -> "テーマの保存に失敗しました"
        Msg.moduleLanguageSaveFailed -> "言語の保存に失敗しました"
        Msg.moduleShareChooserTitle -> "RDC を共有"
        Msg.moduleCaptureMissing -> "成果物が存在しないか移動済み、またはファイルアクセスが制限されています。フォルダのパスをコピーして開いてください"
        Msg.modulePathOutsideCapture -> "パスが成果物フォルダの外にあります"
        Msg.moduleNoParentFolder -> "親ディレクトリがありません"
        Msg.moduleLogFolderMissing -> "ログフォルダがまだありません。先にレイヤーログを一度開いてください"
        Msg.moduleFolderUnresolved -> "フォルダを特定できません"
        Msg.moduleBrowseFailed -> "このフォルダを開けません。パスをコピーしてファイルマネージャーで開いてください"
        Msg.moduleBrowseFailedDetail -> "このフォルダを開けません。パスをコピーしてファイルマネージャーで開いてください：%1\$s"

        Msg.captureChannelName -> "キャプチャ完了"
        Msg.captureChannelDescription -> "キャプチャ完了後のファイル名とサムネイル"
        Msg.captureNotificationTitle -> "キャプチャ完了: %1\$s"

        Msg.notificationPermissionBusy -> "通知権限のリクエストを処理中です"

        Msg.thumbnailMissingId -> "キャプチャ ID がありません。一覧を更新してください"
        Msg.thumbnailEmpty -> "サムネイルが空です"
        Msg.thumbnailSaveFailed -> "サムネイルを保存できません"

        Msg.wallpaperSaveSettingsFailed -> "壁紙の設定を保存できません"
        Msg.wallpaperChooseFirst -> "先に背景画像を選択してください"
        Msg.wallpaperCreateFolderFailed -> "壁紙フォルダを作成できません"
        Msg.wallpaperReadFailed -> "背景画像を読み取れません"
        Msg.wallpaperTooLarge -> "画像が 32 MB を超えています。小さい画像を選択してください"
        Msg.wallpaperInvalidFormat -> "有効な JPEG・PNG・WebP 画像を選択してください"
        Msg.wallpaperDecodeFailed -> "背景画像をデコードできません"
        Msg.wallpaperWriteFailed -> "背景画像を保存できません"

        Msg.environmentReadTimeout -> "読み取りがタイムアウトしました"
        Msg.environmentGraphicsSource -> "Android システムプロパティ / PackageManager 機能宣言"

        Msg.agentArgsNewline -> "リクエスト引数に改行は使用できません"
        Msg.agentRealtimeNotReady -> "リアルタイム制御サービスが未準備です。操作は送信していません。更新するか、しばらくしてから再試行してください"
        Msg.agentQueueTimeout -> "リクエスト待ちがタイムアウトしました。操作は送信していません"
        Msg.agentInterrupted -> "待機が中断されました。操作は送信していません"
        Msg.agentNeedsStatus -> "前回の操作は未確認です。先に状態を更新してください。操作は再送しません"
        Msg.agentRealtimeDown -> "リアルタイム制御サービスが動作していません。状態を更新するか、端末を再起動してから再試行してください"
        Msg.agentDeadline -> "リクエストの期限が切れました。操作は送信していません"
        Msg.agentSubmitFailed -> "エージェントへのリクエストを送信できません"
        Msg.agentBadResponse -> "エージェントの応答形式が不正です"
        Msg.agentTimeout -> "エージェントのリクエストがタイムアウトしました。送信済みの操作が実行中の可能性があります。自動再送はしていません。状態を更新して確認してください"
        Msg.agentInterruptedAfterSubmit -> "待機が中断されました。送信済みの操作は自動再送していません"

        Msg.realtimeSubmitting -> "送信中"
        Msg.realtimeAccepted -> "リクエスト受理済み"
        Msg.realtimeSent -> "コマンド送信済み"
        Msg.realtimeResultConfirmed -> "結果を確認済み：%1\$s"
        Msg.realtimeResultConfirmedPrefix -> "結果を確認済み"
        Msg.realtimeDeadline -> "リクエストの期限が切れました。操作は送信していません"
        Msg.realtimeSubmitFailed -> "リアルタイムリクエストを送信できません"
        Msg.realtimeBadResponse -> "リアルタイム応答の形式が不正です（リクエスト %1\$s）"
        Msg.realtimeUnconfirmed -> "リアルタイム結果が未確認です（%1\$s）。操作が実行中の可能性があります。再送はしていません。状態を更新してください"
        Msg.realtimeInterrupted -> "待機が中断されました（%1\$s）。送信済みの操作は再送していません"
        Msg.realtimeFailure -> "%1\$s（リクエスト %2\$s）"

        Msg.exportCannotDeleteActive -> "タスクが実行中です。先にエクスポートをキャンセルしてください"
        Msg.exportMissingCaptureId -> "キャプチャ ID のあるファイルを選択してください"
        Msg.exportNoSpace -> "空き容量が不足しています：一時ファイルとエクスポートで 2 つ分の容量が必要です"
        Msg.exportChannelName -> "RDC エクスポート"
        Msg.exportPreparing -> "エクスポート準備中"
        Msg.exportNotificationTitle -> "Parasite エクスポート"
        Msg.exportProgressCopying -> "成果物を読み込み中 %1\$s%%"
        Msg.exportProgressPublishing -> "Download に書き込み中 %1\$s%%"
        Msg.exportCancelled -> "キャンセル済み"
        Msg.exportReadFailed -> "成果物の読み込みに失敗：%1\$s"
        Msg.exportPartSizeMismatch -> "一時ファイルのサイズが一致しません"
        Msg.exportCreateDownloadFailed -> "ダウンロードファイルを作成できません"
        Msg.exportNeedSystemSaver -> "保存先の指定にはシステムのファイル保存画面が必要です"
        Msg.exportSizeMismatch -> "エクスポートのサイズが一致しません"
        Msg.exportShaMismatch -> "エクスポートの SHA-256 が一致しません"
        Msg.exportVerifyFailed -> "書き込み後の検証に失敗しました"

        Msg.bridgeTargetUnknown -> "ターゲット状態不明"
        Msg.bridgeFrozen -> "PID %1\$s はシステムに凍結されています。前面に戻してください"
        Msg.bridgeConnected -> "PID %1\$s に接続済み"
        Msg.bridgeConnecting -> "接続中"
        Msg.bridgeBusy -> "前回の接続は %1\$s が使用中です"
        Msg.bridgeStatusReadFailed -> "接続状態を読み取れません"
        Msg.bridgeDisconnected -> "未接続"
        Msg.bridgeApiUnsupported -> "キャプチャ非対応"
        Msg.bridgeApiNotPresenting -> "Presenting でない"
        Msg.bridgeWaitingApis -> "API の報告待ち"
        Msg.bridgeWaitingReport -> "報告待ち"
        Msg.bridgeSourceUnknown -> "ソース不明"
        Msg.bridgeArmedUnknown -> "アタッチ状態不明"
        Msg.bridgeArmed -> "アタッチ済み"
        Msg.bridgeDisarmed -> "未アタッチ"
        Msg.bridgeUnknown -> "不明"
        Msg.bridgeUpdatedAt -> "\n更新 %1\$s"
        Msg.bridgeReadErrorKept -> " · 通信の読み取りに失敗しました。直近の状態を表示：%1\$s"
        Msg.bridgeSummary -> "キャプチャ層 %1\$s\n%2\$s  %3\$s\n%4\$s · キャプチャ可能ウィンドウ %5\$s\n%6\$s\n成果物 %7\$s%8\$s"
        Msg.bridgeParseFailed -> "状態の解析に失敗"

        Msg.overlayChannelName -> "オーバーレイ"
        Msg.overlayChannelDescription -> "Parasite オーバーレイ実行中"
        Msg.overlayNotificationTitle -> "Parasite オーバーレイ"
        Msg.overlayNotificationText -> "通知をタップしてアプリに戻るか、ここでオーバーレイを閉じます"
        Msg.overlayStopAction -> "オーバーレイを閉じる"
        Msg.overlayNoConnection -> "ターゲット接続はありません。自動再接続をオフにしました"
        Msg.overlayRefreshing -> "状態を更新中…"
        Msg.overlayPanelCreateFailed -> "オーバーレイパネルを作成できません：%1\$s"
        Msg.overlayCapturingRetry -> "キャプチャ実行中です。完了してから再操作してください"
        Msg.overlayBusyRetry -> "前の操作を実行中です。しばらくしてから再操作してください"
        Msg.overlayDisarmNotice -> "3 秒後にこのアプリを終了します"
        Msg.overlayDisarmStarting -> "3 秒後にアプリを終了して接続解除します…"
        Msg.overlayDisarmCountdown -> "%1\$s 秒後にアプリを終了して接続解除します…"
        Msg.overlayDisarmNoticeFailed -> "解除は実行していません。終了通知を表示できないため、再試行してください"
        Msg.overlayDisarmNow -> "0 秒 · アプリを終了して接続解除中…"
        Msg.overlayCommandSent -> "コマンド送信済み · PID %1\$s"
        Msg.overlayCommandNoOutput -> "%1\$s：出力なし"
        Msg.overlayCommandRunning -> "%1\$s …"
        Msg.overlayCaptureBusy -> "操作を実行中です。完了してから再キャプチャしてください"
        Msg.overlayTargetFrozen -> "ターゲットプロセスが凍結されています。先にターゲットを前面に戻してください"
        Msg.overlayRealtimeNotReady -> "リアルタイム制御サービスが未準備です。更新するか、しばらくしてから再試行してください"
        Msg.overlayConnectFirst -> "先にキャプチャ可能なプロセスへ接続してください"
        Msg.overlaySelectingCapturing -> "キャプチャ実行中です。完了してから選び直してください"
        Msg.overlaySelectingBusy -> "操作を実行中です。完了してからプロセスを選び直してください"
        Msg.overlayTakeoverTitle -> "接続を引き継ぐ"
        Msg.overlayTakeoverMessage -> "前回の接続で %1\$s がこのプロセスを使用中です。引き継ぐとその接続を切断します。続行しますか？"
        Msg.overlayWaitForProcess -> "ターゲットプロセスの起動と RenderDoc ソケットの確立を待機中"
        Msg.overlayChooseProcessTitle -> "RenderDoc プロセスを選択 (%1\$s)"
        Msg.overlayDialogFailed -> "選択画面を表示できません：%1\$s"
        Msg.overlayPreviousBusy -> "前の操作を実行中です。完了してから選び直してください"
        Msg.overlayAlreadyConnected -> "このプロセスに接続済みです"
        Msg.overlayCandidateFrozen -> "PID %1\$s は凍結されています。先にターゲットを前面に戻してください"
        Msg.overlayConnecting -> "PID %1\$s に接続中…"
        Msg.overlayButtonArm -> "追加"
        Msg.overlayButtonDisarm -> "解除"
        Msg.overlayButtonLaunch -> "起動"
        Msg.overlayButtonCapture -> "キャプチャ"
        Msg.overlayButtonConnect -> "接続"
        Msg.overlayButtonDisconnect -> "切断"
        Msg.overlayButtonNextWindow -> "次"
        Msg.overlayButtonCollapse -> "畳む"
        Msg.overlayButtonHide -> "隠す"
        Msg.overlayButtonRefresh -> "更新"
        Msg.overlayButtonTakeover -> "引き継ぐ"
        Msg.overlayButtonOtherProcess -> "別のプロセス"
        Msg.overlayButtonCancel -> "キャンセル"
        Msg.overlayLabelConnect -> "接続"
        Msg.overlayLabelCycle -> "切替"
    }
}
