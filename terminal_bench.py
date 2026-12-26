#!/usr/bin/env python3
"""Head-to-head terminal benchmark suite (Schema 4.0.0: witty, ghostty, kitty, alacritty, wezterm, foot).

Measures across Linux, macOS, and Windows (strictly separated per OS):
  - Counterbalanced / randomized trial blocks with recorded PRNG order_seed & schedule
  - Cold vs warm startup latency (with posix_fadvise on Linux and documented OS semantics)
  - First-usable-frame / offscreen Metal screenshot latency (`witty --screenshot`)
  - Live-PTY VT throughput across 4 deterministic payloads (dense_ascii, sgr_color_flood,
    unicode_grapheme, alt_screen_tui) using DSR (\\033[5n -> \\033[0n) synchronization
  - Idle CPU % and context switches / wakeups per second (`idle_power`)
  - Scrollback scaling from 1k to 10M lines (`scrollback_scaling`) with memory-limit safety gate
  - Frame pacing & input-to-photon hooks (`frame_pacing`, honest UNSUPPORTED/BLOCKED when absent)
  - Process-tree memory footprint (Linux smaps_rollup, macOS ps, Windows GetProcessMemoryInfo)
  - Artifact sizes and supplementary internal `witty-bench` metrics
  - 10-value explicit classification enum on every record
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import bench
import vte_bench

TERMINAL_ORDER = ("witty", "ghostty", "kitty", "alacritty", "wezterm", "foot")
DEFAULT_ORDER_SEED = 20260401
DEFAULT_SCROLLBACK_TIERS = (1_000, 100_000, 1_000_000, 10_000_000)

_CLOCK_HELPER_C = r"""
#include <stdio.h>
#include <time.h>

int main(int argc, char **argv) {
    struct timespec ts;
    if (timespec_get(&ts, TIME_UTC) != TIME_UTC) {
        return 1;
    }
    long long ns = (long long)ts.tv_sec * 1000000000LL + (long long)ts.tv_nsec;
    FILE *out = argc > 1 ? fopen(argv[1], "w") : stdout;
    if (!out) {
        return 2;
    }
    fprintf(out, "%lld\n", ns);
    if (argc > 1) {
        fclose(out);
    }
    return 0;
}
"""

_CLOCK_HELPER_POSIX_C = r"""
#include <stdio.h>
#include <time.h>

int main(int argc, char **argv) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 1;
    }
    long long ns = (long long)ts.tv_sec * 1000000000LL + (long long)ts.tv_nsec;
    FILE *out = argc > 1 ? fopen(argv[1], "w") : stdout;
    if (!out) {
        return 2;
    }
    fprintf(out, "%lld\n", ns);
    if (argc > 1) {
        fclose(out);
    }
    return 0;
}
"""

_PTY_VT_DRIVER_SCRIPT = r"""
import json
import os
import sys
import time
from pathlib import Path

IS_WIN = sys.platform.startswith("win")
if not IS_WIN:
    import select
    import termios
    import tty


class _RawConsole:
    def __init__(self):
        self.fd = None
        self.close_fd = False
        self.old_attrs = None
        self.win_in = None
        self.win_out = None
        self.old_in_mode = None
        self.old_out_mode = None

    def __enter__(self):
        if IS_WIN:
            import ctypes
            k32 = ctypes.windll.kernel32
            self.k32 = k32
            self.win_in = k32.GetStdHandle(-10)
            self.win_out = k32.GetStdHandle(-11)
            in_mode = ctypes.c_uint32()
            out_mode = ctypes.c_uint32()
            if k32.GetConsoleMode(self.win_in, ctypes.byref(in_mode)):
                self.old_in_mode = in_mode.value
                # Raw input + VT input, disable echo/line/processed input
                new_in = (in_mode.value & ~0x0007) | 0x0200
                k32.SetConsoleMode(self.win_in, new_in)
            if k32.GetConsoleMode(self.win_out, ctypes.byref(out_mode)):
                self.old_out_mode = out_mode.value
                k32.SetConsoleMode(self.win_out, out_mode.value | 0x0004)
            self.fd = sys.stdin.fileno()
            return self
        self.fd = sys.stdin.fileno() if os.isatty(sys.stdin.fileno()) else os.open("/dev/tty", os.O_RDWR)
        self.close_fd = self.fd != sys.stdin.fileno()
        self.old_attrs = termios.tcgetattr(self.fd)
        tty.setraw(self.fd)
        return self

    def __exit__(self, *_exc):
        if IS_WIN:
            if self.old_in_mode is not None:
                self.k32.SetConsoleMode(self.win_in, self.old_in_mode)
            if self.old_out_mode is not None:
                self.k32.SetConsoleMode(self.win_out, self.old_out_mode)
            return
        if self.old_attrs is not None:
            termios.tcsetattr(self.fd, termios.TCSADRAIN, self.old_attrs)
        if self.close_fd:
            os.close(self.fd)

    def drain(self):
        if IS_WIN:
            import msvcrt
            while msvcrt.kbhit():
                msvcrt.getch()
            return
        while True:
            r, _, _ = select.select([self.fd], [], [], 0.0)
            if not r:
                break
            try:
                chunk = os.read(self.fd, 4096)
            except BlockingIOError:
                break
            if not chunk:
                break

    def write_all(self, data: bytes):
        if IS_WIN:
            out_fd = sys.stdout.fileno()
            view = memoryview(data)
            offset = 0
            while offset < len(data):
                written = os.write(out_fd, view[offset : min(len(data), offset + 65536)])
                if written <= 0:
                    raise OSError("short write 0")
                offset += written
            return
        view = memoryview(data)
        offset = 0
        total = len(data)
        while offset < total:
            end = min(total, offset + 65536)
            try:
                written = os.write(self.fd, view[offset:end])
            except BlockingIOError:
                select.select([], [self.fd], [], 0.5)
                continue
            if written <= 0:
                raise OSError("short write 0 to PTY")
            offset += written

    def wait_dsr(self, timeout_sec: float = 60.0):
        deadline = time.monotonic() + timeout_sec
        buf = bytearray()
        if IS_WIN:
            import msvcrt
            while time.monotonic() < deadline:
                if msvcrt.kbhit():
                    buf.extend(msvcrt.getch())
                    if b"\x1b[0n" in buf:
                        return
                else:
                    time.sleep(0.002)
            raise TimeoutError(f"timed out waiting for DSR \\x1b[0n; buffered={bytes(buf[-64:])!r}")
        while time.monotonic() < deadline:
            remaining = max(0.01, deadline - time.monotonic())
            r, _, _ = select.select([self.fd], [], [], min(0.5, remaining))
            if not r:
                continue
            chunk = os.read(self.fd, 4096)
            if not chunk:
                break
            buf.extend(chunk)
            if b"\x1b[0n" in buf:
                return
        raise TimeoutError(f"timed out waiting for DSR \\x1b[0n; buffered={bytes(buf[-64:])!r}")


def main() -> int:
    manifest_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    runs = int(sys.argv[3])
    warmup = int(sys.argv[4])
    payloads = json.loads(manifest_path.read_text(encoding="utf-8"))

    with _RawConsole() as con:
        con.drain()
        con.write_all(b"\x1b[5n")
        con.wait_dsr(timeout_sec=30.0)

        results = {}
        for name, meta in payloads.items():
            payload = Path(meta["path"]).read_bytes()
            samples_ms = []
            for idx in range(warmup + runs):
                con.drain()
                con.write_all(b"\x1b[?1049l\x1b[0m\x1b[2J\x1b[3J\x1b[H\x1b[5n")
                con.wait_dsr(timeout_sec=30.0)

                t0 = time.perf_counter()
                con.write_all(payload)
                con.write_all(b"\x1b[5n")
                con.wait_dsr(timeout_sec=120.0)
                elapsed_ms = (time.perf_counter() - t0) * 1000.0
                if idx >= warmup:
                    samples_ms.append(elapsed_ms)
            results[name] = samples_ms
        out_path.write_text(json.dumps({"samples_ms": results}), encoding="utf-8")
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
"""

_PTY_MEMORY_DRIVER_SCRIPT = r"""
import os
import sys
import time
from pathlib import Path

IS_WIN = sys.platform.startswith("win")
if not IS_WIN:
    import select
    import termios
    import tty


def _write_all(fd: int, data: bytes) -> None:
    view = memoryview(data)
    offset = 0
    total = len(data)
    while offset < total:
        end = min(total, offset + 65536)
        if IS_WIN:
            written = os.write(fd, view[offset:end])
            if written <= 0:
                raise OSError("short write 0")
            offset += written
            continue
        try:
            written = os.write(fd, view[offset:end])
        except BlockingIOError:
            select.select([], [fd], [], 0.5)
            continue
        if written <= 0:
            raise OSError("short write 0 to PTY")
        offset += written


def _wait_dsr(fd: int, timeout_sec: float = 30.0) -> None:
    deadline = time.monotonic() + timeout_sec
    buf = bytearray()
    if IS_WIN:
        import msvcrt
        while time.monotonic() < deadline:
            if msvcrt.kbhit():
                buf.extend(msvcrt.getch())
                if b"\x1b[0n" in buf:
                    return
            else:
                time.sleep(0.002)
        raise TimeoutError("timed out waiting for DSR \\x1b[0n")
    while time.monotonic() < deadline:
        r, _, _ = select.select([fd], [], [], 0.25)
        if not r:
            continue
        chunk = os.read(fd, 4096)
        if not chunk:
            break
        buf.extend(chunk)
        if b"\x1b[0n" in buf:
            return
    raise TimeoutError("timed out waiting for DSR \\x1b[0n")


def main() -> int:
    work_dir = Path(sys.argv[1])
    scrollback_path = Path(sys.argv[2])
    idle_settle_ms = int(sys.argv[3])

    idle_ready = work_dir / "idle.ready"
    go_scroll = work_dir / "go.scroll"
    scroll_ready = work_dir / "scroll.ready"
    done_flag = work_dir / "done.flag"

    if IS_WIN:
        import ctypes
        k32 = ctypes.windll.kernel32
        win_in = k32.GetStdHandle(-10)
        win_out = k32.GetStdHandle(-11)
        in_mode = ctypes.c_uint32()
        out_mode = ctypes.c_uint32()
        old_in = None
        old_out = None
        if k32.GetConsoleMode(win_in, ctypes.byref(in_mode)):
            old_in = in_mode.value
            k32.SetConsoleMode(win_in, (in_mode.value & ~0x0007) | 0x0200)
        if k32.GetConsoleMode(win_out, ctypes.byref(out_mode)):
            old_out = out_mode.value
            k32.SetConsoleMode(win_out, out_mode.value | 0x0004)
        in_fd = sys.stdin.fileno()
        out_fd = sys.stdout.fileno()
        close_tty = False
        old_attrs = None
    else:
        in_fd = sys.stdin.fileno() if os.isatty(sys.stdin.fileno()) else os.open("/dev/tty", os.O_RDWR)
        out_fd = in_fd
        close_tty = in_fd != sys.stdin.fileno()
        old_attrs = termios.tcgetattr(in_fd)
        tty.setraw(in_fd)

    try:
        _write_all(out_fd, b"\x1b[5n")
        _wait_dsr(in_fd)
        time.sleep(max(0.1, idle_settle_ms / 1000.0))
        idle_ready.write_text("ready\n", encoding="utf-8")

        deadline = time.monotonic() + 30.0
        while not go_scroll.exists() and time.monotonic() < deadline:
            time.sleep(0.05)

        t0 = time.perf_counter()
        with scrollback_path.open("rb") as fh:
            while True:
                chunk = fh.read(1024 * 1024)
                if not chunk:
                    break
                _write_all(out_fd, chunk)
        _write_all(out_fd, b"\x1b[5n")
        _wait_dsr(in_fd, timeout_sec=300.0)
        drain_ms = (time.perf_counter() - t0) * 1000.0
        time.sleep(0.3)
        scroll_ready.write_text(f"{drain_ms:.3f}\n", encoding="utf-8")

        deadline = time.monotonic() + 30.0
        while not done_flag.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        return 0
    finally:
        if IS_WIN:
            if old_in is not None:
                k32.SetConsoleMode(win_in, old_in)
            if old_out is not None:
                k32.SetConsoleMode(win_out, old_out)
        else:
            termios.tcsetattr(in_fd, termios.TCSADRAIN, old_attrs)
            if close_tty:
                os.close(in_fd)


