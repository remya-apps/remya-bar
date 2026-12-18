<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Remy'a Bar アイコン">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">Arch Linux Hyprland 向けの多機能ステータスバー</h3>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Hyprland-1793D1?style=flat-square&logo=linux&logoColor=white" alt="Platform: Linux | Hyprland">
  <img src="https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Rust-2024-dea584?logo=rust" alt="Rust">
  <img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial-blue" alt="License">
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.es.md">Español</a> ·
  <strong>日本語</strong>
</p>

**Linux Hyprland** 向けのモダンで滑らかなデスクトップステータスバーです。**Flutter** と **Material Design 3 Expressive** で構築され、高性能な **Rust** エンジンによって支えられています。[illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar) からビジュアルの着想を得ており、豊富なステータスウィジェットを提供します。

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> このソフトウェアは現在 **ベータ版** であり、バグや不安定な動作が含まれる可能性があります。機能、挙動、CLI オプション、設定インターフェースは引き続き改善されており、変更されることがあります。

## 🚀 インストール

### 1a. Arch Linux に AUR からインストール

ソースからビルドするなら `remya-bar`、ビルド済みパッケージなら `remya-bar-bin` を選びます。どちらも互換性のある Remya Core を自動でインストールします。

```bash
# paru
paru -S remya-bar

# または yay
yay -S remya-bar
```

### 1b. NixOS x86_64 に flake でインストール

NixOS の flake 入力にリリースの flake を追加します。このモジュールには Remya Core `0.5.0` が含まれます。

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

NixOS 構成の `modules` リストに `inputs.remya-bar.nixosModules.default` を追加し、システムを再構築します。

### 1c. Arch Linux にリリースアーカイブから手動でインストール（x86_64）

先に [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) 以降をインストールします。[Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0) から Linux x86_64 リリースアーカイブと `SHA256SUMS` をダウンロードします。アーカイブを検証し、同梱の `tool/install.py` を実行してください。

```bash
# ファイルハッシュを検証
sha256sum -c SHA256SUMS --ignore-missing

# 展開してインストール
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Hyprland の設定

Hyprland の Lua 設定（例：`~/.config/hypr/hyprland.lua`）に以下のキーバインドを追加し、必要に応じて変更してください。推奨例は次のとおりです：

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- クイック設定サイドバーの切り替え
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- 音量・輝度のキーバインド
hl.bind(
    "XF86AudioRaiseVolume",
    hl.dsp.exec_cmd(barShortcutSignal .. 'VolumeUp "$HYPRLAND_INSTANCE_SIGNATURE"'),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86AudioLowerVolume",
    hl.dsp.exec_cmd(barShortcutSignal .. 'VolumeDown "$HYPRLAND_INSTANCE_SIGNATURE"'),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86AudioMute",
    hl.dsp.exec_cmd(barShortcutSignal .. 'VolumeMute "$HYPRLAND_INSTANCE_SIGNATURE"'),
    { locked = true }
)
hl.bind(
    "XF86MonBrightnessUp",
    hl.dsp.exec_cmd(barShortcutSignal .. 'BrightnessUp "$HYPRLAND_INSTANCE_SIGNATURE"'),
    { locked = true, repeating = true }
)
hl.bind(
    "XF86MonBrightnessDown",
    hl.dsp.exec_cmd(barShortcutSignal .. 'BrightnessDown "$HYPRLAND_INSTANCE_SIGNATURE"'),
    { locked = true, repeating = true }
)

hl.layer_rule({ match = { namespace = "^top\\.remya\\.bar/(notifications-panel|sidebar)$" }, no_anim = true })
```

Shelf は、ドラッグアンドドロップ、クリップボードからの貼り付け（Ctrl+V）、または `remya_bar shelf add` でファイルとテキストを受け取ります。貼り付けでは画像も追加できます。E で保存したテキストを編集し、L でファイルの場所を開きます。使えるコマンドは `remya_bar shelf --help` を参照してください。

## ✨ 機能

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **モニタごとに 1 本のバー**: 各出力に 40 px のカプセルを置き、モニタのホットプラグに追従します。
- **設定できるレイアウト**: ピルはグループに並べ、中央に 1 グループを置きます。
- **Material Design 3 Expressive**: 形状、動き、色を Remya Core 経由で Remy'a Settings と共有し、ライトとダークに対応します。
- **Rust バックエンド**: Hyprland、メディア、通知、システムデータは Rust エンジンから得ます。

