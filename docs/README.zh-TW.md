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

將發行版 flake 加入 NixOS 設定的 flake 輸入。此模組包含 Remya Core `0.6.0`。

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.6.0/remya-bar-0.6.0-nix-x86_64.tar.gz";
```

將 `inputs.remya-bar.nixosModules.default` 加入系統設定的 `modules` 清單，然後重建系統。

### 1c. 在 Arch Linux 上使用發行壓縮檔手動安裝（x86_64）

請先安裝 [Remya Core 0.6.0](https://github.com/remya-apps/remya-core/releases/tag/v0.6.0) 或更新版本。從 [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.6.0) 下載 Linux x86_64 發行壓縮檔和 `SHA256SUMS`，驗證後執行隨附的 `tool/install.py`。

```bash
# 校驗檔案雜湊
sha256sum -c SHA256SUMS --ignore-missing

# 解壓縮並安裝
tar --zstd -xf remya_bar-0.6.0-linux-x86_64.tar.zst
cd remya_bar-0.6.0-linux-x86_64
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
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="2560">
</p>

- **每台顯示器一條狀態列**：每個輸出上一條 40 px 膠囊，並跟隨顯示器熱插拔。
- **版面編輯**：可在分組之間拖曳膠囊、移動整個分組，並選擇哪個分組保持置中。
- **Material Design 3 Expressive**：形狀、動效與色彩透過 Remya Core 與 Remy'a Settings 共用，支援淺色與深色。
- **Rust 後端**：Hyprland、媒體、通知與系統資料來自 Rust 引擎。

### 狀態列膠囊

<p align="center">
  <img src="../showcase/images/group-status.svg" alt="通知、作用中視窗、系統資源與媒體膠囊" width="713">
</p>

- **通知**：未讀數量與勿擾狀態。
- **作用中視窗**：目前聚焦的 Hyprland 視窗標題。
- **系統資源**：即時 CPU、記憶體與網路速率。
- **媒體**：目前曲目與其進度，色調取自封面。

<p align="center">
  <img src="../showcase/images/group-workspaces.svg" alt="工作區與時鐘膠囊" width="437">
</p>

- **工作區**：應用圖示、焦點與緊急狀態指示、特殊工作區，以及可在工作區之間拖放的視窗預覽。
- **時鐘**：使用 Remya 共用格式的時間與日期。

<p align="center">
  <img src="../showcase/images/group-time.svg" alt="計時器與系統匣膠囊" width="280">
</p>

- **計時器**：下一次倒數、鬧鐘或碼錶。
- **系統匣**：StatusNotifierItem 圖示與選單，並可折疊。

<p align="center">
  <img src="../showcase/images/group-system.svg" alt="AI 用量、天氣、電池與快速設定膠囊" width="475">
</p>

- **AI 用量**：各 AI 訂閱的剩餘配額。
- **天氣**：來自 Open-Meteo 的目前天氣。
- **電池**：電量與充電狀態。
- **快速設定**：網路、藍牙與音量狀態。

**Shelf** 存放檔案、文字和新的下載項目。沒有內容時保持精簡，有內容時在清單旁顯示預覽。

### 懸停卡片

將指標懸停在膠囊上會展開其詳細卡片。

<p align="center">
  <img src="../showcase/images/card-resources.svg" alt="系統資源卡片" width="420" align="middle">
  <img src="../showcase/images/card-ai-usage.svg" alt="AI 用量卡片" width="420" align="middle">
</p>

- **系統監控**繪製 CPU、GPU、記憶體與網路活動圖表。
- **AI 用量**顯示各提供方的工作階段與每週配額、重設時間與花費。

<p align="center">
  <img src="../showcase/images/card-media.svg" alt="媒體卡片" width="420" align="middle">
  <img src="../showcase/images/card-battery.svg" alt="電池卡片" width="420" align="middle">
</p>

- **媒體**使用專輯封面配色，並包含播放、進度拖曳與音量控制。
- **電池**顯示功耗、電池健康度與電源模式。

<p align="center">
  <img src="../showcase/images/card-weather.svg" alt="天氣卡片" width="420" align="middle">
  <img src="../showcase/images/card-time.svg" alt="時間卡片" width="420" align="middle">
</p>

- **天氣**顯示體感溫度、濕度、日出與日落，以及逐小時溫度與降水。
- **計時器**包含倒數、鬧鐘與碼錶。倒數可以釘選到桌面。

<p align="center">
  <img src="../showcase/images/time-pinned.svg" alt="釘選的計時器" width="312">
</p>

<p align="center">
  <img src="../showcase/images/card-clock.svg" alt="帶日曆與任務的時鐘卡片" width="896">
</p>

**時鐘**卡片結合本地時間、Google 日曆與 Google Tasks。任務分為正在處理、今天、即將到來與稍後。

### 快速設定與通知

<p align="center">
  <img src="../showcase/images/sidebar.svg" alt="快速設定面板" width="420">
  <img src="../showcase/images/notifications.svg" alt="通知中心" width="420">
</p>

- **快速設定**控制亮度、音量、麥克風與連線狀態。可自訂磁貼包括 Remya Screen Capture 的螢幕標尺捷徑。
- **通知中心**依應用分組通知。勿擾可手動開啟、依排程執行，或在視窗全螢幕時啟用。

<p align="center">
  <img src="../showcase/images/sidebar-edit.svg" alt="含大型與精簡磁貼的快速設定磁貼編輯器" width="420">
</p>

狀態列與快速設定共用編輯模式。你可以調整大小、重新排列、新增或移除磁貼，並對膠囊與磁貼的變更進行復原或重做。

### 螢幕顯示與系統匣選單

<p align="center">
  <img src="../showcase/images/osd-volume.svg" alt="音量 OSD" width="260" align="middle">
  <img src="../showcase/images/osd-brightness.svg" alt="亮度 OSD" width="260" align="middle">
  <img src="../showcase/images/tray-menu.svg" alt="系統匣選單" width="240" align="middle">
</p>

**螢幕顯示**顯示音量（含增益）以及硬體或軟體亮度。**系統匣選單**使用狀態列主題。

### 設定

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="狀態列設定，版面頁" width="1100">
</p>

狀態列設定涵蓋版面、天氣、通知與 AI 配額環。介面跟隨 Remya Core 的語言偏好，並支援 20 種語言。

## ⚡ 效能

**v0.6.0**：常駐狀態列在閒置時使用 259 MiB 記憶體和單核 9.1% 的 CPU（3 台顯示器，Intel Core Ultra 7 255H）。

## ⌨️ 開發

技術棧、環境與檢查寫在文件裡：

- [開發](https://apps.remya.top/zh-TW/docs/bar/development): 技術棧、倉庫結構、橋接程式再生與檢查
- [設定與內部機制](https://apps.remya.top/zh-TW/docs/bar/internals): 檔案、服務與依賴
- [命令列](https://apps.remya.top/zh-TW/docs/bar/cli): 參數、設定頁與快捷信號
- [效能測試](https://apps.remya.top/zh-TW/docs/bar/benchmark): 閒置記憶體與 CPU

## 📜 授權條款

本專案基於 [PolyForm Noncommercial License 1.0.0](../LICENSE) 授權條款釋出。第三方聲明收錄於 `assets/licenses/`。