if __name__ == "__main__":
    raise SystemExit(main())
"""

_PTY_IDLE_DRIVER_SCRIPT = r"""
import sys
import time
from pathlib import Path


def main() -> int:
    work_dir = Path(sys.argv[1])
    settle_ms = int(sys.argv[2])
    ready_flag = work_dir / "idle_power.ready"
    done_flag = work_dir / "idle_power.done"
    time.sleep(max(0.1, settle_ms / 1000.0))
    ready_flag.write_text("ready\n", encoding="utf-8")
    deadline = time.monotonic() + 60.0
    while not done_flag.exists() and time.monotonic() < deadline:
        time.sleep(0.1)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
"""


def monotonic_now_ns() -> int:
    if hasattr(time, "clock_gettime_ns") and hasattr(time, "CLOCK_MONOTONIC"):
        return time.clock_gettime_ns(time.CLOCK_MONOTONIC)
    return time.monotonic_ns()


def generate_counterbalanced_schedule(
    terminals: list[str],
    blocks: int,
    *,
    seed: int = DEFAULT_ORDER_SEED,
    phase: str = "trial",
) -> list[dict[str, Any]]:
    """Generate a deterministic counterbalanced Latin-square terminal order per block."""
    if not terminals or blocks <= 0:
        return []
    rng = random.Random(seed)
    base = list(terminals)
    rng.shuffle(base)
    k = len(base)
    schedule: list[dict[str, Any]] = []
    block_idx = 0
    while block_idx < blocks:
        cycle_rows = [base[shift:] + base[:shift] for shift in range(k)]
        rng.shuffle(cycle_rows)
        for row in cycle_rows:
            if block_idx >= blocks:
                break
            schedule.append(
                {
                    "block": block_idx,
                    "phase": phase,
                    "order": list(row),
                }
            )
            block_idx += 1
    return schedule


@dataclass
class TerminalAdapter:
    """Per-terminal binary discovery and CLI launch adapter."""

    terminal_id: str
    display_name: str
    binary_path: Path | None
    raw_binary_path: Path | None = None
    bundle_or_prefix_path: Path | None = None
    tarball_path: Path | None = None
    version: str | None = None
    skip_reason: str | None = None

    def supports_screenshot(self, platform_name: str | None = None) -> bool:
        """Return True if the terminal has a verified offscreen/headless screenshot CLI."""
        _ = platform_name
        return self.terminal_id == "witty"

    def build_config(
        self,
        work_dir: Path,
        cols: int = 120,
        rows: int = 40,
        *,
        scrollback_lines: int = 100_000,
    ) -> Path:
        if self.terminal_id in ("witty", "ghostty"):
            cfg = work_dir / f"{self.terminal_id}-{scrollback_lines}.conf"
            cfg.write_text(
                "\n".join(
                    [
                        f"window-width = {cols}",
                        f"window-height = {rows}",
                        "confirm-close-surface = false",
                        "quit-after-last-window-closed = true",
                        "shell-integration = none",
                        "cursor-style-blink = false",
                        f"scrollback-limit = {max(1000, scrollback_lines)}",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "kitty":
            cfg = work_dir / f"kitty-{scrollback_lines}.conf"
            cfg.write_text(
                "\n".join(
                    [
                        "remember_window_size no",
                        f"initial_window_width {cols}c",
                        f"initial_window_height {rows}c",
                        "confirm_os_window_close 0",
                        f"scrollback_lines {max(1000, scrollback_lines)}",
                        "shell_integration disabled",
                        "cursor_blink_interval 0",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "alacritty":
            cfg = work_dir / f"alacritty-{scrollback_lines}.toml"
            cfg.write_text(
                "\n".join(
                    [
                        "[window.dimensions]",
                        f"columns = {cols}",
                        f"lines = {rows}",
                        "",
                        "[scrolling]",
                        f"history = {min(100_000, max(1000, scrollback_lines))}",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "wezterm":
            cfg = work_dir / f"wezterm-{scrollback_lines}.lua"
            cfg.write_text(
                "\n".join(
                    [
                        "local wezterm = require 'wezterm'",
                        "local config = wezterm.config_builder and wezterm.config_builder() or {}",
                        f"config.initial_cols = {cols}",
                        f"config.initial_rows = {rows}",
                        f"config.scrollback_lines = {max(1000, scrollback_lines)}",
                        "config.window_close_confirmation = 'NeverPrompt'",
                        "config.enable_tab_bar = false",
                        "config.default_cursor_style = 'SteadyBlock'",
                        "config.check_for_updates = false",
                        "config.automatically_reload_config = false",
                        "return config",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "foot":
            cfg = work_dir / f"foot-{scrollback_lines}.ini"
            cfg.write_text(
                "\n".join(
                    [
                        "[main]",
                        f"initial-window-size-chars={cols}x{rows}",
                        "",
                        "[scrollback]",
                        f"lines={max(1000, scrollback_lines)}",
                        "",
                        "[cursor]",
                        "blink=no",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        raise ValueError(f"unsupported terminal_id {self.terminal_id}")

    def build_launch_cmd(
        self,
        child_cmd: list[str],
        config_path: Path,
        *,
        platform_name: str | None = None,
    ) -> list[str]:
        if self.binary_path is None:
            raise RuntimeError(f"{self.terminal_id} binary missing")
        plat = (platform_name or sys.platform).lower()
        exe = str(self.binary_path)
        if self.terminal_id == "witty":
            return [
                exe,
                "--config-default-files=false",
                f"--config-file={config_path}",
                "-e",
                *child_cmd,
            ]
        if self.terminal_id == "ghostty":
            cmd = [
                exe,
                "--config-default-files=false",
                f"--config-file={config_path}",
            ]
            if plat.startswith("linux"):
                cmd.append("--gtk-single-instance=false")
            cmd.extend(["-e", *child_cmd])
            return cmd
        if self.terminal_id == "kitty":
            return [exe, "--config", str(config_path), *child_cmd]
        if self.terminal_id == "alacritty":
            return [exe, "--config-file", str(config_path), "-e", *child_cmd]
        if self.terminal_id == "wezterm":
            return [
                exe,
                "--config-file",
                str(config_path),
                "start",
                "--always-new-process",
                "--",
                *child_cmd,
            ]
        if self.terminal_id == "foot":
            return [exe, f"--config={config_path}", *child_cmd]
        raise ValueError(f"unsupported terminal_id {self.terminal_id}")

    def build_screenshot_cmd(
        self,
        png_path: Path,
        child_cmd: list[str],
        config_path: Path,
        *,
        platform_name: str | None = None,
    ) -> list[str]:
        if not self.supports_screenshot(platform_name):
            raise RuntimeError(f"{self.terminal_id} does not support --screenshot")
        if self.binary_path is None:
            raise RuntimeError(f"{self.terminal_id} binary missing")
        return [
            str(self.binary_path),
            "--config-default-files=false",
            f"--config-file={config_path}",
            f"--screenshot={png_path}",
            "-e",
            *child_cmd,
        ]


def _macos_app_candidates(app_name: str, exe_name: str) -> list[Path]:
    return [
        Path(f"/Applications/{app_name}.app/Contents/MacOS/{exe_name}"),
        Path.home() / "Applications" / f"{app_name}.app" / "Contents" / "MacOS" / exe_name,
    ]


def _windows_app_candidates(terminal_id: str) -> list[Path]:
    cands: list[Path] = []
    prog = os.environ.get("ProgramFiles", r"C:\Program Files")
    local = os.environ.get("LOCALAPPDATA", "")
    mapping = {
        "witty": [Path(prog) / "Witty" / "bin" / "witty.exe"],
        "alacritty": [Path(prog) / "Alacritty" / "alacritty.exe"],
        "wezterm": [
            Path(prog) / "WezTerm" / "wezterm.exe",
            Path(prog) / "WezTerm" / "wezterm-gui.exe",
        ],
        "kitty": [],
        "ghostty": [],
        "foot": [],
    }
    cands.extend(mapping.get(terminal_id, []))
    if local:
        cands.append(Path(local) / terminal_id.capitalize() / f"{terminal_id}.exe")
        cands.append(Path(local) / "Programs" / terminal_id.capitalize() / f"{terminal_id}.exe")
    return cands


_SHARED_SYSTEM_PREFIXES = frozenset(
    {
        Path("/"),
        Path("/usr"),
        Path("/usr/local"),
        Path("/opt"),
        Path("/opt/homebrew"),
        Path("/home/linuxbrew/.linuxbrew"),
    }
)


def _infer_bundle_or_prefix(binary_path: Path, explicit_prefix: Path | None) -> Path | None:
    if explicit_prefix is not None and explicit_prefix.exists():
        return explicit_prefix.resolve()
    resolved = binary_path.resolve()
    parts = resolved.parts
    for idx, part in enumerate(parts):
        if part.endswith(".app"):
            return Path(*parts[: idx + 1])
    if resolved.parent.name == "bin":
        candidate = resolved.parent.parent
        home_dir = Path.home().resolve()
        if candidate not in _SHARED_SYSTEM_PREFIXES and candidate != home_dir:
            return candidate
    return None


def _dpkg_query_package(binary_path: Path) -> str | None:
    if not shutil.which("dpkg-query") and not shutil.which("dpkg"):
        return None
    tool = shutil.which("dpkg-query") or "dpkg"
    try:
        res = subprocess.run(
            [tool, "-S", str(binary_path)],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode != 0:
            return None
        first = res.stdout.strip().splitlines()[0]
        if ":" in first:
            return first.split(":", 1)[0].split(",", 1)[0].strip()
    except (OSError, subprocess.TimeoutExpired, IndexError):
        return None
    return None


def _dpkg_list_files(package_name: str) -> list[Path]:
    tool = shutil.which("dpkg-query") or shutil.which("dpkg")
    if not tool:
        return []
    try:
        res = subprocess.run(
            [tool, "-L", package_name],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode != 0:
            return []
        paths: list[Path] = []
        for line in res.stdout.splitlines():
            p = Path(line.strip())
            if p.is_file() and not p.is_symlink():
                paths.append(p)
        return paths
    except (OSError, subprocess.TimeoutExpired):
        return []


def measure_linux_system_package(
    binary_path: Path,
    terminal_id: str,
    *,
    raw_binary_path: Path | None = None,
    dpkg_query_fn: Any = None,
    dpkg_list_fn: Any = None,
) -> dict[str, Any] | None:
    """Measure only the terminal's own files in a shared Linux system prefix."""
    q_fn = dpkg_query_fn or _dpkg_query_package
    l_fn = dpkg_list_fn or _dpkg_list_files

    pkg_name = q_fn(binary_path)
    if pkg_name is None and raw_binary_path is not None and raw_binary_path != binary_path:
        pkg_name = q_fn(raw_binary_path)

    candidate_paths: list[Path] = [binary_path]
    source = "binary_and_subdirs"
    if pkg_name:
        pkg_files = l_fn(pkg_name)
        if pkg_files:
            candidate_paths.extend(pkg_files)
            source = f"dpkg:{pkg_name}"

    prefixes: list[Path] = []
    for candidate_bin in (binary_path, raw_binary_path):
        if candidate_bin is not None and candidate_bin.parent.name == "bin":
            prefixes.append(candidate_bin.parent.parent)
    for sys_prefix in prefixes:
        for sub in ("lib", "share"):
            d = sys_prefix / sub / terminal_id
            if d.is_dir():
                candidate_paths.append(d)

    if len(candidate_paths) <= 1 and source == "binary_and_subdirs":
        return None

    measured = bench.measure_package_files(candidate_paths)
    return {
        "source": source,
        "package": pkg_name,
        "size_bytes": measured["size_bytes"],
        "size_mib": measured["size_mib"],
        "file_count": measured["file_count"],
    }


