# Setup prompts

How a card, or a section of a card, looks and behaves before it can show
anything: no location chosen, Google not connected, or a first load that
failed. Shared code: `lib/widgets/bar_setup_prompt.dart` (`BarSetupPrompt`).
The Weather card's first-run state is the reference.

## States

Every feature that needs setup moves through the same states. Each state has
one owner widget; never show two of them at once.

| State | Shown when | Widget |
| --- | --- | --- |
| Unconfigured | No setup and nothing cached | `BarSetupPrompt`, filled action |
| Unavailable here | The installation cannot set it up (no Google client, missing service) | `BarSetupPrompt`, action disabled, detail says why |
| Pending | The user started setup outside Bar (browser sign-in) | `BarSetupPrompt`, tonal `Cancel sign-in` |
| Loading | Setup done, first data not yet received | The feature's own content-shaped loader |
| First load failed | Setup done, nothing cached, request failed | `BarSetupPrompt`, tonal `Retry` |
| Ready | Data available | Content |
| Stale or sync error | Data cached, refresh failed or is old | Content plus `BarStatusBanner` at the top |

Rules:

- The prompt replaces the content area only. The card header (title, refresh,
  settings) stays, so Settings is always one click away.
- Setup starts from the prompt's primary action and nowhere else on the card.
  Settings may offer the same entry point.
- After the primary action Bar moves straight to Pending or Loading without
  closing the card. When setup finishes, the card shows Ready in place; never
  ask the user to reopen it.
- Once any data is cached, errors never bring the prompt back: keep the content
  and use `BarStatusBanner` (see `docs/backend.md` for stale-after rules).
- Loading keeps the feature's own loader (Weather's LoadingIndicator, the Tasks
  and Calendar skeletons): it previews the shape of what is coming.
- A dismissible prompt (`Not now`) is only for a section that shares a card with
  other content, such as Calendar under the clock. Dismissal is a Bar preference
  and Settings can bring the prompt back.

## Layout

`BarSetupPrompt` is a centered column:

1. An MD3E 12-sided cookie in `surfaceContainerHighest` with an `onSurface`
   glyph: 80 px with a 36 px icon, or 56 px with a 28 px icon when `inline`.
   Features may pass their own glyph (`leading`), as Weather does for
   `not-available`.
2. Title: `titleLarge` (`titleMedium` when `inline`), centered.
3. Detail: `bodyMedium` in `onSurfaceVariant`, centered, one sentence.
4. Actions: one `FilledButton` for the step that sets things up (with a leading
   icon when it adds something, such as `Icons.add_rounded`), or a tonal
   `FilledButton` for `Retry` and `Cancel sign-in`; an optional `TextButton`
   for `Not now`. Never `OutlinedButton`.

Use the full size when the prompt is the card's only content (Weather) and
`inline: true` when it is one section among others (Calendar, Tasks).

## Copy

- Title names the outcome the user wants, as a verb phrase or the product:
  `Choose a location`, `Connect Google Calendar`, `Connect Google Tasks`.
- Detail says what they get or, when blocked, why:
  `Search by city or postal code.`, `See your events under the clock.`,
  `Finish signing in in your browser.`,
  `Google sign-in is unavailable on this installation.`
- Primary action is the shortest verb: `Add location`, `Connect`, `Retry`,
  `Cancel sign-in`.
- Sentence case; detail ends with a period, title and buttons do not.

## Current uses

| Card | Section | Unconfigured | Pending | Failed first load |
| --- | --- | --- | --- | --- |
| Weather | whole card | `Choose a location` / `Add location` | none | `Weather unavailable` or `Updates paused` / `Retry` |
| Calendar | agenda, `inline` | `Connect Google Calendar` / `Connect`, `Not now` | `Cancel sign-in` | `Calendar unavailable` / `Retry` |
| Tasks | task list, `inline` | `Connect Google Tasks` / `Connect` | `Cancel sign-in` | banner (tasks keep cached data) |

New setup-gated cards (for example a future account or provider card) follow
the table above and reuse `BarSetupPrompt`; add their row here.
