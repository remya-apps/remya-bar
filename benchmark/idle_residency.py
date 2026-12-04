#!/usr/bin/env python3
"""Measure idle CPU, wakeups, memory, and thread breakdown of live remya_bar."""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import pathlib
import subprocess
import sys
import time


@dataclasses.dataclass(frozen=True)
class ThreadSample:
    tid: int
    name: str
    ticks: int


@dataclasses.dataclass(frozen=True)
class ProcessSample:
    timestamp: float
    ticks: int
    voluntary_ctxt_switches: int
    nonvoluntary_ctxt_switches: int
    threads: dict[int, ThreadSample]


@dataclasses.dataclass(frozen=True)
class MemorySnapshot:
    pss_kib: int
    pss_anon_kib: int
    pss_file_kib: int
    rss_kib: int
    threads: int
    mapped_gpu_libs: list[str]


def _clock_ticks_per_second() -> int:
    return os.sysconf(os.sysconf_names["SC_CLK_TCK"])


def _find_pids(name: str) -> list[int]:
    result = subprocess.run(
        ["pgrep", "-x", name],
        check=False,
        capture_output=True,
        text=True,
    )
    if result.returncode not in (0, 1):
        raise RuntimeError(f"pgrep {name} failed: {result.stderr.strip()}")
    return [int(line) for line in result.stdout.splitlines() if line.strip()]


def _find_child_pid(parent_pid: int, comm: str) -> int | None:
    children_path = pathlib.Path(f"/proc/{parent_pid}/task")
    if not children_path.exists():
        return None
    for tid_dir in children_path.iterdir():
        children_file = tid_dir / "children"
        if not children_file.exists():
            continue
        for token in children_file.read_text().split():
            pid = int(token)
            comm_path = pathlib.Path(f"/proc/{pid}/comm")
            if comm_path.exists() and comm_path.read_text().strip() == comm:
                return pid
    return None


def _read_stat_ticks(stat_path: pathlib.Path) -> int:
    text = stat_path.read_text()
    rparen = text.rfind(")")
    fields = text[rparen + 2 :].split()
    # Field 14 (utime) and 15 (stime) in 1-based proc(5), after comm+space => indices 11 and 12.
    return int(fields[11]) + int(fields[12])


def _read_status(pid: int) -> tuple[int, int, int, int]:
    rss_kib = 0
    threads = 0
    vcs = 0
    nvcs = 0
    for line in pathlib.Path(f"/proc/{pid}/status").read_text().splitlines():
        if line.startswith("VmRSS:"):
            rss_kib = int(line.split()[1])
        elif line.startswith("Threads:"):
            threads = int(line.split()[1])
        elif line.startswith("voluntary_ctxt_switches:"):
            vcs = int(line.split()[1])
        elif line.startswith("nonvoluntary_ctxt_switches:"):
            nvcs = int(line.split()[1])
    return rss_kib, threads, vcs, nvcs


def _read_smaps_rollup(pid: int) -> tuple[int, int, int]:
    pss = pss_anon = pss_file = 0
    for line in pathlib.Path(f"/proc/{pid}/smaps_rollup").read_text().splitlines():
        if line.startswith("Pss:"):
            pss = int(line.split()[1])
        elif line.startswith("Pss_Anon:"):
            pss_anon = int(line.split()[1])
        elif line.startswith("Pss_File:"):
            pss_file = int(line.split()[1])
    return pss, pss_anon, pss_file


def _mapped_gpu_libs(pid: int) -> list[str]:
    libs: set[str] = set()
    for line in pathlib.Path(f"/proc/{pid}/maps").read_text().splitlines():
        if "libnvidia-ml" in line or "libcuda" in line:
            parts = line.split(None, 5)
            if len(parts) == 6:
                libs.add(parts[5].strip())
    return sorted(libs)


def _sample_process(pid: int) -> ProcessSample:
    ticks = _read_stat_ticks(pathlib.Path(f"/proc/{pid}/stat"))
    _, _, vcs, nvcs = _read_status(pid)
    threads: dict[int, ThreadSample] = {}
    task_dir = pathlib.Path(f"/proc/{pid}/task")
    for tid_dir in task_dir.iterdir():
        try:
            tid = int(tid_dir.name)
            comm = (tid_dir / "comm").read_text().strip()
            t_ticks = _read_stat_ticks(tid_dir / "stat")
            threads[tid] = ThreadSample(tid=tid, name=comm, ticks=t_ticks)
        except OSError:
            continue
    return ProcessSample(
        timestamp=time.monotonic(),
        ticks=ticks,
        voluntary_ctxt_switches=vcs,
        nonvoluntary_ctxt_switches=nvcs,
        threads=threads,
    )


