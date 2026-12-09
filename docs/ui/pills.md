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
outline; workspace slots and notification rows use the same one. Size, corner
and colour changes take 200 ms with `Easing.emphasizedDecelerate`; reduced
motion jumps. An attached pill joins its card through the card's neck (`BarCardSurface`) and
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
300 ms unless Layout lists the card under `click-cards`, a click opens it with
keyboard focus, and Escape closes a focused card.
