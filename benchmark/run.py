#!/usr/bin/env python3
"""Measure the resident bar's idle memory and CPU on the live desktop."""

from pathlib import Path
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "remya-core/tool/benchmark"))
from residency import residency
from result import main

LIMITS = {"memory": 375, "cpu": 16}
SUMMARY = (
    "The resident bar uses {memory} MiB and {cpu}% of one CPU core while idle "
    "({displays} displays, {machine})."
)


def measure():
    # Let a newly installed bar finish its first weather, usage and account refreshes.
    time.sleep(120)
    return residency("top.remya.bar.service", 300)


if __name__ == "__main__":
    raise SystemExit(main(Path.home() / ".local/bin/remya_bar", measure, LIMITS, SUMMARY))
