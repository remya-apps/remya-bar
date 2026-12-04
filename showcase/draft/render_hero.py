#!/usr/bin/env python3
"""Render the hero video with one flutter_tester process per timeline part.

flutter_tester rasterizes on the CPU with about one core, so parts render in
parallel processes and are then joined by the `hero video` test.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEST = "showcase/draft/hero.dart"


def flutter_test(name: str) -> subprocess.Popen:
    return subprocess.Popen(
        ["fvm", "flutter", "test", TEST, "--plain-name", name],
        cwd=ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )


def main() -> int:
    parts = int(re.search(r"const heroParts = (\d+);", (ROOT / TEST).read_text())[1])
    runs = [flutter_test(f"hero part {part}/") for part in range(parts)]
    failed = False
    for part, run in enumerate(runs):
        output, _ = run.communicate()
        if run.returncode:
            failed = True
            print(f"part {part} failed:\n{output}", file=sys.stderr)
    if failed:
        return 1
    join = flutter_test("hero video")
    output, _ = join.communicate()
    if join.returncode:
        print(output, file=sys.stderr)
        return 1
    print(ROOT / "showcase/out/hero.mp4")
    return 0


if __name__ == "__main__":
    sys.exit(main())
