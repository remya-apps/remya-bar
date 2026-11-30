# README Showcase

From the Bar checkout, run the following with the pinned FVM toolchain and the Inter system font installed.

```bash
fvm flutter test --update-goldens showcase/clock_card_test.dart
```

Flutter renders the wide clock card from Bar's clock, calendar, and task widgets. The date and time come from the render session. Calendar events and tasks are sample data, so regeneration needs no Google account or running Core service. Review `clock-card.png` before committing the image.
