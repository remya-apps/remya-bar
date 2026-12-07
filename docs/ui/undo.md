# Undo

How Bar offers to undo an action it has already applied. Shared code:
`lib/widgets/bar_undo.dart` (`BarUndoWindow`, `BarUndoBar`, `BarUndoOffer`,
`barUndoDuration`, `barUndoKey`).

## When to offer Undo

Offer Undo for a single user action that removes or completes something the
user can see and that Bar can restore exactly: removing shelf items, completing
a task. Do not offer it for:

- actions that are their own inverse on the same control (toggles, Keep, mute);
- actions confirmed in a dialog first; a confirmed action is final;
- actions Bar cannot restore exactly (sent messages, opened files).

Apply the action at once. Never delay the real change until the Undo window
closes: other views, the CLI and sync must see the new state immediately.

## State machine

One `BarUndoWindow<T>` per surface. `T` identifies what to restore.

```
          offer(value, message)                 timer (8 s) / clear()
  idle ───────────────────────────▶ offered ─────────────────────────▶ idle (final)
   ▲                                  │  │
   │       take() → restore(value)    │  │ offer(newer)
   └──────────────────────────────────┘  └──────────▶ offered (older one is final)
```

- **offer** after the action succeeded. A failed action shows its error and
  offers nothing.
- **One pending offer per surface.** A newer offer makes the older change final;
  Bar never shows a stack of Undo strips.
- **take** claims the offer before restoring, so a double click or a key repeat
  restores once.
- **Expiry** after `barUndoDuration` (8 s) makes the change final. It is not
  paused on hover; 8 s is long enough to read the strip and reach the key.
- **clear** makes the change final early when the restore is no longer exact:
  the account changed, sync settled the item, or the item was edited elsewhere.
- **Ownership.** The window lives with the state owner (backend or store
  singleton), not with the widget, so closing and reopening a card inside the
  window still shows Undo. The owner disposes it.

A restore is itself a change: it goes through the same backend path (and sync
queue) as any edit. If it fails, show the error in the surface's existing error
channel with the copy `Couldn’t undo.` (or the backend's concise reason) and do
not offer the original Undo again.

## UI

`BarUndoBar` is an inline MD3 snackbar:

- inverse surface, `onInverseSurface` text (`bodyMedium`), `inversePrimary`
  `TextButton` labelled `Undo`; radius 16, minimum height 48;
- placed at the bottom of the card or panel, inside its padding and above the
  key-hint row, so it never covers the content it restores;
- a live region, so screen readers announce it;
- no icon, no close button, no countdown.

Use `BarStatusBanner` for status and errors, never for Undo.

## Copy

`<What> <past participle>`, sentence case, no period, no object names:

| Action                  | Message             |
| ----------------------- | ------------------- |
| Remove one shelf item   | `Item removed`      |
| Remove several          | `3 items removed`   |
| Complete a task         | `Task completed`    |

The action label is always `Undo`.

## Keyboard

Surfaces that take single-key commands bind `U` (`barUndoKey`) while an offer is
pending and show `U Undo` in their key-hint row only then. The key does nothing
when there is no offer, and never acts while a text field has focus.

## Current uses

| Surface | Owner | `T` | Restore |
| --- | --- | --- | --- |
| Shelf panel | `ShelfBackend.removal` | removed count | `shelf_undo` (Rust keeps the last removal) |
| Tasks (Calendar card) | `TasksStore._undo` | task key | drop the queued change or queue the inverse status |

The tasks list keeps a just-completed task visible while its offer is pending
(`completionUndoable`), so Undo restores it in place.
