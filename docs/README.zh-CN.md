<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Remy'a Bar 图标">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">适用于 Arch Linux Hyprland 的多功能状态栏</h3>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Hyprland-1793D1?style=flat-square&logo=linux&logoColor=white" alt="Platform: Linux | Hyprland">
  <img src="https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Rust-2024-dea584?logo=rust" alt="Rust">
  <img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial-blue" alt="License">
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <strong>简体中文</strong> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.ja.md">日本語</a>
</p>

一款面向 **Linux Hyprland** 的现代化流畅桌面状态栏，基于 **Flutter** 与 **Material Design 3 Expressive** 打造，并由高性能 **Rust** 引擎驱动。视觉灵感源自 [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar)，提供丰富的状态组件。

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> 本软件目前处于 **Beta** 测试阶段，可能存在错误或不稳定情况。功能、行为、CLI 选项与配置接口仍在完善中，并可能发生变化。

## 🚀 安装

### 1a. 在 Arch Linux 上通过 AUR 安装

选择 `remya-bar` 从源码构建，或选择 `remya-bar-bin` 安装预编译包。两者都会自动安装兼容版本的 Remya Core。

```bash
# paru
paru -S remya-bar

# 或 yay
yay -S remya-bar
```

### 1b. 在 NixOS x86_64 上通过 flake 安装

将发行版 flake 添加到 NixOS 配置的 flake 输入中。该模块包含 Remya Core `0.7.0`。

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.7.0/remya-bar-0.7.0-nix-x86_64.tar.gz";
```

在系统配置的 `modules` 列表中加入 `inputs.remya-bar.nixosModules.default`，然后重建系统。

### 1c. 在 Arch Linux 上使用发行压缩包手动安装（x86_64）

请先安装 [Remya Core 0.7.0](https://github.com/remya-apps/remya-core/releases/tag/v0.7.0) 或更高版本。从 [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.7.0) 下载 Linux x86_64 发行压缩包和 `SHA256SUMS`，校验后运行随附的 `tool/install.py`。

```bash
# 校验文件哈希
sha256sum -c SHA256SUMS --ignore-missing

