#!/usr/bin/env python3
"""Unit tests for terminal_bench.py (Schema 4.0.0, counterbalancing, adapters, suites)."""

from __future__ import annotations

import json
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_DIR))

import bench  # noqa: E402
import generate_report as gr  # noqa: E402
import terminal_bench as tb  # noqa: E402
import vte_bench  # noqa: E402


MOCK_TERMINAL_SCRIPT = r"""#!/usr/bin/env python3
import fcntl
import os
import pty
import select
import subprocess
import sys
import termios

argv = sys.argv[1:]
if argv == ["--version"]:
    print("mock-term 1.0.0")
    raise SystemExit(0)

# Support --screenshot=<path> for witty mock first-frame test
screenshot_path = None
filtered = []
for a in argv:
    if a.startswith("--screenshot="):
        screenshot_path = a.split("=", 1)[1]
    else:
        filtered.append(a)
argv = filtered

cmd = []
i = 0
while i < len(argv):
    arg = argv[i]
    if arg == "-e":
        cmd = argv[i + 1 :]
        break
    if arg in ("--config", "--config-file"):
        i += 2
        continue
    if arg.startswith("--"):
        i += 1
        continue
    cmd = argv[i:]
    break

if screenshot_path:
    with open(screenshot_path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n" + b"\x00" * 32)
    res = subprocess.run(cmd, check=False)
    raise SystemExit(res.returncode)

master_fd, slave_fd = pty.openpty()

def _setup_tty():
    os.setsid()
    fcntl.ioctl(slave_fd, termios.TIOCSCTTY, 0)

proc = subprocess.Popen(
    cmd,
    stdin=slave_fd,
    stdout=slave_fd,
    stderr=slave_fd,
    preexec_fn=_setup_tty,
    close_fds=True,
)
os.close(slave_fd)

buf = bytearray()
while True:
    r, _, _ = select.select([master_fd], [], [], 0.05)
    if r:
        try:
            data = os.read(master_fd, 65536)
        except OSError:
            break
        if not data:
            break
        buf.extend(data)
        while b"\x1b[5n" in buf:
            idx = buf.index(b"\x1b[5n")
            del buf[: idx + 4]
            os.write(master_fd, b"\x1b[0n")
    elif proc.poll() is not None:
        break

os.close(master_fd)
raise SystemExit(proc.wait())
"""


