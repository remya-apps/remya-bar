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

将发行版 flake 添加到 NixOS 配置的 flake 输入中。该模块包含 Remya Core `0.5.0`。

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

在系统配置的 `modules` 列表中加入 `inputs.remya-bar.nixosModules.default`，然后重建系统。

### 1c. 在 Arch Linux 上使用发行压缩包手动安装（x86_64）

请先安装 [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) 或更高版本。从 [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0) 下载 Linux x86_64 发行压缩包和 `SHA256SUMS`，校验后运行随附的 `tool/install.py`。

```bash
# 校验文件哈希
sha256sum -c SHA256SUMS --ignore-missing

# 解压并安装
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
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

Shelf 接受通过拖放、剪贴板粘贴（Ctrl+V）或 `remya_bar shelf add` 放入的文件和文本。可用命令见 `remya_bar shelf --help`。

## ✨ 功能特性

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **每台显示器一条状态栏**: 每个输出上一条 40 px 胶囊，并跟随显示器热插拔。
- **可配置布局**: 胶囊按分组排列，并有一个居中分组。
- **Material Design 3 Expressive**: 形状、动效与颜色通过 Remya Core 与 Remy'a Settings 共享，支持浅色与深色。
- **Rust 后端**: Hyprland、媒体、通知与系统数据来自 Rust 引擎。

### 状态栏胶囊

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="通知、活动窗口、系统资源与媒体胶囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>通知</strong>：未读数量与勿扰状态</li>
        <li><strong>活动窗口</strong>：当前聚焦的 Hyprland 窗口标题</li>
        <li><strong>系统资源</strong>：实时 CPU、内存与网络速率</li>
        <li><strong>媒体</strong>：当前曲目及其进度，色调取自封面</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="工作区与时钟胶囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>工作区</strong>：应用图标、焦点与紧急状态指示、特殊工作区，以及可在工作区之间拖放的窗口预览</li>
        <li><strong>时钟</strong>：使用 Remya 共享格式的时间与日期</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="计时器与托盘胶囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>计时器</strong>：下一次倒计时、闹钟或秒表</li>
        <li><strong>系统托盘</strong>：StatusNotifierItem 图标与菜单，并支持折叠</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="AI 用量、天气、电池与快捷设置胶囊" width="100%"></td>
    <td>
      <ul>
        <li><strong>AI 用量</strong>：各 AI 订阅的剩余配额</li>
        <li><strong>天气</strong>：来自 Open-Meteo 的当前天气</li>
        <li><strong>电池</strong>：电量与充电状态</li>
        <li><strong>快捷设置</strong>：网络、蓝牙与音量状态</li>
      </ul>
    </td>
  </tr>
</table>

**Shelf** 存放文件、文本和新下载项。没有内容时保持紧凑，有内容时在列表旁显示预览。

### 悬停卡片

每个胶囊都会展开一张从自身长出的详情卡片。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="系统资源卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="媒体卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>系统监控</b>：CPU、GPU、内存与网络历史</sub></td>
    <td align="center"><sub><b>媒体</b>：专辑封面配色、进度拖动与输出音量</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="AI 用量卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="天气卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI 用量</b>：各提供方的会话与每周配额、重置时间与花费</sub></td>
    <td align="center"><sub><b>天气</b>：体感温度、湿度、风速、日出与日落，以及温度和降水的逐小时图表</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="时间卡片" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="电池卡片" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="固定的计时器" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>计时器</b>：倒计时、闹钟与秒表</sub></td>
    <td align="center"><sub><b>电池与固定计时器</b>：功耗、健康度与电源模式；固定到桌面的计时器</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="带日历与任务的时钟卡片" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>时钟</b>：本地时间、Google 日历、Google Tasks，以及本地的进行中任务列表</sub></td>
  </tr>
</table>

### 快捷设置与通知

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="快捷设置面板" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="通知中心" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>快捷设置</b>：亮度、音量、麦克风、连接状态，以及可自定义的磁贴，包括 Remya Screen Capture 的屏幕标尺快捷方式</sub></td>
    <td align="center"><sub><b>通知中心</b>：按应用分组的通知，支持手动、定时与全屏勿扰</sub></td>
  </tr>
</table>

### 屏幕显示与托盘菜单

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="音量 OSD" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="亮度 OSD" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="托盘菜单" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>：带增益的音量，以及硬件或软件亮度</sub></td>
    <td align="center"><sub><b>托盘菜单</b>：使用状态栏自身主题的应用菜单</sub></td>
  </tr>
</table>

### 设置

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="状态栏设置，布局页" width="100%">
</p>

独立的设置窗口涵盖布局、天气、通知与 AI 配额环，更改会立即生效。

## ⚡ 性能

**v0.5.0**：常驻状态栏在空闲时占用 274 MiB 内存和单核 5.6% 的 CPU（3 台显示器，Intel Core Ultra 7 255H）。

## ⌨️ 开发

### 技术栈与架构

- **Flutter**：通过 FVM 固定使用 `3.47.9`，搭配 Material Design 3 Expressive（`material_ui`）。
  版本 3.50.2 在使用 Mesa EGL 呈现 Wayland 帧时可能崩溃。
  升级前，请在 Hyprland 上运行[窗口冒烟测试](../test/bar_window_smoke.py)。
- **Rust**：`2024` edition，使用根目录 `rust-toolchain.toml` 作为 Cargo 工作区进行管理。
- **FFI**：通过 `flutter_rust_bridge` 将 `remya_bar_hyprland` 和 `remya_bar_system` 桥接至 Flutter。
- **Wayland**：原生 GTK 运行时动态链接 `gtk-layer-shell`，用于实现逐显示器状态栏窗口、`BarPopup` 浮动宿主以及 `--settings` 独立设置窗口。
- **Core 集成**：通过会话 D-Bus（`top.remya.Core1`）接入 `remya-core` 提供的 `remya_client` 与 `remya_ui` 包，管理共享主题与原子化偏好持久化。契约详情请参阅 [docs/backend.md](backend.md)。

```
┌────────────────────────────────────────────────────────┐
│                   Flutter UI Layer                     │
│  - MD3 Expressive widgets & spring animations          │
│  - Per-monitor GTK Layer-Shell views                   │
│  - Floating popup host (BarPopup) & --settings window  │
└───────────────────────────▲────────────────────────────┘
                            │ flutter_rust_bridge
