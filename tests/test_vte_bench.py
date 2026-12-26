#!/usr/bin/env python3
"""Unit tests for vte_bench.py (payload determinism, streaming scrollback, witty-bench)."""

from __future__ import annotations

import hashlib
import stat
import sys
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_DIR))

import vte_bench  # noqa: E402


class PayloadDeterminismTests(unittest.TestCase):
    def test_all_four_payloads_are_deterministic_and_exact_size(self):
        with tempfile.TemporaryDirectory() as tmp1, tempfile.TemporaryDirectory() as tmp2:
            m1 = vte_bench.materialize_payloads(Path(tmp1), seed=12345, scale=0.01)
            m2 = vte_bench.materialize_payloads(Path(tmp2), seed=12345, scale=0.01)
            self.assertEqual(
                list(m1.keys()),
                ["dense_ascii", "sgr_color_flood", "unicode_grapheme", "alt_screen_tui"],
            )
            for name in m1:
                self.assertEqual(m1[name]["sha256"], m2[name]["sha256"])
                self.assertEqual(m1[name]["bytes"], m2[name]["bytes"])
                data = Path(m1[name]["path"]).read_bytes()
                self.assertEqual(len(data), m1[name]["bytes"])
                self.assertEqual(hashlib.sha256(data).hexdigest(), m1[name]["sha256"])

            m3 = vte_bench.materialize_payloads(Path(tmp2) / "other", seed=99999, scale=0.01)
            self.assertNotEqual(m1["dense_ascii"]["sha256"], m3["dense_ascii"]["sha256"])

    def test_payload_content_and_streaming_scrollback_matches(self):
        sgr = vte_bench.generate_sgr_color_flood(8192, seed=42)
        self.assertIn(b"\x1b[38;2;", sgr)
        self.assertIn(b";48;5;", sgr)

        uni = vte_bench.generate_unicode_grapheme(8192, seed=42)
        decoded = uni.decode("utf-8")
        self.assertIn("漢", decoded)
        self.assertIn("\u0301", decoded)

        tui = vte_bench.generate_alt_screen_tui(8192, seed=42)
        self.assertTrue(tui.startswith(b"\x1b[?1049h"))
        self.assertTrue(tui.endswith(b"\x1b[?1049l"))

        scroll = vte_bench.generate_scrollback_lines(250, seed=42)
        self.assertEqual(scroll.count(b"\n"), 250)

        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "scroll.bin"
            meta = vte_bench.write_scrollback_lines(out_path, lines=250, seed=42, chunk_lines=64)
            self.assertEqual(meta["lines"], 250)
            self.assertEqual(meta["bytes"], len(scroll))
            self.assertEqual(meta["sha256"], hashlib.sha256(scroll).hexdigest())
            self.assertEqual(out_path.read_bytes(), scroll)


class WittyInternalBenchRunnerTests(unittest.TestCase):
    def test_run_witty_internal_bench_with_mock_binary(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            payloads = vte_bench.materialize_payloads(tmp_dir / "p", scale=0.002)
            mock_wb = tmp_dir / "witty-bench"
            mock_wb.write_text(
                "#!/usr/bin/env python3\n"
                "import sys\n"
                "assert len(sys.argv) >= 2 and sys.argv[1].startswith('+')\n",
                encoding="utf-8",
            )
            mock_wb.chmod(mock_wb.stat().st_mode | stat.S_IXUSR)

            res = vte_bench.run_witty_internal_bench(mock_wb, payloads, runs=2, warmup=1)
            self.assertEqual(res["status"], "ok")
            self.assertEqual(res["classification"], "PASS")
            for key in (
                "terminal-stream:dense_ascii",
                "terminal-parser:dense_ascii",
                "terminal-stream:sgr_color_flood",
                "codepoint-width:simd",
                "screen-clone:clone",
            ):
                self.assertIn(key, res["benchmarks"])
                self.assertEqual(res["benchmarks"][key]["status"], "ok")
                self.assertEqual(res["benchmarks"][key]["classification"], "PASS")
                self.assertEqual(res["benchmarks"][key]["n"], 2)


if __name__ == "__main__":
    unittest.main()