def _read_version(binary_path: Path, terminal_id: str) -> str | None:
    _ = terminal_id
    try:
        res = subprocess.run(
            [str(binary_path), "--version"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        out = (res.stdout or res.stderr or "").strip()
        if out:
            return out.splitlines()[0].strip()
    except (OSError, subprocess.TimeoutExpired):
        return None
    return None


def _resolve_macos_wrapper(
    binary_path: Path,
    app_candidates: list[Path] | None = None,
) -> Path:
    """Follow small shell wrappers (e.g. Homebrew bin/kitty) to the real .app Mach-O binary."""
    try:
        if binary_path.stat().st_size >= 4096:
            return binary_path
        head = binary_path.read_bytes()[:512]
        if not head.startswith(b"#!"):
            return binary_path
        text = head.decode("utf-8", errors="replace")
        for token in text.replace('"', " ").replace("'", " ").split():
            if ".app/Contents/MacOS/" in token:
                target = Path(token).resolve()
                if target.is_file() and os.access(target, os.X_OK):
                    return target
    except OSError:
        return binary_path

    for cand in app_candidates or []:
        if cand.is_file() and os.access(cand, os.X_OK):
            return cand.resolve()
    return binary_path


def discover_terminal(
    terminal_id: str,
    *,
    explicit_bin: Path | None = None,
    explicit_prefix: Path | None = None,
    tarball_path: Path | None = None,
    which_fn: Any = None,
    platform_name: str | None = None,
    macos_app_candidates_fn: Any = None,
    windows_app_candidates_fn: Any = None,
) -> TerminalAdapter:
    """Discover a terminal executable and bundle/prefix across Linux, macOS, and Windows."""
    plat = (platform_name or sys.platform).lower()
    if plat == "win32":
        plat = "windows"
    resolver = which_fn or shutil.which
    display_names = {
        "witty": "Witty",
        "ghostty": "Ghostty",
        "kitty": "Kitty",
        "alacritty": "Alacritty",
        "wezterm": "WezTerm",
        "foot": "Foot",
    }
    app_names = {
        "witty": ("Witty", "witty"),
        "ghostty": ("Ghostty", "ghostty"),
        "kitty": ("kitty", "kitty"),
        "alacritty": ("Alacritty", "alacritty"),
        "wezterm": ("WezTerm", "wezterm"),
        "foot": ("foot", "foot"),
    }
    display_name = display_names[terminal_id]
    app_name, exe_name = app_names[terminal_id]
    app_cands = (
        (macos_app_candidates_fn or _macos_app_candidates)(app_name, exe_name)
        if plat == "darwin"
        else []
    )
    win_cands = (
        (windows_app_candidates_fn or _windows_app_candidates)(terminal_id)
        if plat == "windows"
        else []
    )

    resolved: Path | None = None
    raw_path: Path | None = None
    if explicit_bin is not None:
        if explicit_bin.is_file() and os.access(explicit_bin, os.X_OK):
            raw_path = explicit_bin
            resolved = explicit_bin.resolve()
        else:
            return TerminalAdapter(
                terminal_id=terminal_id,
                display_name=display_name,
                binary_path=None,
                tarball_path=tarball_path,
                skip_reason=f"explicit binary not executable: {explicit_bin}",
            )
    else:
        env_var = f"{terminal_id.upper()}_BIN"
        env_val = os.environ.get(env_var, "").strip()
        if env_val and Path(env_val).is_file() and os.access(env_val, os.X_OK):
            raw_path = Path(env_val)
            resolved = raw_path.resolve()
        if resolved is None and plat == "darwin":
            for cand in app_cands:
                if cand.is_file() and os.access(cand, os.X_OK):
                    raw_path = cand
                    resolved = cand.resolve()
                    break
        if resolved is None and plat == "windows":
            for cand in win_cands:
                if cand.is_file():
                    raw_path = cand
                    resolved = cand.resolve()
                    break
        if resolved is None:
            found = resolver(f"{terminal_id}.exe" if plat == "windows" else terminal_id) or resolver(
                terminal_id
            )
            if found:
                raw_path = Path(found)
                resolved = raw_path.resolve()

    if resolved is None:
        if terminal_id == "foot" and plat != "linux":
            reason = "foot is a Linux Wayland-only terminal emulator"
        else:
            reason = f"{terminal_id} executable not found on PATH or standard install paths"
        return TerminalAdapter(
            terminal_id=terminal_id,
            display_name=display_name,
            binary_path=None,
            tarball_path=tarball_path,
            skip_reason=reason,
        )

    if plat == "darwin":
        resolved = _resolve_macos_wrapper(resolved, app_cands)

    bundle_or_prefix = _infer_bundle_or_prefix(resolved, explicit_prefix)
    version = _read_version(resolved, terminal_id)
    return TerminalAdapter(
        terminal_id=terminal_id,
        display_name=display_name,
        binary_path=resolved,
        raw_binary_path=raw_path,
        bundle_or_prefix_path=bundle_or_prefix,
        tarball_path=tarball_path.resolve() if tarball_path and tarball_path.exists() else None,
        version=version,
        skip_reason=None,
    )


def _prepare_clock_helper(work_dir: Path) -> list[str]:
    """Compile a tiny monotonic sentinel writer if a C compiler exists, else Python."""
    is_win = sys.platform.startswith("win")
    c_file = work_dir / "clock_ns.c"
    bin_file = work_dir / ("clock_ns.exe" if is_win else "clock_ns")
    if bin_file.is_file():
        return [str(bin_file)]
    c_file.write_text(_CLOCK_HELPER_C if is_win else _CLOCK_HELPER_POSIX_C, encoding="utf-8")
    cc = shutil.which("cc") or shutil.which("clang") or shutil.which("gcc")
    if cc:
        res = subprocess.run(
            [cc, "-O2", str(c_file), "-o", str(bin_file)],
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        if res.returncode == 0 and bin_file.is_file():
            return [str(bin_file)]
    return [
        sys.executable,
        "-c",
        (
            "import sys,time; "
            "ns = time.clock_gettime_ns(time.CLOCK_MONOTONIC) "
            "if hasattr(time,'clock_gettime_ns') else time.monotonic_ns(); "
            "open(sys.argv[1],'w').write(str(ns)+'\\n')"
        ),
    ]


def measure_terminal_size(adapter: TerminalAdapter) -> dict[str, Any]:
    """Measure binary, bundle/prefix (or Linux package footprint), and tarball/archive sizes."""
    assert adapter.binary_path is not None
    bin_art = bench.measure_artifact(adapter.binary_path)
    prefix_art = (
        bench.measure_artifact(adapter.bundle_or_prefix_path)
        if adapter.bundle_or_prefix_path is not None
        else None
    )
    pkg_art = (
        measure_linux_system_package(
            adapter.binary_path,
            adapter.terminal_id,
            raw_binary_path=adapter.raw_binary_path,
        )
        if prefix_art is None and sys.platform.startswith("linux")
        else None
    )
    tar_art = (
        bench.measure_artifact(adapter.tarball_path)
        if adapter.tarball_path is not None
        else None
    )

    bundle_bytes = (
        prefix_art["size_bytes"]
        if prefix_art
        else (pkg_art["size_bytes"] if pkg_art else None)
    )
    bundle_mib = (
        prefix_art["size_mib"]
        if prefix_art
        else (pkg_art["size_mib"] if pkg_art else None)
    )
    bundle_source = (
        "bundle_or_prefix"
        if prefix_art
        else (pkg_art["source"] if pkg_art else None)
    )

    return {
        "binary_bytes": bin_art["size_bytes"],
        "binary_mib": bin_art["size_mib"],
        "binary_sha256": bin_art["sha256"],
        "bundle_or_prefix_path": (
            str(adapter.bundle_or_prefix_path) if adapter.bundle_or_prefix_path else None
        ),
        "bundle_or_prefix_source": bundle_source,
        "bundle_or_prefix_bytes": bundle_bytes,
        "bundle_or_prefix_mib": bundle_mib,
        "tarball_path": str(adapter.tarball_path) if adapter.tarball_path else None,
        "tarball_bytes": tar_art["size_bytes"] if tar_art else None,
        "tarball_mib": tar_art["size_mib"] if tar_art else None,
    }


def _run_startup_once(
    adapter: TerminalAdapter,
    config_path: Path,
    clock_cmd: list[str],
    sentinel: Path,
    target_paths: list[Path],
    *,
    drop_cache: bool,
    timeout_sec: float = 30.0,
) -> tuple[float | None, float, dict[str, Any] | None]:
    assert adapter.binary_path is not None
    if sentinel.exists():
        sentinel.unlink()
    cache_eviction: dict[str, Any] | None = None
    if drop_cache and target_paths:
        cache_eviction = bench.drop_file_page_cache(target_paths)

    child_cmd = [*clock_cmd, str(sentinel)]
    cmd = adapter.build_launch_cmd(child_cmd, config_path)
    t0_ns = monotonic_now_ns()
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        _, stderr_bytes = proc.communicate(timeout=timeout_sec)
        rc = proc.returncode
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        raise TimeoutError(f"{adapter.terminal_id} startup timed out after {timeout_sec}s")
    t_exit_ns = monotonic_now_ns()
    if rc != 0:
        err_msg = (stderr_bytes or b"").decode("utf-8", errors="replace").strip()[:240]
        raise RuntimeError(f"{adapter.terminal_id} exited {rc}: {err_msg}")
    lifecycle_ms = (t_exit_ns - t0_ns) / 1e6
    ready_ms: float | None = None
    if sentinel.is_file():
        txt = sentinel.read_text(encoding="utf-8").strip()
        if txt.isdigit():
            t_ready_ns = int(txt)
            if t_ready_ns >= t0_ns:
                ready_ms = (t_ready_ns - t0_ns) / 1e6
    return ready_ms, lifecycle_ms, cache_eviction


def measure_terminal_startup(
    adapter: TerminalAdapter,
    config_path: Path,
    work_dir: Path,
    *,
    cold_runs: int = 1,
    warmup_runs: int = 1,
    warm_runs: int = 10,
    timeout_sec: float = 30.0,
) -> dict[str, Any]:
    """Measure cold and warm startup latency via child ready-sentinel timestamping."""
    assert adapter.binary_path is not None
    clock_cmd = _prepare_clock_helper(work_dir)
    target_paths = bench.resolve_binary_and_libs(adapter.binary_path)
    cache_eviction: dict[str, Any] | None = None

    cold_ready_ms: list[float] = []
    cold_lifecycle_ms: list[float] = []
    for i in range(max(0, cold_runs)):
        r_ms, l_ms, cev = _run_startup_once(
            adapter,
            config_path,
            clock_cmd,
            work_dir / f"sentinel-{adapter.terminal_id}-cold-{i}.txt",
            target_paths,
            drop_cache=True,
            timeout_sec=timeout_sec,
        )
        if cev is not None:
            cache_eviction = cev
        cold_ready_ms.append(r_ms if r_ms is not None else l_ms)
        cold_lifecycle_ms.append(l_ms)

    for i in range(max(0, warmup_runs)):
        _run_startup_once(
            adapter,
            config_path,
            clock_cmd,
            work_dir / f"sentinel-{adapter.terminal_id}-warmup-{i}.txt",
            target_paths,
            drop_cache=False,
            timeout_sec=timeout_sec,
        )

    warm_ready_ms: list[float] = []
    warm_lifecycle_ms: list[float] = []
    for i in range(max(0, warm_runs)):
        r_ms, l_ms, _ = _run_startup_once(
            adapter,
            config_path,
            clock_cmd,
            work_dir / f"sentinel-{adapter.terminal_id}-warm-{i}.txt",
            target_paths,
            drop_cache=False,
            timeout_sec=timeout_sec,
        )
        warm_ready_ms.append(r_ms if r_ms is not None else l_ms)
        warm_lifecycle_ms.append(l_ms)

    return {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "method": "child_ready_sentinel_clock_monotonic",
        "cache_eviction": cache_eviction,
        "startup_cold": bench.summarize_ms(cold_ready_ms),
        "startup_warm": bench.summarize_ms(warm_ready_ms),
        "startup_cold_lifecycle": bench.summarize_ms(cold_lifecycle_ms),
        "startup_warm_lifecycle": bench.summarize_ms(warm_lifecycle_ms),
    }


def _classify_startup_exception(exc: Exception, plat_key: str) -> tuple[str, str, str]:
    err_text = str(exc)
    is_headless_nsgl = plat_key == "macos" and (
        "NSGL: Failed to find a suitable pixel format" in err_text
        or "timed out" in err_text
        or "WindowServer" in err_text
    )
    if is_headless_nsgl:
        return (
            "blocked",
            bench.Classification.BLOCKED.value,
            f"headless macOS WindowServer/NSGL unavailable: {err_text}",
        )
    return ("failed", bench.Classification.FAIL.value, err_text)


def measure_interleaved_startup(
    adapters: dict[str, TerminalAdapter],
    configs: dict[str, Path],
    work_dir: Path,
    *,
    plat_key: str,
    cold_runs: int = 1,
    warmup_runs: int = 1,
    warm_runs: int = 10,
    order_seed: int = DEFAULT_ORDER_SEED,
    timeout_sec: float = 30.0,
) -> tuple[dict[str, dict[str, Any]], list[dict[str, Any]]]:
    """Run cold and warm startup trials interleaved in counterbalanced trial blocks."""
    clock_cmd = _prepare_clock_helper(work_dir)
    active_ids = [tid for tid, ad in adapters.items() if ad.binary_path is not None]
    target_paths_map = {
        tid: bench.resolve_binary_and_libs(adapters[tid].binary_path)  # type: ignore[arg-type]
        for tid in active_ids
    }

    cold_ready: dict[str, list[float]] = {tid: [] for tid in active_ids}
    cold_life: dict[str, list[float]] = {tid: [] for tid in active_ids}
    warm_ready: dict[str, list[float]] = {tid: [] for tid in active_ids}
    warm_life: dict[str, list[float]] = {tid: [] for tid in active_ids}
    cache_eviction: dict[str, dict[str, Any] | None] = {tid: None for tid in active_ids}
    failures: dict[str, tuple[str, str, str]] = {}
    schedule_records: list[dict[str, Any]] = []

    # Cold blocks in counterbalanced order
    cold_sched = generate_counterbalanced_schedule(
        active_ids, max(0, cold_runs), seed=order_seed ^ 0x101, phase="startup_cold"
    )
    schedule_records.extend(cold_sched)
    for blk in cold_sched:
        for tid in blk["order"]:
            if tid in failures:
                continue
            try:
                r_ms, l_ms, cev = _run_startup_once(
                    adapters[tid],
                    configs[tid],
                    clock_cmd,
                    work_dir / f"sentinel-{tid}-cold-{blk['block']}.txt",
                    target_paths_map[tid],
                    drop_cache=True,
                    timeout_sec=timeout_sec,
                )
                if cev is not None:
                    cache_eviction[tid] = cev
                cold_ready[tid].append(r_ms if r_ms is not None else l_ms)
                cold_life[tid].append(l_ms)
            except (RuntimeError, TimeoutError, OSError) as exc:
                failures[tid] = _classify_startup_exception(exc, plat_key)

    # Warmup blocks
    warmup_sched = generate_counterbalanced_schedule(
        active_ids, max(0, warmup_runs), seed=order_seed ^ 0x202, phase="startup_warmup"
    )
    for blk in warmup_sched:
        for tid in blk["order"]:
            if tid in failures:
                continue
            try:
                _run_startup_once(
                    adapters[tid],
                    configs[tid],
                    clock_cmd,
                    work_dir / f"sentinel-{tid}-warmup-{blk['block']}.txt",
                    target_paths_map[tid],
                    drop_cache=False,
                    timeout_sec=timeout_sec,
                )
            except (RuntimeError, TimeoutError, OSError) as exc:
                failures[tid] = _classify_startup_exception(exc, plat_key)

    # Warm blocks in counterbalanced order
    warm_sched = generate_counterbalanced_schedule(
        active_ids, max(0, warm_runs), seed=order_seed ^ 0x303, phase="startup_warm"
    )
    schedule_records.extend(warm_sched)
    for blk in warm_sched:
        for tid in blk["order"]:
            if tid in failures:
                continue
            try:
                r_ms, l_ms, _ = _run_startup_once(
                    adapters[tid],
                    configs[tid],
                    clock_cmd,
                    work_dir / f"sentinel-{tid}-warm-{blk['block']}.txt",
                    target_paths_map[tid],
                    drop_cache=False,
                    timeout_sec=timeout_sec,
                )
                warm_ready[tid].append(r_ms if r_ms is not None else l_ms)
                warm_life[tid].append(l_ms)
            except (RuntimeError, TimeoutError, OSError) as exc:
                failures[tid] = _classify_startup_exception(exc, plat_key)

    results: dict[str, dict[str, Any]] = {}
    for tid in active_ids:
        if tid in failures:
            st, cls_val, reason = failures[tid]
            results[tid] = {
                "status": st,
                "classification": cls_val,
                "skip_reason": reason,
                "startup_cold": bench.summarize_ms([]),
                "startup_warm": bench.summarize_ms([]),
                "startup_cold_lifecycle": bench.summarize_ms([]),
                "startup_warm_lifecycle": bench.summarize_ms([]),
                "cache_eviction": cache_eviction[tid],
            }
        else:
            results[tid] = {
                "status": "ok",
                "classification": bench.Classification.PASS.value,
                "method": "interleaved_counterbalanced_ready_sentinel",
                "cache_eviction": cache_eviction[tid],
                "startup_cold": bench.summarize_ms(cold_ready[tid]),
                "startup_warm": bench.summarize_ms(warm_ready[tid]),
                "startup_cold_lifecycle": bench.summarize_ms(cold_life[tid]),
                "startup_warm_lifecycle": bench.summarize_ms(warm_life[tid]),
            }
    return results, schedule_records


def measure_terminal_vt_throughput(
    adapter: TerminalAdapter,
    config_path: Path,
    payloads: dict[str, dict[str, Any]],
    work_dir: Path,
    *,
    runs: int = 5,
    warmup: int = 1,
    timeout_sec: float = 300.0,
) -> dict[str, Any]:
    """Measure live-PTY VT throughput with DSR (\\033[5n -> \\033[0n) synchronization."""
    driver = work_dir / "pty_vt_driver.py"
    driver.write_text(_PTY_VT_DRIVER_SCRIPT, encoding="utf-8")
    manifest = work_dir / "payloads_manifest.json"
    manifest.write_text(json.dumps(payloads), encoding="utf-8")
    out_file = work_dir / f"vt_{adapter.terminal_id}.json"
    if out_file.exists():
        out_file.unlink()

    child_cmd = [
        sys.executable,
        str(driver),
        str(manifest),
        str(out_file),
        str(runs),
        str(warmup),
    ]
    cmd = adapter.build_launch_cmd(child_cmd, config_path)
    try:
        res = subprocess.run(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout_sec,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return {
            "status": "failed",
            "classification": bench.Classification.FAIL.value,
            "skip_reason": f"vt_throughput timed out after {timeout_sec}s",
            "workloads": {},
        }
    if res.returncode != 0 or not out_file.is_file():
        err_msg = (res.stderr or "").strip()[:240]
        return {
            "status": "failed",
            "classification": bench.Classification.FAIL.value,
            "skip_reason": f"vt_throughput driver exited {res.returncode}: {err_msg}",
            "workloads": {},
        }

    raw = json.loads(out_file.read_text(encoding="utf-8"))
    samples_by_name = raw.get("samples_ms", {})
    workloads: dict[str, Any] = {}
    for name, meta in payloads.items():
        vals_ms = [float(x) for x in samples_by_name.get(name, [])]
        summary = bench.summarize_ms(vals_ms)
        mib_per_sec: float | None = None
        if summary["median_ms"] and summary["median_ms"] > 0:
            mib_per_sec = round(
                (meta["bytes"] / (1024 * 1024)) / (summary["median_ms"] / 1000.0), 3
            )
        cls = (
            bench.Classification.PASS.value
            if summary["n"] > 0
            else bench.Classification.INVALID_MEASUREMENT.value
        )
        workloads[name] = {
            "classification": cls,
            "bytes": meta["bytes"],
            "mib": meta["mib"],
            "sha256": meta["sha256"],
            "median_mib_per_sec": mib_per_sec,
            **summary,
        }

    return {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "method": "live_pty_dsr_5n_sync",
        "workloads": workloads,
    }


def measure_terminal_memory(
    adapter: TerminalAdapter,
    config_path: Path,
    scrollback_path: Path,
    work_dir: Path,
    *,
    idle_settle_ms: int = 1200,
    timeout_sec: float = 120.0,
) -> dict[str, Any]:
    """Measure idle and post-scrollback process-tree memory footprint."""
    mem_dir = work_dir / f"mem_{adapter.terminal_id}_{scrollback_path.stem}"
    mem_dir.mkdir(parents=True, exist_ok=True)
    driver = work_dir / "pty_memory_driver.py"
    driver.write_text(_PTY_MEMORY_DRIVER_SCRIPT, encoding="utf-8")

    idle_ready = mem_dir / "idle.ready"
    go_scroll = mem_dir / "go.scroll"
    scroll_ready = mem_dir / "scroll.ready"
    done_flag = mem_dir / "done.flag"
    for f in (idle_ready, go_scroll, scroll_ready, done_flag):
        if f.exists():
            f.unlink()

    child_cmd = [
        sys.executable,
        str(driver),
        str(mem_dir),
        str(scrollback_path),
        str(idle_settle_ms),
    ]
    cmd = adapter.build_launch_cmd(child_cmd, config_path)
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    drain_ms: float | None = None
    try:
        deadline = time.monotonic() + timeout_sec
        while not idle_ready.exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not idle_ready.exists():
            return {
                "status": "failed",
                "classification": bench.Classification.FAIL.value,
                "skip_reason": f"{adapter.terminal_id} did not reach idle_ready (rc={proc.poll()})",
                "idle": None,
                "post_100k_scrollback": None,
            }
        idle_snap = bench.sample_process_tree(proc.pid)
        go_scroll.write_text("go\n", encoding="utf-8")

        deadline_scroll = time.monotonic() + max(timeout_sec, 180.0)
        while not scroll_ready.exists() and proc.poll() is None and time.monotonic() < deadline_scroll:
            time.sleep(0.05)
        if not scroll_ready.exists():
            return {
                "status": "failed",
                "classification": bench.Classification.FAIL.value,
                "skip_reason": f"{adapter.terminal_id} did not finish scrollback (rc={proc.poll()})",
                "idle": idle_snap,
                "post_100k_scrollback": None,
            }
        try:
            drain_ms = float(scroll_ready.read_text(encoding="utf-8").strip())
        except ValueError:
            drain_ms = None
        scroll_snap = bench.sample_process_tree(proc.pid)
        done_flag.write_text("done\n", encoding="utf-8")
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=5)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)

    delta_rss_kb: int | None = None
    delta_pss_kb: int | None = None
    if (
        idle_snap.get("total_rss_kb") is not None
        and scroll_snap.get("total_rss_kb") is not None
    ):
        delta_rss_kb = int(scroll_snap["total_rss_kb"]) - int(idle_snap["total_rss_kb"])
    if (
        idle_snap.get("total_pss_kb") is not None
        and scroll_snap.get("total_pss_kb") is not None
    ):
        delta_pss_kb = int(scroll_snap["total_pss_kb"]) - int(idle_snap["total_pss_kb"])

    return {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "drain_ms": round(drain_ms, 3) if drain_ms is not None else None,
        "idle": idle_snap,
        "post_100k_scrollback": scroll_snap,
        "scrollback_delta_rss_kb": delta_rss_kb,
        "scrollback_delta_pss_kb": delta_pss_kb,
    }


def measure_terminal_idle_power(
    adapter: TerminalAdapter,
    config_path: Path,
    work_dir: Path,
    *,
    idle_settle_ms: int = 800,
    window_sec: float = 3.0,
    timeout_sec: float = 60.0,
) -> dict[str, Any]:
    """Measure steady-state idle CPU % and context-switch wakeups/sec over a quiet window."""
    idle_dir = work_dir / f"idle_power_{adapter.terminal_id}"
    idle_dir.mkdir(parents=True, exist_ok=True)
    driver = work_dir / "pty_idle_driver.py"
    driver.write_text(_PTY_IDLE_DRIVER_SCRIPT, encoding="utf-8")

    ready_flag = idle_dir / "idle_power.ready"
    done_flag = idle_dir / "idle_power.done"
    for f in (ready_flag, done_flag):
        if f.exists():
            f.unlink()

    child_cmd = [sys.executable, str(driver), str(idle_dir), str(idle_settle_ms)]
    cmd = adapter.build_launch_cmd(child_cmd, config_path)
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        deadline = time.monotonic() + timeout_sec
        while not ready_flag.exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not ready_flag.exists():
            return {
                "status": "failed",
                "classification": bench.Classification.FAIL.value,
                "skip_reason": f"{adapter.terminal_id} did not reach idle_power ready (rc={proc.poll()})",
            }
        activity = bench.measure_idle_activity(proc.pid, window_sec=window_sec)
        done_flag.write_text("done\n", encoding="utf-8")
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.terminate()
            proc.wait(timeout=5)
        return activity
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)


def check_scrollback_tier_safety(
    lines: int,
    env_info: dict[str, Any],
    *,
    work_dir: Path | None = None,
) -> tuple[bool, str | None]:
    """Guard against OOM/disk exhaustion on deep scrollback tiers (1M-10M lines)."""
    ram_avail = env_info.get("ram_available_bytes") or env_info.get("ram_total_bytes")
    cg_max = (env_info.get("cgroup") or {}).get("memory_max_bytes")
    effective_mem: int | None = None
    if isinstance(ram_avail, int) and isinstance(cg_max, int):
        effective_mem = min(ram_avail, cg_max)
    elif isinstance(cg_max, int):
        effective_mem = cg_max
    elif isinstance(ram_avail, int):
        effective_mem = ram_avail

    # Conservative estimated memory budget: ~350 bytes/line (raw file + terminal cell/row pages)
    required_mem_bytes = max(64 * 1024 * 1024, lines * 400)
    if effective_mem is not None and effective_mem < required_mem_bytes:
        eff_mib = round(effective_mem / (1024 * 1024), 1)
        req_mib = round(required_mem_bytes / (1024 * 1024), 1)
        return (
            False,
            f"insufficient effective memory ({eff_mib} MiB < required {req_mib} MiB for {lines} lines)",
        )

    if work_dir is not None:
        try:
            free_disk = shutil.disk_usage(work_dir).free
            if free_disk < lines * 160:
                return (
                    False,
                    f"insufficient free disk ({free_disk} bytes) for {lines}-line scrollback file",
                )
        except OSError:
            pass
    return True, None


def measure_terminal_scrollback_scaling(
    adapter: TerminalAdapter,
    work_dir: Path,
    env_info: dict[str, Any],
    *,
    tiers: tuple[int, ...] = DEFAULT_SCROLLBACK_TIERS,
    cols: int = 120,
    rows: int = 40,
    seed: int = vte_bench.DEFAULT_SEED,
    idle_settle_ms: int = 800,
) -> dict[str, Any]:
    """Measure RSS/PSS and drain latency across 1k to 10M scrollback line tiers."""
    tier_results: dict[str, Any] = {}
    for lines in tiers:
        tier_key = str(lines)
        safe, reason = check_scrollback_tier_safety(lines, env_info, work_dir=work_dir)
        if not safe:
            tier_results[tier_key] = {
                "lines": lines,
                "status": "blocked",
                "classification": bench.Classification.BLOCKED.value,
                "skip_reason": reason,
            }
            continue
        if adapter.terminal_id == "alacritty" and lines > 100_000:
            tier_results[tier_key] = {
                "lines": lines,
                "status": "unsupported",
                "classification": bench.Classification.UNSUPPORTED.value,
                "skip_reason": "alacritty [scrolling] history is capped at 100000 lines",
            }
            continue

        cfg = adapter.build_config(work_dir, cols=cols, rows=rows, scrollback_lines=lines)
        scroll_file = work_dir / f"scrollback_{lines}.bin"
        if not scroll_file.exists():
            vte_bench.write_scrollback_lines(scroll_file, lines=lines, seed=seed)

        mem = measure_terminal_memory(
            adapter,
            cfg,
            scroll_file,
            work_dir,
            idle_settle_ms=idle_settle_ms,
            timeout_sec=180.0 if lines >= 1_000_000 else 120.0,
        )
        if mem.get("status") != "ok":
            tier_results[tier_key] = {
                "lines": lines,
                "status": mem.get("status", "failed"),
                "classification": mem.get("classification", bench.Classification.FAIL.value),
                "skip_reason": mem.get("skip_reason"),
            }
            continue

        post = mem["post_100k_scrollback"] or {}
        delta_rss_kb = mem.get("scrollback_delta_rss_kb")
        delta_pss_kb = mem.get("scrollback_delta_pss_kb")
        bpl_rss = (
            round((delta_rss_kb * 1024.0) / lines, 2)
            if isinstance(delta_rss_kb, int) and lines > 0
            else None
        )
        bpl_pss = (
            round((delta_pss_kb * 1024.0) / lines, 2)
            if isinstance(delta_pss_kb, int) and lines > 0
            else None
        )
        tier_results[tier_key] = {
            "lines": lines,
            "status": "ok",
            "classification": bench.Classification.PASS.value,
            "drain_ms": mem.get("drain_ms"),
            "idle": mem.get("idle"),
            "post_scrollback": post,
            "rss_mib": post.get("total_rss_mib"),
            "pss_mib": post.get("total_pss_mib"),
            "delta_rss_kb": delta_rss_kb,
            "delta_pss_kb": delta_pss_kb,
            "bytes_per_line_rss": bpl_rss,
            "bytes_per_line_pss": bpl_pss,
        }
    return tier_results


def measure_terminal_first_frame(
    adapter: TerminalAdapter,
    config_path: Path,
    work_dir: Path,
    *,
    runs: int = 3,
    warmup: int = 1,
    timeout_sec: float = 30.0,
    platform_name: str | None = None,
) -> dict[str, Any]:
    """Measure first-usable-frame latency via --screenshot offscreen/PNG capture where supported."""
    if not adapter.supports_screenshot(platform_name):
        return {
            "status": "unsupported",
            "classification": bench.Classification.UNSUPPORTED.value,
            "skip_reason": f"{adapter.terminal_id} has no CLI --screenshot first-frame hook",
            "distribution": bench.summarize_ms([]),
        }
    if adapter.binary_path is None:
        return {
            "status": "skipped",
            "classification": bench.Classification.SKIPPED.value,
            "skip_reason": f"{adapter.terminal_id} binary missing",
            "distribution": bench.summarize_ms([]),
        }

    clock_cmd = _prepare_clock_helper(work_dir)
    env = dict(os.environ, SCREENSHOT_SETTLE_SECONDS="0")
    samples_ms: list[float] = []

    for idx in range(max(0, warmup) + max(1, runs)):
        png_path = work_dir / f"first_frame_{adapter.terminal_id}_{idx}.png"
        sentinel = work_dir / f"ff_sentinel_{adapter.terminal_id}_{idx}.txt"
        for p in (png_path, sentinel):
            if p.exists():
                p.unlink()
        child_cmd = [*clock_cmd, str(sentinel)]
        cmd = adapter.build_screenshot_cmd(
            png_path, child_cmd, config_path, platform_name=platform_name
        )
        t0 = time.perf_counter()
        try:
            res = subprocess.run(
                cmd,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                env=env,
                timeout=timeout_sec,
                check=False,
            )
        except subprocess.TimeoutExpired:
            return {
                "status": "blocked",
                "classification": bench.Classification.BLOCKED.value,
                "skip_reason": f"{adapter.terminal_id} --screenshot timed out after {timeout_sec}s",
                "distribution": bench.summarize_ms(samples_ms),
            }
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        if res.returncode != 0 or not png_path.is_file():
            err_msg = (res.stderr or "").strip()[:240]
            return {
                "status": "failed",
                "classification": bench.Classification.FAIL.value,
                "skip_reason": f"{adapter.terminal_id} --screenshot exited {res.returncode}: {err_msg}",
                "distribution": bench.summarize_ms(samples_ms),
            }
        header = png_path.read_bytes()[:8]
        if header != b"\x89PNG\r\n\x1a\n":
            return {
                "status": "failed",
                "classification": bench.Classification.INVALID_MEASUREMENT.value,
                "skip_reason": f"{adapter.terminal_id} --screenshot output is not a valid PNG",
                "distribution": bench.summarize_ms(samples_ms),
            }
        if idx >= max(0, warmup):
            samples_ms.append(elapsed_ms)

    dist = bench.summarize_ms(samples_ms)
    return {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "method": "witty_screenshot_offscreen_png",
        "distribution": dist,
    }


def summarize_frame_pacing(
    frame_intervals_ms: list[float],
    *,
    target_hz: float = 60.0,
    input_to_photon_samples_ms: list[float] | None = None,
) -> dict[str, Any]:
    """Summarize genuine frame-interval and optional input-to-photon samples."""
    if not frame_intervals_ms:
        return {
            "status": "invalid",
            "classification": bench.Classification.INVALID_MEASUREMENT.value,
            "reason": "no frame interval samples provided",
            "target_hz": target_hz,
            "jank_pct": None,
            "frame_intervals": bench.summarize_ms([]),
            "input_to_photon": bench.summarize_ms([]),
        }
    dist = bench.summarize_ms(frame_intervals_ms)
    budget_ms = 1000.0 / max(1.0, target_hz)
    jank_count = sum(1 for v in frame_intervals_ms if v > (1.5 * budget_ms))
    jank_pct = round((jank_count / len(frame_intervals_ms)) * 100.0, 3)
    itp = (
        bench.summarize_ms(input_to_photon_samples_ms)
        if input_to_photon_samples_ms
        else bench.summarize_ms([])
    )
    return {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "target_hz": target_hz,
        "frame_budget_ms": round(budget_ms, 3),
        "jank_pct": jank_pct,
        "frame_intervals": dist,
        "input_to_photon": itp,
    }


def measure_terminal_frame_pacing(
    adapter: TerminalAdapter,
    display: dict[str, Any],
    *,
    frame_trace_path: Path | None = None,
    target_hz: float = 60.0,
) -> dict[str, Any]:
    """Collect frame-pacing and input-to-photon metrics when a real hook exists."""
    if frame_trace_path is not None and frame_trace_path.is_file():
        try:
            trace = json.loads(frame_trace_path.read_text(encoding="utf-8"))
            intervals = [float(x) for x in trace.get("frame_intervals_ms", [])]
            itp = [float(x) for x in trace.get("input_to_photon_ms", [])] or None
            if intervals:
                res = summarize_frame_pacing(
                    intervals,
                    target_hz=float(trace.get("target_hz", target_hz)),
                    input_to_photon_samples_ms=itp,
                )
                res["method"] = trace.get("method", "frame_trace_hook")
                return res
        except (OSError, ValueError, json.JSONDecodeError) as exc:
            return {
                "status": "failed",
                "classification": bench.Classification.INVALID_MEASUREMENT.value,
                "skip_reason": f"corrupt frame trace {frame_trace_path}: {exc}",
                "target_hz": target_hz,
                "jank_pct": None,
                "frame_intervals": bench.summarize_ms([]),
                "input_to_photon": bench.summarize_ms([]),
            }

    if not display.get("gui_window_available", display.get("available")):
        return {
            "status": "blocked",
            "classification": bench.Classification.BLOCKED.value,
            "skip_reason": display.get("reason") or "GUI display unavailable for live frame pacing",
            "target_hz": target_hz,
            "jank_pct": None,
            "frame_intervals": bench.summarize_ms([]),
            "input_to_photon": bench.summarize_ms([]),
        }
    if display.get("software_gl"):
        return {
            "status": "unsupported",
            "classification": bench.Classification.UNSUPPORTED.value,
            "skip_reason": (
                f"{adapter.terminal_id}: software OpenGL / Xvfb lacks hardware vblank/swap timestamps"
            ),
            "target_hz": target_hz,
            "jank_pct": None,
            "frame_intervals": bench.summarize_ms([]),
            "input_to_photon": bench.summarize_ms([]),
        }
    return {
        "status": "unsupported",
        "classification": bench.Classification.UNSUPPORTED.value,
        "skip_reason": f"{adapter.terminal_id} does not expose a native frame-pacing/input-to-photon trace hook",
        "target_hz": target_hz,
        "jank_pct": None,
        "frame_intervals": bench.summarize_ms([]),
        "input_to_photon": bench.summarize_ms([]),
    }


def _platform_key() -> str:
    if sys.platform == "darwin":
        return "macos"
    if sys.platform.startswith("win"):
        return "windows"
    if sys.platform.startswith("linux"):
        return "linux"
    return sys.platform


def compare_reports(
    baseline: dict[str, Any],
    candidate: dict[str, Any],
    *,
    allow_throttled: bool = False,
    alpha: float = 0.05,
    min_effect_pct: float = 5.0,
) -> dict[str, Any]:
    """Compare candidate Schema 4.0.0 report against a baseline report per OS and terminal."""
    comparisons: dict[str, Any] = {}
    base_plats = baseline.get("platforms") or {}
    cand_plats = candidate.get("platforms") or {}

    for plat_name in ("linux", "macos", "windows"):
        b_plat = base_plats.get(plat_name) or {}
        c_plat = cand_plats.get(plat_name) or {}
        if c_plat.get("status") != "ok" or b_plat.get("status") != "ok":
            comparisons[plat_name] = {
                "classification": (
                    bench.Classification.NOT_RUN.value
                    if c_plat.get("status") != "ok"
                    else bench.Classification.BLOCKED.value
                ),
                "reason": f"baseline={b_plat.get('status')}, candidate={c_plat.get('status')}",
                "terminals": {},
            }
            continue

        b_env = b_plat.get("environment") or {}
        c_env = c_plat.get("environment") or {}
        b_terms = b_plat.get("terminals") or {}
        c_terms = c_plat.get("terminals") or {}
        term_comps: dict[str, Any] = {}

        for tid, c_entry in c_terms.items():
            b_entry = b_terms.get(tid) or {}
            c_status = c_entry.get("status", "not_run")
            b_status = b_entry.get("status", "not_run")

            metrics: dict[str, Any] = {}
            metrics["startup_warm"] = bench.compare_distributions(
                (b_entry.get("startup_warm") or {}).get("samples_ms") or [],
                (c_entry.get("startup_warm") or {}).get("samples_ms") or [],
                higher_is_better=False,
                alpha=alpha,
                min_effect_pct=min_effect_pct,
                baseline_env=b_env,
                candidate_env=c_env,
                allow_throttled=allow_throttled,
                baseline_status=b_status,
                candidate_status=c_status,
            )
            for wl_name in ("dense_ascii", "sgr_color_flood", "unicode_grapheme", "alt_screen_tui"):
                b_wl = ((b_entry.get("vt_throughput") or {}).get(wl_name)) or {}
                c_wl = ((c_entry.get("vt_throughput") or {}).get(wl_name)) or {}
                # Note: raw samples are elapsed ms, so lower elapsed ms == higher throughput!
                metrics[f"vt_{wl_name}"] = bench.compare_distributions(
                    b_wl.get("samples_ms") or [],
                    c_wl.get("samples_ms") or [],
                    higher_is_better=False,
                    alpha=alpha,
                    min_effect_pct=min_effect_pct,
                    baseline_env=b_env,
                    candidate_env=c_env,
                    allow_throttled=allow_throttled,
                    baseline_status=b_status,
                    candidate_status=c_status,
                )
            term_comps[tid] = metrics

        comparisons[plat_name] = {
            "classification": bench.Classification.PASS.value,
            "terminals": term_comps,
        }
    return comparisons


def check_display_compatibility(
    terminal_id: str,
    plat_key: str,
    display: dict[str, Any],
) -> tuple[bool, str, str, str | None]:
    """Check whether a discovered terminal supports the host OS and active display server."""
    if terminal_id == "foot":
        if plat_key != "linux":
            return (
                False,
                "unsupported",
                bench.Classification.UNSUPPORTED.value,
                f"foot is a Linux Wayland-only terminal emulator (host={plat_key})",
            )
        gui_ok = bool(display.get("gui_window_available", display.get("available")))
        if not gui_ok:
            return (
                False,
                "blocked",
                bench.Classification.BLOCKED.value,
                display.get("reason") or "Wayland compositor unavailable for foot",
            )
        if display.get("kind") != "wayland":
            return (
                False,
                "unsupported",
                bench.Classification.UNSUPPORTED.value,
                f"foot requires a Wayland compositor (WAYLAND_DISPLAY unset; current display kind={display.get('kind')})",
            )
    return True, "ok", bench.Classification.PASS.value, None


def run_suite(
    *,
    terminals: list[str] | None = None,
    probe_only: bool = False,
    runs: int = 10,
    cold_runs: int = 1,
    warmup_runs: int = 1,
    vt_runs: int = 5,
    vt_warmup: int = 1,
    payload_scale: float = 1.0,
    payload_seed: int = vte_bench.DEFAULT_SEED,
    order_seed: int = DEFAULT_ORDER_SEED,
    cols: int = 120,
    rows: int = 40,
    idle_window_sec: float = 3.0,
    scrollback_tiers: tuple[int, ...] = DEFAULT_SCROLLBACK_TIERS,
    skip_idle_power: bool = False,
    skip_scrollback_scaling: bool = False,
    skip_frame_pacing: bool = False,
    witty_bin: Path | None = None,
    witty_prefix: Path | None = None,
    witty_tarball: Path | None = None,
    witty_bench_bin: Path | None = None,
    witty_repo_dir: Path | None = None,
    witty_git_dirty: bool | None = None,
    ghostty_bin: Path | None = None,
    kitty_bin: Path | None = None,
    alacritty_bin: Path | None = None,
    wezterm_bin: Path | None = None,
    foot_bin: Path | None = None,
    witty_repo: str = "witty-terminal/witty",
    witty_ref: str = "master",
    witty_commit: str | None = None,
    build_flags: list[str] | None = None,
) -> dict[str, Any]:
    """Run the full head-to-head terminal benchmark suite on the current host."""
    selected = list(terminals or TERMINAL_ORDER)
    env_info = bench.collect_environment(
        build_flags=build_flags,
        sample_sizes={
            "startup_cold_runs": cold_runs,
            "startup_warmup_runs": warmup_runs,
            "startup_warm_runs": runs,
            "vt_runs": vt_runs,
            "vt_warmup_runs": vt_warmup,
            "payload_scale": payload_scale,
            "idle_window_sec": idle_window_sec,
            "scrollback_tiers": list(scrollback_tiers),
            "cols": cols,
            "rows": rows,
        },
        witty_repo_dir=witty_repo_dir,
        witty_commit=witty_commit,
        witty_git_dirty=witty_git_dirty,
    )
    plat_key = _platform_key()
    display = env_info["display"]
    gui_available = bool(display.get("gui_window_available", display.get("available")))

    explicit_bins = {
        "witty": witty_bin,
        "ghostty": ghostty_bin,
        "kitty": kitty_bin,
        "alacritty": alacritty_bin,
        "wezterm": wezterm_bin,
        "foot": foot_bin,
    }
    explicit_prefixes = {"witty": witty_prefix}
    explicit_tarballs = {"witty": witty_tarball}

    caveats: list[str] = []
    if env_info.get("cgroup_throttled"):
        caveats.append(
            "Host is running inside a throttled cgroup "
            f"({'; '.join(env_info['cgroup']['throttle_reasons'])}); "
            "results must NOT be treated as unrestricted native performance."
        )
    if plat_key == "linux":
        if display.get("software_gl") or not gui_available:
            caveats.append(
                "Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; "
                "GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes."
            )
    elif plat_key == "macos":
        caveats.append(
            "macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree."
        )
        if not gui_available:
            caveats.append(
                f"{display.get('reason')}; interactive GUI windows are BLOCKED while offscreen Metal "
                "screenshot first-frame (witty --screenshot), artifact sizes, and witty-bench run natively."
            )
    elif plat_key == "windows":
        caveats.append(
            "Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY."
        )
        if display.get("software_gl"):
            caveats.append(
                f"Windows display uses software Mesa WGL ({display.get('gl_renderer')}); "
                "GPU rasterization numbers are software-emulated."
            )

    trial_schedule: list[dict[str, Any]] = []
    with tempfile.TemporaryDirectory(prefix="witty-terminal-bench-") as tmp_str:
        work_dir = Path(tmp_str)
        payloads: dict[str, dict[str, Any]] = {}
        scrollback_100k_path: Path | None = None

        if not probe_only:
            payloads = vte_bench.materialize_payloads(
                work_dir / "payloads",
                seed=payload_seed,
                scale=payload_scale,
                rows=rows,
                cols=cols,
            )
            if gui_available:
                scrollback_100k_path = work_dir / "scrollback_100000.bin"
                vte_bench.write_scrollback_lines(
                    scrollback_100k_path, lines=100_000, seed=payload_seed
                )

        adapters: dict[str, TerminalAdapter] = {}
        sizes: dict[str, dict[str, Any]] = {}
        configs: dict[str, Path] = {}
        terminal_results: dict[str, Any] = {}

        for tid in selected:
            adapter = discover_terminal(
                tid,
                explicit_bin=explicit_bins.get(tid),
                explicit_prefix=explicit_prefixes.get(tid),
                tarball_path=explicit_tarballs.get(tid),
            )
            adapters[tid] = adapter
            if adapter.binary_path is None:
                is_platform_unsupported = (
                    (plat_key == "windows" and tid in ("ghostty", "kitty", "foot"))
                    or (plat_key != "linux" and tid == "foot")
                )
                terminal_results[tid] = {
                    "id": tid,
                    "name": adapter.display_name,
                    "status": "unsupported" if is_platform_unsupported else "skipped",
                    "classification": (
                        bench.Classification.UNSUPPORTED.value
                        if is_platform_unsupported
                        else bench.Classification.SKIPPED.value
                    ),
                    "skip_reason": adapter.skip_reason,
                    "version": None,
                    "binary": None,
                    "size": None,
                    "startup_cold": bench.summarize_ms([]),
                    "startup_warm": bench.summarize_ms([]),
                    "first_frame": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                        "distribution": bench.summarize_ms([]),
                    },
                    "frame_pacing": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                    },
                    "vt_throughput": {},
                    "idle_power": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                    },
                    "scrollback_scaling": {},
                    "memory": None,
                }
                continue
            sizes[tid] = measure_terminal_size(adapter)
            if not probe_only:
                compat_ok, compat_status, compat_cls, compat_reason = check_display_compatibility(
                    tid, plat_key, display
                )
                if not compat_ok:
                    terminal_results[tid] = {
                        "id": tid,
                        "name": adapter.display_name,
                        "status": compat_status,
                        "classification": compat_cls,
                        "skip_reason": compat_reason,
                        "version": adapter.version,
                        "binary": str(adapter.binary_path),
                        "size": sizes[tid],
                        "startup_cold": bench.summarize_ms([]),
                        "startup_warm": bench.summarize_ms([]),
                        "first_frame": {
                            "status": "unsupported",
                            "classification": bench.Classification.UNSUPPORTED.value,
                            "skip_reason": f"{tid} has no CLI --screenshot first-frame hook",
                            "distribution": bench.summarize_ms([]),
                        },
                        "frame_pacing": {
                            "status": compat_status,
                            "classification": compat_cls,
                            "skip_reason": compat_reason,
                        },
                        "vt_throughput": {},
                        "idle_power": {
                            "status": compat_status,
                            "classification": compat_cls,
                            "skip_reason": compat_reason,
                        },
                        "scrollback_scaling": {},
                        "memory": None,
                    }
                    continue
            configs[tid] = adapter.build_config(work_dir, cols=cols, rows=rows)

        ready_tids = [tid for tid in selected if tid not in terminal_results]

        if probe_only:
            for tid in ready_tids:
                adapter = adapters[tid]
                terminal_results[tid] = {
                    "id": tid,
                    "name": adapter.display_name,
                    "status": "not_run",
                    "classification": bench.Classification.NOT_RUN.value,
                    "skip_reason": "probe-only mode (--probe-only)",
                    "version": adapter.version,
                    "binary": str(adapter.binary_path),
                    "size": sizes[tid],
                    "startup_cold": bench.summarize_ms([]),
                    "startup_warm": bench.summarize_ms([]),
                    "first_frame": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                        "distribution": bench.summarize_ms([]),
                    },
                    "frame_pacing": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                    },
                    "vt_throughput": {},
                    "idle_power": {
                        "status": "not_run",
                        "classification": bench.Classification.NOT_RUN.value,
                    },
                    "scrollback_scaling": {},
                    "memory": None,
                }
        else:
            # First-frame / offscreen Metal screenshot probe runs even on headless macOS!
            first_frames: dict[str, dict[str, Any]] = {}
            ff_sched = generate_counterbalanced_schedule(
                ready_tids, 1, seed=order_seed ^ 0x404, phase="first_frame"
            )
            trial_schedule.extend(ff_sched)
            if ff_sched:
                for tid in ff_sched[0]["order"]:
                    if skip_frame_pacing:
                        first_frames[tid] = {
                            "status": "not_run",
                            "classification": bench.Classification.NOT_RUN.value,
                            "distribution": bench.summarize_ms([]),
                        }
                    elif plat_key == "macos" and not display.get("offscreen_metal_supported") and not gui_available:
                        first_frames[tid] = {
                            "status": "blocked",
                            "classification": bench.Classification.BLOCKED.value,
                            "skip_reason": display.get("reason"),
                            "distribution": bench.summarize_ms([]),
                        }
                    else:
                        first_frames[tid] = measure_terminal_first_frame(
                            adapters[tid],
                            configs[tid],
                            work_dir,
                            runs=min(3, max(1, runs)),
                            warmup=min(1, warmup_runs),
                            platform_name=plat_key,
                        )

            if not gui_available:
                reason = f"display unavailable ({display.get('reason', 'no display')})"
                for tid in ready_tids:
                    adapter = adapters[tid]
                    ff_res = first_frames.get(tid) or {
                        "status": "blocked",
                        "classification": bench.Classification.BLOCKED.value,
                        "distribution": bench.summarize_ms([]),
                    }
                    terminal_results[tid] = {
                        "id": tid,
                        "name": adapter.display_name,
                        "status": "blocked",
                        "classification": bench.Classification.BLOCKED.value,
                        "skip_reason": reason,
                        "version": adapter.version,
                        "binary": str(adapter.binary_path),
                        "size": sizes[tid],
                        "startup_cold": bench.summarize_ms([]),
                        "startup_warm": bench.summarize_ms([]),
                        "first_frame": ff_res,
                        "frame_pacing": measure_terminal_frame_pacing(adapter, display),
                        "vt_throughput": {},
                        "idle_power": {
                            "status": "blocked",
                            "classification": bench.Classification.BLOCKED.value,
                            "skip_reason": reason,
                        },
                        "scrollback_scaling": {},
                        "memory": None,
                    }
            else:
                # Interleaved counterbalanced cold & warm startup trials
                startup_map, startup_sched = measure_interleaved_startup(
                    {tid: adapters[tid] for tid in ready_tids},
                    configs,
                    work_dir,
                    plat_key=plat_key,
                    cold_runs=cold_runs,
                    warmup_runs=warmup_runs,
                    warm_runs=runs,
                    order_seed=order_seed,
                )
                trial_schedule.extend(startup_sched)

                # Counterbalanced phase schedules for VT throughput, idle power, and scrollback
                vt_sched = generate_counterbalanced_schedule(
                    ready_tids, 1, seed=order_seed ^ 0x505, phase="vt_throughput"
                )
                idle_sched = generate_counterbalanced_schedule(
                    ready_tids, 1, seed=order_seed ^ 0x606, phase="idle_power"
                )
                mem_sched = generate_counterbalanced_schedule(
                    ready_tids, 1, seed=order_seed ^ 0x707, phase="memory_and_scrollback"
                )
                trial_schedule.extend(vt_sched + idle_sched + mem_sched)

                vt_results: dict[str, dict[str, Any]] = {}
                for tid in (vt_sched[0]["order"] if vt_sched else []):
                    if startup_map[tid]["status"] != "ok":
                        vt_results[tid] = {
                            "status": startup_map[tid]["status"],
                            "classification": startup_map[tid]["classification"],
                            "skip_reason": startup_map[tid]["skip_reason"],
                            "workloads": {},
                        }
                    else:
                        vt_results[tid] = measure_terminal_vt_throughput(
                            adapters[tid],
                            configs[tid],
                            payloads,
                            work_dir,
                            runs=vt_runs,
                            warmup=vt_warmup,
                        )

                idle_results: dict[str, dict[str, Any]] = {}
                for tid in (idle_sched[0]["order"] if idle_sched else []):
                    if skip_idle_power:
                        idle_results[tid] = {
                            "status": "not_run",
                            "classification": bench.Classification.NOT_RUN.value,
                        }
                    elif startup_map[tid]["status"] != "ok":
                        idle_results[tid] = {
                            "status": startup_map[tid]["status"],
                            "classification": startup_map[tid]["classification"],
                            "skip_reason": startup_map[tid]["skip_reason"],
                        }
                    else:
                        idle_results[tid] = measure_terminal_idle_power(
                            adapters[tid],
                            configs[tid],
                            work_dir,
                            window_sec=idle_window_sec,
                        )

                mem_results: dict[str, dict[str, Any]] = {}
                scaling_results: dict[str, dict[str, Any]] = {}
                for tid in (mem_sched[0]["order"] if mem_sched else []):
                    if startup_map[tid]["status"] != "ok":
                        mem_results[tid] = {
                            "status": startup_map[tid]["status"],
                            "classification": startup_map[tid]["classification"],
                            "skip_reason": startup_map[tid]["skip_reason"],
                        }
                        scaling_results[tid] = {}
                        continue
                    assert scrollback_100k_path is not None
                    mem_results[tid] = measure_terminal_memory(
                        adapters[tid], configs[tid], scrollback_100k_path, work_dir
                    )
                    if skip_scrollback_scaling:
                        scaling_results[tid] = {}
                    else:
                        scaling_results[tid] = measure_terminal_scrollback_scaling(
                            adapters[tid],
                            work_dir,
                            env_info,
                            tiers=scrollback_tiers,
                            cols=cols,
                            rows=rows,
                            seed=payload_seed,
                        )

                for tid in ready_tids:
                    adapter = adapters[tid]
                    st_entry = startup_map[tid]
                    if st_entry["status"] != "ok":
                        terminal_results[tid] = {
                            "id": tid,
                            "name": adapter.display_name,
                            "status": st_entry["status"],
                            "classification": st_entry["classification"],
                            "skip_reason": st_entry["skip_reason"],
                            "version": adapter.version,
                            "binary": str(adapter.binary_path),
                            "size": sizes[tid],
                            "startup_cold": st_entry["startup_cold"],
                            "startup_warm": st_entry["startup_warm"],
                            "first_frame": first_frames.get(tid),
                            "frame_pacing": measure_terminal_frame_pacing(adapter, display),
                            "vt_throughput": {},
                            "idle_power": idle_results.get(tid),
                            "scrollback_scaling": {},
                            "memory": None,
                        }
                        continue

                    vt_entry = vt_results[tid]
                    fp_entry = (
                        {
                            "status": "not_run",
                            "classification": bench.Classification.NOT_RUN.value,
                        }
                        if skip_frame_pacing
                        else measure_terminal_frame_pacing(adapter, display)
                    )
                    terminal_results[tid] = {
                        "id": tid,
                        "name": adapter.display_name,
                        "status": "ok",
                        "classification": bench.Classification.PASS.value,
                        "skip_reason": None,
                        "version": adapter.version,
                        "binary": str(adapter.binary_path),
                        "size": sizes[tid],
                        "startup_cold": st_entry["startup_cold"],
                        "startup_warm": st_entry["startup_warm"],
                        "startup_cold_lifecycle": st_entry["startup_cold_lifecycle"],
                        "startup_warm_lifecycle": st_entry["startup_warm_lifecycle"],
                        "cache_eviction": st_entry["cache_eviction"],
                        "first_frame": first_frames.get(tid),
                        "frame_pacing": fp_entry,
                        "vt_throughput": vt_entry.get("workloads", {}),
                        "vt_throughput_status": vt_entry.get("status"),
                        "idle_power": idle_results.get(tid),
                        "scrollback_scaling": scaling_results.get(tid, {}),
                        "memory": mem_results.get(tid),
                    }

        resolved_bench_bin = witty_bench_bin
        if resolved_bench_bin is None:
            found_wb = shutil.which("witty-bench")
            if found_wb:
                resolved_bench_bin = Path(found_wb)
            elif witty_prefix is not None and (witty_prefix / "bin" / "witty-bench").is_file():
                resolved_bench_bin = witty_prefix / "bin" / "witty-bench"

        internal_bench = (
            {
                "status": "not_run",
                "classification": bench.Classification.NOT_RUN.value,
                "skip_reason": "probe-only mode (--probe-only)",
                "binary": str(resolved_bench_bin) if resolved_bench_bin else None,
                "benchmarks": {},
            }
            if probe_only
            else vte_bench.run_witty_internal_bench(
                resolved_bench_bin,
                payloads,
                runs=vt_runs,
                warmup=vt_warmup,
                rows=rows,
                cols=cols,
            )
        )

    payload_manifest = {
        k: {
            "bytes": v["bytes"],
            "mib": v["mib"],
            "sha256": v["sha256"],
            "seed": v["seed"],
            "description": v["description"],
        }
        for k, v in payloads.items()
    }

    experimental_design = {
        "order_method": "counterbalanced_latin_square",
        "order_seed": order_seed,
        "terminals": selected,
        "trial_schedule": trial_schedule,
        "cold_cache_semantics": env_info["cache_semantics"],
    }

    platform_entry = {
        "status": "ok",
        "classification": bench.Classification.PASS.value,
        "skip_reason": None,
        "environment": env_info,
        "experimental_design": experimental_design,
        "terminals": terminal_results,
        "witty_internal_bench": internal_bench,
        "caveats": caveats,
    }

    platforms = {
        name: (
            platform_entry
            if plat_key == name
            else {
                "status": "not_run" if probe_only else "skipped",
                "classification": (
                    bench.Classification.NOT_RUN.value
                    if probe_only
                    else bench.Classification.SKIPPED.value
                ),
                "skip_reason": f"not measured on host OS ({plat_key})",
                "terminals": {},
            }
        )
        for name in ("linux", "macos", "windows")
    }

    return {
        "schema_version": bench.SCHEMA_VERSION,
        "generated_at": env_info["timestamp_utc"],
        "metadata": {
            "generator": "witty-terminal/benchmarks",
            "witty_repo": witty_repo,
            "witty_ref": witty_ref,
            "witty_commit": env_info.get("witty_commit") or witty_commit,
            "witty_git_dirty": env_info.get("witty_git_dirty"),
            "compiler": env_info.get("compiler"),
            "v_version": env_info.get("v_version"),
            "build_flags": env_info.get("build_flags") or [],
            "payload_seed": payload_seed,
            "payload_scale": payload_scale,
            "grid": {"cols": cols, "rows": rows},
            "payloads": payload_manifest,
            "sample_sizes": env_info["sample_sizes"],
            "experimental_design": experimental_design,
        },
        "platforms": platforms,
        "caveats": caveats,
    }


