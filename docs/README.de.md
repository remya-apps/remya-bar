<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Remy'a Bar Symbol">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">Eine vielseitige Statusleiste für Arch Linux Hyprland</h3>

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
  <strong>Deutsch</strong> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.ja.md">日本語</a>
</p>

Eine moderne, flüssige Desktop-Statusleiste für **Linux Hyprland**, entwickelt mit **Flutter** und **Material Design 3 Expressive**, angetrieben von einer leistungsstarken **Rust**-Engine. Visuell inspiriert von [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar), bietet sie eine Vielzahl von Status-Widgets.

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> Diese Software befindet sich derzeit in der **Beta**-Phase und kann Fehler oder Instabilitäten enthalten. Funktionen, Verhalten, CLI-Optionen und Konfigurationsschnittstellen werden noch verfeinert und können sich ändern.

## 🚀 Installation

### 1a. Arch Linux über AUR

Wähle `remya-bar`, um aus dem Quelltext zu bauen, oder `remya-bar-bin` für das vorkompilierte Paket. Beide installieren automatisch eine passende Version von Remya Core.

```bash
# paru
paru -S remya-bar

# oder yay
yay -S remya-bar
```

### 1b. NixOS x86_64 über Flake

Füge den Release-Flake zu den Eingaben deines NixOS-Flakes hinzu. Das Modul enthält Remya Core `0.5.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

Füge `inputs.remya-bar.nixosModules.default` zur `modules`-Liste deiner Systemkonfiguration hinzu und baue das System neu.

### 1c. Manuelle Installation unter Arch Linux aus dem Release-Archiv (x86_64)

Installiere zuerst [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) oder neuer. Lade das Linux-x86_64-Release-Archiv und `SHA256SUMS` von [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0) herunter. Prüfe das Archiv und führe das mitgelieferte `tool/install.py` aus.

```bash
# Datei-Prüfsumme verifizieren
sha256sum -c SHA256SUMS --ignore-missing

# Entpacken und installieren
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Hyprland-Konfiguration

Füge folgende Tastenkürzel in deine Hyprland-Lua-Konfiguration (z. B. `~/.config/hypr/hyprland.lua`) ein und passe sie bei Bedarf an. Hier ist ein empfohlenes Beispiel:

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- Schnelleinstellungen-Seitenleiste umschalten
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- Lautstärke- und Helligkeits-Tastenkürzel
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

Das Shelf nimmt Dateien und Text per Drag-and-drop, aus der Zwischenablage (Ctrl+V) oder mit `remya_bar shelf add` entgegen. Die verfügbaren Befehle stehen in `remya_bar shelf --help`.

## ✨ Funktionen

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **Eine Leiste pro Monitor**: eine 40-px-Kapsel auf jedem Ausgang, die dem An- und Abstecken von Monitoren folgt.
- **Konfigurierbares Layout**: Pills sind in Gruppen angeordnet, darunter eine zentrierte Gruppe.
- **Material Design 3 Expressive**: Formen, Bewegung und Farben, die über Remya Core mit Remy'a Settings geteilt werden, in Hell und Dunkel.
- **Rust-Backends**: Hyprland-, Medien-, Benachrichtigungs- und Systemdaten kommen von einer Rust-Engine.

### Statusleisten-Pills

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="Pills für Benachrichtigungen, aktives Fenster, Ressourcen und Medien" width="100%"></td>
    <td>
      <ul>
        <li><strong>Benachrichtigungen</strong>: Anzahl ungelesener Meldungen und Nicht-stören-Status</li>
        <li><strong>Aktives Fenster</strong>: Titel des fokussierten Hyprland-Fensters</li>
        <li><strong>Systemressourcen</strong>: aktuelle CPU-, Speicher- und Netzwerkraten</li>
        <li><strong>Medien</strong>: aktueller Titel und Fortschritt, eingefärbt nach dem Cover</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="Pills für Arbeitsbereiche und Uhr" width="100%"></td>
    <td>
      <ul>
        <li><strong>Arbeitsbereiche</strong>: App-Symbole, Fokus- und Dringlichkeitsanzeigen, spezielle Arbeitsbereiche und Fenstervorschauen mit Drag-and-drop zwischen Arbeitsbereichen</li>
        <li><strong>Uhr</strong>: Uhrzeit und Datum in den gemeinsamen Remya-Formaten</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="Pills für Timer und Ablage" width="100%"></td>
    <td>
      <ul>
        <li><strong>Timer</strong>: der nächste Countdown, Wecker oder die Stoppuhr</li>
        <li><strong>Systemablage</strong>: StatusNotifierItem-Symbole und -Menüs, mit Einklappen</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="Pills für KI-Nutzung, Wetter, Akku und Schnelleinstellungen" width="100%"></td>
    <td>
      <ul>
        <li><strong>KI-Nutzung</strong>: verbleibendes Kontingent je KI-Abonnement</li>
        <li><strong>Wetter</strong>: aktuelle Bedingungen von Open-Meteo</li>
        <li><strong>Akku</strong>: Ladestand und Ladezustand</li>
        <li><strong>Schnelleinstellungen</strong>: Status von Netzwerk, Bluetooth und Lautstärke</li>
      </ul>
    </td>
  </tr>
