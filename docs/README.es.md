<p align="center">
  <img src="../assets/icons/app_icon-full.svg" width="128" alt="Icono de Remy'a Bar">
</p>

<h1 align="center">Remy'a Bar</h1>

<h3 align="center">Barra de estado multifunción para Arch Linux Hyprland</h3>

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
  <strong>Español</strong> ·
  <a href="README.ja.md">日本語</a>
</p>

Una barra de estado de escritorio moderna y fluida para **Linux Hyprland**, creada con **Flutter** y **Material Design 3 Expressive**, e impulsada por un motor **Rust** de alto rendimiento. Inspirada visualmente en [illogical-impulse's Bar](https://github.com/end-4/dots-hyprland/tree/main/dots/.config/quickshell/ii/modules/ii/bar), ofrece un completo conjunto de widgets de estado.

<!-- Insert showcase hero video here (using GitHub assets, local video will not show in GitHub README). -->

> [!WARNING]
> Este software se encuentra actualmente en fase **Beta** y puede presentar errores o inestabilidad. Las funciones, el comportamiento, las opciones de la CLI y las interfaces de configuración siguen perfeccionándose y pueden cambiar.

## 🚀 Instalación

### 1a. Arch Linux mediante AUR

Elige `remya-bar` para compilar desde el código o `remya-bar-bin` para el paquete precompilado. Ambos instalan automáticamente una versión compatible de Remya Core.

```bash
# paru
paru -S remya-bar

# o yay
yay -S remya-bar
```

### 1b. NixOS x86_64 mediante flake

Añade el flake de la versión a las entradas de tu flake de NixOS. El módulo incluye Remya Core `0.5.0`.

```nix
inputs.remya-bar.url = "tarball+https://github.com/remya-apps/remya-bar/releases/download/v0.5.0/remya-bar-0.5.0-nix-x86_64.tar.gz";
```

Añade `inputs.remya-bar.nixosModules.default` a la lista `modules` de tu configuración y recompila el sistema.

### 1c. Instalación manual en Arch Linux desde el archivo de lanzamiento (x86_64)

Instala primero [Remya Core 0.5.0](https://github.com/remya-apps/remya-core/releases/tag/v0.5.0) o posterior. Descarga el archivo de lanzamiento para Linux x86_64 y `SHA256SUMS` desde [Releases](https://github.com/remya-apps/remya-bar/releases/tag/v0.5.0). Verifica el archivo y ejecuta el script incluido `tool/install.py`.

```bash
# Verificar la suma de comprobación
sha256sum -c SHA256SUMS --ignore-missing

# Extraer e instalar
tar --zstd -xf remya_bar-0.5.0-linux-x86_64.tar.zst
cd remya_bar-0.5.0-linux-x86_64
python tool/install.py
```

### 2. Configuración de Hyprland

Añade los siguientes atajos de teclado en tu configuración Lua de Hyprland (por ejemplo, `~/.config/hypr/hyprland.lua`) y modifícalos según necesites. Este es un ejemplo recomendado:

```lua
local barShortcutSignal = 'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.'

-- Alternar la barra lateral de Ajustes rápidos
hl.bind(
    "SUPER + A",
    hl.dsp.exec_cmd(barShortcutSignal .. 'ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"')
)

-- Atajos de volumen y brillo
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

Shelf acepta archivos y texto arrastrándolos, pegándolos desde el portapapeles (Ctrl+V) o con `remya_bar shelf add`. Al pegar también admite imágenes. Pulsa E para editar un texto guardado y L para abrir la ubicación de un archivo. Los comandos disponibles están en `remya_bar shelf --help`.

## ✨ Características

<p align="center">
  <img src="../showcase/images/bar.svg" alt="Remy'a Bar" width="100%">
</p>

- **Una barra por monitor**: una cápsula de 40 px en cada salida, que sigue la conexión en caliente de los monitores.
- **Distribución configurable**: las cápsulas se ordenan en grupos, con un grupo centrado.
- **Material Design 3 Expressive**: formas, movimiento y colores compartidos con Remy'a Settings a través de Remya Core, en claro y oscuro.
- **Backends en Rust**: Hyprland, medios, notificaciones y datos del sistema proceden de un motor en Rust.

### Cápsulas de la barra de estado

<table>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-status.svg" alt="Cápsulas de notificaciones, ventana activa, recursos y medios" width="100%"></td>
    <td>
      <ul>
        <li><strong>Notificaciones</strong>: recuento de no leídas y estado de No molestar</li>
        <li><strong>Ventana activa</strong>: título de la ventana de Hyprland con el foco</li>
        <li><strong>Recursos del sistema</strong>: tasas en vivo de CPU, memoria y red</li>
        <li><strong>Medios</strong>: la pista actual y su progreso, teñidos por la carátula</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-workspaces.svg" alt="Cápsulas de espacios de trabajo y reloj" width="100%"></td>
    <td>
      <ul>
        <li><strong>Espacios de trabajo</strong>: iconos de apps, indicadores de foco y urgencia, espacios especiales y vistas previas de ventanas con arrastre entre espacios</li>
        <li><strong>Reloj</strong>: hora y fecha en los formatos compartidos de Remya</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-time.svg" alt="Cápsulas de temporizador y bandeja" width="100%"></td>
    <td>
      <ul>
        <li><strong>Temporizadores</strong>: la siguiente cuenta atrás, alarma o cronómetro</li>
        <li><strong>Bandeja del sistema</strong>: iconos y menús StatusNotifierItem, con plegado</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="45%" align="center"><img src="../showcase/images/group-system.svg" alt="Cápsulas de uso de IA, tiempo, batería y Ajustes rápidos" width="100%"></td>
    <td>
      <ul>
        <li><strong>Uso de IA</strong>: cuota restante por suscripción de IA</li>
        <li><strong>Tiempo</strong>: condiciones actuales de Open-Meteo</li>
        <li><strong>Batería</strong>: nivel de carga y estado de carga</li>
        <li><strong>Ajustes rápidos</strong>: estado de red, Bluetooth y volumen</li>
      </ul>
    </td>
  </tr>
</table>

El **Shelf** guarda archivos, texto y las descargas nuevas. Vacío permanece compacto y, cuando tiene contenido, muestra una vista previa junto a la lista.

### Tarjetas al pasar el cursor

Cada cápsula abre una tarjeta de detalle que crece desde ella.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-resources.svg" alt="Tarjeta de recursos del sistema" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-media.svg" alt="Tarjeta de medios" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Monitor del sistema</b>: historial de CPU, GPU, memoria y red</sub></td>
    <td align="center"><sub><b>Medios</b>: colores de la carátula, avance por la pista y volumen de salida</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-ai-usage.svg" alt="Tarjeta de uso de IA" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-weather.svg" alt="Tarjeta del tiempo" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Uso de IA</b>: cuotas de sesión y semanales, horas de reinicio y gasto por proveedor</sub></td>
    <td align="center"><sub><b>Tiempo</b>: sensación térmica, humedad, viento, amanecer y atardecer, y un gráfico por horas de temperatura y precipitación</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-time.svg" alt="Tarjeta de tiempo" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/card-battery.svg" alt="Tarjeta de batería" width="100%">
      <br><br>
      <img src="../showcase/images/time-pinned.svg" alt="Temporizador fijado" width="75%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Temporizadores</b>: cuentas atrás, alarmas y un cronómetro</sub></td>
    <td align="center"><sub><b>Batería y temporizadores fijados</b>: consumo, salud y perfiles de energía; temporizadores fijados al escritorio</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="../showcase/images/card-clock.svg" alt="Tarjeta del reloj con calendario y tareas" width="100%">
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub><b>Reloj</b>: hora local, Google Calendar y Google Tasks con una lista local de tareas en curso</sub></td>
  </tr>
</table>

### Ajustes rápidos y notificaciones

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/sidebar.svg" alt="Panel de Ajustes rápidos" width="100%">
    </td>
    <td width="50%" align="center" valign="top">
      <img src="../showcase/images/notifications.svg" alt="Centro de notificaciones" width="100%">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>Ajustes rápidos</b>: brillo, volumen, micrófono, conectividad y mosaicos personalizables, incluido un acceso a la regla de pantalla de Remya Screen Capture</sub></td>
    <td align="center"><sub><b>Centro de notificaciones</b>: notificaciones agrupadas por aplicación, con No molestar manual, programado y a pantalla completa</sub></td>
  </tr>
</table>

### Indicador en pantalla y menús de la bandeja

<table>
  <tr>
    <td width="50%" align="center">
      <img src="../showcase/images/osd-volume.svg" alt="OSD de volumen" width="260">
      <br>
      <img src="../showcase/images/osd-brightness.svg" alt="OSD de brillo" width="260">
    </td>
    <td width="50%" align="center">
      <img src="../showcase/images/tray-menu.svg" alt="Menú de la bandeja" width="240">
    </td>
  </tr>
  <tr>
    <td align="center"><sub><b>OSD</b>: volumen con refuerzo, y brillo por hardware o software</sub></td>
    <td align="center"><sub><b>Menús de la bandeja</b>: menús de apps con el tema propio de la barra</sub></td>
  </tr>
</table>

### Ajustes

<p align="center">
  <img src="../showcase/images/settings-layout.svg" alt="Ajustes de la barra, página Distribución" width="100%">
</p>

Una ventana de ajustes dedicada cubre la distribución, el tiempo, las notificaciones y los anillos de cuota de IA, y los cambios se aplican de inmediato.

## ⚡ Rendimiento

**v0.5.0**: La barra residente usa 274 MiB y el 5.6% de un núcleo de CPU en reposo (3 pantallas, Intel Core Ultra 7 255H).

Propósito, método y este resultado: [Evaluación](https://apps.remya.top/es/docs/bar/benchmark).

## ⌨️ Desarrollo

La pila, la preparación y las comprobaciones están en la documentación:

- [Desarrollo](https://apps.remya.top/es/docs/bar/development): pila, diseño del repositorio, regeneración del puente y comprobaciones
- [Configuración e internos](https://apps.remya.top/es/docs/bar/internals): archivos, servicios y dependencias
- [Línea de comandos](https://apps.remya.top/es/docs/bar/cli): opciones, páginas de ajustes y señales
- [Evaluación](https://apps.remya.top/es/docs/bar/benchmark): memoria y CPU en reposo de la v0.5.0

## 📜 Licencia

Este proyecto se distribuye bajo la licencia [PolyForm Noncommercial License 1.0.0](../LICENSE). Los avisos de terceros están en `assets/licenses/`.
