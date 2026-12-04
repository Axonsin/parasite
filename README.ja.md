# RDC-Parasite

[English](README.md) · [中文](README.zh-CN.md) · **日本語**

<p align="center">
  <img src="app/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="Parasite" width="128" />
  <br />
  <strong>Parasite は、モバイル端末における RenderDoc の制限を解除するための KernelSU モジュールです。</strong>
</p>


<p align="center">
  <img src="https://img.shields.io/badge/Release-v0.15.4-blue.svg" alt="Release" />
  <img src="https://img.shields.io/badge/Android-8.0+_(API_26+)-brightgreen.svg" alt="Android" />
  <img src="https://img.shields.io/badge/Architecture-ARM64--v8a-orange.svg" alt="Architecture" />
  <img src="https://img.shields.io/badge/Root-KernelSU%20%7C%20APatch%20%7C%20Magisk-red.svg" alt="Root Solution" />
  <img src="https://img.shields.io/badge/RenderDoc-Protocol_9_(v1.44~v1.46+)-blueviolet.svg" alt="RenderDoc Protocol" />
  <img src="https://img.shields.io/badge/License-AGPL--3.0-blue.svg" alt="License" />
</p>

---

# プロジェクト概要

**Parasite** は **KernelSU モジュール** とオプションの **Flutter ホストアプリ** を組み合わせたツールです。モジュール間通信と `su` 権限によるデバイス環境の準備を通じて、適切な実機に `renderdoc.so` を配置し、PC に接続することなく指定したアプリケーションパッケージのフレームキャプチャを行えます。

リリース版で不要な要素が削られた、インストルメントされていないパッケージのデバッグに特に適しており、リリース版パッケージから報告されたレンダリング問題を再現して比較するのに役立ちます。

既定では、変更を加えた RenderDoc v1.46 を使用してキャプチャを行います。

---

## 主な機能

- より手軽なスタンドアロンクライアント：直感的なアプリ選択、ステータス詳細の展開、キャプチャタイムラインの管理、きめ細かな互換性設定、システムレベルの診断を提供します。
- 一部の Unity ゲームで Vulkan の初期化時にポインタが見つからない問題に対する専用の対応を行っています。また、一部アプリ向けの特殊な RenderDoc 対応とフォールバックも備えています。
- Play ストアアプリ向けのインストール修復：Play のストリーミングインストールで生成される incremental-fs フォルダーや PairIP の検証を受けるアプリを扱えます。確認後はアプリを完全に再インストールし、インストール元を復元することで、lib ディレクトリが書き込み不可であることが原因のキャプチャ失敗を解消します。
- 同梱バージョンでは renderdoc.so に独自の変更を加えています。PLT/GOT フックの代わりに inlinehook を追加し、グローバルプロパティのデバッグにも対応しています。

---

# 動作環境

私がテストに使用した端末は Legion Y700（第 3 世代）です。

|  | 要件 |
| :--- | :--- |
| **推奨デバイスアーキテクチャ** | `AArch64 (ARM64-v8a)` |
| **Android バージョン（テスト時）** | Android 15 |
| **Root 実行環境** | KernelSU / SukiSU-Ultra |
| **必要なサポート** | 端末には少なくとも `resetprop` `su` ツールのサポートが必要です。これは KernelSU に標準搭載されており、比較的新しい Magisk でも（おそらく）使用できます |
| **PC 再生環境** | RenderDoc 公式 v1.46+ を推奨 |

### 併用を推奨するモジュール：

- [SUSFS-FOR—KERNELSU](https://github.com/sidex15/susfs4ksu-module)：環境をさらに偽装するシステムモジュールです。resetprop によって生じる変数変更の問題を打ち消せる可能性があり、複数のゲームの Root 検出への対策にも使用できます。

---

## 上級者向け

### 1. コマンドライン操作 (CLI)
Flutter を起動せずに、root ADB シェルまたは端末のターミナルからターゲットの設定、追加、キャプチャ、成果物の照会とエクスポートを行えます。コマンドの一覧は [CLI リファレンス](docs/reference/CLI.ja.md) を参照してください。
```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# 現在の状態と概要を表示
su -c "sh $SH overview"

# ターゲットを登録・選択（既存のターゲットも使用可）し、追加して起動
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"

# リアルタイムのターゲット検出とキャプチャ（1 フレーム）
su -c "sh $SH trigger 1 auto"

# 同期・照会・成果物のエクスポート。ID は capture list から取得
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"

# 追加を解除
su -c "sh $SH disarm"
```

共有エクスポートファイルは `/sdcard/Download/RDCParasite` にあります。タスクは `capture export` が返す job ID で照会またはキャンセルできます。



# バージョン履歴

**v1.0.0**: 数週間にわたる KSU での安定性テストを経て、このモジュールがリリースされました

---

# その他

## 言語

アプリの「設定 → 言語」で English / 中文 / 日本語 / システムに従う を選択できます（既定は English）。このドキュメントは English（既定）・中文・日本語 の 3 版で提供しています。

## 今後の展望

安定した Magisk サポートを追加します。（現在も Magisk は使用可能ですが、まだ十分な安定性テストを行っていません）

## 原画

アイコン画像は AI による作成で、原画の作者は @Laoyb です。

## Legal Disclaimer

```
This project is intended for educational and personal use only. It is not intended for any commercial purposes or distribution.
```

この声明はプロジェクトの用途を説明するものであり、下記の [AGPL-3.0](LICENSE) が付与する権利に対する追加の制限ではありません。

## ライセンス

- **Parasite 本体**（KernelSU モジュール、アプリ、およびリポジトリのソースコードを含む）は [GNU Affero General Public License v3.0（AGPL-3.0）](https://www.gnu.org/licenses/agpl-3.0.html) の下で公開されています。ライセンス全文はリポジトリ直下の [LICENSE](LICENSE) を参照してください。
- **同梱の RenderDoc を含む上流コンポーネント** は **MIT** ライセンスです。本プロジェクトのキャプチャレイヤーは [RenderDoc](https://github.com/baldurk/renderdoc) を基にカスタマイズ・拡張したもので、上流の MIT ライセンスに従います。元のライセンス表記とサードパーティの謝辞は [app/assets/renderdoc-license.txt](app/assets/renderdoc-license.txt) にあります。
