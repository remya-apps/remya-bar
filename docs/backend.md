# Bar backend and Core integration

Remya Bar (`top.remya.bar`, executable `remya_bar`) owns its surfaces, preferences,
Hyprland IPC, notifications, tray, media controls, resources and keyboard. System
settings and shared appearance belong to the separately installed Remya Core.
The installer requires `dbus-1/services/top.remya.Core1.service` and orders
`top.remya.bar.service` after `top.remya.core.service`.

Core is the canonical reference for the [public API](../../remya-core/docs/public-api.md),
[XDG layout](../../remya-core/docs/xdg-layout.md),
[app preferences](../../remya-core/docs/app-preferences.md) and
[shared theme](../../remya-core/docs/app-preferences.md#shared-theme-toml).
Bar uses `remya_client` and `remya_ui`, never Settings implementation code.
Compiled bundles do not require sibling checkouts.

## Bar preferences and settings window

[linux/packaging/remya-bar.json](../linux/packaging/remya-bar.json) owns schemas,
defaults and pages, including `layout`, `sidebar`, `osd`, `notifications`, `ai-ring`,
`calendar` and `tasks`. The `language`, `material-theme` and `account` pages use Core’s
shared language, theme and avatar editors. An avatar saved in either the Bar Account page
or Remya Settings updates Bar’s sidebar profile. The Account page also uses Core's Google OAuth
service for identity-only sign-in. Bar links to the [Remya Apps privacy policy](https://apps.remya.top/privacy),
and allows users to disconnect the shared authorization. The profile picture
can sync with Google after the user grants profile access. Core owns the tokens,
browser flow and periodic avatar refresh. Turning sync off restores the locally
chosen picture.
It is installed at `$XDG_DATA_HOME/remya/apps/remya-bar.json`. `BarPreferences`
accesses values only through `AppPreferences('remya-bar')`; editors use
revision-checked Replace.
Bar additionally validates pill uniqueness, center bounds, identifier UTF-8 byte
bounds and priority app uniqueness. Invalid values retain the last valid value
and revision. Conflicts are shown without retrying or silently repairing data.
Tray edits read a fresh value before Replace; sidebar edits use the displayed revision.
`position` (`top` or `bottom`) picks the layer-shell edge the bar anchors to;
cards, tooltips, menus, panels, toasts and the OSD follow that edge, and the
attached pill corners and card neck flip with it. Changes apply live.

`remya_bar --settings [page]` forwards to the resident GApplication. The primary
creates a normal GTK toplevel on the application engine with
`fl_view_new_for_engine`. `top.remya.bar/settings` carries `open({viewId, page})`,
`closed(viewId)` and Dart's `ready` handshake. Bar views request `open(page)`.
`close`, `startMove` and `pickAvatar` require the current settings view ID.
The avatar chooser is modal to that window and cancels if the view closes.
Repeated opens reuse the window and deliver a new request serial; an unknown or
empty page keeps the current page. Closing destroys only its view. The desktop
settings action uses `--settings`, accepting Core's OpenApp handoff.

The settings controller subscribes to Core changes and owner changes before
reading. Failed reads/writes retain valid values and expose Reload; a conflict
remains until that preference is reloaded or saved. Controls being saved are
disabled; dependent options hide when their parent is off.
System-page actions use `openRemyaSettings` and appear only when Settings' desktop
entry exists in an absolute XDG data root, rechecked at most every five seconds.

Release uses `SettingsThemeController.service`. Debug theme priority is Bar's
`config/config.local.toml`, Core's `config/shared/theme.toml`, then installed shared
theme. The runner supplies an absolute repository root independently of cwd,
through the application-wide `top.remya.paths` channel. Invalid themes retain
the last valid theme. Fonts are optional (Arch optional dependencies).

## Hyprland IPC and output lifetime

`remya_bar_hyprland` owns request/event IPC and typed snapshots, exposed through
FRB 2.13.0 and `lib/features/hyprland/hyprland_backend.dart`. Regenerate with the
matching generator and `flutter_rust_bridge.yaml`; CMake bundles the library.
The empty core crate has no feature responsibility.

Following the [Hyprland IPC protocol](https://wiki.hypr.land/IPC/):

- Request sockets open per request and close on completion, failure or a two-second
  timeout. Replies must be UTF-8 and at most 8 MiB; idle connections are never retained.
- One process-wide event worker serves the app, reconnecting after one
  second. Newline framing preserves raw event data. Invalid or over-64-KiB frames
  fail the connection. The 256-update queue emits `resync` for lagging consumers.
- Updates carry `kind`, `name`, `data`; the subscriber receives current connection
  status on startup. A one-second heartbeat releases closed subscriptions and is hidden by Dart.
- Paths require absolute XDG_RUNTIME_DIR and a single-component instance signature.
  There is no `/tmp/hypr` fallback. Transport uses Tokio; the GPL `hyprland` crate
  is incompatible with the dependency policy.

GTK maintains one bar per GDK monitor. Dart matches logical geometry against
Hyprland snapshots; ambiguous mirrored geometry is unavailable. Connector names
identify workspace ownership, never monitor indices. The app store coalesces
workspace, monitor, window and fullscreen events into one snapshot request
sequence, with one refresh in flight and an 80 ms event window. Its 30-second
reconciliation covers missed events. Results from an obsolete connection
generation are discarded. Each output projects its own active window, workspace
slots and fullscreen state. Workspace addresses identify named and special
workspaces across snapshots and actions. Numbered slots retain their numeric IDs.
Fullscreen requires a mapped, visible client in
the active workspace or current special workspace with the fullscreen mode
bit set. Failed reads keep the last valid snapshot but hide the workspace pill
until recovery. Bar's shared workspace count drives the snapshot and actions.
Workspace actions target the owning
output; wheel uses monitor-relative `r±1` and Back toggles the special workspace.

Hovering the workspace pill opens the `workspace-preview` card; right click
opens it with keyboard focus (arrows, Enter, Esc). Each tile letterboxes the
owning output at its logical size and places windows by their logical
geometry relative to that output. Thumbnails come from
`hyprland_window_preview`, which runs `grim -t png -l 1 -s <scale> -T <stableId>`
with a validated hex identifier, a 0.01 to 1 buffer scale and a 5-second
timeout. Captures run only while the card is open, two at a time, sized to the
tile's device pixels, and are reused for 15 seconds unless the window's size or
title changes; closing the card drops queued captures and the thumbnails of
windows that no longer exist. Failed captures keep the app-icon placeholder.
Tile clicks switch workspace, window clicks focus the window, and dropping a
window on another tile runs `hl.dsp.window.move` with `follow = false`; only
addresses from the current snapshot reach these Lua dispatchers. Displays are
marked with Material shapes whose corners or lobes count the display number:
circle, bun, triangle, 4-sided cookie, pentagon, 6-, 7-sided cookie, 8-leaf
clover, 9-sided cookie, then 12-sided cookie.

When at least one output subscribes, one
shared worker checks Super every 100 ms while connected. There are no Super
queries without a subscriber or a compositor connection.

Workspace and notification icon lookups share application-wide bounded LRUs
with a 15-second retry delay for misses. GTK icon theme changes invalidate
cached lookups. Notification icon and image bytes each have a 16 MiB cache.
File-backed notification and tray artwork uses bounded regular-file reads and background decoding.
Absolute notification image paths are rechecked every 30 seconds while referenced.
Path images keep their size up to 640 px. Elongated images of at least 256 px and
any image over 512 px show as content; smaller ones replace the leading icon.

Fullscreen clients on the active or open special workspace hide only their
output's bar, close its popups and release its exclusive zone. Leaving fullscreen
restores the same Flutter view and 40-pixel reservation. Output removal releases
that view immediately. After the topology or scale settles, Bar re-execs with
one engine and fresh graphics contexts. With zero outputs it waits for a
display to return. Wake also re-execs. Each re-exec reloads Core preferences and
saved notification history.

## Popup transport

Use `BarTooltip` for hints: Flutter overlays cannot leave the bar's native
40-pixel surface. `BarPopup.show` sends `kind`, a view-local anchor, logical size,
component data and the Core theme; `BarPopupApp` renders content. GTK owns only
placement, focus policy, visibility and lifetime. Popup surfaces have zero
exclusive space and monitor-clamped bounds. gtk-layer-shell stays dynamically linked.

One application engine starts with a realized, unmapped implicit GTK view.
Native publishes complete revisioned view snapshots on `top.remya.bar/views`.
Dart requests `list` and receives `changed` with `{revision, views}`, where
`views` maps decimal Flutter view IDs to `bar`, `popup` or `settings`. The
`ViewCollection` mounts a view when both its descriptor and Flutter metrics are
available. IDs increase within the engine lifetime. Bar windows and popup owners
use `top.remya.bar/bar/<id>/window` and `top.remya.bar/bar/<id>/popup`. Popup views
use `top.remya.bar/popup/<id>`. Closing a view clears its route and cancels
pending popup actions. Native forwards actions to the owning bar view, which
supplies its theme. App services stay alive when the last output is removed.

Detail cards share one per-output slot. Native injects `data.pill: [x, width]`
in popup coordinates. Flutter draws the neck and animated shape. For
variable-height detail cards, the sidebar and notification history, GTK
allocates the usable output height on open. The `resize` message updates
only the edge-aligned GTK input region so transparent space beyond the
content passes pointer events through. The card measurement includes the
neck and shadows. The calendar and shelf keep their own sizing. When the monitor clamps a
card's height, the neck and header stay fixed and only the body below the
header scrolls. A pill wider than its card tapers into the body with rounded
curves. Weather opens on click by default. Other cards open on hover unless listed
in Layout `click-cards`. The settings Layout page renders the real pills through the
application's shared services, without popups or pointer input. Media `cardSeed` makes pill
and card use the same artwork palette. Sidebar/tray openings hide and block cards.
Cards use an OVERLAY surface with ON_DEMAND focus. Weather takes keyboard focus
when opened. Escape hides the focused card immediately.

A view sends `ready` before native sends `content`. `opening: true` is used only
on mapping or kind changes; same-kind updates never replay emergence. After the
180 ms leave delay, native sends `dismiss`, waiting for `hidden` or a 400 ms
fallback. `enter` or another same-kind show cancels dismissal and resumes the
current progress; updates during retraction do not interrupt closing. Explicit
hide is immediate. `card.state` actions report kind/open; stale closes for other
kinds are ignored. Open pills track changed data, theme and anchor bounds,
including scrolling. Reduced motion jumps to animation endpoints.
Tooltips wait 500 ms and close on exit/disposal. Removing an output releases its
windows, views and channels without cooling the shared engine.

## Command line

`remya_bar timer`, `stopwatch` and `shelf` are clients, handled in `main()` before
the application exists. They never start a bar, and a re-exec never replays them.
Each makes one call to `Run(as args, s cwd, ay stdin) -> (i code, ay stdout, ay
stderr)` on `top.remya.bar.Cli`, path `/top/remya/bar/cli`, interface
`top.remya.bar.Cli1`. Rust parses the arguments and formats the reply. Exit codes
are 0 done, 1 failed or cancelled, 2 usage and 3 when Bar is not running. Calls
run concurrently, retry for a second while Bar re-execs, and `timer wait`
reconnects for six seconds. `-` reads up to 1 MiB of standard input.

## Countdowns and stopwatch

A timer and an alarm are one countdown: a duration makes a timer that notifies
once, a clock time makes an alarm that rings. `--ring` and `--notify` override
that. Alarms cannot be paused. A clock time that has passed means tomorrow.
Rust owns the state, saved atomically with absolute deadlines in
`$XDG_STATE_HOME/remya/bar/time.json` (0600), so a re-exec or suspend loses nothing.
It sleeps until the next deadline, at most 60 seconds while one is pending, and
does not wake otherwise. An alarm more than 60 seconds late is reported as missed.
An unreadable file is moved to `time.json.invalid`.

Ringing and missed countdowns send a Critical transient notification with
Dismiss and Snooze, and repeat `alarm-clock-elapsed` for up to 60 seconds. A
finished timer sends a Normal one with Repeat and +5 min.
The pill, its card and the sidebar's Time page share `TimeBackend.instance`.
`remya_bar timer show` opens the Time page on the focused output with keyboard
focus. Views tick on the shared clock only while visible and changing.
The pinned surface is one per session. It shares the floating on-screen
keyboard's placement and dragging, never takes focus, stays above fullscreen
windows, and saves its position and output in
`$XDG_STATE_HOME/remya/bar/pinned.ini`. The output is stored by its origin
(`output-x`, `output-y`), not an index. Dropping the card on another output
moves it there. It reopens on the saved output; when that output is gone, it
opens on the bar's output at the default position.

## Shelf

The shelf holds references to files, and text up to 256 KiB each. It never moves,
changes or deletes a file, except the pasted images it owns. State is saved atomically in
`$XDG_STATE_HOME/remya/bar/shelf.json` (0600), 50 items at most. Downloads and text
leave after 24 hours, other files after 7 days, kept items never. A missing or
replaced file leaves when the panel opens.

With `shelf-downloads` on, one non-recursive inotify watch covers
`XDG_DOWNLOAD_DIR`; off means no watch. Finished files are staged 500 ms after their
last change. Hidden, partial and empty files are skipped, and more than 20 new
names within two seconds count as unpacking. A download is used once it is opened,
copied or dragged from the shelf, changed, or recorded by `GtkRecentManager` at
least three seconds after staging. Used downloads leave when the panel closes.

The shelf pill is always shown (an icon alone when empty) and opens the shelf as
a card under the same rules as the other card pills: hover previews it attached
to the pill, a click gives it keyboard focus so Escape closes the entire card,
and it closes once the pointer leaves the pill and card. Layout's
per-pill "Open card" choice makes it open and close on click only. Only drags
hold it open: one out of it, or one resting on a bar for 300 ms, which opens the
shelf there until the drag ends, without click-catching windows. Every bar and
the shelf card accept dragged files and text as copies; other cards never accept
drops. `remya_bar shelf show` opens it focused; as the pointer may never enter
it, a click anywhere else also closes it. Dragging out makes its surface ignore
input until the drop. The shelf uses the `top.remya.bar/card`
layer namespace.

The clipboard is read only by an explicit paste, through `wl-paste`; text its owner
marks as a password is refused. Launcher keeps owning clipboard history. Copied
files come first, then plain text, then an image (PNG, JPEG, WebP, GIF, SVG or BMP,
64 MiB at most), then other text. An image is written to
`$XDG_STATE_HOME/remya/bar/shelf-images/` (0600) and staged as a file. It is
deleted at the next save after it leaves the shelf and undo can no longer restore it.

Text and links are edited in the preview pane (`shelf_edit_text`). Escape,
selecting another item or closing the card saves; blank text leaves the item
unchanged, and text equal to another item merges with it. An edit restarts the
24 hours. While editing, `shelf.editing` keeps the card open when the pointer
leaves, and a click elsewhere closes it.

`shelf_open_location` selects a file through `org.freedesktop.FileManager1.ShowItems`,
or opens its folder with `xdg-open` when no file manager answers.

An empty shelf uses a 288 × 152 card with a centered inbox icon and drop or
paste hint. Adding the first item expands the card in place. The right
preview pane stays open even on narrow outputs. The list and preview
scroll independently. The first item is current on open. Hover, click and keyboard
navigation change the preview, preserving explicit selections on hover. Removing
the current item chooses the next item or the preceding one at the end.

Shelf and Launcher use Core's `FileIconTile`, `RemyaSplitBody` and
`RemyaFilePreview`. After 80 ms on one item, Bar requests `shelf_preview(id)`.
Rust verifies the staged file identity and passes its version to Core's
`remya_preview` reader. Files and directories use the same bounded preview
data as Launcher. Pasted text and links stay local to Shelf (16 lines, 8 KiB).
At most two reads run concurrently. The isolated `remya_bar --preview-image`
child limits CPU, memory, pixels and time. It renders PNG, JPEG, WebP, GIF,
BMP, ICO and SVG into static thumbnails. SVG input is limited to 10 MiB,
external references are ignored, and text uses available Fontconfig matches.
Closing or switching items discards late results. Launcher preferences only
affect Launcher.

## Notifications and tray

`remya_bar_system` owns `org.freedesktop.Notifications` process-wide. It requests
the bus name with `DoNotQueue` and retries every five seconds when another
daemon owns it. The notification card's Retry button requests an immediate
attempt. Capabilities are `actions sound body body-markup body-hyperlinks
icon-static persistence`.

IDs skip zero and live IDs. Only the originating D-Bus connection can close or
replace an entry. A replacement for an unknown or foreign ID creates a new
entry. Actions and closure signals go directly to the originating connection.
A same-owner replacement updates in place and starts a new
heads-up alert only when the title changes. Images validate
rowstride and are capped at 128 px. Body markup allows only bold, italic,
underline and http/https/mailto links. Malformed or excessively nested markup
falls back to plain text. Each notification admits up to 16 KiB of body text
and 16 action pairs.
The nonstandard `value` hint supplies progress. Low urgency goes to Silent
history. Timeout -1 uses Bar's configured duration (5 seconds by default,
configurable from 1 to 600 seconds). Positive durations have a two-second
minimum, while zero and Critical keep the toast open. Hover pauses timers.
Expiry retains history except for transient entries and sends reason 1 when
removing them. Explicit app closure sends reason 3 and user dismissal sends
reason 2. Actions close unless resident. History retains 200 items.

History and the next ID commit transactionally to
`$XDG_STATE_HOME/remya/bar/notifications.sqlite3` with absolute HOME fallback.
Transient entries stay in memory. Restored entries retain the resident flag.
Bulk removal clears matching history entries in one transaction and preserves
resident entries. Global clearing also preserves Critical notifications by
default. Settings → Notifications can include Critical entries in global clear.
Restored entries never replay popups, sounds or actions belonging to the old
daemon. The original sender can still close or replace its entry after a Bar
restart on the same session bus. Older entries without verified ownership
remain available in the notification center. Tests use isolated state roots and buses.
Popups and notification sounds wait for the first valid Core notification
preferences. Eligible notifications can enter history while settings load.
All outputs observe the same applied Do Not Disturb setting. Rust sleeps until
the next schedule boundary, recomputed when preferences change. Critical,
priority-call and priority-app
notifications bypass suppression. Sound uses `canberra-gtk-play` unless disabled
or suppressed. Playback concurrency and duration are bounded. Replacements stay silent.

The bell opens notification history in a card on the left. The notification
card and right sidebar each open on one output at a time and sit 8 px from
the bar. Opening either panel on another output closes its previous copy.
The focused output claims the heads-up stack until it empties. A separate overlay shows up to three
alerts and an overflow link on the configured side, left by default. The gap is
16 px below a top bar or 24 px above a bottom bar. Changing Popup position in
Settings → Notifications moves an active stack immediately. The stack is hidden
while that output's notification card is open. Closing either panel or the toast
stack unmaps its surface and clears the Flutter content. Above a fullscreen
window only the newest alert that bypasses suppression shows, for ten seconds;
Bar's own alarms stay until answered. The rest return when fullscreen ends. Each output retains
those native views so in-flight GTK keyboard callbacks can finish safely.

The tray registers a StatusNotifierHost and supplies a watcher only if absent.
Its watcher admits up to 16 paths per connection and 128 in total. It releases
a disconnected publisher’s registrations when its unique bus name disappears.
Visible tray widgets share one D-Bus signal subscription (`StatusNotifierItem`,
`StatusNotifierWatcher` and `NameOwnerChanged`, debounced 50 ms with a 60 s
full-resync safety net) and icon lookup. Rust re-reads only items whose sender
and path matched (or refreshes the item list on watcher or owner changes) and
emits only changed snapshots; Dart re-runs icon lookup only when item icon
names or paths change or the GTK icon theme invalidates. Passive or
disconnected items hide.

Each tray menu page is as wide as its longest label needs, from 160 to 280 px at
100% text scale, and at most 480 px high, or the usable output height if smaller. The application header (Back in submenus) and the overflow action stay
fixed while application entries scroll with a persistent scrollbar. A trailing
group of up to three entries that contains Quit is pinned below them. Labels use
one line and show their full text in a tooltip when truncated. Up and Down move
between enabled rows, Home and End jump to the first and last.
Icons validate ARGB or resolve through GTK. Menus load one level at a time with
AboutToShow/GetLayout and revalidate enabled leaf actions before Event. Activation,
secondary activation and scrolling target the current D-Bus owner. Without a
usable DBusMenu, ContextMenu remains available. XEmbed is unsupported.
Folded identities use SNI ID plus executable when available; all outputs follow
the same Bar preference. Outside clicks dismiss menus and consume the click.

## System controls, OSD and media

Sidebar sound, brightness, network, Bluetooth, power, night light, appearance and
account controls use Core's owning APIs. Core's feature documents define system
policy and permissions. Bar requests `power.idle-daemon start` on startup.
Do Not Disturb and sidebar layout remain Bar preferences.
`sidebar-layout` is an ordered list of `{id, size}` tiles, `size` being `large`
(two per row, icon, name and status) or `small` (five per row, icon, with name
and non-trivial status in its tooltip); ids are unique. Large tiles always show
above small ones, each in saved order, and the editor saves them in that order.
Every tile has both sizes; a small tile with a detail page opens it on secondary
click. The editor selects tiles by click or arrows, moves them within their
section by drag or Shift+arrows, resizes them with the handle (click or
horizontal drag) or R, removes them with the badge, Delete or a drag back to the
available tiles, and adds tiles from category groups by click or drag. A resized
tile lands where the sections meet; a tile dropped on another takes its size. Reset
returns to the registration default; Done or Escape saves with a
revision-checked Replace. When Core reports the stored value invalid (saved
under an older schema), the sidebar shows the default, the editor starts from it,
and Done writes the new layout with Set; nothing is written until then. The default hides the on-screen keyboard, keyboard
lock and mic mute tiles; the microphone slider already mutes. The Power Saver toggle selects Core's power-saver profile or returns
to balanced.

Writes run FIFO; queued volume/brightness values coalesce per action and target.
Predictions reconcile with confirmed results, and refresh reads wait for the
queue to drain. Volume respects the Bar ceiling (100–150%); zero also mutes,
audible levels unmute, and unmuting silence restores one step. Hardware brightness
`0` is Core's device-specific, nonzero minimum. The inner panel can use raw
`1` when its controller is opted in. Other backlights and DDC/CI use conservative
positive floors. Brightness reaches the confirmed hardware minimum before
entering software dimming and restores gamma to 100 before raising hardware.
Hardware and software brightness both target the selected output. Bar uses
Core's per-output `display-gamma:<output>` API for software dimming. An output
with a usable gamma ramp can dim without hardware control. When its ramp is
unavailable, Bar leaves only the hardware range if present. If applying gamma
fails after a move to the hardware minimum, Bar attempts to restore the prior
hardware brightness. The icon on the sidebar brightness track toggles Core's
`auto-brightness.enabled`; it is inert when Core reports no usable light source.
Observations with `automatic: true` update levels without showing the OSD. The
sidebar brightness track is one continuous 1:1 scale
over both ranges with a tick at the hardware minimum; the OSD shows them as two
stages that brightness keys cross. Sliders throttle to 60 ms, send release values
and hold them
until readback catches up or 1.5 seconds pass.

OSD follows Core change signals, reloads its baseline on reconnect/output changes,
and reconciles predicted key presses with readback. Brightness feedback targets
the affected output. Volume feedback targets the focused output. The capsule
accepts pointer drags without taking keyboard focus and stays visible until
the drag ends. Dragging brightness adjusts the displayed hardware or software
range. The optional label above the capsule lets clicks pass through.
Shortcuts at `/top/remya/bar`, interface `top.remya.bar.Shortcuts`, are VolumeUp,
VolumeDown, VolumeMute, BrightnessUp, BrightnessDown and ToggleSidebar. Repeats
coalesce without skipping the hardware/gamma boundary. Signals are scoped to the
current Hyprland instance. To bind the sidebar manually:

```lua
hl.bind("SUPER + A", hl.dsp.exec_cmd(
    'gdbus emit --session --object-path /top/remya/bar --signal top.remya.bar.Shortcuts.ToggleSidebar "$HYPRLAND_INSTANCE_SIGNATURE"'))
```

Session actions use logind. Suspend, log out, reboot and shutdown require a second
click within three seconds.

Screenshot, Screen record, Color picker, Screen ruler, Scan QR code and Copy
text tiles run `remya_screen_capture` with no arguments, `record`, `color`,
`ruler`, `qr` or `text`. The Clipboard tile and the on-screen keyboard's
Characters and Clipboard buttons run `remya_launcher --clipboard` or
`--characters`. Bar stays independent of both apps: the `actions` preference
(Sidebar page) holds an optional command per action, run detached through
`/bin/sh -c` as the user, like a Hyprland bind. Without a command Bar resolves
the app from the debug build, the XDG bundle, `~/.local/bin`, then absolute
`PATH` entries, rechecked at most every five seconds. When neither exists the
tile shows as unavailable ("Needs Screen Capture" or "Needs Launcher") and stays
in the editor. The sidebar closes once the command starts. Launcher owns
clipboard history and policy.

The Keyboard lock tile turns off physical keyboards (Hyprland keyboards whose
name contains `keyboard`, not `hl-virtual-keyboard*`, so the on-screen keyboard
keeps working) with runtime `hl.device({ name, enabled = false })` evaluations.
Nothing is written to Hyprland configuration, and a Hyprland reload restores the
keyboards. They unlock after `keyboard-lock.restore-minutes` (1–60, default 2),
on a second click, or when Bar exits. The locked names are first written
atomically to `$XDG_RUNTIME_DIR/remya-bar/keyboard-lock`; a starting Bar
re-enables names left there by a crash and deletes the file. Unlocking enables
exactly the names Bar locked, so a keyboard also disabled by a user `device`
rule with the same name is enabled until the next Hyprland reload.

MPRIS signals coalesce for 25 ms; Dart interpolates playback position while
playing instead of re-reading every second.
Player selection is shared across outputs; reconnects use bounded backoff and
unchanged snapshots are suppressed. Optimistic playback expires after two seconds
or rolls back on failure. Seek validates capabilities, unique owner and track ID.
Media artwork supplies the pill and card palette. Local artwork loads directly.
For online artwork, the media card offers approval for the current player's
unique session bus connection. Approval and cached images are cleared when the
owner disconnects or the bus connection is lost. Approved tracks share a small
in-memory cache across outputs and the card. Downloads connect directly to
validated public addresses, including on redirects, and have a five-second
deadline and a 5 MiB limit. Optional marquee runs at 20 Hz and pauses while the
keyboard is visible. Core owns output-device volume writes.

The application owns one AI usage poller and applies Core preference updates
from change and service-availability signals. Normal and forced reads share the
same single-flight logic. A failed fetch keeps the latest sample; providers
older than `ai-ring.stale-after` (10, 15, 30 or 60 minutes, default 15) are
dimmed, not hidden. A quota window past its `resetsAt` has no known value, and
the poller reads again five seconds after the earliest upcoming reset. Large
response bodies decode off the UI isolate.

The AI quota pill shows providers with usable quota data in pinned order. With
no providers pinned, it shows every tracked provider with usable data.

## Data freshness

Retrieved data is fresh, out of date or expired. Each source has its own
`stale-after` preference, sized to its refresh cadence. Out-of-date data stays
visible: its pill content is dimmed, its tooltip adds `Updated … ago`, and its
card shows a status banner with Retry. Expired data is dropped: weather after
24 hours and AI quota windows at reset. Calendar and Tasks data never expires.
Errors such as a required sign-in take precedence over the out-of-date state.

## Weather

The Weather pill and forecast card use one controller per Flutter engine.
Layout controls whether the Weather pill is shown in the bar, and Weather
background updates run while the pill is placed in the bar. Open
**System → Weather** in Bar Settings to choose a location and set display or
update preferences. The location picker accepts a city, postal code or named
coordinates. Search can take a language and country filter. The
`weather-location` preference stores both the active location and saved
locations in a revision-checked Core transaction. An empty object or an object
with only `saved` has no active location. The `weather` preference stores the
other controls separately.

Open-Meteo supplies model conditions, up to 25 hourly entries and seven local
calendar days. The bridge supplies Unix seconds for hourly and current
validity, retrieval, sunrise and sunset. Daily buckets retain the provider's
local dates. The UI uses the forecast's IANA time zone for timestamps and
formats metric source values into the selected display units. A change of
display unit can update a cached forecast immediately. Precipitation probability
stays a percentage. Missing fields degrade independently and unknown weather
codes use the global theme.

All views share one Rust cache. It coalesces attempts for the same coordinates
within 30 seconds. It keeps the latest forecast for up to eight locations,
including the selected location and those in the location menu, and evicts the
oldest when full. Forecasts are saved atomically to
`$XDG_CACHE_HOME/remya/bar/weather.json` with absolute HOME fallback.
The cache-only bridge method reads it without a provider call. Background
requests wait for the saved refresh preference to load. With background
fetching off, opening a forecast can refresh the cache and closing the last
forecast stops automatic requests. Refresh errors retain cached data for the
same coordinates for up to 24 hours. The controller applies retry backoff and
honors a provider Retry-After response. The UI distinguishes retrieval time
from model validity. A forecast older than `weather.stale-after` (30, 60, 120
or 180 minutes, default 60, always longer than the refresh interval) or with a
refresh error is out of date.

Weather icons are Remya's own two-tone SVGs, drawn in the
[Weather design](https://www.figma.com/design/86FHxWxh0HF55G8pGU45cf/Remya-Bar?node-id=289-307)
on a 24-unit grid. Each Open-Meteo weather code has its own glyph, with day and
night variants for clear and partly cloudy skies. Structure takes the ambient
icon colour (`currentColor`); sun, moon, water, ice and bolt accents use their
dark-theme hue in the asset and a deeper tone in light themes. The hero glyph
repeats a 4 s pass while the card is open, as designed in
[Weather motion](https://www.figma.com/design/86FHxWxh0HF55G8pGU45cf/Remya-Bar?node-id=547-3367).
`WeatherMotionIcon` draws it in layers, because the assets are merged per
colour and already cut around the clouds; a pass starts and ends on the static
glyph, so change both together (`test/weather_motion_test.dart` compares them).
Reduced motion keeps the static pose, and the pill, forecast and tiles never
move. The location menu
approximates the MD3E menu (rounded container and items); `material_ui` has no
MD3E grouped menu yet, so its groups share one container. The card header
switches between up to five recent saved locations from a menu. Opening the
menu reads their cached weather and refreshes only stale entries. The hourly
view draws temperature as a line, with sunrise and sunset marked between
hours. With `weather.appearance` set to `weather`, the card and pill scheme is
seeded by the largest accent of the condition's glyph (sun, moon, water, ice or
bolt), with the global scheme variant, brightness and contrast. Cloudy and fog
glyphs have no accent and use the app theme.

Search text and forecast coordinates are sent to Open-Meteo's non-commercial
API. Displayed values are rounded and localized by Remya. About lists the
weather data and location search sources. See
[Open-Meteo terms](https://open-meteo.com/en/terms),
[data license](https://open-meteo.com/en/licence),
[forecast API](https://open-meteo.com/en/docs) and
[GeoNames search attribution](https://open-meteo.com/en/docs/geocoding-api).

## Google Tasks

The clock card is the only Tasks surface. It groups incomplete tasks as Working
on, Today, Upcoming and Later. Undated tasks appear after dated tasks in
Upcoming and are included at every Upcoming range; tasks scheduled beyond the
Upcoming range appear in Later sorted by due date. Tasks and Calendar share the
Google account,
browser authorization and account selection in Google app links. Bar sends
calendar and task URLs directly to the desktop OpenURI portal over the session
bus, including signed meeting links. Settings →
Tasks requests the existing Tasks read/write grant, shows the last successful
sync, and edits `tasks-clock` through BarPreferences. The setting owns the visible
lists, Upcoming range, Working on switch and limit, and assigned-task
visibility. Disconnect offers to keep or discard queued completion changes.

One store serves all outputs. It paginates all task lists and their tasks
through Core. The card supports status changes and an eight-second undo.
Assigned tasks remain read-only in Bar and can link to their source. Other
edits open Google Tasks in the browser. The store compares the current remote
status before writing and uses the remote status when it changed. Failures
restore the confirmed row state, retain unsent changes and show a retry banner.

Refresh runs when the clock card opens and its data is older than 60 seconds,
every five minutes while any clock card is open, every 15 minutes in the
background, and after resume or renewed connectivity. Failures back off for
one, two, five and 15 minutes. Cached tasks remain visible during failures.
A last sync older than `tasks-clock.stale-after` (30, 60, 120 or 360 minutes,
default 60) shows an out-of-date banner.
The card shows progress for the first load without a cache.

The account-specific cache, completion journal and Working on IDs live in
private state under `$XDG_STATE_HOME/remya/bar/tasks/`, with the absolute HOME
fallback. The completion queue is stored in `status-queue.json`. Working on IDs
are atomically stored in a separate `working-on.json` file. Bookmarks belong to this device and use no Google API
operations. Core owns OAuth tokens and the authenticated request transport.

## Local observations and keyboard

One wall-clock timer serves visible bar clocks. It aligns to the second while
any clock displays seconds, otherwise to the minute. Fullscreen and removed
views release their demand. The Calendar card uses the same clock and opens the
system Date & time settings through the public opener.
Battery and resource samples are shared across views. Only system batteries count.
Low charge takes precedence over energy-saver color. Battery policy comes from Core.

CPU, memory and network counters are sampled on the configured System card
refresh interval (`500` ms minimum, `1000` ms default) while `resources` is in
the layout or a System/Battery card is open, or every 30 seconds while only
`battery` is in the layout (plus immediate refreshes on Core `power` changes),
and binned over the configured history time range (`30`–`600` seconds, `60`
seconds default) via
`hardware_snapshot(refresh_interval_ms, time_range_seconds, disk_paths)`.
Each sample also requests CPU frequency, temperature and GPU readings from a
separate blocking worker. All views share the readings and retained history (up
to 600 seconds), including while the resource card is closed. The resource pill
updates every three seconds.
GPU history only records measured utilization and shows gaps for unsampled
intervals. CPU topology, GPU identity and sensor paths are cached with periodic
rediscovery. NVIDIA uses one shared NVML library.
Watched volumes (`resources.disks`, up to 8 absolute mount points, `/` by
default) are measured with `statvfs` at most every 10 seconds, whatever the CPU
refresh rate, in a blocking task bounded by a 2-second timeout so a stale network
mount reports the volume as unavailable instead of stalling the sample. A path
that is not a mount point in `/proc/self/mounts` is reported as not mounted,
never as its parent filesystem. Usage follows `df`: used / (used + available),
so reserved blocks count as full. `mounted_volumes()` lists block-device and
network mounts (squashfs and optical images excluded) for the settings picker;
network shares are listed without a size. Missing sensors remain unknown
and network totals mark partial daily coverage. Core-backed quick status follows
Changed signals. Account has a 15-minute fallback for edits made outside Core.

The keyboard uses a non-focusable virtual-keyboard overlay, following Hyprland's
layout group and Caps Lock. Native compiles XKB and sends evdev events through
`zwp_virtual_keyboard_v1`. Moving across outputs moves the whole panel; docking
reserves space. Floating position is atomically stored in
`$XDG_STATE_HOME/remya/bar/keyboard.ini`; touch-key preview is a Bar preference.

## Validation

Use AGENTS.md for required checks. `python test/bar_registration_test.py` validates
schema/default boundaries with python-jsonschema; `python test/install_test.py`
uses temporary XDG roots. Keep debug/release builds sequential. Native lifecycle
checks and window smoke scripts exercise different surface and engine regressions
on an isolated bus; preserve installed desktop state.
`python test/bar_resume_smoke.py` needs python-dbus and Hyprland and exercises wake
without suspending. `fvm dart run test/hyprland_ipc_smoke.dart` needs real request
and event endpoints; create a window/layer to produce an event within 20 seconds.
A canceled bridge stream may emit a final failed-post diagnostic during disposal.

## Calendar

Bar’s clock pill opens the clock card with Tasks and Calendar. The card uses
the owning output’s logical dimensions. On wide outputs, the task list and
agenda scroll independently. Narrow outputs share the viewport below the
clock. Calendar opens in week view by default. Expanding the month grid
reduces the agenda viewport. The calendar uses the local civil day for its
grids and agenda. Week-start, default view,
week numbers, agenda range, event filters and calendar visibility are Bar app
preferences. The last manually chosen view is stored separately. Calendar
visibility overrides are scoped to the Google account that set them.

The card and Settings call Core’s read-only Google Calendar interface. Core
owns OAuth, Secret Service, fixed HTTPS endpoints and the private calendar
cache. Bar watches Core’s Google account invalidation, network reconnection
and logind resume, and schedules refresh while the card is open and in the
background. The agenda retains cached events during a refresh failure. Events
synced longer ago than `calendar.stale-after` (30, 60, 120 or 360 minutes,
default 60) show an out-of-date banner. Google
Calendar handles creating, editing and responding to events in the browser.
