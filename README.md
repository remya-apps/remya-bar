<p align="center">
  <img src="assets/icons/app_icon-full.svg" width="128" alt="Remy'a Bar icon">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">A feature-rich status bar for Arch Linux Hyprland</h3>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20Hyprland-1793D1?style=flat-square&logo=linux&logoColor=white" alt="Platform: Linux | Hyprland">
  <img src="https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Rust-2024-dea584?logo=rust" alt="Rust">
  <img src="https://img.shields.io/badge/License-PolyForm%20Noncommercial-blue" alt="License">
</p>

<p align="center">
  <strong>English</strong> ·
  <a href="docs/README.zh-CN.md">简体中文</a> ·
  <a href="docs/README.zh-TW.md">繁體中文</a> ·
  <a href="docs/README.ru.md">Русский</a> ·
  <a href="docs/README.de.md">Deutsch</a> ·
  <a href="docs/README.es.md">Español</a> ·
  <a href="docs/README.ja.md">日本語</a>
</p>

A modern, fluid desktop status bar for **Linux Hyprland**, built with **Flutter** and **Material Design 3 Expressive**, powered by a high-performance **Rust** engine. Visually inspired by [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar), it provides a rich set of status widgets.

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> This software is currently in **Beta** and may contain bugs or instability. Features, behavior, CLI options, and configuration interfaces are still being refined and are subject to change.

## 🚀 Installation

### 1a. Arch Linux via AUR

Choose `remya-bar` to build from source or `remya-bar-bin` for the prebuilt package. Both install a compatible version of Remya Core automatically.

```bash
# paru
paru -S remya-bar

# or yay
yay -S remya-bar
```

### 1b. NixOS x86_64 via flake

Add the release flake to your NixOS flake inputs. The module includes Remya Core `0.5.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

Add `inputs.remya-bar.nixosModules.default` to your system's `modules` list and rebuild.

### 1c. Manual Arch Linux installation from the release archive (x86_64)

First install [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) or later. Download the Linux x86_64 release archive and `SHA256SUMS` from [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0). Verify the archive and run the bundled `tool/install.py`.

```bash
# Verify file checksum
sha256sum -c SHA256SUMS --ignore-missing

# Extract and install
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Hyprland Configuration

Add the following keybindings to your Hyprland Lua configuration (e.g., `~/.config/hypr/hyprland.lua`) and modify them as needed. Here is a recommended example:

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- Toggle Quick Settings sidebar
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- Volume and brightness keybindings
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

The Shelf accepts files and text by drag and drop, clipboard paste (Ctrl+V), or `remya_bar shelf add`. See `remya_bar shelf --help` for the available commands.

## ✨ Features

<p align="center">
  <img src="showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **One bar per monitor**: a 40 px capsule on every output, following monitor hotplug.
- **Configurable layout**: pills are arranged in groups with a centered group.
- **Material Design 3 Expressive**: shapes, motion, and colors shared with Remy'a Settings through Remya Core, in light and dark.
- **Rust backends**: Hyprland, media, notifications, and system data come from a Rust engine.

### Status Bar Pills

<table>
  <tr>
    <td width="45%" align="center"><img src="showcase/images/group-status.svg" alt="Notifications, active window, resources, and media pills" width="100%"></td>
    <td>
      <ul>
        <li><strong>Notifications</strong>: unread count and Do Not Disturb state</li>
        <li><strong>Active window</strong>: title of the focused Hyprland window</li>
        <li><strong>System resources</strong>: live CPU, memory, and network rates</li>
        <li><strong>Media</strong>: the current track and its progress, tinted by its artwork</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="showcase/images/group-workspaces.svg" alt="Workspaces and clock pills" width="100%"></td>
    <td>
      <ul>
        <li><strong>Workspaces</strong>: app icons, focus and urgency indicators, special workspaces, and window previews with drag and drop between workspaces</li>
        <li><strong>Clock</strong>: time and date in the shared Remya formats</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="showcase/images/group-time.svg" alt="Timer and tray pills" width="100%"></td>
    <td>
      <ul>
        <li><strong>Timers</strong>: the next countdown, alarm, or stopwatch</li>
        <li><strong>System tray</strong>: StatusNotifierItem icons and menus, with folding</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="showcase/images/group-system.svg" alt="AI usage, weather, battery, and Quick Settings pills" width="100%"></td>
    <td>
      <ul>
        <li><strong>AI usage</strong>: remaining quota per AI subscription</li>
        <li><strong>Weather</strong>: current conditions from Open-Meteo</li>
        <li><strong>Battery</strong>: charge level and charging state</li>
        <li><strong>Quick Settings</strong>: network, Bluetooth, and volume status</li>
      </ul>
    </td>
  </tr>
