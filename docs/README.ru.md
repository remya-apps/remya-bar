<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Значок Remy'a Bar">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">Многофункциональная панель состояния для Arch Linux Hyprland</h3>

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
  <strong>Русский</strong> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.ja.md">日本語</a>
</p>

Современная плавная панель состояния для **Linux Hyprland**, созданная на **Flutter** и **Material Design 3 Expressive** и работающая на высокопроизводительном движке **Rust**. Визуально вдохновлена [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar) и предлагает богатый набор виджетов состояния.

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> Это программное обеспечение находится в стадии **Beta** и может содержать ошибки или работать нестабильно. Функции, поведение, параметры CLI и интерфейсы конфигурации продолжают дорабатываться и могут измениться.

## 🚀 Установка

### 1a. Arch Linux через AUR

Выберите `remya-bar`, чтобы собрать из исходников, или `remya-bar-bin` для готового пакета. Оба варианта автоматически устанавливают совместимую версию Remya Core.

```bash
# paru
paru -S remya-bar

# или yay
yay -S remya-bar
```

### 1b. NixOS x86_64 через flake

Добавьте flake релиза в список входов вашего flake NixOS. Модуль включает Remya Core `0.5.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

Добавьте `inputs.remya-bar.nixosModules.default` в список `modules` системной конфигурации и пересоберите систему.

### 1c. Ручная установка в Arch Linux из релизного архива (x86_64)

Сначала установите [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) или новее. Скачайте релизный архив Linux x86_64 и файл `SHA256SUMS` со страницы [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0). Проверьте архив и запустите скрипт `tool/install.py` из архива.

```bash
# Проверка контрольной суммы
sha256sum -c SHA256SUMS --ignore-missing

# Распаковка и установка
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Настройка Hyprland

Добавьте следующие комбинации клавиш в конфигурацию Hyprland на Lua (например, `~/.config/hypr/hyprland.lua`) и измените их по необходимости. Ниже приведён рекомендуемый пример:

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- Переключение боковой панели быстрых настроек
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- Горячие клавиши громкости и яркости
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

Shelf принимает файлы и текст перетаскиванием, вставкой из буфера обмена (Ctrl+V) или командой `remya_bar shelf add`. Доступные команды перечислены в `remya_bar shelf --help`.

## ✨ Возможности

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **Одна панель на монитор**: капсула высотой 40 px на каждом выходе, с учётом горячего подключения мониторов.
- **Настраиваемая раскладка**: капсулы собраны в группы, одна из групп по центру.
- **Material Design 3 Expressive**: формы, движение и цвета, общие с Remy'a Settings через Remya Core, в светлой и тёмной теме.
- **Бэкенды на Rust**: данные Hyprland, медиа, уведомлений и системы поступают из движка на Rust.

### Капсулы панели состояния

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="Капсулы уведомлений, активного окна, ресурсов и медиа" width="100%"></td>
    <td>
      <ul>
        <li><strong>Уведомления</strong>: число непрочитанных и режим «Не беспокоить»</li>
        <li><strong>Активное окно</strong>: заголовок сфокусированного окна Hyprland</li>
        <li><strong>Системные ресурсы</strong>: текущие загрузка ЦП, память и скорость сети</li>
        <li><strong>Медиа</strong>: текущий трек и его прогресс, с оттенком обложки</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="Капсулы рабочих областей и часов" width="100%"></td>
    <td>
      <ul>
        <li><strong>Рабочие области</strong>: значки приложений, индикаторы фокуса и срочности, специальные области и предпросмотр окон с перетаскиванием между областями</li>
        <li><strong>Часы</strong>: время и дата в общих форматах Remya</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="Капсулы таймера и трея" width="100%"></td>
    <td>
      <ul>
        <li><strong>Таймеры</strong>: ближайший обратный отсчёт, будильник или секундомер</li>
        <li><strong>Системный трей</strong>: значки и меню StatusNotifierItem, со сворачиванием</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="Капсулы использования ИИ, погоды, батареи и быстрых настроек" width="100%"></td>
    <td>
      <ul>
        <li><strong>Использование ИИ</strong>: остаток квоты по каждой подписке на ИИ</li>
        <li><strong>Погода</strong>: текущие условия от Open-Meteo</li>
        <li><strong>Батарея</strong>: уровень заряда и состояние зарядки</li>
        <li><strong>Быстрые настройки</strong>: состояние сети, Bluetooth и громкости</li>
      </ul>
    </td>
  </tr>
</table>

**Shelf** хранит файлы, текст и новые загрузки. Пустым он остаётся компактным, а с содержимым показывает предпросмотр рядом со списком.

### Карточки при наведении

Каждая капсула открывает карточку с подробностями, которая вырастает из неё.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="Карточка системных ресурсов" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="Карточка медиа" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Системный монитор</b>: история ЦП, ГП, памяти и сети</sub></td>
    <td align="center"><sub><b>Медиа</b>: цвета обложки, перемотка и громкость вывода</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="Карточка использования ИИ" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="Карточка погоды" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Использование ИИ</b>: сессионные и недельные квоты, время сброса и расходы по каждому провайдеру</sub></td>
    <td align="center"><sub><b>Погода</b>: ощущаемая температура, влажность, ветер, восход и закат и почасовой график температуры и осадков</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="Карточка времени" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="Карточка батареи" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="Закреплённый таймер" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Таймеры</b>: обратные отсчёты, будильники и секундомер</sub></td>
    <td align="center"><sub><b>Батарея и закреплённые таймеры</b>: потребление, состояние и профили питания; таймеры, закреплённые на рабочем столе</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="Карточка часов с календарём и задачами" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>Часы</b>: местное время, Google Календарь и Google Задачи с локальным списком задач в работе</sub></td>
  </tr>
