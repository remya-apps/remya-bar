# README Showcase

Every image in the English README's Features section is rendered from Bar's real widgets with sample data. When the UI changes, regenerate them instead of editing images by hand.

## Regenerate

Requirements: the pinned FVM toolchain and the Inter system font (`fc-match Inter`). No Google account, running Core, or Hyprland session is needed.

```bash
fvm flutter test showcase
```

Render one group with a single file: `bar_test.dart`, `cards_test.dart` or `panels_test.dart`. These tests live outside `test/`, so the normal suite and CI never run them.

## Layout

| Path | Purpose |
|---|---|
| `support.dart` | Fonts, theme, capture, and the light/dark SVG writer |
| `samples.dart` | Sample data and fake backends shared by all scenes, including the list of hover cards |
| `clock_card.dart` | The wide clock card scene |
| `*_test.dart` | One file per image group |
| `images/` | Committed output, one `<name>.svg` per image |
| `out/` | Ignored scratch output (generated artwork, draft video) |
| `draft/` | The unfinished hero video; see the notes in `draft/hero.dart` |

Each image is one SVG holding a light and a dark PNG at 2x, switched with `prefers-color-scheme`, so GitHub shows the reader's theme. Its `width` and `height` are logical pixels.

## Adding an image

Add the scene to the matching `*_test.dart` with `captureAdaptive`, plus an `expect` on some visible text so broken sample data fails loudly. Put shared data in `samples.dart`. Hover cards only need an entry in `ShowcaseBar.cards`.

## Review before committing

- Open the changed SVGs in a browser in both light and dark mode.
- Look for clipped content, placeholder text (`—`, `N/A`, `Unavailable`), missing icons, and square boxes from unloaded fonts.
- Make sure the README references only files that exist in `images/`.