class CounterbalancingAndAdapterTests(unittest.TestCase):
    def test_counterbalanced_schedule_is_deterministic_and_balanced(self):
        terms = ["witty", "ghostty", "kitty", "alacritty"]
        s1 = tb.generate_counterbalanced_schedule(terms, 8, seed=20260401, phase="warm")
        s2 = tb.generate_counterbalanced_schedule(terms, 8, seed=20260401, phase="warm")
        s3 = tb.generate_counterbalanced_schedule(terms, 8, seed=999999, phase="warm")
        self.assertEqual(s1, s2)
        self.assertNotEqual(s1, s3)
        self.assertEqual(len(s1), 8)

        # Across 8 blocks (2 Latin-square cycles of 4), each terminal appears at each position twice
        pos_counts = {tid: [0, 0, 0, 0] for tid in terms}
        for blk in s1:
            for pos, tid in enumerate(blk["order"]):
                pos_counts[tid][pos] += 1
        for tid in terms:
            self.assertEqual(pos_counts[tid], [2, 2, 2, 2])

    def test_missing_terminal_returns_skip_reason(self):
        adapter = tb.discover_terminal("ghostty", which_fn=lambda _n: None, platform_name="linux")
        self.assertIsNone(adapter.binary_path)
        self.assertIn("not found", adapter.skip_reason or "")

    def test_windows_discovery_and_launch_cmd(self):
        with tempfile.TemporaryDirectory() as tmp:
            exe = Path(tmp) / "Witty" / "bin" / "witty.exe"
            exe.parent.mkdir(parents=True)
            exe.write_bytes(b"MZ")
            exe.chmod(0o755)
            adapter = tb.discover_terminal(
                "witty",
                which_fn=lambda _n: None,
                platform_name="windows",
                windows_app_candidates_fn=lambda tid: [exe] if tid == "witty" else [],
            )
            self.assertEqual(adapter.binary_path, exe.resolve())
            self.assertEqual(adapter.bundle_or_prefix_path, (Path(tmp) / "Witty").resolve())
            cfg = adapter.build_config(Path(tmp))
            cmd = adapter.build_launch_cmd(["cmd.exe", "/c", "echo"], cfg, platform_name="windows")
            self.assertEqual(cmd[0], str(exe.resolve()))
            self.assertIn("-e", cmd)

    def test_macos_app_bundle_and_wrapper_resolution(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            app_exe = tmp_dir / "kitty.app" / "Contents" / "MacOS" / "kitty"
            app_exe.parent.mkdir(parents=True)
            app_exe.write_bytes(b"#!/bin/sh\necho kitty 0.45.0\n" + b"X" * 4096)
            app_exe.chmod(0o755)

            shim = tmp_dir / "kitty-shim"
            shim.write_text(f'#!/bin/sh\nexec "{app_exe}" "$@"\n', encoding="utf-8")
            shim.chmod(0o755)

            adapter = tb.discover_terminal(
                "kitty",
                which_fn=lambda name: str(shim) if name == "kitty" else None,
                platform_name="darwin",
                macos_app_candidates_fn=lambda _a, _e: [app_exe],
            )
            self.assertEqual(adapter.binary_path, app_exe.resolve())
            self.assertEqual(adapter.bundle_or_prefix_path, (tmp_dir / "kitty.app").resolve())
            sz = tb.measure_terminal_size(adapter)
            self.assertGreater(sz["binary_bytes"], 4096)

    def test_shared_system_prefix_is_never_walked_as_bundle_prefix(self):
        self.assertIsNone(tb._infer_bundle_or_prefix(Path("/usr/bin/ghostty"), None))
        self.assertIsNone(tb._infer_bundle_or_prefix(Path("/usr/local/bin/kitty"), None))
        self.assertIsNone(tb._infer_bundle_or_prefix(Path("/opt/homebrew/bin/alacritty"), None))

    def test_scrollback_safety_gate_blocks_unsafe_tier(self):
        small_env = {
            "ram_available_bytes": 512 * 1024 * 1024,
            "ram_total_bytes": 1024 * 1024 * 1024,
            "cgroup": {"memory_max_bytes": 512 * 1024 * 1024},
        }
        safe_1k, _ = tb.check_scrollback_tier_safety(1_000, small_env)
        safe_10m, reason_10m = tb.check_scrollback_tier_safety(10_000_000, small_env)
        self.assertTrue(safe_1k)
        self.assertFalse(safe_10m)
        self.assertIn("insufficient effective memory", reason_10m or "")


class MockPtyExecutionAndSuiteTests(unittest.TestCase):
    def test_mock_terminal_executes_v4_suites_end_to_end(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            mock_bin = tmp_dir / "bin" / "witty"
            mock_bin.parent.mkdir(parents=True)
            mock_bin.write_text(MOCK_TERMINAL_SCRIPT, encoding="utf-8")
            mock_bin.chmod(mock_bin.stat().st_mode | stat.S_IXUSR)

            adapter = tb.discover_terminal("witty", explicit_bin=mock_bin, explicit_prefix=tmp_dir)
            cfg = adapter.build_config(tmp_dir)

            startup = tb.measure_terminal_startup(
                adapter, cfg, tmp_dir, cold_runs=1, warmup_runs=1, warm_runs=2
            )
            self.assertEqual(startup["status"], "ok")
            self.assertEqual(startup["classification"], "PASS")
            self.assertEqual(startup["startup_warm"]["n"], 2)

            ff = tb.measure_terminal_first_frame(adapter, cfg, tmp_dir, runs=2, warmup=1)
            self.assertEqual(ff["status"], "ok")
            self.assertEqual(ff["classification"], "PASS")
            self.assertEqual(ff["distribution"]["n"], 2)

            ghost = tb.TerminalAdapter("ghostty", "Ghostty", mock_bin)
            ff_ghost = tb.measure_terminal_first_frame(ghost, cfg, tmp_dir)
            self.assertEqual(ff_ghost["classification"], "UNSUPPORTED")

            payloads = vte_bench.materialize_payloads(tmp_dir / "payloads", scale=0.001)
            vt = tb.measure_terminal_vt_throughput(
                adapter, cfg, payloads, tmp_dir, runs=2, warmup=1
            )
            self.assertEqual(vt["status"], "ok")
            for name in payloads:
                wl = vt["workloads"][name]
                self.assertEqual(wl["classification"], "PASS")
                self.assertEqual(wl["n"], 2)

            idle_pwr = tb.measure_terminal_idle_power(
                adapter, cfg, tmp_dir, idle_settle_ms=150, window_sec=0.25
            )
            self.assertEqual(idle_pwr["status"], "ok")
            self.assertEqual(idle_pwr["classification"], "PASS")
            self.assertGreaterEqual(idle_pwr["cpu_pct"], 0.0)

            scroll_path = tmp_dir / "scrollback.bin"
            vte_bench.write_scrollback_lines(scroll_path, lines=200)
            mem = tb.measure_terminal_memory(
                adapter, cfg, scroll_path, tmp_dir, idle_settle_ms=150
            )
            self.assertEqual(mem["status"], "ok")
            self.assertEqual(mem["classification"], "PASS")

            # Test frame pacing trace parser + software GL honest UNSUPPORTED
            trace_file = tmp_dir / "trace.json"
            trace_file.write_text(
                json.dumps(
                    {
                        "target_hz": 60.0,
                        "frame_intervals_ms": [16.5, 16.7, 16.6, 28.0, 16.4],
                        "input_to_photon_ms": [8.1, 9.2, 8.7],
                    }
                ),
                encoding="utf-8",
            )
            fp_ok = tb.measure_terminal_frame_pacing(
                adapter, {"available": True, "software_gl": False}, frame_trace_path=trace_file
            )
            self.assertEqual(fp_ok["classification"], "PASS")
            self.assertEqual(fp_ok["jank_pct"], 20.0)
            self.assertEqual(fp_ok["frame_intervals"]["p99_ms"], 28.0)

            fp_sw = tb.measure_terminal_frame_pacing(
                adapter, {"available": True, "gui_window_available": True, "software_gl": True}
            )
            self.assertEqual(fp_sw["classification"], "UNSUPPORTED")

    def test_probe_only_emits_valid_schema_v4(self):
        report = tb.run_suite(probe_only=True, payload_scale=0.001)
        gr.validate_schema_v4(report)
        self.assertEqual(report["schema_version"], "4.0.0")
        for plat_key in ("linux", "macos", "windows"):
            self.assertIn(plat_key, report["platforms"])

    def test_headless_darwin_blocks_gui_but_runs_offscreen_metal_screenshot_and_witty_bench(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            app_exe = tmp_dir / "Witty.app" / "Contents" / "MacOS" / "witty"
            app_exe.parent.mkdir(parents=True)
            app_exe.write_text(MOCK_TERMINAL_SCRIPT, encoding="utf-8")
            app_exe.chmod(0o755)

            wb = tmp_dir / "witty-bench"
            wb.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            wb.chmod(0o755)

            headless_disp = {
                "available": False,
                "gui_window_available": False,
                "offscreen_metal_supported": True,
                "kind": "aqua_no_display",
                "manager": "Aqua",
                "active_displays": 0,
                "gl_renderer": "Apple M1 (Virtual)",
                "software_gl": False,
                "reason": "macOS Aqua session has 0 active CoreGraphics displays",
            }
            fake_env = {
                "timestamp_utc": "2026-12-26T00:00:00+00:00",
                "hostname": "mac-runner",
                "os": "Darwin",
                "os_release": "24.0.0",
                "kernel": "Darwin 24.0.0",
                "platform": "macOS-15-arm64",
                "arch": "arm64",
                "cpu_model": "Apple M1",
                "cpu_count": 3,
                "ram_total_bytes": 7 * 1024**3,
                "ram_total_mib": 7168.0,
                "ram_available_bytes": 5 * 1024**3,
                "ram_available_mib": 5120.0,
                "python": "3.14.0",
                "gnu_time_present": False,
                "display": headless_disp,
                "cgroup": {"cgroup_throttled": False, "throttle_reasons": []},
                "cgroup_throttled": False,
                "cache_semantics": bench.cache_eviction_semantics("darwin"),
                "compiler": "Apple clang",
                "v_version": "V 0.5.3",
                "witty_commit": "deadbeef",
                "witty_git_dirty": False,
                "build_flags": [],
                "sample_sizes": {},
            }
            with (
                mock.patch.object(tb, "_platform_key", return_value="macos"),
                mock.patch.object(tb.bench, "collect_environment", return_value=fake_env),
            ):
                report = tb.run_suite(
                    terminals=["witty"],
                    runs=2,
                    cold_runs=1,
                    warmup_runs=1,
                    vt_runs=1,
                    vt_warmup=0,
                    payload_scale=0.001,
                    witty_bin=app_exe,
                    witty_prefix=tmp_dir / "Witty.app",
                    witty_bench_bin=wb,
                )

            gr.validate_schema_v4(report)
            mac_plat = report["platforms"]["macos"]
            self.assertEqual(mac_plat["status"], "ok")
            witty_entry = mac_plat["terminals"]["witty"]
            self.assertEqual(witty_entry["status"], "blocked")
            self.assertEqual(witty_entry["classification"], "BLOCKED")
            self.assertEqual(witty_entry["first_frame"]["status"], "ok")
            self.assertEqual(witty_entry["first_frame"]["classification"], "PASS")
            self.assertEqual(witty_entry["frame_pacing"]["classification"], "BLOCKED")
            self.assertEqual(mac_plat["witty_internal_bench"]["status"], "ok")


if __name__ == "__main__":
    unittest.main()
