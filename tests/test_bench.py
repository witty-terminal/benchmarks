#!/usr/bin/env python3
"""Unit tests for bench.py (Schema 4.0.0 stats, classifier, cgroup, OS collectors)."""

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


class StatsAndClassifierTests(unittest.TestCase):
    def test_percentile_nearest_rank(self):
        vals = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0]
        self.assertEqual(bench.percentile(vals, 50), 50.0)
        self.assertEqual(bench.percentile(vals, 95), 100.0)
        self.assertEqual(bench.percentile(vals, 99), 100.0)

    def test_summarize_latencies_computes_v4_fields_and_ci95(self):
        summary = bench.summarize_latencies([0.010, 0.020, 0.030, 0.040, 0.050])
        self.assertEqual(summary["n"], 5)
        self.assertEqual(summary["min_ms"], 10.0)
        self.assertEqual(summary["p50_ms"], 30.0)
        self.assertEqual(summary["median_ms"], 30.0)
        self.assertEqual(summary["p95_ms"], 50.0)
        self.assertEqual(summary["p99_ms"], 50.0)
        self.assertEqual(summary["max_ms"], 50.0)
        self.assertEqual(summary["mean_ms"], 30.0)
        self.assertGreater(summary["stdev_ms"], 0.0)
        self.assertLess(summary["ci95_low_ms"], summary["mean_ms"])
        self.assertGreater(summary["ci95_high_ms"], summary["mean_ms"])
        self.assertEqual(summary["samples_ms"], [10.0, 20.0, 30.0, 40.0, 50.0])

    def test_summarize_empty_and_single(self):
        empty = bench.summarize_latencies([])
        self.assertEqual(empty["n"], 0)
        self.assertIsNone(empty["p99_ms"])
        self.assertIsNone(empty["ci95_low_ms"])
        self.assertIsNone(empty["ci95_high_ms"])

        single = bench.summarize_ms([42.5])
        self.assertEqual(single["n"], 1)
        self.assertEqual(single["ci95_low_ms"], 42.5)
        self.assertEqual(single["ci95_high_ms"], 42.5)

    def test_statistical_tests_and_all_10_classifications(self):
        self.assertEqual(len(bench.Classification), 10)

        # Threshold classifications: PASS, FAIL, BLOCKED, SKIPPED, UNSUPPORTED, NOT_RUN, INVALID_MEASUREMENT
        self.assertEqual(
            bench.classify_threshold(12.0, max_val=20.0, samples=[12.0])["classification"],
            "PASS",
        )
        self.assertEqual(
            bench.classify_threshold(25.0, max_val=20.0, samples=[25.0])["classification"],
            "FAIL",
        )
        self.assertEqual(
            bench.classify_threshold(None, status="blocked")["classification"], "BLOCKED"
        )
        self.assertEqual(
            bench.classify_threshold(None, status="skipped")["classification"], "SKIPPED"
        )
        self.assertEqual(
            bench.classify_threshold(None, status="unsupported")["classification"], "UNSUPPORTED"
        )
        self.assertEqual(
            bench.classify_threshold(None, status="not_run")["classification"], "NOT_RUN"
        )
        self.assertEqual(
            bench.classify_threshold(float("nan"))["classification"], "INVALID_MEASUREMENT"
        )

        # Distribution comparisons: IMPROVEMENT, REGRESSION, STATISTICALLY_EQUIVALENT
        base = [100.0, 102.0, 99.0, 101.0, 100.5, 98.5, 101.5, 100.2]
        faster = [70.0, 72.0, 69.0, 71.0, 70.5, 68.5, 71.5, 70.2]
        slower = [140.0, 142.0, 139.0, 141.0, 140.5, 138.5, 141.5, 140.2]
        equiv = [100.5, 101.5, 99.5, 100.8, 100.2, 99.1, 101.0, 100.1]

        imp = bench.compare_distributions(base, faster, higher_is_better=False)
        self.assertEqual(imp["classification"], "IMPROVEMENT")
        self.assertLess(imp["mann_whitney_u"]["p_value"], 0.01)
        self.assertLess(imp["welch_t"]["p_value"], 0.01)

        reg = bench.compare_distributions(base, slower, higher_is_better=False)
        self.assertEqual(reg["classification"], "REGRESSION")

        eq = bench.compare_distributions(base, equiv, higher_is_better=False)
        self.assertEqual(eq["classification"], "STATISTICALLY_EQUIVALENT")

    def test_compare_distributions_enforces_cgroup_and_os_guards(self):
        base = [100.0, 101.0, 99.0, 100.5, 102.0]
        cand = [70.0, 71.0, 69.0, 70.5, 72.0]

        native_env = {"os": "Linux", "cgroup": {"cgroup_throttled": False}}
        throttled_env = {"os": "Linux", "cgroup": {"cgroup_throttled": True}}
        macos_env = {"os": "Darwin", "cgroup": {"cgroup_throttled": False}}

        throt_cmp = bench.compare_distributions(
            base, cand, baseline_env=native_env, candidate_env=throttled_env
        )
        self.assertEqual(throt_cmp["classification"], "INVALID_MEASUREMENT")
        self.assertIn("cgroup throttling", throt_cmp["reason"])

        allowed_cmp = bench.compare_distributions(
            base, cand, baseline_env=native_env, candidate_env=throttled_env, allow_throttled=True
        )
        self.assertEqual(allowed_cmp["classification"], "IMPROVEMENT")

        os_cmp = bench.compare_distributions(
            base, cand, baseline_env=native_env, candidate_env=macos_env
        )
        self.assertEqual(os_cmp["classification"], "INVALID_MEASUREMENT")
        self.assertIn("cross-OS", os_cmp["reason"])