### ステータスバーのピル

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="通知、アクティブウィンドウ、リソース、メディアのピル" width="100%"></td>
    <td>
      <ul>
        <li><strong>通知</strong>：未読数とおやすみモードの状態</li>
        <li><strong>アクティブウィンドウ</strong>：フォーカス中の Hyprland ウィンドウのタイトル</li>
        <li><strong>システムリソース</strong>：CPU、メモリ、ネットワーク速度のリアルタイム表示</li>
        <li><strong>メディア</strong>：再生中の曲とその進行。色はアートワークに合わせます</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="ワークスペースと時計のピル" width="100%"></td>
    <td>
      <ul>
        <li><strong>ワークスペース</strong>：アプリアイコン、フォーカスと緊急の表示、特別なワークスペース、ワークスペース間でドラッグアンドドロップできるウィンドウプレビュー</li>
        <li><strong>時計</strong>：Remya 共通形式の時刻と日付</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="タイマーとトレイのピル" width="100%"></td>
    <td>
      <ul>
        <li><strong>タイマー</strong>：次のカウントダウン、アラーム、またはストップウォッチ</li>
        <li><strong>システムトレイ</strong>：StatusNotifierItem のアイコンとメニュー。折りたたみに対応</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="AI 使用量、天気、バッテリー、クイック設定のピル" width="100%"></td>
    <td>
      <ul>
        <li><strong>AI 使用量</strong>：AI サブスクリプションごとの残りクォータ</li>
        <li><strong>天気</strong>：Open-Meteo の現在の気象</li>
        <li><strong>バッテリー</strong>：残量と充電状態</li>
        <li><strong>クイック設定</strong>：ネットワーク、Bluetooth、音量の状態</li>
      </ul>
    </td>
  </tr>
</table>

**Shelf** はファイル、テキスト、新しいダウンロードを保持します。空のときはコンパクトなままで、項目があるとリストの横にプレビューを表示します。

### ホバーカード

各ピルは、そこから伸びる詳細カードを開きます。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="システムリソースカード" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="メディアカード" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>システムモニタ</b>：CPU、GPU、メモリ、ネットワークの履歴</sub></td>
    <td align="center"><sub><b>メディア</b>：アルバムアートの色、シーク、出力音量</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="AI 使用量カード" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="天気カード" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI 使用量</b>：プロバイダごとのセッションおよび週間クォータ、リセット時刻、支出</sub></td>
    <td align="center"><sub><b>天気</b>：体感温度、湿度、風、日の出と日の入り、気温と降水の 1 時間ごとのグラフ</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="時間カード" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="バッテリーカード" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="ピン留めしたタイマー" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>タイマー</b>：カウントダウン、アラーム、ストップウォッチ</sub></td>
    <td align="center"><sub><b>バッテリーとピン留めタイマー</b>：消費電力、健全性、電源プロファイル。デスクトップにピン留めしたタイマー</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="カレンダーとタスク付きの時計カード" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>時計</b>：現地時刻、Google カレンダー、Google ToDo リスト、ローカルの作業中リスト</sub></td>
  </tr>
</table>

### クイック設定と通知

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="クイック設定パネル" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="通知センター" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>クイック設定</b>：明るさ、音量、マイク、接続状態、カスタマイズできるタイル。Remya Screen Capture の画面定規へのショートカットを含む</sub></td>
    <td align="center"><sub><b>通知センター</b>：アプリごとにまとめた通知。手動、スケジュール、フルスクリーンのおやすみモードに対応</sub></td>
  </tr>
</table>

### オンスクリーンディスプレイとトレイメニュー

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="音量 OSD" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="明るさ OSD" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="トレイメニュー" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>：ブースト付きの音量と、ハードウェアまたはソフトウェアの明るさ</sub></td>
    <td align="center"><sub><b>トレイメニュー</b>：バー自身のテーマで表示するアプリメニュー</sub></td>
  </tr>
</table>

### 設定

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="バーの設定、レイアウトページ" width="100%">
</p>

専用の設定ウィンドウでレイアウト、天気、通知、AI クォータリングを扱い、変更はすぐに反映されます。

## ⚡ パフォーマンス

**v0.5.0**: 常駐するバーは、アイドル時に 274 MiB と CPU 1 コアの 5.6% を使います（ディスプレイ 3 台、Intel Core Ultra 7 255H）。

目的、方法、今回の結果: [ベンチマーク](https://apps.remya.top/ja/docs/bar/benchmark).

## ⌨️ 開発

技術構成、準備、確認手順はドキュメントにあります。

- [開発](https://apps.remya.top/ja/docs/bar/development): 技術構成、リポジトリ構成、ブリッジ再生成、確認
- [構成と内部](https://apps.remya.top/ja/docs/bar/internals): ファイル、サービス、依存関係
- [コマンドライン](https://apps.remya.top/ja/docs/bar/cli): フラグ、設定ページ、ショートカット信号
- [ベンチマーク](https://apps.remya.top/ja/docs/bar/benchmark): v0.5.0 のアイドル時メモリと CPU

## 📜 ライセンス

本プロジェクトは [PolyForm Noncommercial License 1.0.0](../LICENSE) のもとで公開されています。サードパーティの表記は `assets/licenses/` に含まれます。
