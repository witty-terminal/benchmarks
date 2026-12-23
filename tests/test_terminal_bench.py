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


if __name__ == "__main__":
    unittest.main()