def _memory_snapshot(pid: int) -> MemorySnapshot:
    pss, pss_anon, pss_file = _read_smaps_rollup(pid)
    rss, threads, _, _ = _read_status(pid)
    return MemorySnapshot(
        pss_kib=pss,
        pss_anon_kib=pss_anon,
        pss_file_kib=pss_file,
        rss_kib=rss,
        threads=threads,
        mapped_gpu_libs=_mapped_gpu_libs(pid),
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pid", type=int, help="Target remya_bar PID")
    parser.add_argument(
        "--windows",
        type=int,
        default=3,
        help="Number of consecutive idle measurement windows (default: 3)",
    )
    parser.add_argument(
        "--seconds",
        type=float,
        default=30.0,
        help="Duration in seconds per window (default: 30.0)",
    )
    parser.add_argument(
        "--max-cpu-pct",
        type=float,
        default=5.0,
        help="Maximum allowed mean single-core CPU%% across windows",
    )
    parser.add_argument("--json", action="store_true", help="Emit JSON report")
    args = parser.parse_args()

    if args.pid is not None:
        pid = args.pid
    else:
        pids = _find_pids("remya_bar")
        if len(pids) != 1:
            print(
                f"Expected 1 live remya_bar process, found {pids}; pass --pid",
                file=sys.stderr,
            )
            return 2
        pid = pids[0]

    clk_tck = _clock_ticks_per_second()
    windows_report: list[dict[str, object]] = []

    for index in range(args.windows):
        child_pid = _find_child_pid(pid, "codexbar")
        start_bar = _sample_process(pid)
        start_child = _sample_process(child_pid) if child_pid else None
        time.sleep(args.seconds)
        end_bar = _sample_process(pid)
        end_child = _sample_process(child_pid) if child_pid else None

        elapsed = max(end_bar.timestamp - start_bar.timestamp, 1e-6)
        bar_cpu_pct = 100.0 * (end_bar.ticks - start_bar.ticks) / (elapsed * clk_tck)
        vcs_per_sec = (
            end_bar.voluntary_ctxt_switches - start_bar.voluntary_ctxt_switches
        ) / elapsed
        nvcs_per_sec = (
            end_bar.nonvoluntary_ctxt_switches - start_bar.nonvoluntary_ctxt_switches
        ) / elapsed

        thread_deltas: list[dict[str, object]] = []
        for tid, end_t in end_bar.threads.items():
            start_t = start_bar.threads.get(tid)
            if start_t is None:
                continue
            dticks = end_t.ticks - start_t.ticks
            if dticks <= 0:
                continue
            t_cpu = 100.0 * dticks / (elapsed * clk_tck)
            thread_deltas.append(
                {"tid": tid, "name": end_t.name, "cpu_pct": round(t_cpu, 3)}
            )
        thread_deltas.sort(key=lambda item: float(item["cpu_pct"]), reverse=True)

        mem = _memory_snapshot(pid)
        child_report = None
        if child_pid and start_child and end_child:
            c_elapsed = max(end_child.timestamp - start_child.timestamp, 1e-6)
            c_cpu = 100.0 * (end_child.ticks - start_child.ticks) / (c_elapsed * clk_tck)
            c_mem = _memory_snapshot(child_pid)
            child_report = {
                "pid": child_pid,
                "cpu_pct": round(c_cpu, 3),
                "pss_kib": c_mem.pss_kib,
                "pss_anon_kib": c_mem.pss_anon_kib,
                "threads": c_mem.threads,
            }

        window_entry = {
            "window": index + 1,
            "seconds": round(elapsed, 2),
            "cpu_pct": round(bar_cpu_pct, 3),
            "vcs_per_sec": round(vcs_per_sec, 2),
            "nvcs_per_sec": round(nvcs_per_sec, 2),
            "pss_kib": mem.pss_kib,
            "pss_anon_kib": mem.pss_anon_kib,
            "pss_file_kib": mem.pss_file_kib,
            "rss_kib": mem.rss_kib,
            "threads": mem.threads,
            "mapped_gpu_libs": mem.mapped_gpu_libs,
            "top_threads": thread_deltas[:8],
            "codexbar": child_report,
        }
        windows_report.append(window_entry)

    mean_cpu = sum(float(w["cpu_pct"]) for w in windows_report) / max(
        len(windows_report), 1
    )
    report = {
        "pid": pid,
        "mean_cpu_pct": round(mean_cpu, 3),
        "max_cpu_pct": args.max_cpu_pct,
        "windows": windows_report,
    }

    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print(f"remya_bar PID {pid} | mean_cpu={mean_cpu:.2f}% (limit {args.max_cpu_pct:.2f}%)")
        for w in windows_report:
            top = ", ".join(
                f"{t['name']}:{t['cpu_pct']:.2f}%" for t in w["top_threads"][:5]
            )
            cb = w["codexbar"]
            cb_str = (
                f" | codexbar cpu={cb['cpu_pct']:.2f}% pss={cb['pss_kib'] / 1024:.1f} MiB"
                if cb
                else ""
            )
            print(
                f"  win {w['window']}: cpu={w['cpu_pct']:.2f}% vcs/s={w['vcs_per_sec']:.1f} "
                f"pss={w['pss_kib'] / 1024:.1f} MiB (anon {w['pss_anon_kib'] / 1024:.1f} MiB) "
                f"threads={w['threads']} gpu_libs={w['mapped_gpu_libs']}{cb_str}"
            )
            if top:
                print(f"    top threads: {top}")

    return 0 if mean_cpu <= args.max_cpu_pct else 1


if __name__ == "__main__":
    raise SystemExit(main())
