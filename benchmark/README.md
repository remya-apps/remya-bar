# Remya Bar benchmark

`run.py` holds the app's configuration and limits. The measuring code is shared by
every Remya app and lives in the sibling Core checkout under
[`tool/benchmark/`](https://github.com/remya-apps/remya-core/tree/main/tool/benchmark).
Each release commits one result as `results/<version>.json`.

```bash
python benchmark/run.py                      # print the result
python benchmark/run.py --output result.json # also save it
```

It measures the installed release build and exits with 1 when a metric exceeds
its limit. The `benchmark` phase of the `remya-release` skill runs it on each
candidate, saves the result and updates the README's Performance section. A
release cannot be published without a passing result for the same bundle.

## Metrics

| Name | Meaning |
| --- | --- |
| `memory` | Median PSS of the bar and its child processes over five idle minutes. |
| `cpu` | Mean CPU of the `top.remya.bar.service` cgroup in the same window, as a percentage of one core. |

Sampling starts after two minutes, so a newly installed bar finishes its first
refreshes.

## Conditions

Run it in the workstation's Hyprland session with AC power, the usual three
displays and no builds or other heavy load. Leave the bar and its popups alone
during the run. Compare results only between runs with the same displays.
