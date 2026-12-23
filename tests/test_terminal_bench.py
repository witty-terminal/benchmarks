#!/usr/bin/env python3
"""Unit tests for terminal_bench.py (adapters, mock PTY DSR, startup, memory, probe)."""

from __future__ import annotations

import stat
import sys
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_DIR))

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

# Parse -e <cmd...> or kitty-style direct args after --config <file>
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


class AdapterDiscoveryAndCommandTests(unittest.TestCase):
    def test_missing_terminal_returns_skip_reason(self):
        adapter = tb.discover_terminal("ghostty", which_fn=lambda _n: None, platform_name="linux")
        self.assertIsNone(adapter.binary_path)
        self.assertIn("not found", adapter.skip_reason or "")

    def test_macos_app_bundle_inferred_from_binary_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            app_dir = Path(tmp) / "Witty.app" / "Contents" / "MacOS"
            app_dir.mkdir(parents=True)
            exe = app_dir / "witty"
            exe.write_text("#!/bin/sh\necho witty 0.0.8\n", encoding="utf-8")
            exe.chmod(exe.stat().st_mode | stat.S_IXUSR)

            adapter = tb.discover_terminal("witty", explicit_bin=exe, platform_name="darwin")
            self.assertEqual(adapter.binary_path, exe.resolve())
            self.assertEqual(adapter.bundle_or_prefix_path, (Path(tmp) / "Witty.app").resolve())

    def test_macos_wrapper_script_resolves_to_real_app_macho_binary(self):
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

    def test_linux_system_package_size_counts_only_package_files_and_subdirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            usr_bin = root / "usr" / "bin"
            usr_lib_kitty = root / "usr" / "lib" / "kitty"
            usr_share_other = root / "usr" / "share" / "unrelated-huge-pkg"
            usr_bin.mkdir(parents=True)
            usr_lib_kitty.mkdir(parents=True)
            usr_share_other.mkdir(parents=True)

            kitty_bin = usr_bin / "kitty"
            kitty_bin.write_bytes(b"A" * 1000)
            kitty_so = usr_lib_kitty / "fast_data_types.so"
            kitty_so.write_bytes(b"B" * 5000)
            (usr_share_other / "huge.bin").write_bytes(b"Z" * 50000)

            res = tb.measure_linux_system_package(
                kitty_bin,
                "kitty",
                dpkg_query_fn=lambda _p: "kitty",
                dpkg_list_fn=lambda _pkg: [kitty_bin, kitty_so],
            )
            self.assertIsNotNone(res)
            assert res is not None
            self.assertEqual(res["source"], "dpkg:kitty")
            self.assertEqual(res["size_bytes"], 6000)
            self.assertEqual(res["file_count"], 2)

            # Fallback without dpkg still excludes unrelated directories under /usr.
            res_fallback = tb.measure_linux_system_package(
                kitty_bin,
                "kitty",
                dpkg_query_fn=lambda _p: None,
                dpkg_list_fn=lambda _pkg: [],
            )
            self.assertIsNotNone(res_fallback)
            assert res_fallback is not None
            self.assertEqual(res_fallback["source"], "binary_and_subdirs")
            self.assertEqual(res_fallback["size_bytes"], 6000)

    def test_build_launch_cmd_handles_linux_and_macos_quirks(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            fake = tmp_dir / "bin"
            fake.write_text("#!/bin/sh\n", encoding="utf-8")
            fake.chmod(0o755)

            ghostty = tb.TerminalAdapter("ghostty", "Ghostty", fake)
            cfg = ghostty.build_config(tmp_dir)
            linux_cmd = ghostty.build_launch_cmd(["/bin/sh"], cfg, platform_name="linux")
            mac_cmd = ghostty.build_launch_cmd(["/bin/sh"], cfg, platform_name="darwin")
            self.assertIn("--gtk-single-instance=false", linux_cmd)
            self.assertNotIn("--gtk-single-instance=false", mac_cmd)

            kitty = tb.TerminalAdapter("kitty", "Kitty", fake)
            k_cfg = kitty.build_config(tmp_dir)
            k_cmd = kitty.build_launch_cmd(["/bin/sh"], k_cfg)
            self.assertEqual(k_cmd[:3], [str(fake), "--config", str(k_cfg)])
            self.assertNotIn("-e", k_cmd)


class MockPtyExecutionTests(unittest.TestCase):
    def test_mock_terminal_executes_startup_vt_and_memory_end_to_end(self):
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
            self.assertEqual(startup["startup_cold"]["n"], 1)
            self.assertEqual(startup["startup_warm"]["n"], 2)

            payloads = vte_bench.materialize_payloads(tmp_dir / "payloads", scale=0.001)
            vt = tb.measure_terminal_vt_throughput(
                adapter, cfg, payloads, tmp_dir, runs=2, warmup=1
            )
            self.assertEqual(vt["status"], "ok")
            for name in payloads:
                wl = vt["workloads"][name]
                self.assertEqual(wl["n"], 2)
                self.assertGreater(wl["median_ms"], 0)
                self.assertGreater(wl["median_mib_per_sec"], 0)

            scroll_path = tmp_dir / "scrollback.bin"
            scroll_path.write_bytes(vte_bench.generate_scrollback_lines(200))
            mem = tb.measure_terminal_memory(
                adapter, cfg, scroll_path, tmp_dir, idle_settle_ms=150
            )
            self.assertEqual(mem["status"], "ok")
            self.assertEqual(mem["idle"]["status"], "ok")
            self.assertEqual(mem["post_100k_scrollback"]["status"], "ok")

    def test_probe_only_emits_valid_schema_v3_with_skipped_terminals(self):
        report = tb.run_suite(probe_only=True, payload_scale=0.001)
        gr.validate_schema_v3(report)
        self.assertEqual(report["schema_version"], "3.0.0")
        for plat_key in ("linux", "macos"):
            self.assertIn(plat_key, report["platforms"])

    def test_headless_darwin_skips_gui_while_measuring_size_and_witty_bench(self):
        from unittest import mock

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            app_exe = tmp_dir / "Witty.app" / "Contents" / "MacOS" / "witty"
            app_exe.parent.mkdir(parents=True)
            app_exe.write_bytes(b"#!/bin/sh\necho Witty 1.3.0\n" + b"W" * 5000)
            app_exe.chmod(0o755)

            wb = tmp_dir / "witty-bench"
            wb.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            wb.chmod(0o755)

            headless_disp = {
                "available": False,
                "kind": "headless_background",
                "manager": "Background",
                "gl_renderer": None,
                "software_gl": False,
                "reason": "headless macOS CI runner lacks Aqua WindowServer/NSGL display session (launchctl managername=Background)",
            }
            fake_env = {
                "timestamp_utc": "2026-12-23T00:00:00+00:00",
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
                "python": "3.13.0",
                "gnu_time_present": False,
                "display": headless_disp,
                "build_flags": [],
                "sample_sizes": {},
            }
            with (
                mock.patch.object(tb, "_platform_key", return_value="macos"),
                mock.patch.object(tb.bench, "collect_environment", return_value=fake_env),
            ):
                report = tb.run_suite(
                    terminals=["witty"],
                    runs=1,
                    cold_runs=1,
                    warmup_runs=0,
                    vt_runs=1,
                    vt_warmup=0,
                    payload_scale=0.001,
                    witty_bin=app_exe,
                    witty_prefix=tmp_dir / "Witty.app",
                    witty_bench_bin=wb,
                )

            gr.validate_schema_v3(report)
            mac_plat = report["platforms"]["macos"]
            self.assertEqual(mac_plat["status"], "ok")
            witty_entry = mac_plat["terminals"]["witty"]
            self.assertEqual(witty_entry["status"], "skipped")
            self.assertIn("launchctl managername=Background", witty_entry["skip_reason"])
            self.assertGreater(witty_entry["size"]["binary_bytes"], 5000)
            self.assertEqual(mac_plat["witty_internal_bench"]["status"], "ok")
            self.assertIn("terminal-stream:dense_ascii", mac_plat["witty_internal_bench"]["benchmarks"])


if __name__ == "__main__":
    unittest.main()