</table>

The **Shelf** holds files, text, and new downloads. It stays compact when empty and shows a preview beside the list when populated.

### Hover Cards

Each pill opens a detail card that grows out of it.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-resources.svg" alt="System resources card" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-media.svg" alt="Media card" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>System Monitor</b>: CPU, GPU, memory, and network history</sub></td>
    <td align="center"><sub><b>Media</b>: Album art colors, seeking, and output volume</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-ai-usage.svg" alt="AI usage card" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-weather.svg" alt="Weather card" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>AI Usage</b>: Session and weekly quotas, reset times, and spend per provider</sub></td>
    <td align="center"><sub><b>Weather</b>: Feels-like, humidity, wind, sunrise and sunset, and an hourly chart of temperature and precipitation</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-time.svg" alt="Time card" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/card-battery.svg" alt="Battery card" width="100%">
      <br><br>
      <img src="showcase/images/time-pinned.svg" alt="Pinned timer" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Timers</b>: Countdowns, alarms, and a stopwatch</sub></td>
    <td align="center"><sub><b>Battery &amp; Pinned Timers</b>: Power draw, health, and power profiles; timers pinned to the desktop</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="showcase/images/card-clock.svg" alt="Clock card with calendar and tasks" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>Clock</b>: Local time, Google Calendar, and Google Tasks with a local Working on list</sub></td>
  </tr>
</table>

### Quick Settings &amp; Notifications

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/sidebar.svg" alt="Quick Settings panel" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="showcase/images/notifications.svg" alt="Notification center" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Quick Settings</b>: Brightness, volume, microphone, connectivity, and customizable tiles, including a screen ruler shortcut for Remya Screen Capture</sub></td>
    <td align="center"><sub><b>Notification Center</b>: Notifications grouped by app, with manual, scheduled, and fullscreen Do Not Disturb</sub></td>
  </tr>
</table>

### On-Screen Display &amp; Tray Menus

<table>
  <tr>
    <td width="50%" align="center">
      <img src="showcase/images/osd-volume.svg" alt="Volume OSD" width="260">
      <br>
      <img src="showcase/images/osd-brightness.svg" alt="Brightness OSD" width="260">
    </td>
    <td width="50%" align="center">
      <img src="showcase/images/tray-menu.svg" alt="Tray menu" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>: Volume with boost, and hardware or software brightness</sub></td>
    <td align="center"><sub><b>Tray Menus</b>: App menus in the bar's own theme</sub></td>
  </tr>
</table>

### Settings

<p align="center">
  <img src="showcase/images/settings-layout.svg" alt="Bar settings, Layout page" width="100%">
</p>

A dedicated settings window covers the layout, weather, notifications, and AI quota rings, and changes apply immediately.

## ⚡ Performance

**v0.5.0**: The resident bar uses 274 MiB and 5.6% of one CPU core while idle (3 displays, Intel Core Ultra 7 255H).

## ⌨️ Development

### Tech Stack & Architecture

- **Flutter**: Pinned to `3.47.9` via FVM, paired with Material Design 3 Expressive (`material_ui`).
  Version 3.50.2 can crash during Wayland frame presentation with Mesa EGL.
  Before upgrading, run the [window smoke test](test/bar_window_smoke.py) on Hyprland.
