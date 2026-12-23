#!/usr/bin/env python3
"""Unit tests for generate_report.py, Schema 3.0.0 validation, and repo invariants."""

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


def _fake_terminal_entry(tid: str, cold_ms: float, warm_ms: float, rss_kb: int) -> dict:
    return {
        "id": tid,
        "name": tid.capitalize(),
        "status": "ok",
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
        "startup_warm": bench.summarize_ms([warm_ms, warm_ms + 1.0]),
        "vt_throughput": {
            "dense_ascii": {
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "abc",
                "median_mib_per_sec": 100.0,
                **bench.summarize_ms([10.0, 10.0]),
            },
            "sgr_color_flood": {
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "def",
                "median_mib_per_sec": 80.0,
                **bench.summarize_ms([12.5, 12.5]),
            },
            "unicode_grapheme": {
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "ghi",
                "median_mib_per_sec": 50.0,
                **bench.summarize_ms([20.0, 20.0]),
            },
            "alt_screen_tui": {
                "bytes": 1024 * 1024,
                "mib": 1.0,
                "sha256": "jkl",
                "median_mib_per_sec": 60.0,
                **bench.summarize_ms([16.6, 16.6]),
            },
        },
        "memory": {
            "status": "ok",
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


def _fake_os_report(plat_key: str) -> dict:
    other = "macos" if plat_key == "linux" else "linux"
    caveat = (
        "Linux CI runs under Xvfb + Mesa llvmpipe."
        if plat_key == "linux"
        else "macOS uses unprivileged ps."
    )
    return {
        "schema_version": "3.0.0",
        "generated_at": "2026-04-01T00:00:00+00:00",
        "metadata": {
            "generator": "witty-terminal/benchmarks",
            "witty_repo": "witty-terminal/witty",
            "witty_ref": "master",
            "witty_commit": "deadbeef",
            "payload_seed": 20260401,
            "payload_scale": 1.0,
            "payloads": {
                "dense_ascii": {"bytes": 1024 * 1024, "mib": 1.0, "sha256": "abc"},
            },
        },
        "platforms": {
            plat_key: {
                "status": "ok",
                "skip_reason": None,
                "environment": {
                    "os": "Linux" if plat_key == "linux" else "Darwin",
                    "os_release": "6.8",
                    "arch": "x86_64" if plat_key == "linux" else "arm64",
                    "cpu_model": "Test CPU",
                    "cpu_count": 4,
                    "ram_total_mib": 16384.0,
                    "display": {"kind": "x11", "gl_renderer": "llvmpipe", "software_gl": plat_key == "linux"},
                },
                "terminals": {
                    "witty": _fake_terminal_entry("witty", 42.125, 18.5, 24576),
                    "ghostty": {
                        "id": "ghostty",
                        "name": "Ghostty",
                        "status": "skipped",
                        "skip_reason": "not installed in fixture",
                    },
                },
                "caveats": [caveat],
            },
            other: {
                "status": "skipped",
                "skip_reason": "other OS",
                "terminals": {},
            },
        },
        "caveats": [caveat],
    }


class ReportMergeAndValidationTests(unittest.TestCase):
    def test_merge_keeps_linux_and_macos_separate_and_renders_from_json(self):
        linux_r = _fake_os_report("linux")
        macos_r = _fake_os_report("macos")
        merged = gr.merge_platform_reports(linux_report=linux_r, macos_report=macos_r)
        gr.validate_schema_v3(merged)

        md = gr.render_benchmarks_markdown(merged)
        self.assertIn("Platform: Linux (`ubuntu-26.04`)", md)
        self.assertIn("Platform: macOS (`macos-15`)", md)
        self.assertIn("42.125", md)
        self.assertIn("skipped", md)
        self.assertIn("llvmpipe", md)
        self.assertNotIn("\u2014", md)

    def test_rejects_mismatched_distribution_count(self):
        bad = _fake_os_report("linux")
        bad["platforms"]["linux"]["terminals"]["witty"]["startup_warm"]["n"] = 99
        with self.assertRaises(ValueError):
            gr.validate_schema_v3(bad)

    def test_repo_benchmarks_md_in_sync_and_no_em_dashes_or_unpinned_actions(self):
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

        sha_re = re.compile(r"^\s*-?\s*uses:\s+[^@\s]+@([0-9a-f]{40})\b")
        uses_line_re = re.compile(r"^\s*-?\s*uses:\s+")
        for wf in (REPO_DIR / ".github" / "workflows").glob("*.yml"):
            for line in wf.read_text(encoding="utf-8").splitlines():
                if uses_line_re.match(line):
                    self.assertRegex(line, sha_re, f"unpinned action in {wf}: {line}")

    def test_cli_merge_writes_json_md_and_csv(self):
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            l_path = t / "linux.json"
            m_path = t / "macos.json"
            out_json = t / "latest.json"
            out_md = t / "BENCHMARKS.md"
            out_csv = t / "latest.csv"
            l_path.write_text(json.dumps(_fake_os_report("linux")), encoding="utf-8")
            m_path.write_text(json.dumps(_fake_os_report("macos")), encoding="utf-8")

            rc = gr.main(
                [
                    "--linux",
                    str(l_path),
                    "--macos",
                    str(m_path),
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
            csv_text = out_csv.read_text(encoding="utf-8")
            self.assertIn("linux,witty,ok", csv_text)
            self.assertIn("macos,witty,ok", csv_text)


if __name__ == "__main__":
    unittest.main()
