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
outline; workspace slots, the preview cursor and notification rows use the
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

A shape is a container behind content, never a stroke over it: a workspace
shown on another display sits on that display's filled shape, and the preview
card puts number and shape in each tile's label row, beside the windows rather
than over them.

## Workspace preview

The workspace pill's card shows one tile per slot, four columns (three on
outputs under 864 px). Tiles take the output's aspect ratio and grow to fill
90% of its width or 85% of its height, whichever is tighter, from 160 to 420 px
wide. Each tile is the owning output's screen (`surfaceContainerLowest`, 16 px
corners) with the windows at their logical geometry, and a label 8 px below
it: the workspace number, followed by the owning display's shape when that
is another display (filled `tertiary` while that display shows it). Nothing
is drawn over the screen except the windows' own app icons. The active
workspace fills its number with `primary` and rings its screen in 2 px
`primary` 3 px outside the edge; a drop target takes the same ring at 104%
scale. Windows round at 6 px and hover with the 8% state layer. Each carries
its app icon, 36% of its shorter side from 16 to 36 px, in one
`surfaceContainerHighest` rounded square, so round, square and padded icon
art read alike; card icons keep their drawn shape, while pill slots crop to
circles.

Workspace icons are trimmed to their art (`BarTrimmedIcon`): each icon file
is measured once at 64 px, ignoring pixels under 10% alpha, and drawn so its
visible bounds fill the icon box, so icons with transparent margins match
those without. Bounds are cached per file (256 entries); an icon first
appears once measured, never at its untrimmed size.

In the pill, a 1 x 14 px `outlineVariant` rule follows the display's own
shape so the workspace numbers start clearly after it.

A tonal cursor (`onSurface` 8%, plus the focus indicator with keyboard focus)
follows the pointer or arrow keys with `Springs.standardFastSpatial`. Each move
retargets the spring from the current position and velocity and the spring
does not overshoot, so sweeps across tiles stay smooth. Tiles rise in one after
another as the card emerges; thumbnails fade in over the app icon; a dragged
window lifts to 108% and its source stays at 30%.
