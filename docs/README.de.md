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

Füge den Release-Flake zu den Eingaben deines NixOS-Flakes hinzu. Das Modul enthält Remya Core `0.6.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.6.0/remya-bar-0.6.0-nix-x86_64.tar.gz";
```

Füge `inputs.remya-bar.nixosModules.default` zur `modules`-Liste deiner Systemkonfiguration hinzu und baue das System neu.

### 1c. Manuelle Installation unter Arch Linux aus dem Release-Archiv (x86_64)

Installiere zuerst [Remya Core 0.6.0](https://github.com/remya-apps/remya-core/releases/tag/v0.6.0) oder neuer. Lade das Linux-x86_64-Release-Archiv und `SHA256SUMS` von [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.6.0) herunter. Prüfe das Archiv und führe das mitgelieferte `tool/install.py` aus.

```bash
# Datei-Prüfsumme verifizieren
sha256sum -c SHA256SUMS --ignore-missing

# Entpacken und installieren
tar --zstd -xf remya_bar-0.6.0-linux-x86_64.tar.zst
cd remya_bar-0.6.0-linux-x86_64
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

Das Shelf nimmt Dateien und Text per Drag-and-drop, aus der Zwischenablage (Ctrl+V) oder mit `remya_bar shelf add` entgegen. Aus der Zwischenablage lassen sich auch Bilder einfügen. E bearbeitet einen abgelegten Text, L öffnet den Speicherort einer Datei. Die verfügbaren Befehle stehen in `remya_bar shelf --help`.

## ✨ Funktionen

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="2560">
</p>

- **Eine Leiste pro Monitor**: eine 40-px-Kapsel auf jedem Ausgang, die dem An- und Abstecken von Monitoren folgt.
- **Layoutbearbeitung** lässt dich Pills zwischen Gruppen ziehen, ganze Gruppen verschieben und wählen, welche Gruppe zentriert bleibt.
- **Material Design 3 Expressive**: Formen, Bewegung und Farben, die über Remya Core mit Remy'a Settings geteilt werden, in Hell und Dunkel.
- **Rust-Backends**: Hyprland-, Medien-, Benachrichtigungs- und Systemdaten kommen von einer Rust-Engine.

### Statusleisten-Pills

<p align="center">
  <img src="../showcase/images/group-status.svg" alt="Pills für Benachrichtigungen, aktives Fenster, Ressourcen und Medien" width="713">
</p>

- **Benachrichtigungen**: Anzahl ungelesener Meldungen und Nicht-stören-Status.
- **Aktives Fenster**: Titel des fokussierten Hyprland-Fensters.
- **Systemressourcen**: aktuelle CPU-, Speicher- und Netzwerkraten.
- **Medien**: aktueller Titel und Fortschritt, eingefärbt nach dem Cover.

<p align="center">
  <img src="../showcase/images/group-workspaces.svg" alt="Pills für Arbeitsbereiche und Uhr" width="437">
</p>

- **Arbeitsbereiche**: App-Symbole, Fokus- und Dringlichkeitsanzeigen, spezielle Arbeitsbereiche und Fenstervorschauen mit Drag-and-drop zwischen Arbeitsbereichen.
- **Uhr**: Uhrzeit und Datum in den gemeinsamen Remya-Formaten.

<p align="center">
  <img src="../showcase/images/group-time.svg" alt="Pills für Timer und Ablage" width="280">
</p>

- **Timer**: der nächste Countdown, Wecker oder die Stoppuhr.
- **Systemablage**: StatusNotifierItem-Symbole und -Menüs, mit Einklappen.

<p align="center">
  <img src="../showcase/images/group-system.svg" alt="Pills für KI-Nutzung, Wetter, Akku und Schnelleinstellungen" width="475">
</p>

- **KI-Nutzung**: verbleibendes Kontingent je KI-Abonnement.
- **Wetter**: aktuelle Bedingungen von Open-Meteo.
- **Akku**: Ladestand und Ladezustand.
- **Schnelleinstellungen**: Status von Netzwerk, Bluetooth und Lautstärke.

Das **Shelf** enthält Dateien, Text und neue Downloads. Ohne Inhalt bleibt es kompakt und zeigt mit Inhalt eine Vorschau neben der Liste.

### Hover-Karten

Das Überfahren einer Pill mit dem Zeiger klappt ihre Detailkarte auf.

<p align="center">
  <img src="../showcase/images/card-resources.svg" alt="Karte der Systemressourcen" width="420" align="middle">
  <img src="../showcase/images/card-ai-usage.svg" alt="Karte der KI-Nutzung" width="420" align="middle">
</p>

- **Systemmonitor** zeichnet CPU-, GPU-, Speicher- und Netzwerkaktivität.
- **KI-Nutzung** zeigt Sitzungs- und Wochenkontingente, Rücksetzzeiten und Ausgaben je Anbieter.

<p align="center">
  <img src="../showcase/images/card-media.svg" alt="Medienkarte" width="420" align="middle">
  <img src="../showcase/images/card-battery.svg" alt="Akkukarte" width="420" align="middle">
</p>

- **Medien** nutzen die Farben des Albumcovers und enthalten Wiedergabe, Spulen und Lautstärkeregler.
- **Akku** zeigt Leistungsaufnahme, Akkuzustand und Energieprofile.

<p align="center">
  <img src="../showcase/images/card-weather.svg" alt="Wetterkarte" width="420" align="middle">
  <img src="../showcase/images/card-time.svg" alt="Zeitkarte" width="420" align="middle">
</p>

- **Wetter** zeigt die gefühlte Temperatur, Luftfeuchtigkeit, Sonnenauf- und -untergang sowie stündliche Temperatur und Niederschlag.
- **Timer** umfassen Countdowns, Wecker und eine Stoppuhr. Ein Countdown kann auf dem Desktop angeheftet bleiben.

<p align="center">
  <img src="../showcase/images/time-pinned.svg" alt="Angehefteter Timer" width="312">
</p>

<p align="center">
  <img src="../showcase/images/card-clock.svg" alt="Uhrkarte mit Kalender und Aufgaben" width="896">
</p>

Die **Uhr**-Karte vereint Ortszeit, Google Kalender und Google Tasks. Aufgaben sind in In Arbeit, Heute, Anstehend und Später gruppiert.

### Schnelleinstellungen &amp; Benachrichtigungen

<p align="center">
  <img src="../showcase/images/sidebar.svg" alt="Schnelleinstellungen" width="420">
  <img src="../showcase/images/notifications.svg" alt="Benachrichtigungszentrale" width="420">
</p>

- **Schnelleinstellungen** steuern Helligkeit, Lautstärke, Mikrofon und Konnektivität. Anpassbare Kacheln umfassen eine Verknüpfung zum Bildschirmlineal von Remya Screen Capture.
- **Benachrichtigungszentrale** gruppiert Benachrichtigungen nach App. Nicht stören kann manuell, nach Zeitplan oder bei einem Vollbildfenster laufen.

<p align="center">
  <img src="../showcase/images/sidebar-edit.svg" alt="Kacheleditor der Schnelleinstellungen mit großen und kompakten Kacheln" width="420">
</p>

Leiste und Schnelleinstellungen teilen einen Bearbeitungsmodus. Du kannst Kacheln in der Größe ändern, neu anordnen, hinzufügen oder entfernen und Änderungen an Pills und Kacheln rückgängig machen oder wiederholen.

### Bildschirmanzeige &amp; Ablagemenüs

<p align="center">
  <img src="../showcase/images/osd-volume.svg" alt="Lautstärke-OSD" width="260" align="middle">
  <img src="../showcase/images/osd-brightness.svg" alt="Helligkeits-OSD" width="260" align="middle">
  <img src="../showcase/images/tray-menu.svg" alt="Ablagemenü" width="240" align="middle">
</p>

Die **Bildschirmanzeige** zeigt die Lautstärke einschließlich Verstärkung sowie Hardware- oder Software-Helligkeit. **Ablagemenüs** nutzen das Thema der Leiste.

### Einstellungen

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="Leisteneinstellungen, Seite Layout" width="1100">
</p>

Die Leisteneinstellungen umfassen Layout, Wetter, Benachrichtigungen und KI-Kontingentringe. Die Oberfläche folgt der Spracheinstellung von Remya Core und unterstützt 20 Gebietsschemata.

## ⚡ Leistung

**v0.6.0**: Die residente Leiste belegt im Leerlauf 259 MiB und 9.1% eines CPU-Kerns (3 Bildschirme, Intel Core Ultra 7 255H).

## ⌨️ Entwicklung

Stack, Einrichtung und Prüfungen stehen in der Dokumentation:

- [Entwicklung](https://apps.remya.top/de/docs/bar/development): Stack, Repository, Bridge-Erzeugung und Prüfungen
- [Konfiguration und Interna](https://apps.remya.top/de/docs/bar/internals): Dateien, Dienste und Abhängigkeiten
- [Befehlszeile](https://apps.remya.top/de/docs/bar/cli): Flags, Einstellungsseiten und Kurzbefehle
- [Benchmark](https://apps.remya.top/de/docs/bar/benchmark): Speicher- und CPU-Nutzung im Leerlauf

## 📜 Lizenz

Dieses Projekt steht unter der [PolyForm Noncommercial License 1.0.0](../LICENSE). Hinweise zu Drittanbietern stehen in `assets/licenses/`.
