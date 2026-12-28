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

Добавьте flake релиза в список входов вашего flake NixOS. Модуль включает Remya Core `0.6.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.6.0/remya-bar-0.6.0-nix-x86_64.tar.gz";
```

Добавьте `inputs.remya-bar.nixosModules.default` в список `modules` системной конфигурации и пересоберите систему.

### 1c. Ручная установка в Arch Linux из релизного архива (x86_64)

Сначала установите [Remya Core 0.6.0](https://github.com/remya-apps/remya-core/releases/tag/v0.6.0) или новее. Скачайте релизный архив Linux x86_64 и файл `SHA256SUMS` со страницы [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.6.0). Проверьте архив и запустите скрипт `tool/install.py` из архива.

```bash
# Проверка контрольной суммы
sha256sum -c SHA256SUMS --ignore-missing

# Распаковка и установка
tar --zstd -xf remya_bar-0.6.0-linux-x86_64.tar.zst
cd remya_bar-0.6.0-linux-x86_64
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

Shelf принимает файлы и текст перетаскиванием, вставкой из буфера обмена (Ctrl+V) или командой `remya_bar shelf add`. Из буфера обмена можно вставлять и изображения. Клавиша E редактирует сохранённый текст, L открывает расположение файла. Доступные команды перечислены в `remya_bar shelf --help`.

## ✨ Возможности

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="2560">
</p>

- **Одна панель на монитор**: капсула высотой 40 px на каждом выходе, с учётом горячего подключения мониторов.
- **Редактирование раскладки** позволяет перетаскивать капсулы между группами, перемещать целые группы и выбирать, какая группа остаётся по центру.
- **Material Design 3 Expressive**: формы, движение и цвета, общие с Remy'a Settings через Remya Core, в светлой и тёмной теме.
- **Бэкенды на Rust**: данные Hyprland, медиа, уведомлений и системы поступают из движка на Rust.

### Капсулы панели состояния

<p align="center">
  <img src="../showcase/images/group-status.svg" alt="Капсулы уведомлений, активного окна, ресурсов и медиа" width="713">
</p>

- **Уведомления**: число непрочитанных и режим «Не беспокоить».
- **Активное окно**: заголовок сфокусированного окна Hyprland.
- **Системные ресурсы**: текущие загрузка ЦП, память и скорость сети.
- **Медиа**: текущий трек и его прогресс, с оттенком обложки.

<p align="center">
  <img src="../showcase/images/group-workspaces.svg" alt="Капсулы рабочих областей и часов" width="437">
</p>

- **Рабочие области**: значки приложений, индикаторы фокуса и срочности, специальные области и предпросмотр окон с перетаскиванием между областями.
- **Часы**: время и дата в общих форматах Remya.

<p align="center">
  <img src="../showcase/images/group-time.svg" alt="Капсулы таймера и трея" width="280">
</p>

- **Таймеры**: ближайший обратный отсчёт, будильник или секундомер.
- **Системный трей**: значки и меню StatusNotifierItem, со сворачиванием.

<p align="center">
  <img src="../showcase/images/group-system.svg" alt="Капсулы использования ИИ, погоды, батареи и быстрых настроек" width="475">
</p>

- **Использование ИИ**: остаток квоты по каждой подписке на ИИ.
- **Погода**: текущие условия от Open-Meteo.
- **Батарея**: уровень заряда и состояние зарядки.
- **Быстрые настройки**: состояние сети, Bluetooth и громкости.

**Shelf** хранит файлы, текст и новые загрузки. Пустым он остаётся компактным, а с содержимым показывает предпросмотр рядом со списком.

### Карточки при наведении

Наведение на капсулу раскрывает её карточку с подробностями.

<p align="center">
  <img src="../showcase/images/card-resources.svg" alt="Карточка системных ресурсов" width="420" align="middle">
  <img src="../showcase/images/card-ai-usage.svg" alt="Карточка использования ИИ" width="420" align="middle">
</p>

- **Системный монитор** строит графики активности ЦП, ГП, памяти и сети.
- **Использование ИИ** показывает сессионные и недельные квоты, время сброса и расходы по каждому провайдеру.

<p align="center">
  <img src="../showcase/images/card-media.svg" alt="Карточка медиа" width="420" align="middle">
  <img src="../showcase/images/card-battery.svg" alt="Карточка батареи" width="420" align="middle">
</p>

- **Медиа** использует цвета обложки альбома и включает управление воспроизведением, перемоткой и громкостью.
- **Батарея** показывает потребление, состояние батареи и профили питания.

<p align="center">
  <img src="../showcase/images/card-weather.svg" alt="Карточка погоды" width="420" align="middle">
  <img src="../showcase/images/card-time.svg" alt="Карточка времени" width="420" align="middle">
</p>

- **Погода** показывает ощущаемую температуру, влажность, восход и закат, а также почасовые температуру и осадки.
- **Таймеры** включают обратные отсчёты, будильники и секундомер. Обратный отсчёт можно закрепить на рабочем столе.

<p align="center">
  <img src="../showcase/images/time-pinned.svg" alt="Закреплённый таймер" width="312">
</p>

<p align="center">
  <img src="../showcase/images/card-clock.svg" alt="Карточка часов с календарём и задачами" width="896">
</p>

Карточка **часов** объединяет местное время, Google Календарь и Google Задачи. Задачи группируются в «В работе», «Сегодня», «Скоро» и «Позже».

### Быстрые настройки и уведомления

<p align="center">
  <img src="../showcase/images/sidebar.svg" alt="Панель быстрых настроек" width="420">
  <img src="../showcase/images/notifications.svg" alt="Центр уведомлений" width="420">
</p>

- **Быстрые настройки** управляют яркостью, громкостью, микрофоном и подключениями. Настраиваемые плитки включают ярлык экранной линейки Remya Screen Capture.
- **Центр уведомлений** группирует уведомления по приложениям. Режим «Не беспокоить» можно включить вручную, по расписанию или при переходе окна в полноэкранный режим.

<p align="center">
  <img src="../showcase/images/sidebar-edit.svg" alt="Редактор плиток быстрых настроек с крупными и компактными плитками" width="420">
</p>

Панель и быстрые настройки используют общий режим редактирования. Можно изменять размер, порядок, добавлять или удалять плитки, а также отменять и повторять изменения как капсул, так и плиток.

### Экранная индикация и меню трея

<p align="center">
  <img src="../showcase/images/osd-volume.svg" alt="OSD громкости" width="260" align="middle">
  <img src="../showcase/images/osd-brightness.svg" alt="OSD яркости" width="260" align="middle">
  <img src="../showcase/images/tray-menu.svg" alt="Меню трея" width="240" align="middle">
</p>

**Экранная индикация** показывает громкость, включая усиление, и аппаратную или программную яркость. **Меню трея** используют тему панели.

### Настройки

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="Настройки панели, страница раскладки" width="1100">
</p>

Настройки панели охватывают раскладку, погоду, уведомления и кольца квот ИИ. Интерфейс следует языковой настройке Remya Core и поддерживает 20 локалей.

## ⚡ Производительность

**v0.6.0**: Резидентная панель в простое занимает 259 MiB и 9.1% одного ядра CPU (3 дисплея, Intel Core Ultra 7 255H).

## ⌨️ Разработка

Стек, подготовка и проверки описаны в документации:

- [Разработка](https://apps.remya.top/ru/docs/bar/development): стек, структура репозитория, перегенерация моста и проверки
- [Конфигурация и внутреннее устройство](https://apps.remya.top/ru/docs/bar/internals): файлы, службы и зависимости
- [Командная строка](https://apps.remya.top/ru/docs/bar/cli): флаги, страницы настроек и сигналы
- [Замер](https://apps.remya.top/ru/docs/bar/benchmark): память и CPU в простое

## 📜 Лицензия

Проект распространяется под лицензией [PolyForm Noncommercial License 1.0.0](../LICENSE). Уведомления о сторонних компонентах приведены в `assets/licenses/`.