def write_csv_summary(report: dict[str, Any], csv_path: Path) -> None:
    """Write flat CSV rows from a Schema 3.0.0 or 4.0.0 report."""
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "platform",
        "terminal",
        "status",
        "classification",
        "cgroup_throttled",
        "version",
        "binary_bytes",
        "bundle_or_prefix_bytes",
        "startup_cold_p50_ms",
        "startup_warm_p50_ms",
        "startup_warm_p95_ms",
        "startup_warm_p99_ms",
        "startup_warm_ci95_low_ms",
        "startup_warm_ci95_high_ms",
        "first_frame_p50_ms",
        "vt_dense_ascii_mib_s",
        "vt_sgr_color_flood_mib_s",
        "vt_unicode_grapheme_mib_s",
        "vt_alt_screen_tui_mib_s",
        "idle_cpu_pct",
        "idle_wakeups_per_sec",
        "mem_idle_rss_mib",
        "mem_idle_pss_mib",
        "mem_100k_rss_mib",
        "mem_100k_pss_mib",
        "scrollback_1m_rss_mib",
        "scrollback_10m_rss_mib",
    ]
    with csv_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames)
        writer.writeheader()
        for plat_name, plat in report.get("platforms", {}).items():
            env = plat.get("environment") or {}
            throttled = env.get("cgroup_throttled")
            for tid, entry in (plat.get("terminals") or {}).items():
                sz = entry.get("size") or {}
                vt = entry.get("vt_throughput") or {}
                mem = entry.get("memory") or {}
                idle = mem.get("idle") or {}
                post = mem.get("post_100k_scrollback") or {}
                warm = entry.get("startup_warm") or {}
                ff_dist = ((entry.get("first_frame") or {}).get("distribution")) or {}
                ip = entry.get("idle_power") or {}
                sb = entry.get("scrollback_scaling") or {}
                writer.writerow(
                    {
                        "platform": plat_name,
                        "terminal": tid,
                        "status": entry.get("status"),
                        "classification": entry.get("classification"),
                        "cgroup_throttled": throttled,
                        "version": entry.get("version"),
                        "binary_bytes": sz.get("binary_bytes"),
                        "bundle_or_prefix_bytes": sz.get("bundle_or_prefix_bytes"),
                        "startup_cold_p50_ms": (entry.get("startup_cold") or {}).get("p50_ms"),
                        "startup_warm_p50_ms": warm.get("p50_ms"),
                        "startup_warm_p95_ms": warm.get("p95_ms"),
                        "startup_warm_p99_ms": warm.get("p99_ms"),
                        "startup_warm_ci95_low_ms": warm.get("ci95_low_ms"),
                        "startup_warm_ci95_high_ms": warm.get("ci95_high_ms"),
                        "first_frame_p50_ms": ff_dist.get("p50_ms"),
                        "vt_dense_ascii_mib_s": (vt.get("dense_ascii") or {}).get("median_mib_per_sec"),
                        "vt_sgr_color_flood_mib_s": (vt.get("sgr_color_flood") or {}).get("median_mib_per_sec"),
                        "vt_unicode_grapheme_mib_s": (vt.get("unicode_grapheme") or {}).get("median_mib_per_sec"),
                        "vt_alt_screen_tui_mib_s": (vt.get("alt_screen_tui") or {}).get("median_mib_per_sec"),
                        "idle_cpu_pct": ip.get("cpu_pct"),
                        "idle_wakeups_per_sec": ip.get("wakeups_per_sec"),
                        "mem_idle_rss_mib": idle.get("total_rss_mib"),
                        "mem_idle_pss_mib": idle.get("total_pss_mib"),
                        "mem_100k_rss_mib": post.get("total_rss_mib"),
                        "mem_100k_pss_mib": post.get("total_pss_mib"),
                        "scrollback_1m_rss_mib": (sb.get("1000000") or {}).get("rss_mib"),
                        "scrollback_10m_rss_mib": (sb.get("10000000") or {}).get("rss_mib"),
                    }
                )