</table>

Das **Shelf** enthält Dateien, Text und neue Downloads. Ohne Inhalt bleibt es kompakt und zeigt mit Inhalt eine Vorschau neben der Liste.

### Hover-Karten

Jede Pill öffnet eine Detailkarte, die aus ihr herauswächst.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="Karte der Systemressourcen" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="Medienkarte" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Systemmonitor</b>: Verlauf von CPU, GPU, Speicher und Netzwerk</sub></td>
    <td align="center"><sub><b>Medien</b>: Farben des Albumcovers, Spulen und Ausgabelautstärke</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="Karte der KI-Nutzung" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="Wetterkarte" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>KI-Nutzung</b>: Sitzungs- und Wochenkontingente, Rücksetzzeiten und Ausgaben je Anbieter</sub></td>
    <td align="center"><sub><b>Wetter</b>: Gefühlte Temperatur, Luftfeuchtigkeit, Wind, Sonnenauf- und -untergang sowie ein stündliches Diagramm von Temperatur und Niederschlag</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="Zeitkarte" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="Akkukarte" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="Angehefteter Timer" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Timer</b>: Countdowns, Wecker und eine Stoppuhr</sub></td>
    <td align="center"><sub><b>Akku &amp; angeheftete Timer</b>: Leistungsaufnahme, Zustand und Energieprofile; auf dem Desktop angeheftete Timer</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="Uhrkarte mit Kalender und Aufgaben" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>Uhr</b>: Ortszeit, Google Kalender und Google Tasks mit einer lokalen Liste für laufende Aufgaben</sub></td>
  </tr>
</table>

### Schnelleinstellungen &amp; Benachrichtigungen

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="Schnelleinstellungen" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="Benachrichtigungszentrale" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Schnelleinstellungen</b>: Helligkeit, Lautstärke, Mikrofon, Konnektivität und anpassbare Kacheln, darunter eine Verknüpfung zum Bildschirmlineal von Remya Screen Capture</sub></td>
    <td align="center"><sub><b>Benachrichtigungszentrale</b>: nach App gruppierte Benachrichtigungen, mit manuellem, geplantem und Vollbild-Nicht-stören</sub></td>
  </tr>
</table>

### Bildschirmanzeige &amp; Ablagemenüs

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="Lautstärke-OSD" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="Helligkeits-OSD" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="Ablagemenü" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>: Lautstärke mit Verstärkung sowie Hardware- oder Software-Helligkeit</sub></td>
    <td align="center"><sub><b>Ablagemenüs</b>: App-Menüs im eigenen Thema der Leiste</sub></td>
  </tr>
</table>

### Einstellungen

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="Leisteneinstellungen, Seite Layout" width="100%">
</p>

Ein eigenes Einstellungsfenster umfasst Layout, Wetter, Benachrichtigungen und KI-Kontingentringe, und Änderungen gelten sofort.

## ⚡ Leistung

**v0.5.0**: Die residente Leiste belegt im Leerlauf 274 MiB und 5.6% eines CPU-Kerns (3 Bildschirme, Intel Core Ultra 7 255H).

## ⌨️ Entwicklung

### Tech-Stack & Architektur

- **Flutter**: Über FVM auf `3.47.9` fixiert, kombiniert mit Material Design 3 Expressive (`material_ui`).
  Version 3.50.2 kann bei der Wayland-Frame-Darstellung mit Mesa EGL abstürzen.
  Führe vor dem Upgrade den [Fenster-Smoketest](../test/bar_window_smoke.py) unter Hyprland aus.
