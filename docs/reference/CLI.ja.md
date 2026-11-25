[English](CLI.md) · [中文](CLI.zh-CN.md) · **[日本語](CLI.ja.md)**

# Parasite CLI リファレンス

`rdoc.sh` はモジュールのデバイス側コマンドの入口です。WebUI、action メニュー、アプリの root agent、PC 側スクリプトは最終的にすべてこれを呼び出します。本ページはコマンドの索引です。引数の詳細、応答フィールド、状態遷移は各リファレンスを参照してください。

## 呼び出し方

デバイスには root が必要で、モジュールがインストール済みである必要があります：

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# PC から
adb shell su -c "sh $SH status"

# デバイスのターミナル
su -c "sh $SH status"
```

設定は `/data/adb/parasite/config.sh` にあり、モジュールディレクトリの外にあるため、モジュールを更新してもリセットされません。

規約：

- 終了コード `0` は成功、非ゼロは失敗を表し、通常は同時に `ERROR:` または `usage:` が出力されます。
- `status`、`health`、`overview`、`about`、`control`、`trigger`、`layer`、`target`、`capture list/sync/export-*`、`repair` は主に JSON を返します。`arm`、`disarm`、`launch`、`set`、`agent` などは人間が読めるテキストを出力します。
- アプリは API 4 の引数配列とリクエスト UUID を使用し、本ページに記載された人間向け出力は解析しません。

## 状態と診断

| コマンド | 用途 | 詳細 |
| :--- | :--- | :--- |
| `status` | 完全な状態スナップショット：ターゲット、アタッチ状態、レイヤー、キャプチャ、agent、health | [API_4.md](API_4.md) |
| `health` | 集約されたヘルスチェック JSON。スクリプトとカードで共用 | 本文の「モジュールヘルス」 |
| `card` | モジュールパネルの `status: <health> · <attach>` / `target: <pkg>` の 2 行説明を更新 | 本文の「モジュールヘルス」 |
| `overview` | 軽量な状態。SO ハッシュを計算せず、キャプチャも列挙しない | [MODULE.md](MODULE.md) |
| `about` | モジュール、環境、ビルド記録の読み取り専用情報 | [MODULE.md](MODULE.md) |
| `diagnostics [--app-summary-base64 <summary>]` | 診断パッケージを `/sdcard/Download/rdoc_diag_*.txt` に生成 | [MODULE.md](MODULE.md) |
| `log [N]` | runtime ログの直近 N 行（既定 60、最大 2000） | [REALTIME_CONTROL.md](REALTIME_CONTROL.md) |
| `captures [N]` | ターゲットディレクトリと収集ディレクトリの最新 RDC を一覧表示（既定 20） | [API_4.md](API_4.md) |

## モジュールヘルス

`rdoc.sh health` は集約結果を出力し、`rdoc.sh card` は同じ結果でモジュールパネルを更新します：

```json
{"state":"running","reason":"","checks":{"enabled":true,"agent":true,"api":true,"version":true,"layer":true,"target":true}}
```

| 条件 | `state` | カードのテキスト |
| :--- | :--- | :--- |
| モジュールが無効化または削除マーク済み | `not_running` | `Not running` |
| agent が動作しておらず、`agent=0` または `agent.stopped` が存在 | `not_running` | `Not running` |
| agent が動作していないが、設定が `agent=1` で stop マーカーがない | `problems` | `❌ meet some problems` |
| API、バージョン、レイヤー、ターゲットのいずれかのチェックが失敗 | `problems` | `❌ meet some problems` |
| すべて成功 | `running` | `✅ success running` |

カードは常に 2 行です：

```text
status: ✅ success running · ⚪ Not attached
target: com.Sunborn.SnqxExilium
```

アタッチ状態は `✅ Attached` / `⚪ Not attached` として別に保持されます。KSU でモジュールを無効化すると `service.sh` が実行されなくなり、カードは自己更新できません。その場合はマネージャーの有効スイッチを基準とします。無効化時に agent がまだ生存している場合、メンテナンスループが 30 秒以内に `disable` マーカーを検出し、`Not running` を書き込みます。

## ターゲット管理

| コマンド | 用途 |
| :--- | :--- |
| `target use PKG` | 必要に応じてターゲットを登録し、現在のターゲットに設定。アタッチ中は変更を拒否 |
| `target-add PKG` | ターゲットを追加。既に存在する場合はそのまま返す |
| `select-target PKG` | 現在のターゲット `active_target` を設定 |
| `target-remove PKG` | ターゲットを削除。少なくとも 1 つは残す |
| `packages` | デバイス上のサードパーティアプリのパッケージ名を一覧表示 |

ターゲット一覧と `active_target` は `/data/adb/parasite/config.sh` に保存されます。アタッチ中はターゲットを変更できません。

## アタッチ、起動、キャプチャ

| コマンド | 用途 |
| :--- | :--- |
| `arm [PKG...]` | レイヤーを展開し、キャプチャプロパティを設定。引数なしの場合は現在のターゲットのみアタッチ |
| `disarm [PKG...]` | アタッチを解除し、プロパティ/settings をクリア。引数なしの場合は設定済みの全ターゲットをクリア |
| `control arm` / `control disarm` | `arm` / `disarm` と同じだが、JSON 応答で実際の状態を返す |
| `control state` | 軽量なアタッチ状態の読み取り専用照会 |
| `launch` | 現在のターゲットのアプリを起動（`launch-set` で Activity を上書き可能） |
| `launch-info [PKG]` | 既定/上書き/実際の Activity を照会 |
| `launch-set PKG ACTIVITY [EXTRA_ARGS] [0\|1]` | 現在のターゲットの起動 Activity と追加の `am start` 引数を設定 |
| `trigger [FRAMES] [auto\|socket\|prop]` | キャプチャを要求。フレーム数 1〜10、既定 1 / auto |
| `overlay on\|off\|unset` | レイヤー内テキスト表示のスイッチを設定。bundled レイヤーの overlay 機能が必要 |
| `action` | action メニューの切替ロジック: アタッチ済みなら解除、そうでなければアタッチ |

アタッチには、ターゲットに `lib/arm64` が存在し、Play のストリーミングインストールでないことが必要です。失敗時は `install_incremental`、`libdir_unwritable` などのエラーコードを出力します。`trigger` はターゲットが実行中で継続的にフレームを出している必要があります。詳細は [MODULE.md](MODULE.md) を参照してください。

## リアルタイムターゲット制御

| コマンド | 用途 |
| :--- | :--- |
| `target list` | 現在のターゲットプロセスの `@renderdoc_38920..38927` socket を列挙 |
| `target status` | 接続スナップショットを読み取る |
| `target query REQUEST_UUID` | リアルタイムリクエストの結果を照会 |
| `target connect PID START_TIME PORT [OWNER] [TAKEOVER]` | 指定したプロセスに接続 |
| `target cycle SESSION` | ウィンドウを切り替え |
| `target trigger SESSION [FRAMES]` | 接続済みセッションでキャプチャ |
| `target release SESSION` | セッションを解放 |

リアルタイム接続にはプロトコル 9 が必要で、現在のセッションにバインドされます。失敗してもグローバルプロパティによるトリガーにはフォールバックしません。詳細は [LIVE_TARGET_CONTROL.md](LIVE_TARGET_CONTROL.md) と [REALTIME_CONTROL.md](REALTIME_CONTROL.md) を参照してください。

## キャプチャとエクスポート

| コマンド | 用途 |
| :--- | :--- |
| `collect [full\|quick] [時間予算（秒）]` | 完了した RDC を制御側のメディアディレクトリに収集 |
| `capture list` | キャプチャ索引を一覧表示 |
| `capture show ID` | 単一キャプチャの JSON を返し、ファイル同一性を再検証 |
| `capture path ID` | 検証済みのキャプチャパスを出力 |
| `capture sync` | キャプチャ索引を同期。リアルタイムサービスが準備できている場合はバックグラウンドジョブ経由 |
| `capture sync-start` / `capture sync-status UUID` | バックグラウンド同期の送信と照会 |
| `capture delete ID` | 単一キャプチャを削除 |
| `capture delete-all --all` / `capture delete-all PKG` | すべて、または指定パッケージのキャプチャを削除 |
| `capture thumbnail ID APP_PRIVATE_OUTPUT` | JPEG サムネイルを生成 |
| `capture export ID` | CLI 公開の非同期エクスポート。job と output を返す |
| `capture export-start ID APP_PRIVATE_OUTPUT JOB_ID` | アプリ専用の一時領域への非同期エクスポート |
| `capture export-status JOB_ID` / `capture export-cancel JOB_ID` | エクスポートの照会またはキャンセル |
| `capture cleanup` | 7 日を超えた終了済みエクスポートジョブを整理 |

キャプチャの同一性は永続化された `capture_id` を基準とします。サムネイルとアプリの `export-start` 出力は、アプリ専用の `captures` ディレクトリに既に存在する通常ファイルでなければなりません。

CLI の `capture export ID` は `/sdcard/Download/RDCParasite/` に出力し、`job` と `output` を自動的に返します。同名ファイルがある場合は capture ID 付きの名前を使用し、それでも競合する場合は `export_exists` を返し、上書きしません。終了状態には `path` と `sha256` が含まれます。キャンセルまたは失敗時は今回の一時ファイルのみを削除し、元の RDC は保持します。詳細は [API_4.md](API_4.md) を参照してください。

## キャプチャレイヤー

| コマンド | 用途 |
| :--- | :--- |
| `layer scan` | デバイス上の extended 候補レイヤーをスキャン |
| `layer status` | 現在のソース、機能、実際の展開状況を表示 |
| `layer select bundled` | モジュール内蔵レイヤーを使用 |
| `layer select extended [PACKAGE]` | デバイスにインストールされた RenderDocCmd レイヤーを使用 |
| `layer-logs` | `layer_log_keep` 日を超えたレイヤーログを手動で整理 |

ソースを切り替える前に、すべてのアタッチを解除し、ターゲットを終了して接続を切断する必要があります。詳細は [LAYER_SOURCES.md](LAYER_SOURCES.md) を参照してください。

## エージェント

| コマンド | 用途 |
| :--- | :--- |
| `agent start` | root 側 agent を起動 |
| `agent stop` | agent とその管理下の worker を停止 |
| `agent status` | agent の実際のプロセス状態を表示 |

アプリは `su` を直接呼び出しません。すべての特権操作は agent の専用ファイルリクエストチャネルを経由します。詳細は [APP.md](APP.md) を参照してください。

## 設定

| コマンド | 用途 |
| :--- | :--- |
| `set <key> <value>` | `config.sh` の設定を変更 |
| `set launch_activity ''` | 現在のターゲットの自動起動エントリを復元 |
| `compat-set PKG hook_policy auto\|legacy` | ターゲットごとに Hook ポリシーを設定 |
| `compat-set PKG deployment_name parasite\|original\|khronos\|random` | ターゲットごとにデプロイ名を設定 |
| `compat-set PKG frida_preload LIB.so` | Frida gadget の前にターゲットライブラリを 1 つ先読み（空欄で解除） |
| `compat-set PKG frida_rename 0\|1` | ターゲット内の Frida スレッド名を変更（既定 1） |
| `compat-set PKG frida_unhook SECONDS` | 読み込み後 SECONDS 秒間、libc.so / linker64 から Frida の hook を除去し続ける。0-600（既定 0） |

設定可能なキー：`targets`、`active_target`、`settings_gate`、`force_debuggable`、`trigger_wait`、`trigger_mode`、`agent`、`collect`、`layer_log_keep`、`overlay`、`launch_activity`。既定値と値の範囲は [MODULE.md](MODULE.md) の設定表を参照してください。

## インストール修復

| コマンド | 用途 |
| :--- | :--- |
| `repair start PKG` | 事前チェックを行い、Play インクリメンタルインストール / PairIP 修復を開始 |
| `repair status [JOB]` | ジョブを照会。JOB なしの場合は最新のジョブ |
| `repair cancel JOB` | ステージ境界でキャンセル |
| `repair cleanup` | 7 日前の終了済みジョブを整理 |

修復が完了しても自動ではアタッチされません。状態遷移、エラーコード、ロールバック境界は [REPAIR_INSTALL.md](REPAIR_INSTALL.md) を参照してください。

## よく使うフロー

デバイス上では `help`、`help target`、`help capture` でコマンド概要を確認できます。新しいターゲットを初めて選択するとき、`target use` は同じロック操作内で登録と選択を完了します。既存のターゲットは引き続き `target-add` と `select-target` で段階的に操作できます。

アタッチ、起動、1 フレームのキャプチャ、同期、エクスポート：

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"
su -c "sh $SH trigger 1 auto"
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"
su -c "sh $SH disarm"
```

リアルタイム接続後のキャプチャ：

```sh
su -c "sh $SH target list"
su -c "sh $SH target connect <PID> <START_TIME> <PORT>"
su -c "sh $SH target trigger <SESSION> 1"
su -c "sh $SH target release <SESSION>"
```

インストール修復：

```sh
su -c "sh $SH repair start com.example.game"
su -c "sh $SH repair status"
# 完了後に手動で再アタッチ
su -c "sh $SH arm"
```

## 注意事項

- `arm` は既定で現在のターゲットのみをアタッチします。`disarm` は既定で設定済みの全ターゲットをクリアします。両者の範囲は異なります。
- `trigger` の `auto` は socket を優先します。socket が何も出力せず、レイヤーがプロパティをサポートしている場合にのみ `debug.rdoc.capturenow` にフォールバックします。
- ターゲットは継続的にフレームを出している必要があります。読み込み中、一時停止中、フリーズ中は即座にキャプチャを生成しません。
- `capture delete PACKAGE media NAME.rdc` のようなパス指定の旧形式は API 3 の歴史的なものであり、現在は `capture_id` を基準とします。