def _parse_tiers(raw: str) -> tuple[int, ...]:
    vals = [int(x.strip()) for x in raw.split(",") if x.strip()]
    if not vals or any(v <= 0 for v in vals):
        raise ValueError("scrollback tiers must be positive integers")
    return tuple(vals)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--terminal",
        action="append",
        choices=TERMINAL_ORDER,
        help="Restrict to specific terminal(s); defaults to all configured terminals",
    )
    ap.add_argument("--probe-only", action="store_true", help="Probe availability without executing terminals")
    ap.add_argument("--runs", type=int, default=10, help="Warm startup runs (>= 10 recommended)")
    ap.add_argument("--cold-runs", type=int, default=1, help="Cold startup runs")
    ap.add_argument("--warmup", type=int, default=1, help="Startup warmup runs")
    ap.add_argument("--vt-runs", type=int, default=5, help="VT throughput measured runs")
    ap.add_argument("--vt-warmup", type=int, default=1, help="VT throughput warmup runs")
    ap.add_argument("--payload-scale", type=float, default=1.0, help="Scale factor for VT payloads")
    ap.add_argument("--seed", type=int, default=vte_bench.DEFAULT_SEED, help="Deterministic payload PRNG seed")
    ap.add_argument("--order-seed", type=int, default=DEFAULT_ORDER_SEED, help="Counterbalanced order PRNG seed")
    ap.add_argument("--cols", type=int, default=120, help="Terminal columns")
    ap.add_argument("--rows", type=int, default=40, help="Terminal rows")
    ap.add_argument("--idle-window-sec", type=float, default=3.0, help="Idle CPU/wakeup sampling window")
    ap.add_argument(
        "--scrollback-tiers",
        default="1000,100000,1000000,10000000",
        help="Comma-separated scrollback line tiers",
    )
    ap.add_argument("--skip-idle-power", action="store_true")
    ap.add_argument("--skip-scrollback-scaling", action="store_true")
    ap.add_argument("--skip-frame-pacing", action="store_true")
    ap.add_argument("--witty-bin", type=Path, default=None)
    ap.add_argument("--witty-prefix", type=Path, default=None)
    ap.add_argument("--witty-tarball", type=Path, default=None)
    ap.add_argument("--witty-bench-bin", type=Path, default=None)
    ap.add_argument("--witty-repo-dir", type=Path, default=None)
    ap.add_argument("--witty-dirty", choices=("auto", "true", "false"), default="auto")
    ap.add_argument("--build-flag", action="append", default=[])
    ap.add_argument("--ghostty-bin", type=Path, default=None)
    ap.add_argument("--kitty-bin", type=Path, default=None)
    ap.add_argument("--alacritty-bin", type=Path, default=None)
    ap.add_argument("--wezterm-bin", type=Path, default=None)
    ap.add_argument("--foot-bin", type=Path, default=None)
    ap.add_argument("--witty-repo", default="witty-terminal/witty")
    ap.add_argument("--witty-ref", default="master")
    ap.add_argument("--witty-commit", default=None)
    ap.add_argument("--baseline", type=Path, default=None, help="Optional baseline Schema 4.0.0 JSON")
    ap.add_argument("--allow-throttled", action="store_true", help="Allow throttled baseline comparison")
    ap.add_argument("--output", type=Path, default=None, help="Output JSON path")
    ap.add_argument("--md-out", type=Path, default=None, help="Output Markdown path")
    ap.add_argument("--csv-out", type=Path, default=None, help="Output CSV path")
    a = ap.parse_args(argv)

    dirty_flag: bool | None = (
        True if a.witty_dirty == "true" else False if a.witty_dirty == "false" else None
    )
    tiers = _parse_tiers(a.scrollback_tiers)

    report = run_suite(
        terminals=a.terminal,
        probe_only=a.probe_only,
        runs=a.runs,
        cold_runs=a.cold_runs,
        warmup_runs=a.warmup,
        vt_runs=a.vt_runs,
        vt_warmup=a.vt_warmup,
        payload_scale=a.payload_scale,
        payload_seed=a.seed,
        order_seed=a.order_seed,
        cols=a.cols,
        rows=a.rows,
        idle_window_sec=a.idle_window_sec,
        scrollback_tiers=tiers,
        skip_idle_power=a.skip_idle_power,
        skip_scrollback_scaling=a.skip_scrollback_scaling,
        skip_frame_pacing=a.skip_frame_pacing,
        witty_bin=a.witty_bin,
        witty_prefix=a.witty_prefix,
        witty_tarball=a.witty_tarball,
        witty_bench_bin=a.witty_bench_bin,
        witty_repo_dir=a.witty_repo_dir,
        witty_git_dirty=dirty_flag,
        build_flags=a.build_flag,
        ghostty_bin=a.ghostty_bin,
        kitty_bin=a.kitty_bin,
        alacritty_bin=a.alacritty_bin,
        wezterm_bin=a.wezterm_bin,
        foot_bin=a.foot_bin,
        witty_repo=a.witty_repo,
        witty_ref=a.witty_ref,
        witty_commit=a.witty_commit,
    )

    if a.baseline and a.baseline.is_file():
        base_doc = json.loads(a.baseline.read_text(encoding="utf-8"))
        report["comparisons"] = compare_reports(
            base_doc, report, allow_throttled=a.allow_throttled
        )

    text = json.dumps(report, indent=2, allow_nan=False)
    print(text)
    if a.output:
        a.output.parent.mkdir(parents=True, exist_ok=True)
        a.output.write_text(text + "\n", encoding="utf-8")
    if a.csv_out:
        write_csv_summary(report, a.csv_out)
    if a.md_out:
        import generate_report

        a.md_out.parent.mkdir(parents=True, exist_ok=True)
        a.md_out.write_text(generate_report.render_benchmarks_markdown(report), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
