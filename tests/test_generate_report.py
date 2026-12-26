#!/usr/bin/env python3
"""Unit tests for generate_report.py, Schema 4.0.0 validation, and repo invariants."""

from __future__ import annotations

import json
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_DIR))

import bench  # noqa: E402
import generate_report as gr  # noqa: E402


def _fake_terminal_entry(tid: str, cold_ms: float, warm_samples: list[float], rss_kb: int) -> dict:
    return {
        "id": tid,
        "name": tid.capitalize(),
        "status": "ok",
        "classification": "PASS",
        "skip_reason": None,
        "version": f"{tid} 1.0.0",
        "binary": f"/usr/bin/{tid}",
        "size": {
            "binary_bytes": 1024 * 1024,
            "binary_mib": 1.0,
            "bundle_or_prefix_bytes": 4 * 1024 * 1024,
            "bundle_or_prefix_mib": 4.0,
            "tarball_bytes": None,
            "tarball_mib": None,
        },
        "startup_cold": bench.summarize_ms([cold_ms]),
        "startup_warm": bench.summarize_ms(warm_samples),
        "first_frame": {
            "status": "ok" if tid == "witty" else "unsupported",
            "classification": "PASS" if tid == "witty" else "UNSUPPORTED",
            "distribution": bench.summarize_ms([22.0, 23.0]) if tid == "witty" else bench.summarize_ms([]),
        },
        "frame_pacing": {
            "status": "unsupported",
            "classification": "UNSUPPORTED",
            "skip_reason": "no hardware vblank",
        },
        "vt_throughput": {
            "dense_ascii": {
                "classification": "PASS",
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "abc",
                "median_mib_per_sec": 100.0,
                **bench.summarize_ms([10.0, 10.2, 9.8, 10.1, 10.0]),
            },
            "sgr_color_flood": {
                "classification": "PASS",
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "def",
                "median_mib_per_sec": 80.0,
                **bench.summarize_ms([12.5, 12.6, 12.4, 12.5, 12.5]),
            },
            "unicode_grapheme": {
                "classification": "PASS",
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "ghi",
                "median_mib_per_sec": 50.0,
                **bench.summarize_ms([20.0, 20.1, 19.9, 20.0, 20.2]),
            },
            "alt_screen_tui": {
                "classification": "PASS",
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "jkl",
                "median_mib_per_sec": 60.0,
                **bench.summarize_ms([16.6, 16.5, 16.7, 16.6, 16.6]),
            },
        },
        "idle_power": {
            "status": "ok",
            "classification": "PASS",
            "cpu_pct": 0.12,
            "wakeups_per_sec": 0.5,
        },
        "scrollback_scaling": {
            "1000": {"lines": 1000, "status": "ok", "classification": "PASS", "rss_mib": 24.0},
            "100000": {"lines": 100000, "status": "ok", "classification": "PASS", "rss_mib": 28.0},
            "1000000": {"lines": 1000000, "status": "ok", "classification": "PASS", "rss_mib": 64.0},
            "10000000": {"lines": 10000000, "status": "blocked", "classification": "BLOCKED", "skip_reason": "RAM limit"},
        },
        "memory": {
            "status": "ok",
            "classification": "PASS",
            "idle": {
                "method": "linux_proc_smaps_rollup",
                "total_rss_kb": rss_kb,
                "total_rss_mib": round(rss_kb / 1024.0, 3),
                "total_pss_kb": rss_kb - 1000,
                "total_pss_mib": round((rss_kb - 1000) / 1024.0, 3),
            },
            "post_100k_scrollback": {
                "method": "linux_proc_smaps_rollup",
                "total_rss_kb": rss_kb + 4096,
                "total_rss_mib": round((rss_kb + 4096) / 1024.0, 3),
                "total_pss_kb": rss_kb + 3096,
                "total_pss_mib": round((rss_kb + 3096) / 1024.0, 3),
            },
            "scrollback_delta_rss_kb": 4096,
            "scrollback_delta_pss_kb": 3096,
        },
    }