class CgroupAndOsCollectorsTests(unittest.TestCase):
    def test_collect_cgroup_v2_detects_parent_slice_limits(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proc_cg = root / "proc_cgroup"
            proc_cg.write_text("0::/user.slice/witty-bench.scope\n", encoding="utf-8")

            cg_fs = root / "sys_fs_cgroup"
            slice_dir = cg_fs / "user.slice"
            scope_dir = slice_dir / "witty-bench.scope"
            scope_dir.mkdir(parents=True)
            (slice_dir / "cpu.max").write_text("400000 100000\n", encoding="utf-8")
            (slice_dir / "memory.max").write_text(str(6 * 1024**3) + "\n", encoding="utf-8")
            (scope_dir / "cpu.max").write_text("max 100000\n", encoding="utf-8")
            (scope_dir / "memory.max").write_text("max\n", encoding="utf-8")

            info = bench.collect_cgroup_info(
                proc_self_cgroup=proc_cg,
                sys_fs_cgroup=cg_fs,
                ram_total_bytes=32 * 1024**3,
                platform_name="linux",
            )
            self.assertEqual(info["cgroup_version"], 2)
            self.assertTrue(info["cgroup_throttled"])
            self.assertEqual(info["cpu_quota_us"], 400000)
            self.assertEqual(info["memory_max_bytes"], 6 * 1024**3)
            self.assertEqual(info["cpu_quota"], "400.0%")

    def test_collect_cgroup_v2_unthrottled(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proc_cg = root / "proc_cgroup"
            proc_cg.write_text("0::/init.scope\n", encoding="utf-8")
            cg_fs = root / "sys_fs_cgroup"
            scope_dir = cg_fs / "init.scope"
            scope_dir.mkdir(parents=True)
            (scope_dir / "cpu.max").write_text("max 100000\n", encoding="utf-8")
            (scope_dir / "memory.max").write_text("max\n", encoding="utf-8")

            info = bench.collect_cgroup_info(
                proc_self_cgroup=proc_cg,
                sys_fs_cgroup=cg_fs,
                ram_total_bytes=16 * 1024**3,
                platform_name="linux",
            )
            self.assertFalse(info["cgroup_throttled"])
            self.assertEqual(info["throttle_reasons"], [])

    def test_parse_proc_stat_handles_spaces_and_parens(self):
        line = "4321 (witty (GPU) worker) S 1234 4321 4321 0 -1 4194304 10 0 0 0"
        self.assertEqual(bench.parse_proc_stat(line), (4321, 1234, "witty (GPU) worker"))

    def test_linux_process_tree_and_idle_activity(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = Path(tmp)
            p1 = proc / "100"
            (p1 / "task" / "100").mkdir(parents=True)
            (p1 / "task" / "102").mkdir(parents=True)
            (p1 / "stat").write_text("100 (witty) S 1 100 0 0 0 0 0 0 0 0 50 10\n")
            (p1 / "smaps_rollup").write_text("Rss: 20000 kB\nPss: 15000 kB\n")
            (p1 / "task" / "100" / "status").write_text(
                "voluntary_ctxt_switches:\t100\nnonvoluntary_ctxt_switches:\t5\n"
            )
            (p1 / "task" / "102" / "status").write_text(
                "voluntary_ctxt_switches:\t50\nnonvoluntary_ctxt_switches:\t2\n"
            )

            p2 = proc / "101"
            p2.mkdir()
            (p2 / "stat").write_text("101 (sh) S 100 101 0 0 0 0 0 0 0 0 10 5\n")
            (p2 / "status").write_text(
                "Name:\tsh\nVmRSS:\t   4096 kB\n"
                "voluntary_ctxt_switches:\t10\nnonvoluntary_ctxt_switches:\t1\n"
            )

            tree = bench.collect_linux_process_tree(100, proc_root=proc)
            self.assertEqual(tree["status"], "ok")
            self.assertEqual(tree["total_pss_kb"], 15000)
            self.assertEqual(tree["total_rss_kb"], 24096)

            snap0 = bench.collect_linux_proc_activity(100, proc_root=proc)
            self.assertEqual(snap0["voluntary_ctxt_switches"], 160)
            (p1 / "stat").write_text("100 (witty) S 1 100 0 0 0 0 0 0 0 0 52 10\n")
            (p1 / "task" / "100" / "status").write_text(
                "voluntary_ctxt_switches:\t104\nnonvoluntary_ctxt_switches:\t5\n"
            )
            snap1 = bench.collect_linux_proc_activity(100, proc_root=proc)
            delta = bench.compute_idle_activity_delta(snap0, snap1, elapsed_sec=2.0, clk_tck=100)
            self.assertEqual(delta["classification"], "PASS")
            self.assertEqual(delta["cpu_pct"], 1.0)
            self.assertEqual(delta["wakeups_per_sec"], 2.0)

    def test_macos_and_windows_process_tree_collectors(self):
        ps_out = (
            "  200     1  42000 /Applications/Witty.app/Contents/MacOS/witty\n"
            "  201   200   3072 /bin/sh\n"
            "  999     1  88000 /usr/sbin/syslogd\n"
        )
        mac_tree = bench.collect_macos_process_tree(200, ps_output=ps_out)
        self.assertEqual(mac_tree["status"], "ok")
        self.assertEqual(mac_tree["total_rss_kb"], 45072)

        win_rows = [
            {"pid": 300, "ppid": 1, "comm": "witty.exe", "rss_kb": 50000, "private_kb": 32000},
            {"pid": 301, "ppid": 300, "comm": "cmd.exe", "rss_kb": 4096, "private_kb": 2048},
            {"pid": 888, "ppid": 1, "comm": "explorer.exe", "rss_kb": 99999, "private_kb": 88888},
        ]
        win_tree = bench.collect_windows_process_tree(300, snapshot_rows=win_rows)
        self.assertEqual(win_tree["status"], "ok")
        self.assertEqual(win_tree["method"], "win32_get_process_memory_info")
        self.assertEqual(win_tree["process_count"], 2)
        self.assertEqual(win_tree["total_rss_kb"], 54096)
        self.assertEqual(win_tree["total_private_kb"], 34048)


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

    def test_detect_display_darwin_aqua_vs_no_display_vs_background(self):
        aqua_ok = bench.detect_display(
            {},
            platform_name="Darwin",
            darwin_manager_fn=lambda: "Aqua",
            darwin_display_count_fn=lambda: 1,
            darwin_metal_fn=lambda: "Apple M1",
        )
        self.assertTrue(aqua_ok["available"])
        self.assertTrue(aqua_ok["gui_window_available"])
        self.assertEqual(aqua_ok["kind"], "cocoa_metal")

        aqua_nodisp = bench.detect_display(
            {},
            platform_name="Darwin",
            darwin_manager_fn=lambda: "Aqua",
            darwin_display_count_fn=lambda: 0,
            darwin_metal_fn=lambda: "Apple M1 (Virtual)",
        )
        self.assertFalse(aqua_nodisp["available"])
        self.assertFalse(aqua_nodisp["gui_window_available"])
        self.assertTrue(aqua_nodisp["offscreen_metal_supported"])
        self.assertEqual(aqua_nodisp["kind"], "aqua_no_display")

        bg = bench.detect_display(
            {},
            platform_name="Darwin",
            darwin_manager_fn=lambda: "Background",
            darwin_display_count_fn=lambda: 0,
            darwin_metal_fn=lambda: None,
        )
        self.assertFalse(bg["available"])
        self.assertEqual(bg["kind"], "headless_background")
        self.assertIn("launchctl managername=Background", bg["reason"])

    def test_detect_display_windows_software_wgl(self):
        win_sw = bench.detect_display({"GALLIUM_DRIVER": "llvmpipe"}, platform_name="Windows")
        self.assertTrue(win_sw["available"])
        self.assertEqual(win_sw["kind"], "win32_wgl")
        self.assertTrue(win_sw["software_gl"])

    def test_cli_emits_schema_v4(self):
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
            self.assertEqual(data["schema_version"], "4.0.0")
            self.assertEqual(data["classification"], "PASS")
            self.assertEqual(data["startup_warm"]["n"], 3)
            self.assertIn("p99_ms", data["startup_warm"])
            self.assertIn("ci95_low_ms", data["startup_warm"])
            self.assertIn("cgroup", data["environment"])
            self.assertTrue(out_md.is_file())


if __name__ == "__main__":
    unittest.main()