</table>

### Быстрые настройки и уведомления

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="Панель быстрых настроек" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="Центр уведомлений" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Быстрые настройки</b>: яркость, громкость, микрофон, подключения и настраиваемые плитки, включая ярлык экранной линейки Remya Screen Capture</sub></td>
    <td align="center"><sub><b>Центр уведомлений</b>: уведомления по приложениям, с ручным, запланированным и полноэкранным режимом «Не беспокоить»</sub></td>
  </tr>
</table>

### Экранная индикация и меню трея

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="OSD громкости" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="OSD яркости" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="Меню трея" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>: громкость с усилением и аппаратная или программная яркость</sub></td>
    <td align="center"><sub><b>Меню трея</b>: меню приложений в собственной теме панели</sub></td>
  </tr>
</table>

### Настройки

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="Настройки панели, страница раскладки" width="100%">
</p>

Отдельное окно настроек охватывает раскладку, погоду, уведомления и кольца квот ИИ, а изменения применяются сразу.

## ⚡ Производительность

**v0.5.0**: Резидентная панель в простое занимает 274 MiB и 5.6% одного ядра CPU (3 дисплея, Intel Core Ultra 7 255H).

## ⌨️ Разработка

### Стек технологий и архитектура

- **Flutter**: версия `3.47.9`, закреплённая через FVM, с Material Design 3 Expressive (`material_ui`).
  Версия 3.50.2 может аварийно завершаться при показе кадров Wayland через Mesa EGL.
  Перед обновлением запустите [дымовой тест окна](../test/bar_window_smoke.py) в Hyprland.
- **Rust**: редакция `2024`, управляется как Cargo workspace с помощью корневого `rust-toolchain.toml`.
- **FFI**: `flutter_rust_bridge` связывает `remya_bar_hyprland` и `remya_bar_system` с Flutter.
- **Wayland**: нативный GTK-раннер с динамической линковкой `gtk-layer-shell` для окон панели на каждом мониторе, плавающего хоста `BarPopup` и отдельного окна `--settings`.
- **Интеграция с Core**: подключение через сеансовый D-Bus (`top.remya.Core1`) к пакетам `remya_client` и `remya_ui` из `remya-core` для общих тем и атомарного сохранения настроек. Подробности контракта см. в [docs/backend.md](backend.md).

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

- **Структура каталогов**:
  - `lib/main.dart` и `lib/app.dart`: запуск приложения и сборка корневого виджета.
  - `lib/features/`: разделённые по функциям UI, состояния и контроллеры Flutter.
  - `lib/src/rust/`: модульные крейты Rust (`hyprland`, `system`, `core` и сгенерированные bridge-крейты).
  - `linux/`: нативный GTK-раннер, конфигурация `gtk-layer-shell` и скрипты упаковки.
  - `assets/icons/`: значок приложения и функциональные иконки.
  - `tool/install.py`: скрипт установки XDG и настройки пользовательского сервиса systemd.

### Требования и подготовка окружения

- FVM с установленным Flutter SDK `3.47.9`
- Инструментарий Rust (`2024` edition), управляемый через `rustup`
- Для разработки требуется соседний каталог `../remya-core` с исходным кодом, предоставляющий `packages/remya_client`, `packages/remya_ui` и `packages/remya_file_icons` (собранным релизным пакетам он не нужен)
- Во время выполнения требуется установленный и включённый **Remya Core** (предоставляющий `dbus-1/services/top.remya.Core1.service` и `top.remya.core.service`)
- Зависимости времени выполнения и нативной сборки для Arch Linux:

| Зависимость | Назначение |
| :--- | :--- |
| `gtk-layer-shell`, `wayland`, `libxkbcommon`, `wayland-protocols` | Поверхности Wayland layer-shell, обработка ввода и `wayland-scanner` |
| `sqlite` | Хранение истории уведомлений |
| `wl-clipboard` *(необязательно)* | Копирование из Shelf и вставка в Shelf |
| `inter-font`, `noto-fonts-cjk` *(необязательно)* | Системная типографика и запасные шрифты CJK |
| `networkmanager`, `bluez` | Переключатели сети и Bluetooth в быстрых настройках |
| `nvidia-utils` *(необязательно)* | Библиотека `libnvidia-ml.so.1` для метрик NVIDIA GPU |
| `codexbar-cli` *(необязательно)* | Исполняемый файл `codexbar` для получения квот ИИ |

```bash
fvm install
fvm flutter pub get
```

После изменения API моста Rust перегенерируйте привязки с помощью `flutter_rust_bridge_codegen` и `flutter_rust_bridge.yaml`.

### Проверка и локальная установка

```bash
# Форматирование, статический анализ и тесты Dart
fvm dart format --output=none --set-exit-if-changed lib test
fvm flutter analyze
fvm flutter test

# Форматирование, линтеры и тесты Rust
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Отладочная сборка для Linux и нативные lifecycle / smoke-тесты
fvm flutter build linux --debug
cmake --build build/linux/x64/debug --target bar_lifecycle_test
build/linux/x64/debug/bundle/bar_lifecycle_test
python test/bar_window_smoke.py  # Требуется запущенная сессия Hyprland

# Релизная сборка и установка в локальные каталоги XDG
fvm flutter build linux --release
python tool/install.py
```

## 📜 Лицензия

Проект распространяется под лицензией [PolyForm Noncommercial License 1.0.0](../LICENSE). Уведомления о сторонних компонентах приведены в `assets/licenses/`.