┌───────────────────────────▼────────────────────────────┐
│                    Rust Workspace                      │
│  - remya_bar_hyprland: Tokio Unix socket IPC & events  │
│  - remya_bar_system: Cached /proc, sysfs, GPU & MPRIS  │
│  - System tray SNI host & DBusMenu client              │
└───────────────────────────▲────────────────────────────┘
                            │ D-Bus (top.remya.Core1)
┌───────────────────────────▼────────────────────────────┐
│                   Remya Core (remyad)                  │
│  - Shared theme tokens, system settings & preferences  │
└────────────────────────────────────────────────────────┘
```

- **目录结构**：
  - `lib/main.dart` 与 `lib/app.dart`：应用启动与根组件组装。
  - `lib/features/`：按功能模块划分的 Flutter UI、状态与控制器。
  - `lib/src/rust/`：模块化 Rust crate（`hyprland`、`system`、`core` 及生成的桥接 crate）。
  - `linux/`：原生 GTK 运行时、`gtk-layer-shell` 配置及桌面打包脚本。
  - `assets/icons/`：应用图标与功能图标。
  - `tool/install.py`：XDG 安装与 systemd 用户服务辅助脚本。

### 环境要求与配置

- 安装了 Flutter SDK `3.47.9` 的 FVM
- 通过 `rustup` 管理的 Rust 工具链（`2024` edition）
- 开发期需要同级目录 `../remya-core` 检出，用于提供 `packages/remya_client`、`packages/remya_ui` 与 `packages/remya_file_icons`（编译后的发行版包无需同级源码检出）
- 运行时需安装并启用 **Remya Core**（提供 `dbus-1/services/top.remya.Core1.service` 与 `top.remya.core.service`）
- Arch Linux 运行时与原生构建依赖：

| 依赖项 | 用途 |
| :--- | :--- |
| `gtk-layer-shell`, `wayland`, `libxkbcommon`, `wayland-protocols` | Wayland layer-shell 表面、输入处理及 `wayland-scanner` |
| `sqlite` | 持久化通知历史记录 |
| `wl-clipboard` *（可选）* | 从 Shelf 复制以及向 Shelf 粘贴 |
| `inter-font`, `noto-fonts-cjk` *（可选）* | 系统排版字体与中日韩字符回退 |
| `networkmanager`, `bluez` | 网络与蓝牙快捷设置开关 |
| `nvidia-utils` *（可选）* | 提供 `libnvidia-ml.so.1` 以采集 NVIDIA GPU 指标 |
| `codexbar-cli` *（可选）* | 提供 `codexbar` 可执行文件以获取 AI 配额 |

```bash
fvm install
fvm flutter pub get
```

修改 Rust 桥接 API 后，请使用 `flutter_rust_bridge_codegen` 和 `flutter_rust_bridge.yaml` 重新生成绑定代码。

### 验证与本地安装

```bash
# Dart 格式化、静态分析与测试
fvm dart format --output=none --set-exit-if-changed lib test
fvm flutter analyze
fvm flutter test

# Rust 格式化、Lint 检查与测试
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Linux 调试构建与原生生命周期 / 冒烟测试
fvm flutter build linux --debug
cmake --build build/linux/x64/debug --target bar_lifecycle_test
build/linux/x64/debug/bundle/bar_lifecycle_test
python test/bar_window_smoke.py  # 需要正在运行的 Hyprland 会话

# 发布构建并安装到本地 XDG 目录
fvm flutter build linux --release
python tool/install.py
```

## 📜 许可证

本项目基于 [PolyForm Noncommercial License 1.0.0](../LICENSE) 许可证发布。第三方声明收录于 `assets/licenses/`。