- **Rust**: `2024` Edition, verwaltet als Cargo-Workspace mit der `rust-toolchain.toml` im Stammverzeichnis.
- **FFI**: Bindet `remya_bar_hyprland` und `remya_bar_system` über `flutter_rust_bridge` an Flutter an.
- **Wayland**: Nativer GTK-Runner mit dynamisch gelinktem `gtk-layer-shell` für Statusleistenfenster pro Monitor, schwebende `BarPopup`-Hosts sowie das eigenständige `--settings`-Fenster.
- **Core-Integration**: Verbindet sich über Sitzungs-D-Bus (`top.remya.Core1`) mit den von `remya-core` bereitgestellten Paketen `remya_client` und `remya_ui` zur Verwaltung gemeinsamer Themes und atomarer Einstellungs-Persistenz. Vertragsdetails siehe [docs/backend.md](backend.md).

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

- **Verzeichnisstruktur**:
  - `lib/main.dart` und `lib/app.dart`: Anwendungsstart und Wurzel-Widget-Aufbau.
  - `lib/features/`: Nach Funktionsmodulen gegliederte Flutter-UI, Zustände und Controller.
  - `lib/src/rust/`: Modulare Rust-Crates (`hyprland`, `system`, `core` und generierte Bridge-Crates).
  - `linux/`: Nativer GTK-Runner, `gtk-layer-shell`-Konfiguration und Desktop-Paketierungsskripte.
  - `assets/icons/`: App-Symbol und Funktionssymbole.
  - `tool/install.py`: XDG-Installations- und systemd-Benutzerdienst-Hilfsskript.

### Voraussetzungen & Einrichtung

- FVM mit installiertem Flutter SDK `3.47.9`
- Über `rustup` verwaltete Rust-Toolchain (`2024` Edition)
- Während der Entwicklung ist ein benachbarter `../remya-core`-Checkout für `packages/remya_client`, `packages/remya_ui` und `packages/remya_file_icons` erforderlich (kompilierte Release-Pakete benötigen keinen benachbarten Quellcode-Checkout)
- Zur Laufzeit muss **Remya Core** installiert und aktiviert sein (stellt `dbus-1/services/top.remya.Core1.service` und `top.remya.core.service` bereit)
- Laufzeit- und native Build-Abhängigkeiten unter Arch Linux:

| Abhängigkeit | Zweck |
| :--- | :--- |
| `gtk-layer-shell`, `wayland`, `libxkbcommon`, `wayland-protocols` | Wayland-Layer-Shell-Oberflächen, Eingabeverarbeitung und `wayland-scanner` |
| `sqlite` | Persistenter Benachrichtigungsverlauf |
| `wl-clipboard` *(optional)* | Kopieren aus dem Shelf und Einfügen in das Shelf |
| `inter-font`, `noto-fonts-cjk` *(optional)* | Systemtypografie und CJK-Fallback |
| `networkmanager`, `bluez` | Netzwerk- und Bluetooth-Schalter in den Schnelleinstellungen |
| `nvidia-utils` *(optional)* | Stellt `libnvidia-ml.so.1` für NVIDIA-GPU-Metriken bereit |
| `codexbar-cli` *(optional)* | Stellt `codexbar`-Programm für KI-Kontingente bereit |

```bash
fvm install
fvm flutter pub get
```

Nach Änderungen an einer Rust-Bridge-API müssen die Bindings mit `flutter_rust_bridge_codegen` und `flutter_rust_bridge.yaml` neu generiert werden.

### Validierung & lokale Installation

```bash
# Dart-Formatierung, statische Analyse und Tests
fvm dart format --output=none --set-exit-if-changed lib test
fvm flutter analyze
fvm flutter test

# Rust-Formatierung, Lints und Tests
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Linux-Debug-Build und native Lebenszyklus- / Smoke-Tests
fvm flutter build linux --debug
cmake --build build/linux/x64/debug --target bar_lifecycle_test
build/linux/x64/debug/bundle/bar_lifecycle_test
python test/bar_window_smoke.py  # Erfordert eine laufende Hyprland-Sitzung

# Release-Build und Installation in lokale XDG-Verzeichnisse
fvm flutter build linux --release
python tool/install.py
```

## 📜 Lizenz

Dieses Projekt steht unter der [PolyForm Noncommercial License 1.0.0](../LICENSE). Hinweise zu Drittanbietern stehen in `assets/licenses/`.