def _fake_os_report(
    plat_key: str,
    *,
    warm_samples: list[float] | None = None,
    throttled: bool = False,
) -> dict:
    caveat = f"{plat_key} fixture caveat."
    os_name = {"linux": "Linux", "macos": "Darwin", "windows": "Windows"}[plat_key]
    arch = {"linux": "x86_64", "macos": "arm64", "windows": "x86_64"}[plat_key]
    samples = warm_samples or [18.5, 19.0, 18.2, 18.8, 19.1]
    plat_ok = {
        "status": "ok",
        "classification": "PASS",
        "skip_reason": None,
        "environment": {
            "os": os_name,
            "os_release": "6.8",
            "arch": arch,
            "cpu_model": "Test CPU",
            "cpu_count": 4,
            "ram_total_mib": 16384.0,
            "display": {
                "kind": "x11" if plat_key == "linux" else "win32_wgl",
                "gl_renderer": "llvmpipe",
                "software_gl": plat_key in ("linux", "windows"),
            },
            "cgroup": {"cgroup_throttled": throttled, "cpu_max": "max 100000", "memory_max": "max"},
            "cgroup_throttled": throttled,
        },
        "terminals": {
            "witty": _fake_terminal_entry("witty", 42.125, samples, 24576),
            "ghostty": {
                "id": "ghostty",
                "name": "Ghostty",
                "status": "skipped",
                "classification": "SKIPPED",
                "skip_reason": "not installed in fixture",
            },
        },
        "caveats": [caveat],
    }
    platforms = {}
    for p in ("linux", "macos", "windows"):
        if p == plat_key:
            platforms[p] = plat_ok
        else:
            platforms[p] = {
                "status": "skipped",
                "classification": "SKIPPED",
                "skip_reason": "other OS",
                "terminals": {},
            }
    return {
        "schema_version": "4.0.0",
        "generated_at": "2026-12-26T00:00:00+00:00",
        "metadata": {
            "generator": "witty-terminal/benchmarks",
            "witty_repo": "witty-terminal/witty",
            "witty_ref": "master",
            "witty_commit": "deadbeef",
            "witty_git_dirty": False,
            "compiler": "clang 19",
            "v_version": "V 0.5.3",
            "payload_seed": 20260401,
            "payload_scale": 1.0,
            "payloads": {
                "dense_ascii": {"bytes": 1024 * 1024, "mib": 1.0, "sha256": "abc"},
            },
            "experimental_design": {
                "order_method": "counterbalanced_latin_square",
                "order_seed": 20260401,
                "trial_schedule": [{"block": 0, "phase": "startup_warm", "order": ["witty", "ghostty"]}],
            },
        },
        "platforms": platforms,
        "caveats": [caveat],
    }