- **Rust**: `2024` edition, managed as a Cargo workspace using the root `rust-toolchain.toml`.
- **FFI**: Bridges `remya_bar_hyprland` and `remya_bar_system` to Flutter via `flutter_rust_bridge`.
- **Wayland**: Native GTK runtime dynamically linked against `gtk-layer-shell` for per-monitor status bar windows, `BarPopup` floating hosts, and the standalone `--settings` window.
- **Core Integration**: Connects to `remya-core` over session D-Bus (`top.remya.Core1`) via the `remya_client` and `remya_ui` packages to manage shared themes and atomic preference persistence. See [docs/backend.md](docs/backend.md) for contract details.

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

- **Directory Structure**:
  - `lib/main.dart` and `lib/app.dart`: Application startup and root widget composition.
  - `lib/features/`: Feature-based Flutter UI, state, and controllers.
  - `lib/src/rust/`: Modular Rust crates (`hyprland`, `system`, `core`, and generated bridge crates).
  - `linux/`: Native GTK runtime, `gtk-layer-shell` configuration, and desktop packaging scripts.
  - `assets/icons/`: Application icon and feature icons.
  - `tool/install.py`: XDG installation and systemd user service helper script.

### Prerequisites & Setup

- FVM with the Flutter SDK pinned in [`.fvmrc`](.fvmrc)
- Rust toolchain (`2024` edition) managed via `rustup`
- A sibling `../remya-core` checkout during development to provide `packages/remya_client`, `packages/remya_ui`, and `packages/remya_file_icons` (compiled release bundles do not require a sibling source checkout)
- **Remya Core** installed and enabled at runtime (providing `dbus-1/services/top.remya.Core1.service` and `top.remya.core.service`)
- Arch Linux runtime and native build dependencies:

| Dependency                                                        | Purpose                                                             |
|:----------------------------------------------------------------- |:------------------------------------------------------------------- |
| `gtk-layer-shell`, `wayland`, `libxkbcommon`, `wayland-protocols` | Wayland layer-shell surfaces, input handling, and `wayland-scanner` |
| `sqlite`                                                          | Persistent notification history                                     |
| `wl-clipboard` *(optional)*                                       | Copying from and pasting into the Shelf                             |
| `inter-font`, `noto-fonts-cjk` *(optional)*                       | System typography and CJK fallback                                  |
| `networkmanager`, `bluez`                                         | Network and Bluetooth Quick Settings toggles                        |
| `nvidia-utils` *(optional)*                                       | Provides `libnvidia-ml.so.1` for NVIDIA GPU metrics                 |
| `codexbar-cli` *(optional)*                                       | Provides `codexbar` executable for AI quota                         |

```bash
fvm install
fvm flutter pub get
```

After modifying Rust bridge APIs, regenerate the bindings with
`flutter_rust_bridge_codegen` 2.13.0 and `cargo-expand` available on PATH.
Use the Flutter SDK pinned by FVM, then run from the repository root:

```bash
PATH="$PWD/.fvm/flutter_sdk/bin:$PATH" flutter_rust_bridge_codegen generate --config-file flutter_rust_bridge.yaml
PATH="$PWD/.fvm/flutter_sdk/bin:$PATH" flutter_rust_bridge_codegen generate --config-file flutter_rust_bridge.system.yaml
fvm dart format lib/src/rust/hyprland_bridge lib/src/rust/system_bridge
cargo fmt --all
```

### Validation & Local Installation

```bash
# Dart formatting, static analysis, and tests
fvm dart format --output=none --set-exit-if-changed lib test
fvm flutter analyze
fvm flutter test

# Rust formatting, lints, and tests
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Linux debug build and native lifecycle / smoke tests
fvm flutter build linux --debug
cmake --build build/linux/x64/debug --target bar_lifecycle_test
build/linux/x64/debug/bundle/bar_lifecycle_test
python test/bar_window_smoke.py  # Requires a running Hyprland session

# Release build and install to local XDG directories
fvm flutter build linux --release
python tool/install.py
```

## 📜 License

This project is released under the [PolyForm Noncommercial License 1.0.0](LICENSE). Third-party notices are included in `assets/licenses/`.
