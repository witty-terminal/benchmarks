#!/usr/bin/env python3
"""Unit tests for bench.py."""

from __future__ import annotations

import json
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_DIR))

import bench  # noqa: E402


class StatsTests(unittest.TestCase):
    def test_percentile_nearest_rank(self):
        vals = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0]
        self.assertEqual(bench.percentile(vals, 50), 50.0)
        self.assertEqual(bench.percentile(vals, 95), 100.0)
        self.assertEqual(bench.percentile(vals, 90), 90.0)

    def test_summarize_latencies_computes_all_fields(self):
        summary = bench.summarize_latencies([0.010, 0.020, 0.030, 0.040])
        self.assertEqual(summary["n"], 4)
        self.assertEqual(summary["min_ms"], 10.0)
        self.assertEqual(summary["p50_ms"], 25.0)
        self.assertEqual(summary["median_ms"], 25.0)
        self.assertEqual(summary["p95_ms"], 40.0)
        self.assertEqual(summary["max_ms"], 40.0)
        self.assertEqual(summary["mean_ms"], 25.0)
        self.assertGreater(summary["stdev_ms"], 0.0)
        self.assertEqual(summary["samples_ms"], [10.0, 20.0, 30.0, 40.0])

    def test_summarize_empty_returns_none_fields(self):
        summary = bench.summarize_latencies([])
        self.assertEqual(summary["n"], 0)
        self.assertIsNone(summary["median_ms"])
        self.assertIsNone(summary["p50_ms"])
        self.assertEqual(summary["samples_ms"], [])


class ProcAndMacosMemoryTests(unittest.TestCase):
    def test_parse_proc_stat_handles_spaces_and_parens(self):
        line = "4321 (witty (GPU) worker) S 1234 4321 4321 0 -1 4194304 10 0 0 0"
        self.assertEqual(bench.parse_proc_stat(line), (4321, 1234, "witty (GPU) worker"))

    def test_linux_process_tree_sums_descendants_and_falls_back_to_vmrss(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = Path(tmp)
            p1 = proc / "100"
            p1.mkdir()
            (p1 / "stat").write_text("100 (witty) S 1 100 0 0 0\n")
            (p1 / "smaps_rollup").write_text("0000-1000 ---p 0 0:0 0 [rollup]\nRss: 20000 kB\nPss: 15000 kB\n")

            p2 = proc / "101"
            p2.mkdir()
            (p2 / "stat").write_text("101 (sh) S 100 101 0 0 0\n")
            (p2 / "status").write_text("Name:\tsh\nVmRSS:\t   4096 kB\n")

            p3 = proc / "999"
            p3.mkdir()
            (p3 / "stat").write_text("999 (other) S 1 999 0 0 0\n")
            (p3 / "smaps_rollup").write_text("Rss: 99999 kB\nPss: 99999 kB\n")

            tree = bench.collect_linux_process_tree(100, proc_root=proc)
            self.assertEqual(tree["status"], "ok")
            self.assertEqual(tree["method"], "linux_proc_smaps_rollup_with_status_fallback")
            self.assertEqual(tree["process_count"], 2)
            self.assertEqual(tree["total_pss_kb"], 15000)
            self.assertEqual(tree["total_rss_kb"], 24096)
            self.assertEqual([p["comm"] for p in tree["processes"]], ["witty", "sh"])

    def test_macos_unprivileged_ps_process_tree(self):
        ps_out = (
            "  200     1  42000 /Applications/Witty.app/Contents/MacOS/witty\n"
            "  201   200   3072 /bin/sh\n"
            "  999     1  88000 /usr/sbin/syslogd\n"
        )
        tree = bench.collect_macos_process_tree(200, ps_output=ps_out)
        self.assertEqual(tree["status"], "ok")
        self.assertEqual(tree["method"], "macos_ps_rss")
        self.assertEqual(tree["process_count"], 2)
        self.assertEqual(tree["total_rss_kb"], 45072)
        self.assertIsNone(tree["total_pss_kb"])
        self.assertEqual([p["comm"] for p in tree["processes"]], ["witty", "sh"])


class DisplayAndCacheTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform.startswith("linux"), "Linux only")
    def test_posix_fadvise_dontneed_on_temp_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "sample.bin"
            f.write_bytes(b"hello" * 1024)
            res = bench.drop_file_page_cache([f])
            self.assertTrue(res["supported"])
            self.assertEqual(res["files_evicted"], 1)

    @unittest.skipUnless(sys.platform.startswith("linux"), "Linux display test")
    def test_detect_display_identifies_software_gl(self):
        disp = bench.detect_display({"DISPLAY": ":99", "LIBGL_ALWAYS_SOFTWARE": "1"})
        self.assertTrue(disp["available"])
        self.assertEqual(disp["kind"], "x11")
        self.assertTrue(disp["software_gl"])

        nodisp = bench.detect_display({})
        self.assertFalse(nodisp["available"])

    def test_detect_display_darwin_aqua_vs_background(self):
        aqua = bench.detect_display({}, platform_name="Darwin", darwin_manager_fn=lambda: "Aqua")
        self.assertTrue(aqua["available"])
        self.assertEqual(aqua["kind"], "cocoa_metal")
        self.assertEqual(aqua["manager"], "Aqua")

        bg = bench.detect_display({}, platform_name="Darwin", darwin_manager_fn=lambda: "Background")
        self.assertFalse(bg["available"])
        self.assertEqual(bg["kind"], "headless_background")
        self.assertIn("launchctl managername=Background", bg["reason"])

    def test_cli_emits_schema_v3(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            script = tmp_dir / "noop.sh"
            script.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            script.chmod(script.stat().st_mode | stat.S_IXUSR)
            out_json = tmp_dir / "out.json"
            out_md = tmp_dir / "out.md"

            subprocess.run(
                [
                    sys.executable,
                    str(REPO_DIR / "bench.py"),
                    str(script),
                    "--runs",
                    "3",
                    "--cold-runs",
                    "1",
                    "--warmup",
                    "1",
                    "--rss-runs",
                    "1",
                    "--label",
                    "smoke",
                    "--output",
                    str(out_json),
                    "--md-out",
                    str(out_md),
                ],
                capture_output=True,
                text=True,
                check=True,
            )
            data = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertEqual(data["schema_version"], "3.0.0")
            self.assertEqual(data["startup_warm"]["n"], 3)
            self.assertEqual(data["startup_cold"]["n"], 1)
            self.assertIn("platforms", data)
            self.assertTrue(out_md.is_file())


if __name__ == "__main__":
    unittest.main()
