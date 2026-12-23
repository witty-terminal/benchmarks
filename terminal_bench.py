#!/usr/bin/env python3
"""Head-to-head terminal benchmark suite (witty, ghostty, kitty, alacritty).

Measures on Linux (ubuntu-26.04 under Xvfb + Mesa llvmpipe) and macOS (macos-15):
  - Startup latency (cold with posix_fadvise on Linux, and warm with >= 10 runs)
    using a child ready-sentinel timestamp
  - Live-PTY VT throughput across 4 deterministic payloads (dense_ascii,
    sgr_color_flood, unicode_grapheme, alt_screen_tui) using trailing DSR
    (\\033[5n -> \\033[0n) synchronization to separate startup/teardown
  - Process-tree memory footprint at idle and post-100k-line scrollback
    (Linux: /proc/<pid>/smaps_rollup Pss/Rss; macOS: unprivileged `ps -o rss=`)
  - Binary, app bundle/prefix, and tarball sizes
  - Optional supplementary internal `witty-bench` metrics

Never fabricates metrics: missing terminals or display servers are recorded as
`status: "skipped"` with an explicit `skip_reason`.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import select
import shlex
import shutil
import subprocess
import sys
import tempfile
import termios
import time
import tty
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import bench
import vte_bench

TERMINAL_ORDER = ("witty", "ghostty", "kitty", "alacritty")

_CLOCK_HELPER_C = r"""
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
import select
import sys
import termios
import time
import tty
from pathlib import Path


def _drain_nonblocking(fd: int) -> None:
    while True:
        r, _, _ = select.select([fd], [], [], 0.0)
        if not r:
            break
        try:
            chunk = os.read(fd, 4096)
        except BlockingIOError:
            break
        if not chunk:
            break


def _wait_dsr(fd: int, timeout_sec: float = 60.0) -> None:
    deadline = time.monotonic() + timeout_sec
    buf = bytearray()
    while time.monotonic() < deadline:
        remaining = max(0.01, deadline - time.monotonic())
        r, _, _ = select.select([fd], [], [], min(0.5, remaining))
        if not r:
            continue
        chunk = os.read(fd, 4096)
        if not chunk:
            break
        buf.extend(chunk)
        if b"\x1b[0n" in buf:
            return
    raise TimeoutError(f"timed out waiting for DSR \\x1b[0n; buffered={bytes(buf[-64:])!r}")


def _write_all(fd: int, data: bytes) -> None:
    view = memoryview(data)
    offset = 0
    chunk_size = 65536
    total = len(data)
    while offset < total:
        end = min(total, offset + chunk_size)
        try:
            written = os.write(fd, view[offset:end])
        except BlockingIOError:
            select.select([], [fd], [], 0.5)
            continue
        if written <= 0:
            raise OSError("short write 0 to PTY")
        offset += written


def main() -> int:
    manifest_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    runs = int(sys.argv[3])
    warmup = int(sys.argv[4])
    payloads = json.loads(manifest_path.read_text(encoding="utf-8"))

    tty_fd = sys.stdin.fileno() if os.isatty(sys.stdin.fileno()) else os.open("/dev/tty", os.O_RDWR)
    close_tty = tty_fd != sys.stdin.fileno()
    old_attrs = termios.tcgetattr(tty_fd)
    try:
        tty.setraw(tty_fd)
        _drain_nonblocking(tty_fd)
        _write_all(tty_fd, b"\x1b[5n")
        _wait_dsr(tty_fd, timeout_sec=30.0)

        results = {}
        for name, meta in payloads.items():
            payload = Path(meta["path"]).read_bytes()
            samples_ms = []
            for idx in range(warmup + runs):
                _drain_nonblocking(tty_fd)
                _write_all(tty_fd, b"\x1b[?1049l\x1b[0m\x1b[2J\x1b[3J\x1b[H\x1b[5n")
                _wait_dsr(tty_fd, timeout_sec=30.0)

                t0 = time.perf_counter()
                _write_all(tty_fd, payload)
                _write_all(tty_fd, b"\x1b[5n")
                _wait_dsr(tty_fd, timeout_sec=120.0)
                elapsed_ms = (time.perf_counter() - t0) * 1000.0
                if idx >= warmup:
                    samples_ms.append(elapsed_ms)
            results[name] = samples_ms
        out_path.write_text(json.dumps({"samples_ms": results}), encoding="utf-8")
        return 0
    finally:
        termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_attrs)
        if close_tty:
            os.close(tty_fd)