# 解压并安装
tar --zstd -xf remya_bar-0.7.0-linux-x86_64.tar.zst
cd remya_bar-0.7.0-linux-x86_64
python tool/install.py
```

### 2. Hyprland 配置

在您的 Hyprland Lua 配置（如 `~/.config/hypr/hyprland.lua`）中添加以下快捷键绑定，并按需要修改。以下是推荐示例：

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- 切换快捷设置侧边栏
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- 音量与亮度快捷键绑定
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

Shelf 接受通过拖放、剪贴板粘贴（Ctrl+V，也支持图片）或 `remya_bar shelf add` 放入的文件和文本。按 E 编辑已暂存的文本，按 L 打开文件所在位置。可用命令见 `remya_bar shelf --help`。

## ✨ 功能特性

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="2560">
</p>

- **每台显示器一条状态栏**：每个输出上一条 40 px 胶囊，并跟随显示器热插拔。
- **布局编辑**：可在分组之间拖动胶囊、移动整个分组，并选择哪个分组保持居中。
- **Material Design 3 Expressive**：形状、动效与颜色通过 Remya Core 与 Remy'a Settings 共享，支持浅色与深色。
- **Rust 后端**：Hyprland、媒体、通知与系统数据来自 Rust 引擎。

### 状态栏胶囊

<p align="center">
  <img src="../showcase/images/group-status.svg" alt="通知、活动窗口、系统资源与媒体胶囊" width="713">
</p>

- **通知**：未读数量与勿扰状态。
- **活动窗口**：当前聚焦的 Hyprland 窗口标题。
- **系统资源**：实时 CPU、内存与网络速率。
- **媒体**：当前曲目及其进度，色调取自封面。

<p align="center">
  <img src="../showcase/images/group-workspaces.svg" alt="工作区与时钟胶囊" width="437">
</p>

- **工作区**：应用图标、焦点与紧急状态指示、特殊工作区，以及可在工作区之间拖放的窗口预览。
- **时钟**：使用 Remya 共享格式的时间与日期。

<p align="center">
  <img src="../showcase/images/group-time.svg" alt="计时器与托盘胶囊" width="280">
</p>

- **计时器**：下一次倒计时、闹钟或秒表。
- **系统托盘**：StatusNotifierItem 图标与菜单，并支持折叠。

<p align="center">
  <img src="../showcase/images/group-system.svg" alt="AI 用量、天气、电池与快捷设置胶囊" width="475">
</p>

- **AI 用量**：各 AI 订阅的剩余配额。
- **天气**：来自 Open-Meteo 的当前天气。
- **电池**：电量与充电状态。
- **快捷设置**：网络、蓝牙与音量状态。

**Shelf** 存放文件、文本和新下载项。没有内容时保持紧凑，有内容时在列表旁显示预览。

### 悬停卡片

将指针悬停在胶囊上会展开其详情卡片。

<p align="center">
  <img src="../showcase/images/card-resources.svg" alt="系统资源卡片" width="420" align="middle">
  <img src="../showcase/images/card-ai-usage.svg" alt="AI 用量卡片" width="420" align="middle">
</p>

- **系统监控**绘制 CPU、GPU、内存与网络活动图表。
- **AI 用量**显示各提供方的会话与每周配额、重置时间与花费。

<p align="center">
  <img src="../showcase/images/card-media.svg" alt="媒体卡片" width="420" align="middle">
  <img src="../showcase/images/card-battery.svg" alt="电池卡片" width="420" align="middle">
</p>

- **媒体**使用专辑封面配色，并包含播放、进度拖动与音量控制。
- **电池**显示功耗、电池健康度与电源模式。

<p align="center">
  <img src="../showcase/images/card-weather.svg" alt="天气卡片" width="420" align="middle">
  <img src="../showcase/images/card-time.svg" alt="时间卡片" width="420" align="middle">
</p>

- **天气**显示体感温度、湿度、日出与日落，以及逐小时温度与降水。
- **计时器**包含倒计时、闹钟与秒表。倒计时可以固定到桌面。

<p align="center">
  <img src="../showcase/images/time-pinned.svg" alt="固定的计时器" width="312">
</p>

<p align="center">
  <img src="../showcase/images/card-clock.svg" alt="带日历与任务的时钟卡片" width="896">
</p>

**时钟**卡片结合本地时间、Google 日历与 Google Tasks。任务分为正在处理、今天、即将到来与稍后。

### 快捷设置与通知

<p align="center">
  <img src="../showcase/images/sidebar.svg" alt="快捷设置面板" width="420">
  <img src="../showcase/images/notifications.svg" alt="通知中心" width="420">
</p>

- **快捷设置**控制亮度、音量、麦克风与连接状态。可自定义磁贴包括 Remya Screen Capture 的屏幕标尺快捷方式。
- **通知中心**按应用分组通知。勿扰可手动开启、按计划运行，或在窗口全屏时启用。

<p align="center">
  <img src="../showcase/images/sidebar-edit.svg" alt="带大磁贴与紧凑磁贴的快捷设置磁贴编辑器" width="420">
</p>

状态栏与快捷设置共用编辑模式。你可以调整大小、重新排列、添加或移除磁贴，并对胶囊与磁贴的更改进行撤销或重做。

### 屏幕显示与托盘菜单

<p align="center">
  <img src="../showcase/images/osd-volume.svg" alt="音量 OSD" width="260" align="middle">
  <img src="../showcase/images/osd-brightness.svg" alt="亮度 OSD" width="260" align="middle">
  <img src="../showcase/images/tray-menu.svg" alt="托盘菜单" width="240" align="middle">
</p>

**屏幕显示**显示音量（含增益）以及硬件或软件亮度。**托盘菜单**使用状态栏主题。

### 设置

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="状态栏设置，布局页" width="1100">
</p>

状态栏设置涵盖布局、天气、通知与 AI 配额环。界面跟随 Remya Core 的语言偏好，并支持 20 种语言。

## ⚡ 性能

**v0.7.0**：常驻状态栏在空闲时占用 233 MiB 内存和单核 6.4% 的 CPU（3 台显示器，Intel Core Ultra 7 255H）。

## ⌨️ 开发

技术栈、环境与检查写在文档里：

- [开发](https://apps.remya.top/zh-CN/docs/bar/development): 技术栈、仓库结构、桥接代码再生与检查
- [配置与内部机制](https://apps.remya.top/zh-CN/docs/bar/internals): 文件、服务与依赖
- [命令行](https://apps.remya.top/zh-CN/docs/bar/cli): 参数、设置页与快捷信号
- [性能测试](https://apps.remya.top/zh-CN/docs/bar/benchmark): 空闲内存与 CPU

## 📜 许可证

本项目基于 [PolyForm Noncommercial License 1.0.0](../LICENSE) 许可证发布。第三方声明收录于 `assets/licenses/`。