class ReportMergeAndValidationTests(unittest.TestCase):
    def test_merge_keeps_linux_macos_windows_separate_and_compares_baseline(self):
        linux_base = _fake_os_report("linux", warm_samples=[30.0, 31.0, 29.5, 30.5, 30.2])
        linux_cand = _fake_os_report("linux", warm_samples=[18.0, 18.5, 17.8, 18.2, 18.1])
        macos_r = _fake_os_report("macos")
        windows_r = _fake_os_report("windows")

        base_merged = gr.merge_platform_reports(
            linux_report=linux_base, macos_report=macos_r, windows_report=windows_r
        )
        merged = gr.merge_platform_reports(
            linux_report=linux_cand,
            macos_report=macos_r,
            windows_report=windows_r,
            baseline_report=base_merged,
        )
        gr.validate_schema_v4(merged)

        self.assertEqual(
            merged["comparisons"]["linux"]["terminals"]["witty"]["startup_warm"]["classification"],
            "IMPROVEMENT",
        )
        self.assertEqual(
            merged["comparisons"]["macos"]["terminals"]["witty"]["startup_warm"]["classification"],
            "STATISTICALLY_EQUIVALENT",
        )

        md = gr.render_benchmarks_markdown(merged)
        self.assertIn("Platform: Linux (`ubuntu-26.04`)", md)
        self.assertIn("Platform: macOS (`macos-15`)", md)
        self.assertIn("Platform: Windows (`windows-2022`)", md)
        self.assertIn("Baseline Comparisons", md)
        self.assertIn("IMPROVEMENT", md)
        self.assertIn("42.125", md)
        self.assertNotIn("\u2014", md)
        self.assertNotIn("\u2013", md)

    def test_rejects_invalid_v4_fields(self):
        bad = _fake_os_report("linux")
        bad["platforms"]["linux"]["terminals"]["witty"]["startup_warm"]["n"] = 99
        with self.assertRaises(ValueError):
            gr.validate_schema_v4(bad)

        bad_cls = _fake_os_report("linux")
        bad_cls["platforms"]["linux"]["terminals"]["witty"]["classification"] = "BOGUS_ENUM"
        with self.assertRaises(ValueError):
            gr.validate_schema_v4(bad_cls)

        bad_win = _fake_os_report("linux")
        del bad_win["platforms"]["windows"]
        with self.assertRaises(ValueError):
            gr.validate_schema_v4(bad_win)

    def test_repo_benchmarks_md_in_sync_and_no_em_en_dashes_or_unpinned_actions(self):
        self.assertEqual(gr.main(["--check"]), 0)
        if not (REPO_DIR / "results" / "latest.json").is_file():
            md = (REPO_DIR / "BENCHMARKS.md").read_text(encoding="utf-8")
            self.assertIn("No CI benchmark run has been committed", md)

        for path in REPO_DIR.rglob("*"):
            if not path.is_file() or ".git" in path.parts or "__pycache__" in path.parts:
                continue
            if path.suffix in (".py", ".md", ".yml", ".yaml", ".txt"):
                text = path.read_text(encoding="utf-8")
                self.assertNotIn("\u2014", text, f"em-dash found in {path}")
                self.assertNotIn("\u2013", text, f"en-dash found in {path}")

        sha_re = re.compile(r"^\s*-?\s*uses:\s+[^@\s]+@([0-9a-f]{40})\b")
        uses_line_re = re.compile(r"^\s*-?\s*uses:\s+")
        for wf in (REPO_DIR / ".github" / "workflows").glob("*.yml"):
            for line in wf.read_text(encoding="utf-8").splitlines():
                if uses_line_re.match(line):
                    self.assertRegex(line, sha_re, f"unpinned action in {wf}: {line}")

    def test_cli_merge_writes_v4_json_md_and_csv(self):
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            l_path = t / "linux.json"
            m_path = t / "macos.json"
            w_path = t / "windows.json"
            out_json = t / "latest.json"
            out_md = t / "BENCHMARKS.md"
            out_csv = t / "latest.csv"
            l_path.write_text(json.dumps(_fake_os_report("linux")), encoding="utf-8")
            m_path.write_text(json.dumps(_fake_os_report("macos")), encoding="utf-8")
            w_path.write_text(json.dumps(_fake_os_report("windows")), encoding="utf-8")

            rc = gr.main(
                [
                    "--linux",
                    str(l_path),
                    "--macos",
                    str(m_path),
                    "--windows",
                    str(w_path),
                    "--output",
                    str(out_json),
                    "--md-out",
                    str(out_md),
                    "--csv-out",
                    str(out_csv),
                ]
            )
            self.assertEqual(rc, 0)
            self.assertTrue(out_json.is_file())
            self.assertTrue(out_md.is_file())
            self.assertTrue(out_csv.is_file())
            parsed = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertEqual(parsed["schema_version"], "4.0.0")
            csv_text = out_csv.read_text(encoding="utf-8")
            self.assertIn("linux,witty,ok,PASS", csv_text)
            self.assertIn("macos,witty,ok,PASS", csv_text)
            self.assertIn("windows,witty,ok,PASS", csv_text)


if __name__ == "__main__":
    unittest.main()
