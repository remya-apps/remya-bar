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

## Cards

Card pills follow the rules in [backend.md](../backend.md): hover opens after
300 ms unless Layout lists the card under `click-cards`, a click (or a
secondary click with `openOnSecondaryTap`) opens it with keyboard focus, and
Escape closes a focused card.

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

The workspace card opens directly onto a grid in slot order. Six slots form
a 3 × 2 grid, eight form 4 × 2, nine form 3 × 3 and ten form 5 × 2. Narrow
outputs use fewer columns. Allow 24 px of padding and 12 px between tiles.
Screens follow the output aspect ratio up to 248 px on the longer edge.
At 16:9, six 248 × 140 px screens and their 36 px label rows make an
816 × 412 px card.

Occupied screens use `surfaceContainerLowest` with 16 px corners. Letterbox
the owning output inside the screen and preserve the windows' logical
geometry. Put the workspace number and any custom name below on the left.
Empty screens use `surfaceContainerHigh`, with the number centred inside.
All remote workspaces show the connector name and a compact display shape
on the right of the label row. Use `tertiary` for a workspace currently
visible on that display. Keep the urgent dot in the same row.

The active screen has a 2 px `primary` ring with a 3 px gap. Hover adds an
8% state layer to the target tile. Keyboard focus outlines the whole tile
in `secondary` and a valid drop target uses a `tertiary` outline and tint.
Only the card has an entrance animation. A dragged window lifts to 108%
and its source stays at 30%.

Round windows at 6 px. Centre the app icon while waiting for a capture or
when it fails. Once decoded, the thumbnail carries a 20–24 px app icon
in the lower left, inside a tonal rounded square. Omit this badge when
the window's shorter edge is below 40 px. Keep the icon's drawn shape in
the card and crop pill icons to circles.

Workspace icons are trimmed to their art (`BarTrimmedIcon`): each icon file
is measured once at 64 px, ignoring pixels under 10% alpha, and drawn so its
visible bounds fill the icon box, so icons with transparent margins match
those without. Bounds are cached per file (256 entries); an icon first
appears once measured, never at its untrimmed size.

In the pill, a 1 x 14 px `outlineVariant` rule follows the display's own
shape so the workspace numbers start clearly after it.