if __name__ == "__main__":
    raise SystemExit(main())
"""

_PTY_MEMORY_DRIVER_SCRIPT = r"""
import os
import select
import sys
import termios
import time
import tty
from pathlib import Path


def _wait_dsr(fd: int, timeout_sec: float = 30.0) -> None:
    deadline = time.monotonic() + timeout_sec
    buf = bytearray()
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


def _write_all(fd: int, data: bytes) -> None:
    view = memoryview(data)
    offset = 0
    total = len(data)
    while offset < total:
        end = min(total, offset + 65536)
        try:
            written = os.write(fd, view[offset:end])
        except BlockingIOError:
            select.select([], [fd], [], 0.5)
            continue
        if written <= 0:
            raise OSError("short write 0 to PTY")
        offset += written


def main() -> int:
    work_dir = Path(sys.argv[1])
    scrollback_path = Path(sys.argv[2])
    idle_settle_ms = int(sys.argv[3])

    idle_ready = work_dir / "idle.ready"
    go_scroll = work_dir / "go.scroll"
    scroll_ready = work_dir / "scroll.ready"
    done_flag = work_dir / "done.flag"

    tty_fd = sys.stdin.fileno() if os.isatty(sys.stdin.fileno()) else os.open("/dev/tty", os.O_RDWR)
    close_tty = tty_fd != sys.stdin.fileno()
    old_attrs = termios.tcgetattr(tty_fd)
    try:
        tty.setraw(tty_fd)
        _write_all(tty_fd, b"\x1b[5n")
        _wait_dsr(tty_fd)
        time.sleep(max(0.1, idle_settle_ms / 1000.0))
        idle_ready.write_text("ready\n", encoding="utf-8")

        deadline = time.monotonic() + 30.0
        while not go_scroll.exists() and time.monotonic() < deadline:
            time.sleep(0.05)

        data = scrollback_path.read_bytes()
        _write_all(tty_fd, data)
        _write_all(tty_fd, b"\x1b[5n")
        _wait_dsr(tty_fd, timeout_sec=120.0)
        time.sleep(0.5)
        scroll_ready.write_text("ready\n", encoding="utf-8")

        deadline = time.monotonic() + 30.0
        while not done_flag.exists() and time.monotonic() < deadline:
            time.sleep(0.05)
        return 0
    finally:
        termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_attrs)
        if close_tty:
            os.close(tty_fd)


if __name__ == "__main__":
    raise SystemExit(main())
