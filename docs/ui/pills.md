# Pills

How bar pills look and respond. Shared code: `lib/widgets/bar_pill.dart`
(`BarPill`, `BarPillGroup`, `BarPillCard`, `BarPillBorder`) and
`lib/widgets/bar_hover_card.dart`. Build every pill from these; do not draw a
capsule or its states by hand.

## States

| State | Height | Corners | Container | Content |
|---|---|---|---|---|
| Rest | 32 | 16 | `surfaceContainerHigh` (or the pill's `color`) | `onSurface` |
| Hover, focus | 40 | 20 | rest + `onSurface` 8% state layer | unchanged |
| Pressed | 40 | 12 | `primaryContainer` | `onPrimaryContainer` |
| Toggled | as above | as above | `primary` | `onPrimary` |
| Attached to its card | 40 | 20 on the bar side, card side open | card `surfaceContainer` | `onSurface` |

Keyboard focus adds the Material focus indicator, a 3 px `secondary`
outline; workspace slots, preview tiles and notification rows use the
same one. Size, corner and colour changes
take 200 ms with `Easing.emphasizedDecelerate`; reduced motion jumps. An
attached pill joins its card through the card's neck (`BarCardSurface`) and
stays attached while the card is open.

## Group pills

`BarPillGroup` holds several controls in one capsule (workspaces, tray). It
uses the same height, corners, attachment and colours as `BarPill`, and grows
while hovered or while one of its controls has focus. Its controls own their
state layers and focus rings, so the capsule itself draws no state layer and
no outline. A group with a `BarPillCard` opens and attaches its card like any
card pill.

## Reordering

Hold a pill for 250 ms or choose Edit tiles in the sidebar to edit both
surfaces on the current output. A hold closes hover content and opens both editors
without lifting a pill. Moving or releasing that same press cannot reorder
anything. Release and drag with a fresh press, without waiting again.
Only the sidebar requests keyboard focus. An external shelf drag disables
pill editing.

The corner × hides a pill in Settings, except for
the required sidebar pill. Ctrl+Z and Ctrl+Y walk one history of pill and tile
changes. Pill changes use immediate revision-checked Core Replace writes.
Done or Escape saves the tile draft and ends both editors, leaving the regular
sidebar open. Dismissing the panel ends editing and discards unsaved tile edits.
Pills and tiles share press, lift and badge motion with reduced-motion support.

- **Group controls** appear below each visible group (above a bottom bar).
  The first button toggles centering. Drag the grip horizontally to move the
  entire group, keeping its pills and center flag together. The 56 px row
  is transparent around two standard 40 px Expressive icon buttons with
  20 px icons and 8 px spacing. The exclusive zone stays at 40 px.
  In the sidebar every placed tile has a remove badge. Only the selected
  tile shows the resize handle.
- **Group trays**: every visible group reveals a concentric 40 px stadium
  tray (`surfaceContainer` with a 1 px `outlineVariant` border, 4 px padding
  around 32 px rest pills). The centered group carries a 20 × 3 px `primary`
  anchor tick on its inner edge. The active target group tints to
  `secondaryContainer` with a 1.5 px `primary` border and opens a dashed
  `primary` placeholder capsule for the dragged pill.
- **Splitting into a new group**: dragging into the middle third of a narrow gap
  creates a group. The left and right thirds join the adjacent groups. In wide
  gaps each join zone is capped at 96 px. A new group target between groups
  or past the first or last group opens a dashed `primaryContainer` capsule
  with a `+` mark (and `New group` when width allows), creating a standalone
  group via `BarLayout.insertGroup` unless the 10-group schema limit would be
  exceeded.
- **Lifted pill and motion**: the grabbed pill lifts to 106% scale on
  `Springs.expressiveFastSpatial` with a 2 px `primary` ring, elevation shadow
  and `grabbing` cursor, tracking the pointer horizontally with rubber-banded
  vertical damping inside the 40 px bar. Hit-test zones use the resting
  snapshot captured at drag start with up to 4 px of hysteresis; neighbouring pills and
  trays part on `Springs.expressiveFastSpatial`, and releasing glides all
  pills to their final `BarGroupsLayout` positions on
  `Springs.expressiveDefaultSpatial`. Secondary click or pointer cancel
  reverts without saving; reduced motion snaps immediately.

## Cards

Card pills follow the rules in [backend.md](../backend.md): hover opens after
300 ms unless Layout lists the card under `click-cards`, a click (or a
secondary click with `openOnSecondaryTap`) opens it with keyboard focus, and
Escape closes a focused card. Hover previews keep keyboard focus in the
current app until the pointer enters the card. This avoids refocusing the
underlying window when a pill drag dismisses the preview.

Build variable-height detail cards with `BarCardSections`. Keep the header
and tab controls mounted as the selected content changes. The shared body
animates its natural height from the top over 300 ms and skips the transition
with reduced motion. Keep the animation inside the scroll view so a monitor
height limit cannot become the next natural measurement.

`BarPopupApp` anchors the card to the bar edge. Keep the GTK surface height
stable while the card is open. Only the input region follows the visible
height, since a compositor can stretch the entire surface during a resize.
Test both directions with an intermediate frame, a stable
tab position and the final height. Fixed-height panels such as the calendar
manage their own interior layout.

## Display shapes

Displays are numbered by position (rows, then left to right) and marked with
a Material shape whose corners or lobes count that number: circle 1, bun 2,
triangle 3, 4-sided cookie 4, pentagon 5, 6- and 7-sided cookies, 8-leaf clover
8, 9-sided cookie 9, then 12-sided cookie (`outputShape`). Labelled marks print
the number in `onTertiaryContainer` on `tertiaryContainer`; the triangle's
digit sits at its visual centre.

A workspace visible on another display sits on that display's filled shape
in the pill. Compact marks beside connector names and on Super-held slots
show just the shape, without another number.

## Workspace preview

The workspace card opens directly onto a frameless grid of rounded screens in
slot order (matching the pill's `workspaceSlots`), with 24 px card padding and
14 px between tiles. Six slots form a 3 × 2 grid, eight form 4 × 2, nine form
3 × 3 and ten form 5 × 2; narrow outputs use fewer columns. Tiles follow the
output aspect ratio up to 360 px on the longer edge (at 16:9, six 360 × 202 px
screens make an 1156 × 466 px card).

Each tile is a single 18 px rounded screen with no nested outer card:

- Occupied screens use `surfaceContainerLowest`; empty screens use
  `surfaceContainerHigh` with a clean blank canvas.
- A single 28 px floating badge sits in the top-left corner (`10 px` inset),
  combining the workspace number with the owning display's Material shape
  (`outputShape`):
  - Active workspace: `primary` badge + `primary` status dot on the badge's
    upper-right corner + 2 px `primary` screen border.
  - Remote workspace currently visible on another display: `tertiary` badge +
    `tertiary` upper-right status dot + 1.5 px `tertiary` screen border.
  - Remote workspace not currently visible: `tertiaryContainer` badge.
  - Local occupied workspace: `secondaryContainer` badge; local empty:
    `surfaceContainerHighest` badge.
  - Urgent workspace: `error` badge + `error` upper-right status dot + 1.5 px
    `error` screen border.
- Custom workspace names or the title of a hovered window appear in a compact
  floating pill beside the top-left badge; otherwise nothing else sits over
  the screen.

Hover adds an 8% state layer to a tile (suppressed while hovering a child
window so window-level and workspace-level clicks stay distinct). Keyboard
focus outlines the whole tile in 3 px `secondary`; arrow keys, Enter/Space,
digit keys `1`–`9`/`0` and Escape operate the grid. A valid drop target scales
to 102% on `Springs.expressiveFastSpatial`, tints with `tertiaryContainer`,
adds a 2 px `tertiary` border and shows a centred `tertiary` drop icon. A
dragged window lifts to 106% and leaves its source at 28%.

Inside the screen, windows keep their logical geometry with 10 px corners
(clamped on tiny windows) and a subtle 1 px separator (`1.5 px` `primary` for
the focused or hovered window; floating windows cast an elevation shadow).
Keep the 18–24 px app badge in the lower left from the first frame, including
while waiting for a capture or if it fails. Omit it below a 40 px shorter edge.
Fade the first asynchronously decoded thumbnail in behind the badge, and keep
the previous image visible during refresh. Keep the icon's drawn shape in the
card and crop pill icons to circles.

Workspace icons are trimmed to their art (`BarTrimmedIcon`): each icon file
is measured once at 64 px, ignoring pixels under 10% alpha, and drawn so its
visible bounds fill the icon box, so icons with transparent margins match
those without. Bounds are cached per file (256 entries); an icon first
appears once measured, never at its untrimmed size.

In the pill, a 1 x 14 px `outlineVariant` rule follows the display's own
shape so the workspace numbers start clearly after it.
