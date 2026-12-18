<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Remy'a Bar 圖示">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">適用於 Arch Linux Hyprland 的多功能狀態列</h3>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Hyprland-1793D1?style=flat-square&logo=linux&logoColor=white" alt="Platform: Linux | Hyprland">
  <img src="https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Rust-2024-dea584?logo=rust" alt="Rust">
  <img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial-blue" alt="License">
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <strong>繁體中文</strong> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.ja.md">日本語</a>
</p>

一款面向 **Linux Hyprland** 的現代化流暢桌面狀態列，基於 **Flutter** 與 **Material Design 3 Expressive** 打造，並由高效能 **Rust** 引擎驅動。視覺靈感源自 [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar)，提供豐富的狀態元件。

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> 本軟體目前處於 **Beta** 測試階段，可能存在錯誤或不穩定情況。功能、行為、CLI 選項與設定介面仍在完善中，並可能發生變化。

## 🚀 安裝

### 1a. 在 Arch Linux 上透過 AUR 安裝

選擇 `remya-bar` 從原始碼建置，或選擇 `remya-bar-bin` 安裝預先編譯的套件。兩者都會自動安裝相容版本的 Remya Core。

```bash
# paru
paru -S remya-bar

# 或 yay
yay -S remya-bar
```

### 1b. 在 NixOS x86_64 上透過 flake 安裝

將發行版 flake 加入 NixOS 設定的 flake 輸入。此模組包含 Remya Core `0.5.0`。

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

將 `inputs.remya-bar.nixosModules.default` 加入系統設定的 `modules` 清單，然後重建系統。

### 1c. 在 Arch Linux 上使用發行壓縮檔手動安裝（x86_64）

請先安裝 [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) 或更新版本。從 [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0) 下載 Linux x86_64 發行壓縮檔和 `SHA256SUMS`，驗證後執行隨附的 `tool/install.py`。

```bash
# 校驗檔案雜湊
sha256sum -c SHA256SUMS --ignore-missing

# 解壓縮並安裝
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Hyprland 設定

在您的 Hyprland Lua 設定（如 `~/.config/hypr/hyprland.lua`）中加入以下快捷鍵綁定，並按需要修改。以下是推薦範例：

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- 切換快速設定側邊欄
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- 音量與亮度快捷鍵綁定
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

Shelf 接受透過拖放、剪貼簿貼上（Ctrl+V，也支援圖片）或 `remya_bar shelf add` 放入的檔案和文字。按 E 編輯已暫存的文字，按 L 開啟檔案所在位置。可用命令見 `remya_bar shelf --help`。

## ✨ 功能特色

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **每台顯示器一條狀態列**: 每個輸出上一條 40 px 膠囊，並跟隨顯示器熱插拔。
- **可設定版面**: 膠囊依分組排列，並有一個置中分組。
- **Material Design 3 Expressive**: 形狀、動效與色彩透過 Remya Core 與 Remy'a Settings 共用，支援淺色與深色。
- **Rust 後端**: Hyprland、媒體、通知與系統資料來自 Rust 引擎。

### 狀態列膠囊

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="通知、作用中視窗、系統資源與媒體膠囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>通知</strong>：未讀數量與勿擾狀態</li>
        <li><strong>作用中視窗</strong>：目前聚焦的 Hyprland 視窗標題</li>
        <li><strong>系統資源</strong>：即時 CPU、記憶體與網路速率</li>
        <li><strong>媒體</strong>：目前曲目與其進度，色調取自封面</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="工作區與時鐘膠囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>工作區</strong>：應用圖示、焦點與緊急狀態指示、特殊工作區，以及可在工作區之間拖放的視窗預覽</li>
        <li><strong>時鐘</strong>：使用 Remya 共用格式的時間與日期</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="計時器與系統匣膠囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>計時器</strong>：下一次倒數、鬧鐘或碼錶</li>
        <li><strong>系統匣</strong>：StatusNotifierItem 圖示與選單，並可折疊</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="AI 用量、天氣、電池與快速設定膠囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>AI 用量</strong>：各 AI 訂閱的剩餘配額</li>
        <li><strong>天氣</strong>：來自 Open-Meteo 的目前天氣</li>
        <li><strong>電池</strong>：電量與充電狀態</li>
        <li><strong>快速設定</strong>：網路、藍牙與音量狀態</li>
      </ul>
    </td>
  </tr>
</table>

**Shelf** 存放檔案、文字和新的下載項目。沒有內容時保持精簡，有內容時在清單旁顯示預覽。

### 懸停卡片

每個膠囊都會展開一張從自身長出的詳細卡片。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="系統資源卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="媒體卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>系統監控</b>：CPU、GPU、記憶體與網路歷史</sub></td>
    <td align="center"><sub><b>媒體</b>：專輯封面配色、進度拖曳與輸出音量</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="AI 用量卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="天氣卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI 用量</b>：各提供方的工作階段與每週配額、重設時間與花費</sub></td>
    <td align="center"><sub><b>天氣</b>：體感溫度、濕度、風速、日出與日落，以及溫度與降水的逐小時圖表</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="時間卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="電池卡片" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="釘選的計時器" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>計時器</b>：倒數、鬧鐘與碼錶</sub></td>
    <td align="center"><sub><b>電池與釘選計時器</b>：功耗、健康度與電源模式；釘選到桌面的計時器</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="帶日曆與任務的時鐘卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>時鐘</b>：本地時間、Google 日曆、Google Tasks，以及本地的進行中任務清單</sub></td>
  </tr>
</table>

### 快速設定與通知

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="快速設定面板" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="通知中心" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>快速設定</b>：亮度、音量、麥克風、連線狀態，以及可自訂的磁貼，包括 Remya Screen Capture 的螢幕標尺捷徑</sub></td>
    <td align="center"><sub><b>通知中心</b>：依應用分組的通知，支援手動、排程與全螢幕勿擾</sub></td>
  </tr>
</table>

### 螢幕顯示與系統匣選單

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="音量 OSD" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="亮度 OSD" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="系統匣選單" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>：含增益的音量，以及硬體或軟體亮度</sub></td>
    <td align="center"><sub><b>系統匣選單</b>：使用狀態列自身主題的應用選單</sub></td>
  </tr>
</table>

### 設定

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="狀態列設定，版面頁" width="100%">
</p>

獨立的設定視窗涵蓋版面、天氣、通知與 AI 配額環，變更會立即生效。

## ⚡ 效能

**v0.5.0**：常駐狀態列在閒置時使用 274 MiB 記憶體和單核 5.6% 的 CPU（3 台顯示器，Intel Core Ultra 7 255H）。

目的、方法與這次的結果： [效能測試](https://apps.remya.top/zh-TW/docs/bar/benchmark).

## ⌨️ 開發

技術棧、環境與檢查寫在文件裡：

- [開發](https://apps.remya.top/zh-TW/docs/bar/development): 技術棧、倉庫結構、橋接程式再生與檢查
- [設定與內部機制](https://apps.remya.top/zh-TW/docs/bar/internals): 檔案、服務與依賴
- [命令列](https://apps.remya.top/zh-TW/docs/bar/cli): 參數、設定頁與快捷信號
- [效能測試](https://apps.remya.top/zh-TW/docs/bar/benchmark): v0.5.0 的閒置記憶體與 CPU

## 📜 授權條款

本專案基於 [PolyForm Noncommercial License 1.0.0](../LICENSE) 授權條款釋出。第三方聲明收錄於 `assets/licenses/`。
