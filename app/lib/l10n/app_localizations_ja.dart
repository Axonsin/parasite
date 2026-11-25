// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get localeOptionSystem => 'システムに従う';

  @override
  String get settingsLanguageTitle => '言語';

  @override
  String get settingsLanguageSaveFailed => '言語を保存できませんでした。もう一度お試しください。';

  @override
  String get settingsChoiceChange => '変更';

  @override
  String settingsChoiceTooltip(String label) {
    return '$label を選択';
  }

  @override
  String settingsChoiceCurrent(String value) {
    return '現在：$value';
  }

  @override
  String get activityPickerBarrierLabel => 'Activity 選択を閉じる';

  @override
  String get activityPickerCloseTooltip => '閉じる';

  @override
  String get activityPickerEmpty => 'Activity が見つかりません';

  @override
  String get activityPickerFooterHint =>
      '選択すると編集欄に入力され、保存後に反映されます。内部エントリには追加の起動引数が必要な場合があります。';

  @override
  String get activityPickerNoMatch => '一致する Activity はありません';

  @override
  String get activityPickerRetry => '再試行';

  @override
  String activityPickerScanFailed(String error) {
    return 'Activity の読み取りに失敗しました：$error';
  }

  @override
  String get activityPickerScanning => 'Activity をスキャン中…';

  @override
  String get activityPickerSearchHint => 'Activity を検索';

  @override
  String get activityPickerTagAlias => 'エイリアス';

  @override
  String get activityPickerTagDefault => '既定のエントリ';

  @override
  String get activityPickerTagDisabled => '無効';

  @override
  String get activityPickerTagInternal => '内部エントリ';

  @override
  String get activityPickerTitle => '起動 Activity を選択';

  @override
  String get compatCurrentTarget => '現在のターゲット';

  @override
  String get compatDeployKhronos => 'システム検証レイヤーを偽装（khronos_validation）';

  @override
  String get compatDeployOriginal => '元の名前';

  @override
  String get compatDeployParasite => 'Parasite の名前（推奨）';

  @override
  String get compatDeployRandom => 'ランダムサフィックス（アタッチごとに変更）';

  @override
  String get compatDeployedFile => '配置済みファイル';

  @override
  String get compatDeploymentTitle => '配置ファイル名';

  @override
  String get compatEngineCaptureGeneric => 'エンジンインジェクションとレイヤー初期化を確認';

  @override
  String get compatEngineCaptureTitle => 'エンジンキャプチャレイヤー';

  @override
  String compatEngineCaptureWithApi(String api) {
    return 'エンジンインジェクションとレイヤー初期化を確認（$api）';
  }

  @override
  String get compatExtensionUnconfirmed => '現在のキャプチャレイヤーではこの拡張を確認できません';

  @override
  String get compatHookAuto => '自動（推奨）';

  @override
  String get compatHookFallback => 'PLT / dlsym にフォールバックするエントリあり';

  @override
  String get compatHookInline => '通常の inline hook 成功';

  @override
  String get compatHookLegacy => 'ショートエントリ修正を使用しない';

  @override
  String get compatHookPolicyTitle => 'Vulkan hook ポリシー';

  @override
  String get compatHookShort => 'ショートエントリ hook 成功';

  @override
  String get compatHookStatusTitle => 'Hook 実行状態';

  @override
  String get compatHookUnknown => '現在のプロセスの記録なし';

  @override
  String get compatLockedSubtitle => '変更する前にアタッチを解除してください';

  @override
  String get compatLockedTitle => '互換性設定はロック中';

  @override
  String get compatNone => 'なし';

  @override
  String get compatNotConfirmed => '未確認';

  @override
  String get compatNotRunning => '未起動';

  @override
  String get compatPendingWarning => '互換性設定を変更しました。再アタッチして起動すると反映されます。';

  @override
  String get compatRuntimeAuto => '自動';

  @override
  String get compatRuntimePolicy => '実際の実行ポリシー';

  @override
  String get compatRuntimeUnknown => '記録なし';

  @override
  String get compatSectionDescription =>
      '設定はターゲットアプリごとに保存され、再アタッチして起動すると反映されます';

  @override
  String get compatSectionTitle => 'ターゲットアプリの互換性';

  @override
  String get compatShortHookUnsupportedDescription =>
      '現在のキャプチャレイヤーはこの設定に対応していません。bundled 拡張が必要です';

  @override
  String get compatShortHookUnsupportedTitle => 'ショートエントリ Hook 拡張は未確認';

  @override
  String get compatTargetProcess => 'ターゲットプロセス';

  @override
  String get compatFridaSectionTitle => 'Frida の互換性';

  @override
  String get compatFridaSectionDescription =>
      '設定はターゲットアプリごとに保存され、再アタッチして起動すると反映されます';

  @override
  String get compatFridaRenameTitle => 'Frida のスレッド名を変更';

  @override
  String get compatFridaRenameOn => '有効（推奨）';

  @override
  String get compatFridaRenameOff => '無効';

  @override
  String get compatFridaUnhookTitle =>
      '読み込み後に Frida が libc に置いた hook を除去（0 で無効）';

  @override
  String get compatFridaUnhookInvalid => '0〜600 の秒数を入力してください';

  @override
  String get compatFridaPreloadTitle => 'gadget の前に対象ライブラリを先読み';

  @override
  String get compatFridaPreloadHint => '先読みしない';

  @override
  String get compatFridaPreloadInvalid => 'ライブラリのファイル名のみ（英数字、. _ -、最大 128 文字）';

  @override
  String get compatFridaUnsupported => 'このモジュールはこの設定に対応していません。モジュールを更新してください';

  @override
  String get launchActivityLabel => '起動 Activity';

  @override
  String get launchCancel => 'キャンセル';

  @override
  String get launchDefaultUnavailable => '既定の起動エントリを解決できません';

  @override
  String get launchDiscard => '破棄';

  @override
  String get launchExtraArgsLabel => '追加の起動引数';

  @override
  String launchLoadFailed(String error) {
    return '起動エントリの読み取りに失敗しました：$error';
  }

  @override
  String get launchPickActivityTooltip => '起動 Activity を選択';

  @override
  String get launchResolving => '解析中…';

  @override
  String get launchRestoreDefault => '既定に戻す';

  @override
  String get launchRetry => '再試行';

  @override
  String get launchSave => '保存';

  @override
  String launchSaveFailed(String error) {
    return '保存に失敗しました：$error';
  }

  @override
  String get launchSaving => '保存中…';

  @override
  String get launchUnsavedContent => '変更を保存して続行するか、今回の変更を破棄してください。';

  @override
  String get launchUnsavedTitle => '起動設定が保存されていません';

  @override
  String get launchUseExtraArgs => '追加の起動引数を使用';

  @override
  String get launchWrongPackage => '起動エントリが別のアプリを返しました';

  @override
  String moduleApiMismatch(String api) {
    return 'App とモジュールを API 4 に揃えてアップグレードしてください（現在の API $api）';
  }

  @override
  String get moduleControlStateMissing => '制御状態に armed / targets がありません';

  @override
  String get moduleExtraArgsSingleLine => '追加の起動引数は 1 行で指定してください';

  @override
  String get moduleNoOutput => '出力なし';

  @override
  String moduleParseFailed(String error) {
    return '状態の解析に失敗しました：$error';
  }

  @override
  String get modulePhaseBooting => 'システムの再起動完了を待機中';

  @override
  String get modulePhaseCancelled => 'キャンセル済み';

  @override
  String get modulePhaseDone => '修復完了';

  @override
  String get modulePhaseError => '修復失敗';

  @override
  String get modulePhaseExtracting => 'インストールパッケージを展開中';

  @override
  String get modulePhaseInstalling => '再インストール中';

  @override
  String get modulePhasePreparing => '事前チェック中';

  @override
  String get modulePhaseSpoofing => 'インストール元を復元中';

  @override
  String get modulePhaseStopping => 'ターゲットアプリを停止中';

  @override
  String get modulePhaseVerifying => 'インストールディレクトリを検証中';

  @override
  String moduleStatusUnreadable(String error) {
    return 'モジュール状態を読み取れません：$error';
  }

  @override
  String get previewAppDemo => 'サンプルアプリ';

  @override
  String get previewAppEndfield => 'エンドフィールド';

  @override
  String get previewAppNte => 'NTE';

  @override
  String get previewBanner => 'シミュレーションプレビュー';

  @override
  String get previewDiagnosticsDone => 'シミュレーション操作完了。デバイスファイルの読み書きは行っていません。';

  @override
  String get previewLogNotice =>
      '[UI PREVIEW] 以下はシミュレーションログです。root エージェントには接続していません。';

  @override
  String get previewSimulatedBuildId => 'シミュレーション Build ID';

  @override
  String get previewSimulatedData => 'シミュレーションデータ';

  @override
  String get previewSimulatedDone => 'シミュレーション操作完了';

  @override
  String get previewSimulatedGpu => 'シミュレーション Adreno GPU / ドライバー';

  @override
  String get previewSimulatedKernel => 'シミュレーションカーネル';

  @override
  String previewSimulatedValue(String value) {
    return '$value（シミュレーション）';
  }

  @override
  String get wallpaperBlurLabel => '背景のぼかし';

  @override
  String get wallpaperCardTransparencyLabel => 'メッセージカードの透明度';

  @override
  String get wallpaperChooseTitle => '背景を選択';

  @override
  String get wallpaperEnableLabel => '背景画像を有効にする';

  @override
  String get wallpaperFailedSnack => '壁紙の操作に失敗しました。画像を確認して再試行してください';

  @override
  String get wallpaperOpacityLabel => '壁紙の表示強度';

  @override
  String get wallpaperResetTitle => '既定の背景に戻す';

  @override
  String get wallpaperSlidersDisabledHint => '背景画像を有効にすると以下の項目を調整できます';

  @override
  String get aboutAgentResponded => '応答あり';

  @override
  String get aboutArmed => '追加済み';

  @override
  String get aboutBuildRecordInvalid => 'ビルド記録の形式が不正';

  @override
  String get aboutBuildRecordInvalidSize => 'ビルド記録のサイズが不正';

  @override
  String get aboutBuildRecordMissing => '不明（ビルド記録なし）';

  @override
  String get aboutBuildRecordUnreadable => 'ビルド記録を読み取れません';

  @override
  String aboutBytesGiB(String bytes, String gib) {
    return '$gib GiB（$bytes バイト）';
  }

  @override
  String get aboutDeployedConsistent => '配布済みの SO はすべてモジュール SO と一致';

  @override
  String aboutDeployedMismatch(String packages) {
    return '不一致：$packages';
  }

  @override
  String get aboutErrorAppEnvironment => 'アプリ / 端末環境';

  @override
  String aboutErrorDevice(String device) {
    return 'デバイス $device';
  }

  @override
  String get aboutErrorModule => 'モジュール';

  @override
  String get aboutFieldAgentConnection => 'エージェント接続';

  @override
  String get aboutFieldAgentEnabled => '起動時のエージェント';

  @override
  String get aboutFieldAgentRunning => 'エージェント実行';

  @override
  String get aboutFieldApi3Features => 'API 3 拡張機能';

  @override
  String get aboutFieldAppVersion => 'アプリのバージョン';

  @override
  String get aboutFieldArmed => '追加状態';

  @override
  String get aboutFieldBrandManufacturer => 'ブランド / メーカー';

  @override
  String get aboutFieldBuildHost => 'ビルドホスト';

  @override
  String get aboutFieldBuildNumber => 'ビルド番号';

  @override
  String get aboutFieldBuildTime => 'ビルド日時（UTC）';

  @override
  String get aboutFieldBuildType => 'ビルドタイプ';

  @override
  String get aboutFieldConfigDir => '設定ディレクトリ';

  @override
  String get aboutFieldCpuCores => 'CPU コア数（アプリ利用可能）';

  @override
  String get aboutFieldCurrentTarget => '現在のターゲット';

  @override
  String get aboutFieldDartBuild => 'Dart ビルドバージョン';

  @override
  String get aboutFieldDeploymentConsistency => '配布 SO の一致';

  @override
  String get aboutFieldDynamicDeps => '動的依存';

  @override
  String get aboutFieldEglImplementation => 'EGL 実装';

  @override
  String get aboutFieldExportChannel => 'エクスポート通知チャンネル';

  @override
  String get aboutFieldExportDir => 'エクスポート先';

  @override
  String get aboutFieldExportStorageAvailable => 'エクスポート先の空き容量';

  @override
  String get aboutFieldExportStorageTotal => 'エクスポート先の総容量';

  @override
  String get aboutFieldFileName => 'ファイル名';

  @override
  String get aboutFieldFlutterBuild => 'Flutter ビルドバージョン';

  @override
  String get aboutFieldGlobalNotifications => '全体通知';

  @override
  String get aboutFieldGpuDriver => 'GPU / OpenGL ドライバー（システム報告）';

  @override
  String get aboutFieldGpuSource => 'GPU 情報の取得元';

  @override
  String get aboutFieldHasDebugInfo => 'デバッグシンボルを含む';

  @override
  String get aboutFieldKernel => 'カーネル';

  @override
  String get aboutFieldLogDir => 'ログディレクトリ';

  @override
  String get aboutFieldMemoryTotal => 'メモリ総量';

  @override
  String get aboutFieldModel => 'モデル';

  @override
  String get aboutFieldModuleApi => 'モジュール API';

  @override
  String get aboutFieldModuleAuthor => '作者';

  @override
  String get aboutFieldModuleDir => 'モジュールディレクトリ';

  @override
  String get aboutFieldModuleName => 'モジュール名';

  @override
  String get aboutFieldModuleVersion => 'モジュールバージョン';

  @override
  String get aboutFieldModuleVersionCode => 'モジュール versionCode';

  @override
  String get aboutFieldName => '名前';

  @override
  String get aboutFieldNotificationPermission => '通知権限';

  @override
  String get aboutFieldOverlayChannel => 'オーバーレイ通知チャンネル';

  @override
  String get aboutFieldOverlayError => 'オーバーレイエラー';

  @override
  String get aboutFieldOverlayGranted => 'オーバーレイ権限（システム）';

  @override
  String get aboutFieldOverlayRunning => 'オーバーレイ実行中';

  @override
  String get aboutFieldPackageName => 'パッケージ名';

  @override
  String get aboutFieldPath => 'パス';

  @override
  String get aboutFieldPropTrigger => 'プロパティトリガー対応';

  @override
  String get aboutFieldProvenance => 'ビルド由来の検証';

  @override
  String get aboutFieldRenderdicCommit => 'RenderDic コミット';

  @override
  String get aboutFieldRenderdocVersion => 'RenderDoc ベースバージョン';

  @override
  String get aboutFieldRunMode => '実行モード';

  @override
  String get aboutFieldSecurityPatch => 'セキュリティパッチ';

  @override
  String get aboutFieldSize => 'サイズ';

  @override
  String get aboutFieldSoBuildTime => 'SO ビルド日時（UTC）';

  @override
  String get aboutFieldSocManufacturer => 'SoC メーカー';

  @override
  String get aboutFieldSource => 'ソース';

  @override
  String get aboutFieldSourceCommit => 'ソースコミット';

  @override
  String get aboutFieldSourceDirty => 'ビルド時にソース変更あり';

  @override
  String get aboutFieldSupportedAbis => '対応 ABI';

  @override
  String get aboutFieldSupportedApi => 'アプリの最低対応 API';

  @override
  String get aboutFieldSystemBuildNumber => 'システムビルド番号';

  @override
  String get aboutFieldUptime => '稼働時間';

  @override
  String get aboutFieldVulkanImplementation => 'Vulkan 実装';

  @override
  String get aboutFieldVulkanSource => 'Vulkan 情報の取得元';

  @override
  String get aboutFieldVulkanVersion => 'Vulkan バージョン（システム申告）';

  @override
  String get aboutGroupApplication => 'アプリ情報';

  @override
  String get aboutGroupBuildEnv => 'SO ビルド環境';

  @override
  String get aboutGroupDevice => '端末環境';

  @override
  String get aboutGroupGraphics => 'グラフィックと実行状態';

  @override
  String get aboutGroupModule => 'モジュール情報';

  @override
  String get aboutGroupRenderDic => 'RenderDic / SO';

  @override
  String aboutHours(String hours) {
    return '$hours 時間';
  }

  @override
  String get aboutListSeparator => '、';

  @override
  String get aboutModuleInfoFormatInvalid => 'モジュールの情報形式が不正';

  @override
  String get aboutModuleUpgradeRequired => 'モジュールの更新が必要';

  @override
  String get aboutNeverCollected => '未収集';

  @override
  String get aboutNo => 'いいえ';

  @override
  String get aboutNone => 'なし';

  @override
  String get aboutNotArmed => '未追加';

  @override
  String get aboutNotDeployed => '未配布';

  @override
  String get aboutPageCollecting => 'モジュール情報を収集しています。基本情報は表示できます。';

  @override
  String get aboutPageCopied => '診断サマリーをコピーしました';

  @override
  String get aboutPageCopy => '診断サマリーをコピー';

  @override
  String get aboutPageDiagnosticsDesc =>
      '現在の情報スナップショットをコピーするか、設定とログを含む完全な診断パッケージを書き出します。';

  @override
  String get aboutPageDiagnosticsTitle => '診断';

  @override
  String aboutPageDiagnosticsWritten(String path) {
    return '診断パッケージを書き出しました：$path';
  }

  @override
  String get aboutPageExport => '診断パッケージを書き出す';

  @override
  String get aboutPageExportDestination =>
      '診断パッケージは Download/rdoc_diag_*.txt に保存されます。';

  @override
  String aboutPageExportFailed(String error) {
    return '書き出しに失敗しました：$error';
  }

  @override
  String get aboutPageExportNeedsModule =>
      '完全な診断の書き出しには接続可能な API 3 モジュールが必要です。';

  @override
  String get aboutPageExporting => '書き出し中…';

  @override
  String get aboutPageGroupBuildDetails => '詳細なビルドパラメーター';

  @override
  String get aboutPageLicenseNote =>
      'RenderDic は RenderDoc（MIT ライセンス）を基にしています。Baldur Karlsson 氏とすべての貢献者に感謝します。';

  @override
  String get aboutPageLicenses => 'オープンソースライセンス（オフライン）';

  @override
  String aboutPageLicensesFailed(String error) {
    return 'ライセンスを読み込めません：$error';
  }

  @override
  String get aboutPageNotUpdated => '端末情報はまだ更新されていません';

  @override
  String aboutPageOpenFailed(String error) {
    return 'プロジェクトの URL を開けません：$error';
  }

  @override
  String get aboutPageParasiteProject => 'Parasite プロジェクト';

  @override
  String get aboutPageProjectLicensesTitle => 'プロジェクトとライセンス';

  @override
  String get aboutPageRefreshTooltip => '情報を更新';

  @override
  String get aboutPageRenderdicProject => 'RenderDic プロジェクト';

  @override
  String get aboutPageRenderdocWebsite => 'RenderDoc 公式サイト';

  @override
  String get aboutPageSectionAppModule => 'アプリとモジュール';

  @override
  String get aboutPageSectionAppModuleDesc => 'バージョン、ビルド、キャプチャレイヤーの情報';

  @override
  String get aboutPageSectionDevice => '端末と実行環境';

  @override
  String get aboutPageSectionDeviceDesc => 'ハードウェア、グラフィックドライバー、権限の状態';

  @override
  String get aboutPageSupportDesc => 'トラブルシューティング、プロジェクトのソース、ライセンス情報';

  @override
  String get aboutPageSupportTitle => 'サポートとオープンソース';

  @override
  String get aboutPageTagline =>
      'Android で RenderDoc フレームをキャプチャ、プレビュー、書き出しできます。';

  @override
  String get aboutPageTitle => 'このアプリについて';

  @override
  String aboutPageUpdatedAt(String time) {
    return '情報更新 $time';
  }

  @override
  String get aboutPageUpdating => '更新中です。現在の内容も引き続き表示されます。';

  @override
  String aboutPageVersionBuild(String build, String version) {
    return 'バージョン $version · ビルド $build';
  }

  @override
  String get aboutProvenanceMatchedRecord => '現在の SO ハッシュに一致するビルド記録';

  @override
  String get aboutProvenanceMismatch => '不一致（記録が現在の SO に属しません）';

  @override
  String get aboutProvenanceUnverifiable => '検証不可（SO ハッシュ利用不可）';

  @override
  String get aboutProvenanceVerified => 'SHA-256 一致';

  @override
  String aboutSizeMiB(String bytes, String mib) {
    return '$mib MiB（$bytes バイト）';
  }

  @override
  String aboutSummaryCollected(String time) {
    return '収集日時：$time';
  }

  @override
  String get aboutSummaryErrorsSection => '収集エラー';

  @override
  String aboutSummaryRow(String label, String value) {
    return '$label：$value';
  }

  @override
  String get aboutSummaryTitle => 'Parasite 診断サマリー';

  @override
  String get aboutSupported => '対応';

  @override
  String get aboutUnavailable => '利用不可';

  @override
  String get aboutUnknownAgentUnavailable => '不明（エージェント利用不可）';

  @override
  String get aboutUnknownDeployedHash => '不明（配布ハッシュ利用不可）';

  @override
  String get aboutUnknownNotProvided => '不明（未提供）';

  @override
  String get aboutUnknownUnavailable => '不明（取得不可）';

  @override
  String get aboutYes => 'はい';

  @override
  String get capturesCancel => 'キャンセル';

  @override
  String get capturesCancelExport => 'エクスポートを中止';

  @override
  String get capturesCopyDirectoryPath => 'フォルダのパスをコピー';

  @override
  String get capturesCountUnit => '件';

  @override
  String get capturesDelete => '削除';

  @override
  String get capturesDeleteAll => 'すべて削除';

  @override
  String get capturesDeleteAllBody =>
      'ターゲットアプリのフォルダと収集フォルダ内のすべての .rdc が削除され、元に戻せません。';

  @override
  String get capturesDeleteAllTitle => 'キャプチャをすべて削除しますか？';

  @override
  String capturesDeleteOneBody(String name) {
    return '「$name」は削除され、元に戻せません。';
  }

  @override
  String get capturesDeleteOneTitle => 'このキャプチャを削除しますか？';

  @override
  String capturesDeleteRecordTooltip(String name) {
    return '$name の記録を削除';
  }

  @override
  String get capturesDeleteSelectedBody => '選択した .rdc ファイルは削除され、元に戻せません。';

  @override
  String capturesDeleteSelectedTitle(String count) {
    return 'キャプチャ $count 件を削除しますか？';
  }

  @override
  String capturesDeleteTooltip(String name) {
    return '$name を削除';
  }

  @override
  String capturesDeletedCount(String count) {
    return '$count 件を削除しました';
  }

  @override
  String capturesDeletedWithFailures(String count, String names) {
    return '$count 件を削除しました。失敗：$names';
  }

  @override
  String get capturesEmpty => 'キャプチャはまだありません';

  @override
  String capturesEnlargePreview(String name) {
    return '$name を拡大プレビュー';
  }

  @override
  String capturesExportCancelledForName(String name) {
    return '$name（保存をキャンセル）';
  }

  @override
  String get capturesExportListSeparator => '；';

  @override
  String get capturesExportNoneSubmitted => 'エクスポートジョブは送信されませんでした';

  @override
  String capturesExportQueued(String count) {
    return 'エクスポートジョブを $count 件キューに追加';
  }

  @override
  String get capturesExportRecordDeleted => '記録を削除しました（エクスポートしたファイルは残ります）';

  @override
  String get capturesExportStarted => 'エクスポートを開始しました';

  @override
  String get capturesExportToDownload => 'Download にエクスポート';

  @override
  String get capturesFileManagerOpened => 'ファイルマネージャーを開きました';

  @override
  String get capturesJobStateCancelled => 'キャンセル済み';

  @override
  String get capturesJobStateCopying => 'キャプチャを読み込み中';

  @override
  String get capturesJobStateDone => '完了';

  @override
  String get capturesJobStateError => '失敗';

  @override
  String get capturesJobStatePublishing => 'Download に書き込み中';

  @override
  String get capturesJobStateQueued => 'エクスポート準備中';

  @override
  String capturesMoreActionsTooltip(String name) {
    return '$name のその他の操作';
  }

  @override
  String get capturesNameListSeparator => '、';

  @override
  String capturesNoSearchResults(String query) {
    return '「$query」に一致するキャプチャはありません';
  }

  @override
  String get capturesNotificationsOffBanner =>
      'エクスポート通知がオフです · 設定を開く（ジョブは実行されます）';

  @override
  String get capturesOpDeleteAll => 'キャプチャをすべて削除';

  @override
  String capturesOpDeleteItems(String count) {
    return 'キャプチャ $count 件を削除';
  }

  @override
  String capturesOpDeleteRecord(String name) {
    return '$name のエクスポート記録を削除';
  }

  @override
  String capturesOpExportFile(String name) {
    return '$name をエクスポート';
  }

  @override
  String capturesOpExportItems(String count) {
    return 'キャプチャ $count 件をエクスポート';
  }

  @override
  String capturesOpOpenFolder(String name) {
    return '$name のフォルダを開く';
  }

  @override
  String capturesOpShareFile(String name) {
    return '$name を共有';
  }

  @override
  String capturesOpShareItems(String count) {
    return 'キャプチャ $count 件を共有';
  }

  @override
  String get capturesOpenDirectoryFailed => 'フォルダを開けませんでした';

  @override
  String get capturesOpenFolder => '保存先のフォルダを開く';

  @override
  String get capturesRetryExport => 'エクスポートを再試行';

  @override
  String get capturesRetryFileMissing =>
      '元のファイルが置き換えられたか削除されています。ファイルを選び直してください';

  @override
  String get capturesRetryNoMatch => '履歴を一意に特定できません。キャプチャ一覧からファイルを選び直してください';

  @override
  String get capturesSaveCancelled => '保存をキャンセルしました';

  @override
  String get capturesSearchHint => '名前・アプリ・パッケージ名で検索';

  @override
  String get capturesShare => '共有';

  @override
  String get capturesShareRdc => 'RDC を共有';

  @override
  String get capturesShareStarted => 'システムの共有を開きました';

  @override
  String capturesSourceLine(String file, String origin, String source) {
    return '提供元：$source · $origin\n$file';
  }

  @override
  String get capturesSyncDone => 'バックグラウンド同期が完了しました';

  @override
  String get capturesSyncFailed =>
      'バックグラウンド同期に失敗しました。キャプチャ一覧はそのままです。更新して再試行できます';

  @override
  String get capturesSyncFailedShort => 'バックグラウンド同期に失敗しました。更新して再試行してください';

  @override
  String capturesSyncFailedWithError(String error) {
    return 'バックグラウンド同期に失敗しました：$error';
  }

  @override
  String get capturesSyncNotSubmitted => 'バックグラウンド同期は送信されませんでした。キャプチャ一覧はそのままです';

  @override
  String get capturesSyncPreparing => 'バックグラウンド同期を準備しています…';

  @override
  String get capturesSyncProgressUnavailable =>
      '同期の進捗を一時的に取得できません。キャプチャ一覧はそのままです';

  @override
  String get capturesSyncQueued => 'バックグラウンド同期をキューに追加しました。キャプチャ一覧は引き続き使用できます';

  @override
  String get capturesSyncResultUnavailable =>
      '同期結果を一時的に取得できません。キャプチャ一覧はそのままです。更新して確認できます';

  @override
  String get capturesSyncRunning => 'バックグラウンドで同期中';

  @override
  String capturesSyncRunningProgress(String count) {
    return 'バックグラウンドで同期中 · $count 件処理済み';
  }

  @override
  String get capturesSyncStillRunning =>
      'バックグラウンド同期は実行中です。更新して確認できます。キャプチャ一覧はそのままです';

  @override
  String get capturesSyncStillRunningShort => 'バックグラウンド同期は実行中です。キャプチャ一覧はそのままです';

  @override
  String get capturesUnknownSource => '提供元不明';

  @override
  String get logAutoScroll => '末尾まで自動スクロール';

  @override
  String get logClearLog => 'ログをクリア';

  @override
  String get logClearOutput => '出力をクリア';

  @override
  String get logLastResultTitle => '直近の操作結果';

  @override
  String get logLayerLogTitle => 'レイヤーログ';

  @override
  String logLineCount(String count) {
    return '$count 行';
  }

  @override
  String get logNoResult => '操作結果はまだありません';

  @override
  String get logOpenFolder => 'ログフォルダ';

  @override
  String get logReadingHint => 'レイヤーログを読み取り中（logcat の renderdoc タグ、root が必要）…';

  @override
  String get logSectionSubtitle => '操作結果とレイヤーログ';

  @override
  String get logSectionTitle => 'ログと出力';

  @override
  String get logStart => '開始';

  @override
  String get logStartHint =>
      '「開始」を押してレイヤーログを読み取ります（logcat の renderdoc タグ、root が必要）';

  @override
  String get logStop => '停止';

  @override
  String get settingsAbout => 'このアプリについて';

  @override
  String get settingsAboutDescription => 'アプリ・モジュール情報と診断';

  @override
  String get settingsAgent => '起動時に root エージェントを開始';

  @override
  String get settingsAgentDescription =>
      '次回以降の起動時に自動で開始します。オフにしても実行中のエージェントは停止しません';

  @override
  String get settingsFrida => 'アタッチ時に Frida を展開';

  @override
  String get settingsFridaDescription =>
      'キャプチャレイヤーと一緒に検出回避版 Frida Gadget を展開します。ファイル名とポートはアタッチごとに変更されます（ポートはステータスカードを参照）';

  @override
  String get settingsFridaMissingPayload =>
      'このモジュールビルドには Frida ペイロードが同梱されていません（scripts/fetch_frida_gadget.py 実行後に再パッケージしてください）';

  @override
  String get settingsFridaPortRoll => 'アタッチごとにランダムポート';

  @override
  String get settingsFridaPortRollDescription =>
      'アタッチごとに 27000-27999 からポートを選択します。オフなら 27042 固定';

  @override
  String get settingsFridaSection => 'Frida';

  @override
  String get settingsAppInfoSection => 'アプリ情報';

  @override
  String get settingsAppearance => '外観';

  @override
  String get settingsAttachBehavior => 'アタッチ時の動作';

  @override
  String get settingsBackgroundNotifications => 'バックグラウンドと通知';

  @override
  String get settingsByteUnit => 'バイト';

  @override
  String get settingsCaptureFrames => '連続キャプチャのフレーム数';

  @override
  String get settingsCaptureFramesDescription =>
      'キャプチャ要求後に連続してキャプチャするフレーム数。既定は 1 フレーム';

  @override
  String settingsCaptureFramesValue(String count) {
    return '$count フレーム';
  }

  @override
  String get settingsCaptureNotification => 'キャプチャ完了通知';

  @override
  String get settingsCaptureNotificationOff => 'オフ · タップしてシステムの通知設定を開く';

  @override
  String get settingsCaptureNotificationOn => 'RDC ごとに 1 件の通知（ファイル名とサムネイル付き）';

  @override
  String get settingsCaptureSection => 'キャプチャ';

  @override
  String get settingsDayUnit => '日';

  @override
  String get settingsDecreaseCaptureFrames => '連続キャプチャのフレーム数を減らす';

  @override
  String settingsDeployedTo(String target) {
    return '実際に配置済み · $target';
  }

  @override
  String get settingsDeploymentInfo => '現在の配置情報';

  @override
  String get settingsEffectiveTriggerMode => '実際のトリガー方式';

  @override
  String settingsEffectiveTriggerUnavailable(String mode) {
    return '$mode · プロパティキャプチャ不可。bundled 拡張が必要です';
  }

  @override
  String get settingsEntryValidationPassed => 'エントリ検証は通過；プロトコルはハンドシェイクで検証';

  @override
  String get settingsForceDebuggable => 'デバッグプロパティを設定';

  @override
  String get settingsForceDebuggableDescription =>
      'アタッチ時に ro.force.debuggable=1 を設定します。オフの場合はアタッチ時に変更しません';

  @override
  String get settingsIncreaseCaptureFrames => '連続キャプチャのフレーム数を増やす';

  @override
  String get settingsLayerLogCleanup => 'レイヤーログのクリーンアップ';

  @override
  String get settingsLayerLogCleanupDescription =>
      '保持日数を超えたレイヤーセッションログは解除時と起動時に削除されます。0 = 削除しない（各ゲームのフォルダには常に最新 1 件を保持）';

  @override
  String get settingsLayerLogKeep => 'レイヤーログの保持日数';

  @override
  String settingsLayerScanFailed(String error) {
    return 'スキャンに失敗しました。再試行できます：$error';
  }

  @override
  String get settingsLayerSection => 'キャプチャレイヤー管理';

  @override
  String get settingsLayerSource => 'キャプチャレイヤーの提供元';

  @override
  String get settingsLayerSourceBundled => '内蔵 bundled · fork（アプリに同梱）';

  @override
  String get settingsLayerSourceExtended => '外部 extended · RenderDocCmd';

  @override
  String get settingsLayerSourceLocked => '提供元はロックされています';

  @override
  String get settingsLayerSourceLockedDescription =>
      '先にすべてのターゲットを解除して接続を切断してください';

  @override
  String get settingsModuleStateUnavailable =>
      'モジュールの状態を取得できません。「コントロール」ページで root とモジュールを確認してください';

  @override
  String get settingsNoUsableSo => '使用可能な SO が見つかりません';

  @override
  String get settingsNotSelected => '未選択';

  @override
  String get settingsNotSupportedSocket => '非対応（socket を使用）';

  @override
  String settingsOpAgent(String value) {
    return '起動時エージェント = $value';
  }

  @override
  String get settingsOpSaveCompatibility => '互換設定を保存';

  @override
  String get settingsOpSwitchLayerSource => 'キャプチャレイヤーの提供元を切り替え';

  @override
  String settingsOpTriggerMode(String value) {
    return 'トリガー方式 = $value';
  }

  @override
  String get settingsOverlayDefault => '既定（表示）';

  @override
  String get settingsOverlayForceShow => '常に表示';

  @override
  String get settingsOverlayHidden => '非表示';

  @override
  String get settingsOverlayText => 'レイヤー内テキスト';

  @override
  String get settingsOverlayUnavailable => 'レイヤー内テキストの切り替えは使用できません';

  @override
  String get settingsOverlayUnavailableDescription =>
      '現在のキャプチャレイヤーには bundled 拡張が必要です。既存の設定は保持されています';

  @override
  String get settingsPropTriggerSupport => 'プロパティトリガー対応';

  @override
  String get settingsRenderDocSection => 'RenderDoc';

  @override
  String get settingsRescanExternal => '外部提供元を再スキャン';

  @override
  String get settingsRescanExternalDescription =>
      '注入のたびに再取得し、古いコピーで代用しません。プロトコル 9 は接続時に検証されます。';

  @override
  String get settingsRescanHint => '再スキャンしてください';

  @override
  String get settingsScanRenderDocCmd => 'RenderDocCmd をスキャン';

  @override
  String get settingsScanning => 'スキャン中…';

  @override
  String get settingsSelect => '選択';

  @override
  String get settingsSelectedRenderDocCmd => '選択中の RenderDocCmd';

  @override
  String get settingsSelectedSo => '選択中の SO';

  @override
  String get settingsSettingsGate => 'GPU デバッグ設定を書き込む';

  @override
  String get settingsSettingsGateDescription =>
      'アタッチ時に gpu_debug_* settings を書き込みます。オフの場合は何も書き込みません';

  @override
  String get settingsSupported => '対応';

  @override
  String get settingsSystemNotificationSettings => 'システム通知設定';

  @override
  String get settingsSystemNotificationSettingsDescription => '通知の権限とチャンネルを管理';

  @override
  String get settingsThemeDark => 'ダーク';

  @override
  String get settingsThemeLight => 'ライト';

  @override
  String get settingsThemeMode => 'テーマモード';

  @override
  String get settingsThemeSaveFailed => 'テーマを保存できませんでした。もう一度お試しください';

  @override
  String get settingsThemeSystem => 'システムに従う';

  @override
  String get settingsTriggerAuto => '自動（socket 優先、失敗時はプロパティ）';

  @override
  String get settingsTriggerMode => 'トリガー方式';

  @override
  String get settingsTriggerProp => 'プロパティ（debug.rdoc.capturenow）';

  @override
  String get settingsTriggerSocket => 'socket（モジュール内の rdoc-trigger）';

  @override
  String get settingsTriggerWait => '書き込み待機の上限';

  @override
  String get appActionsSection => '操作';

  @override
  String get appCaptureFileMissing => 'そのフレームは削除されたか、現在読み取れません';

  @override
  String get appChooseApp => 'アプリを選択';

  @override
  String get appClosePreview => 'プレビューを閉じる';

  @override
  String get appDefaultShown => 'デフォルト（表示）';

  @override
  String get appDelete => '削除';

  @override
  String get appDetailControlPort => 'target control ポート';

  @override
  String get appDetailInstallFs => 'インストールファイルシステム';

  @override
  String get appDetailInstaller => 'インストール元';

  @override
  String get appDetailLayerFile => 'レイヤーファイル';

  @override
  String get appDetailLayerSha => 'レイヤー SHA256';

  @override
  String get appDetailPairip => 'PairIP 検証';

  @override
  String get appDetailPropTrigger => 'プロパティトリガー';

  @override
  String get appDetailTargetLibDir => 'ターゲット lib ディレクトリ';

  @override
  String get appDisarmBeforeSwitch => 'ターゲットを切り替える前に解除してください';

  @override
  String get appExitSelection => '選択を終了';

  @override
  String get appExportToDownload => 'Download にエクスポート';

  @override
  String appLastValidStatus(String time) {
    return '最後に有効だった状態：$time';
  }

  @override
  String get appLaunchApp => 'アプリを起動';

  @override
  String get appLaunchConfigSection => '起動設定';

  @override
  String appLoadAppsFailed(String error) {
    return 'アプリ一覧を読み取れませんでした：$error';
  }

  @override
  String get appModuleBusy => 'モジュールは別の操作を実行中です';

  @override
  String get appNoMatchingApps => '一致するアプリはありません';

  @override
  String get appNoTargetChosen => 'ターゲットがまだ選択されていません';

  @override
  String get appOpLaunchTarget => 'ターゲットを起動';

  @override
  String get appOpSaveLaunchActivity => '起動 Activity を保存';

  @override
  String appOpSetTarget(String pkg) {
    return 'ターゲットを設定 $pkg';
  }

  @override
  String get appOverlayToggle => 'オーバーレイ';

  @override
  String appProgressWithRequest(String message, String requestId) {
    return '$message（$requestId）';
  }

  @override
  String get appPropTriggerUnsupported =>
      'このレイヤーはプロパティトリガー（debug.rdoc.capturenow）に対応していません。キャプチャは自動的に socket 方式にフォールバックします。プロパティトリガーを有効にするには、新しいレイヤーの .so をモジュールの tools/ に配置してから再度追加してください。';

  @override
  String get appRefreshStatus => '状態を更新';

  @override
  String get appSearchAppsHint => 'アプリ名またはパッケージ名で検索';

  @override
  String get appSelectAllToggle => 'すべて選択 / すべて解除';

  @override
  String appSelectedCount(String count) {
    return '$count 件を選択中';
  }

  @override
  String get appShare => '共有';

  @override
  String get appStatusDetails => '状態の詳細';

  @override
  String get appTabArtifacts => 'キャプチャ';

  @override
  String get appTabControl => 'コントロール';

  @override
  String get appTabSettings => '設定';

  @override
  String get commonBusyRetry => '前の操作を実行中です。完了後に再度お試しください';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String commonExecError(String error) {
    return '実行エラー：$error';
  }

  @override
  String get commonInProgress => '実行中…';

  @override
  String get commonNo => 'いいえ';

  @override
  String commonNoOutputExitCode(String code) {
    return '出力なし（終了コード $code）';
  }

  @override
  String commonRefreshFailed(String error) {
    return '更新に失敗しました：$error';
  }

  @override
  String get commonUnknown => '不明';

  @override
  String get commonYes => 'はい';

  @override
  String get controlArm => '追加';

  @override
  String get controlArmed => '追加済み';

  @override
  String get controlArming => '追加中…';

  @override
  String get controlCapture => 'キャプチャ';

  @override
  String controlCaptureFrames(String frames) {
    return '$frames フレームをキャプチャ';
  }

  @override
  String controlChipCaptures(String count) {
    return 'キャプチャ $count';
  }

  @override
  String controlChipModule(String version) {
    return 'モジュール $version';
  }

  @override
  String controlChipFrida(String port) {
    return 'Frida $port';
  }

  @override
  String controlChipTrigger(String mode) {
    return 'トリガー $mode';
  }

  @override
  String get controlDisarm => '解除';

  @override
  String get controlDisarming => '解除中…';

  @override
  String get controlNoTargetSelected => '対象アプリが選択されていません';

  @override
  String get controlNotArmed => '未追加';

  @override
  String controlOverlayFailed(String error) {
    return 'オーバーレイの操作に失敗しました：$error';
  }

  @override
  String get controlOverlayNotStarted => 'オーバーレイが起動しませんでした。オーバーレイの権限を確認してください';

  @override
  String get controlOverlayNotStopped => 'オーバーレイはまだ停止していません。再試行してください';

  @override
  String controlOverlayStartFailed(String error) {
    return 'オーバーレイが起動しませんでした：$error';
  }

  @override
  String get controlOverlayStarted =>
      'オーバーレイを起動しました：バブルはドラッグでき、タップすると操作パネルが開きます';

  @override
  String get controlOverlayStarting => 'オーバーレイを起動中…';

  @override
  String get controlOverlayStopped => 'オーバーレイを停止しました';

  @override
  String get controlOverlayStopping => 'オーバーレイを停止中…';

  @override
  String get controlStatusUnknown => '状態不明';

  @override
  String get controlTargetNoneOrUninstalled => '対象アプリがインストールされていないか、未選択です';

  @override
  String get controlTargetNotInstalled => 'ターゲットがインストールされていません';

  @override
  String controlTargetRunning(String pid) {
    return 'ターゲット実行中 · pid $pid';
  }

  @override
  String get controlTargetStopped => 'ターゲットは実行中ではありません';

  @override
  String get repairBannerText =>
      'インクリメンタルインストールを検出：ターゲットの lib ディレクトリが書き込み不可のため、追加を完了できません';

  @override
  String get repairBusyHint => '修復中は追加もキャプチャもできません。完了後に「追加」を手動でタップしてください。';

  @override
  String repairConfirmIntro(String fs) {
    return 'ターゲットは Play のストリーミングインストール（$fs）のため、アプリの lib ディレクトリが書き込み不可で、追加に失敗します。\n\n修復方法：現在インストールされている APK を完全に再インストールします。アプリデータは保持され、再ダウンロードも不要ですが、APK サイズの約 2 倍の空き容量が必要です。';
  }

  @override
  String get repairConfirmKeepPower =>
      '開始後はデバイスを電源につないだままにし、完了まで強制再起動しないでください。';

  @override
  String get repairConfirmPairipKnown => 'このアプリには PairIP 起動検証があります';

  @override
  String get repairConfirmPairipUnknown => 'このアプリの PairIP 状態は不明です';

  @override
  String repairConfirmSpoofWarning(String pairip) {
    return '$pairip：再インストールでインストール元が書き換えられる場合があり、その場合は復元が必要です。復元中はシステム画面が約 30〜60 秒黒くなり、このアプリは閉じられます。修復が終わったら再度開いてください。';
  }

  @override
  String get repairConfirmTitle => 'インクリメンタルインストールを検出';

  @override
  String repairDetectedRunning(String phase) {
    return '実行中のインストール修復を検出：$phase';
  }

  @override
  String repairErrorSuffix(String error) {
    return '（$error）';
  }

  @override
  String repairFailed(String error) {
    return 'インストール修復に失敗しました：$error';
  }

  @override
  String get repairIncrementalHint =>
      'インクリメンタルインストールを検出：下の「インストール修復」で自動的に修復できます。';

  @override
  String get repairInstallAction => 'インストール修復';

  @override
  String repairNotStarted(String message) {
    return 'インストール修復は実行されませんでした\n$message';
  }

  @override
  String get repairPrecheckRunning => 'インストール修復：事前チェック…';

  @override
  String repairProgress(String phase) {
    return 'インストール修復：$phase';
  }

  @override
  String repairProgressPercent(String percent, String phase) {
    return 'インストール修復：$phase$percent';
  }

  @override
  String repairProgressWithPercent(String percent, String phase) {
    return 'インストール修復：$phase $percent%';
  }

  @override
  String get repairStart => '修復を開始';

  @override
  String repairStarted(String apks, String sizeMb) {
    return 'インストール修復を開始しました：APK $apks 個、合計 $sizeMb MB';
  }

  @override
  String get repairStartedSpoofNote =>
      '。インストール元が書き換えられた場合は自動的に復元されます。その間、システム画面は約30秒黒くなります';

  @override
  String get repairTimedOut =>
      'インストール修復がタイムアウトしました：デバイスの状態を確認して再試行するか、CLI で repair status を確認してください';

  @override
  String get previewSimulatedPlaceholder => 'シミュレーションプレビュー';

  @override
  String get commonSecondsUnit => '秒';

  @override
  String settingsNumberConfirm(String label) {
    return '$label を確定';
  }

  @override
  String get settingsNumberUnsaved => '未保存';
}