"""


def monotonic_now_ns() -> int:
    if hasattr(time, "clock_gettime_ns") and hasattr(time, "CLOCK_MONOTONIC"):
        return time.clock_gettime_ns(time.CLOCK_MONOTONIC)
    return time.monotonic_ns()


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

    def build_config(self, work_dir: Path, cols: int = 120, rows: int = 40) -> Path:
        if self.terminal_id in ("witty", "ghostty"):
            cfg = work_dir / f"{self.terminal_id}.conf"
            cfg.write_text(
                "\n".join(
                    [
                        f"window-width = {cols}",
                        f"window-height = {rows}",
                        "confirm-close-surface = false",
                        "quit-after-last-window-closed = true",
                        "shell-integration = none",
                        "scrollback-limit = 10000000",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "kitty":
            cfg = work_dir / "kitty.conf"
            cfg.write_text(
                "\n".join(
                    [
                        "remember_window_size no",
                        f"initial_window_width {cols}c",
                        f"initial_window_height {rows}c",
                        "confirm_os_window_close 0",
                        "scrollback_lines 100000",
                        "shell_integration disabled",
                        "",
                    ]
                ),
                encoding="utf-8",
            )
            return cfg
        if self.terminal_id == "alacritty":
            cfg = work_dir / "alacritty.toml"
            cfg.write_text(
                "\n".join(
                    [
                        "[window.dimensions]",
                        f"columns = {cols}",
                        f"lines = {rows}",
                        "",
                        "[scrolling]",
                        "history = 100000",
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
        plat = platform_name or sys.platform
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
        raise ValueError(f"unsupported terminal_id {self.terminal_id}")


def _macos_app_candidates(app_name: str, exe_name: str) -> list[Path]:
    return [
        Path(f"/Applications/{app_name}.app/Contents/MacOS/{exe_name}"),
        Path.home() / "Applications" / f"{app_name}.app" / "Contents" / "MacOS" / exe_name,
    ]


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
            # Also try the non-resolved symlink path (e.g. /usr/bin/alacritty)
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
) -> TerminalAdapter:
    """Discover a terminal executable and bundle/prefix across Linux and macOS."""
    plat = platform_name or sys.platform
    resolver = which_fn or shutil.which
    display_names = {
        "witty": "Witty",
        "ghostty": "Ghostty",
        "kitty": "Kitty",
        "alacritty": "Alacritty",
    }
    app_names = {
        "witty": ("Witty", "witty"),
        "ghostty": ("Ghostty", "ghostty"),
        "kitty": ("kitty", "kitty"),
        "alacritty": ("Alacritty", "alacritty"),
    }
    display_name = display_names[terminal_id]
    app_name, exe_name = app_names[terminal_id]
    app_cands = (
        (macos_app_candidates_fn or _macos_app_candidates)(app_name, exe_name)
        if plat == "darwin"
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
        if resolved is None:
            found = resolver(terminal_id)
            if found:
                raw_path = Path(found)
                resolved = raw_path.resolve()

    if resolved is None:
        return TerminalAdapter(
            terminal_id=terminal_id,
            display_name=display_name,
            binary_path=None,
            tarball_path=tarball_path,
            skip_reason=f"{terminal_id} executable not found on PATH or standard install paths",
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
    """Compile a tiny CLOCK_MONOTONIC sentinel writer if a C compiler exists, else Python."""
    c_file = work_dir / "clock_ns.c"
    bin_file = work_dir / "clock_ns"
    c_file.write_text(_CLOCK_HELPER_C, encoding="utf-8")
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
    """Measure binary, bundle/prefix (or Linux package footprint), and tarball sizes."""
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
        "bundle_or_prefix_path": str(adapter.bundle_or_prefix_path) if adapter.bundle_or_prefix_path else None,
        "bundle_or_prefix_source": bundle_source,
        "bundle_or_prefix_bytes": bundle_bytes,
        "bundle_or_prefix_mib": bundle_mib,
        "tarball_path": str(adapter.tarball_path) if adapter.tarball_path else None,
        "tarball_bytes": tar_art["size_bytes"] if tar_art else None,
        "tarball_mib": tar_art["size_mib"] if tar_art else None,
    }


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
    """Measure cold and warm startup latency via child-shell ready sentinel timestamping."""
    assert adapter.binary_path is not None
    clock_cmd = _prepare_clock_helper(work_dir)
    clock_shell_cmd = f'{shlex.join(clock_cmd)} "$1"'
    target_paths = bench.resolve_binary_and_libs(adapter.binary_path)
    cache_eviction: dict[str, Any] | None = None

    def _run_once(tag: str, drop_cache: bool) -> tuple[float | None, float, int]:
        nonlocal cache_eviction
        sentinel = work_dir / f"sentinel-{tag}.txt"
        if sentinel.exists():
            sentinel.unlink()
        if drop_cache and target_paths:
            cache_eviction = bench.drop_file_page_cache(target_paths)
        child_cmd = ["/bin/sh", "-c", clock_shell_cmd, "bench-ready", str(sentinel)]
        cmd = adapter.build_launch_cmd(child_cmd, config_path)
        t0_ns = monotonic_now_ns()
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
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
        return ready_ms, lifecycle_ms, rc

    cold_ready_ms: list[float] = []
    cold_lifecycle_ms: list[float] = []
    for i in range(max(0, cold_runs)):
        r_ms, l_ms, _ = _run_once(f"cold-{i}", drop_cache=True)
        cold_ready_ms.append(r_ms if r_ms is not None else l_ms)
        cold_lifecycle_ms.append(l_ms)

    for i in range(max(0, warmup_runs)):
        _run_once(f"warmup-{i}", drop_cache=False)

    warm_ready_ms: list[float] = []
    warm_lifecycle_ms: list[float] = []
    for i in range(max(0, warm_runs)):
        r_ms, l_ms, _ = _run_once(f"warm-{i}", drop_cache=False)
        warm_ready_ms.append(r_ms if r_ms is not None else l_ms)
        warm_lifecycle_ms.append(l_ms)

    return {
        "status": "ok",
        "method": "child_ready_sentinel_clock_monotonic",
        "cache_eviction": cache_eviction,
        "startup_cold": bench.summarize_ms(cold_ready_ms),
        "startup_warm": bench.summarize_ms(warm_ready_ms),
        "startup_cold_lifecycle": bench.summarize_ms(cold_lifecycle_ms),
        "startup_warm_lifecycle": bench.summarize_ms(warm_lifecycle_ms),
    }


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
    res = subprocess.run(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout_sec,
        check=False,
    )
    if res.returncode != 0 or not out_file.is_file():
        err_msg = (res.stderr or "").strip()[:240]
        return {
            "status": "failed",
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
        workloads[name] = {
            "bytes": meta["bytes"],
            "mib": meta["mib"],
            "sha256": meta["sha256"],
            "median_mib_per_sec": mib_per_sec,
            **summary,
        }

    return {
        "status": "ok",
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
    """Measure idle and post-100k-line scrollback process-tree memory footprint."""
    mem_dir = work_dir / f"mem_{adapter.terminal_id}"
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
    try:
        deadline = time.monotonic() + timeout_sec
        while not idle_ready.exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not idle_ready.exists():
            return {
                "status": "failed",
                "skip_reason": f"{adapter.terminal_id} did not reach idle_ready (rc={proc.poll()})",
                "idle": None,
                "post_100k_scrollback": None,
            }
        idle_snap = bench.sample_process_tree(proc.pid)
        go_scroll.write_text("go\n", encoding="utf-8")

        while not scroll_ready.exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        if not scroll_ready.exists():
            return {
                "status": "failed",
                "skip_reason": f"{adapter.terminal_id} did not finish 100k scrollback (rc={proc.poll()})",
                "idle": idle_snap,
                "post_100k_scrollback": None,
            }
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
        "idle": idle_snap,
        "post_100k_scrollback": scroll_snap,
        "scrollback_delta_rss_kb": delta_rss_kb,
        "scrollback_delta_pss_kb": delta_pss_kb,
    }


def _platform_key() -> str:
    if sys.platform == "darwin":
        return "macos"
    if sys.platform.startswith("linux"):
        return "linux"
    return sys.platform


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
    cols: int = 120,
    rows: int = 40,
    witty_bin: Path | None = None,
    witty_prefix: Path | None = None,
    witty_tarball: Path | None = None,
    witty_bench_bin: Path | None = None,
    ghostty_bin: Path | None = None,
    kitty_bin: Path | None = None,
    alacritty_bin: Path | None = None,
    witty_repo: str = "witty-terminal/witty",
    witty_ref: str = "master",
    witty_commit: str | None = None,
) -> dict[str, Any]:
    """Run the full head-to-head terminal benchmark suite on the current host."""
    selected = terminals or list(TERMINAL_ORDER)
    env_info = bench.collect_environment(
        sample_sizes={
            "startup_cold_runs": cold_runs,
            "startup_warmup_runs": warmup_runs,
            "startup_warm_runs": runs,
            "vt_runs": vt_runs,
            "vt_warmup_runs": vt_warmup,
            "payload_scale": payload_scale,
            "cols": cols,
            "rows": rows,
        }
    )
    plat_key = _platform_key()
    display = env_info["display"]

    explicit_bins = {
        "witty": witty_bin,
        "ghostty": ghostty_bin,
        "kitty": kitty_bin,
        "alacritty": alacritty_bin,
    }
    explicit_prefixes = {"witty": witty_prefix}
    explicit_tarballs = {"witty": witty_tarball}

    caveats: list[str] = []
    if plat_key == "linux":
        if display.get("software_gl") or not display.get("available"):
            caveats.append(
                "Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; "
                "GPU rasterization numbers on Linux are software-emulated and must not be averaged with macOS."
            )
    elif plat_key == "macos":
        caveats.append(
            "macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree."
        )
        if not display.get("available"):
            caveats.append(
                f"{display.get('reason')}; GUI terminal startup, live-PTY VT throughput, "
                "and GUI memory were skipped while artifact sizes and internal witty-bench ran natively."
            )

    with tempfile.TemporaryDirectory(prefix="witty-terminal-bench-") as tmp_str:
        work_dir = Path(tmp_str)
        payloads: dict[str, dict[str, Any]] = {}
        scrollback_path: Path | None = None

        if not probe_only:
            payloads = vte_bench.materialize_payloads(
                work_dir / "payloads",
                seed=payload_seed,
                scale=payload_scale,
                rows=rows,
                cols=cols,
            )
            if display.get("available"):
                scrollback_path = work_dir / "scrollback_100k.bin"
                scrollback_path.write_bytes(
                    vte_bench.generate_scrollback_lines(100_000, seed=payload_seed)
                )

        terminal_results: dict[str, Any] = {}
        for tid in selected:
            adapter = discover_terminal(
                tid,
                explicit_bin=explicit_bins.get(tid),
                explicit_prefix=explicit_prefixes.get(tid),
                tarball_path=explicit_tarballs.get(tid),
            )
            if adapter.binary_path is None:
                terminal_results[tid] = {
                    "id": tid,
                    "name": adapter.display_name,
                    "status": "skipped",
                    "skip_reason": adapter.skip_reason,
                    "version": None,
                    "binary": None,
                    "size": None,
                    "startup_cold": bench.summarize_ms([]),
                    "startup_warm": bench.summarize_ms([]),
                    "vt_throughput": {},
                    "memory": None,
                }
                continue

            size_info = measure_terminal_size(adapter)
            if probe_only or not display.get("available"):
                reason = (
                    "probe-only mode (--probe-only)"
                    if probe_only
                    else f"display unavailable ({display.get('reason', 'no DISPLAY/WAYLAND_DISPLAY')})"
                )
                terminal_results[tid] = {
                    "id": tid,
                    "name": adapter.display_name,
                    "status": "skipped",
                    "skip_reason": reason,
                    "version": adapter.version,
                    "binary": str(adapter.binary_path),
                    "size": size_info,
                    "startup_cold": bench.summarize_ms([]),
                    "startup_warm": bench.summarize_ms([]),
                    "vt_throughput": {},
                    "memory": None,
                }
                continue

            cfg_path = adapter.build_config(work_dir, cols=cols, rows=rows)
            try:
                startup = measure_terminal_startup(
                    adapter,
                    cfg_path,
                    work_dir,
                    cold_runs=cold_runs,
                    warmup_runs=warmup_runs,
                    warm_runs=runs,
                )
            except (RuntimeError, TimeoutError, OSError) as exc:
                err_text = str(exc)
                is_headless_nsgl = plat_key == "macos" and (
                    "NSGL: Failed to find a suitable pixel format" in err_text
                    or "timed out" in err_text
                )
                terminal_results[tid] = {
                    "id": tid,
                    "name": adapter.display_name,
                    "status": "skipped" if is_headless_nsgl else "failed",
                    "skip_reason": (
                        f"headless macOS WindowServer/NSGL unavailable: {err_text}"
                        if is_headless_nsgl
                        else err_text
                    ),
                    "version": adapter.version,
                    "binary": str(adapter.binary_path),
                    "size": size_info,
                    "startup_cold": bench.summarize_ms([]),
                    "startup_warm": bench.summarize_ms([]),
                    "vt_throughput": {},
                    "memory": None,
                }
                continue

            vt_res = measure_terminal_vt_throughput(
                adapter,
                cfg_path,
                payloads,
                work_dir,
                runs=vt_runs,
                warmup=vt_warmup,
            )
            assert scrollback_path is not None
            mem_res = measure_terminal_memory(
                adapter,
                cfg_path,
                scrollback_path,
                work_dir,
            )

            terminal_results[tid] = {
                "id": tid,
                "name": adapter.display_name,
                "status": "ok",
                "skip_reason": None,
                "version": adapter.version,
                "binary": str(adapter.binary_path),
                "size": size_info,
                "startup_cold": startup["startup_cold"],
                "startup_warm": startup["startup_warm"],
                "startup_cold_lifecycle": startup["startup_cold_lifecycle"],
                "startup_warm_lifecycle": startup["startup_warm_lifecycle"],
                "cache_eviction": startup["cache_eviction"],
                "vt_throughput": vt_res.get("workloads", {}),
                "vt_throughput_status": vt_res.get("status"),
                "memory": mem_res,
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
                "status": "skipped",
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

    platform_entry = {
        "status": "ok",
        "skip_reason": None,
        "environment": env_info,
        "terminals": terminal_results,
        "witty_internal_bench": internal_bench,
        "caveats": caveats,
    }

    platforms = {
        "linux": platform_entry if plat_key == "linux" else {
            "status": "skipped",
            "skip_reason": f"not measured on host OS ({plat_key})",
            "terminals": {},
        },
        "macos": platform_entry if plat_key == "macos" else {
            "status": "skipped",
            "skip_reason": f"not measured on host OS ({plat_key})",
            "terminals": {},
        },
    }

    return {
        "schema_version": bench.SCHEMA_VERSION,
        "generated_at": env_info["timestamp_utc"],
        "metadata": {
            "generator": "witty-terminal/benchmarks",
            "witty_repo": witty_repo,
            "witty_ref": witty_ref,
            "witty_commit": witty_commit,
            "payload_seed": payload_seed,
            "payload_scale": payload_scale,
            "grid": {"cols": cols, "rows": rows},
            "payloads": payload_manifest,
            "sample_sizes": env_info["sample_sizes"],
        },
        "platforms": platforms,
        "caveats": caveats,
    }


def write_csv_summary(report: dict[str, Any], csv_path: Path) -> None:
    """Write flat CSV rows from a Schema 3.0.0 report."""
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "platform",
        "terminal",
        "status",
        "version",
        "binary_bytes",
        "bundle_or_prefix_bytes",
        "startup_cold_p50_ms",
        "startup_warm_p50_ms",
        "startup_warm_p95_ms",
        "vt_dense_ascii_mib_s",
        "vt_sgr_color_flood_mib_s",
        "vt_unicode_grapheme_mib_s",
        "vt_alt_screen_tui_mib_s",
        "mem_idle_rss_mib",
        "mem_idle_pss_mib",
        "mem_100k_rss_mib",
        "mem_100k_pss_mib",
    ]
    with csv_path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames)
        writer.writeheader()
        for plat_name, plat in report.get("platforms", {}).items():
            for tid, entry in (plat.get("terminals") or {}).items():
                sz = entry.get("size") or {}
                vt = entry.get("vt_throughput") or {}
                mem = entry.get("memory") or {}
                idle = mem.get("idle") or {}
                post = mem.get("post_100k_scrollback") or {}
                writer.writerow(
                    {
                        "platform": plat_name,
                        "terminal": tid,
                        "status": entry.get("status"),
                        "version": entry.get("version"),
                        "binary_bytes": sz.get("binary_bytes"),
                        "bundle_or_prefix_bytes": sz.get("bundle_or_prefix_bytes"),
                        "startup_cold_p50_ms": (entry.get("startup_cold") or {}).get("p50_ms"),
                        "startup_warm_p50_ms": (entry.get("startup_warm") or {}).get("p50_ms"),
                        "startup_warm_p95_ms": (entry.get("startup_warm") or {}).get("p95_ms"),
                        "vt_dense_ascii_mib_s": (vt.get("dense_ascii") or {}).get("median_mib_per_sec"),
                        "vt_sgr_color_flood_mib_s": (vt.get("sgr_color_flood") or {}).get("median_mib_per_sec"),
                        "vt_unicode_grapheme_mib_s": (vt.get("unicode_grapheme") or {}).get("median_mib_per_sec"),
                        "vt_alt_screen_tui_mib_s": (vt.get("alt_screen_tui") or {}).get("median_mib_per_sec"),
                        "mem_idle_rss_mib": idle.get("total_rss_mib"),
                        "mem_idle_pss_mib": idle.get("total_pss_mib"),
                        "mem_100k_rss_mib": post.get("total_rss_mib"),
                        "mem_100k_pss_mib": post.get("total_pss_mib"),
                    }
                )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--terminal",
        action="append",
        choices=TERMINAL_ORDER,
        help="Restrict to specific terminal(s); defaults to all four",
    )
    ap.add_argument("--probe-only", action="store_true", help="Probe availability without executing terminals")
    ap.add_argument("--runs", type=int, default=10, help="Warm startup runs (>= 10 recommended)")
    ap.add_argument("--cold-runs", type=int, default=1, help="Cold startup runs")
    ap.add_argument("--warmup", type=int, default=1, help="Startup warmup runs")
    ap.add_argument("--vt-runs", type=int, default=5, help="VT throughput measured runs")
    ap.add_argument("--vt-warmup", type=int, default=1, help="VT throughput warmup runs")
    ap.add_argument("--payload-scale", type=float, default=1.0, help="Scale factor for VT payloads")
    ap.add_argument("--seed", type=int, default=vte_bench.DEFAULT_SEED, help="Deterministic PRNG seed")
    ap.add_argument("--cols", type=int, default=120, help="Terminal columns")
    ap.add_argument("--rows", type=int, default=40, help="Terminal rows")
    ap.add_argument("--witty-bin", type=Path, default=None)
    ap.add_argument("--witty-prefix", type=Path, default=None)
    ap.add_argument("--witty-tarball", type=Path, default=None)
    ap.add_argument("--witty-bench-bin", type=Path, default=None)
    ap.add_argument("--ghostty-bin", type=Path, default=None)
    ap.add_argument("--kitty-bin", type=Path, default=None)
    ap.add_argument("--alacritty-bin", type=Path, default=None)
    ap.add_argument("--witty-repo", default="witty-terminal/witty")
    ap.add_argument("--witty-ref", default="master")
    ap.add_argument("--witty-commit", default=None)
    ap.add_argument("--output", type=Path, default=None, help="Output JSON path")
    ap.add_argument("--md-out", type=Path, default=None, help="Output Markdown path")
    ap.add_argument("--csv-out", type=Path, default=None, help="Output CSV path")
    a = ap.parse_args(argv)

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
        cols=a.cols,
        rows=a.rows,
        witty_bin=a.witty_bin,
        witty_prefix=a.witty_prefix,
        witty_tarball=a.witty_tarball,
        witty_bench_bin=a.witty_bench_bin,
        ghostty_bin=a.ghostty_bin,
        kitty_bin=a.kitty_bin,
        alacritty_bin=a.alacritty_bin,
        witty_repo=a.witty_repo,
        witty_ref=a.witty_ref,
        witty_commit=a.witty_commit,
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
