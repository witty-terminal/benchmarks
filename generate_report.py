#!/usr/bin/env python3
"""Merge per-OS benchmark JSON artifacts into Schema 3.0.0 and render BENCHMARKS.md.

Never fabricates or averages cross-OS metrics: reads measured JSON artifacts from
`terminal_bench.py` (--linux / --macos), validates Schema 3.0.0 invariants, and
renders `BENCHMARKS.md` deterministically from JSON.
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import bench
import terminal_bench

REPO_DIR = Path(__file__).resolve().parent
DEFAULT_LATEST_JSON = REPO_DIR / "results" / "latest.json"
DEFAULT_BENCHMARKS_MD = REPO_DIR / "BENCHMARKS.md"
SCHEMA_VERSION = bench.SCHEMA_VERSION

_DIST_REQUIRED_KEYS = (
    "n",
    "min_ms",
    "median_ms",
    "p50_ms",
    "p95_ms",
    "max_ms",
    "mean_ms",
    "stdev_ms",
    "samples_ms",
)


def validate_distribution(dist: dict[str, Any], label: str) -> None:
    """Validate that a latency/throughput distribution contains all Schema 3.0.0 fields."""
    if not isinstance(dist, dict):
        raise ValueError(f"{label}: expected dict distribution")
    for key in _DIST_REQUIRED_KEYS:
        if key not in dist:
            raise ValueError(f"{label}: missing distribution key {key!r}")
    samples = dist["samples_ms"]
    if not isinstance(samples, list) or len(samples) != dist["n"]:
        raise ValueError(f"{label}: samples_ms length does not match n={dist['n']}")
    if dist["median_ms"] != dist["p50_ms"]:
        raise ValueError(f"{label}: median_ms ({dist['median_ms']}) != p50_ms ({dist['p50_ms']})")


def validate_schema_v3(report: dict[str, Any]) -> None:
    """Validate Schema 3.0.0 top-level and per-OS structure."""
    if report.get("schema_version") != SCHEMA_VERSION:
        raise ValueError(f"schema_version must be {SCHEMA_VERSION!r}")
    for key in ("metadata", "platforms", "caveats"):
        if key not in report:
            raise ValueError(f"missing top-level key {key!r}")
    if not isinstance(report["caveats"], list):
        raise ValueError("caveats must be a list")

    platforms = report["platforms"]
    if not isinstance(platforms, dict):
        raise ValueError("platforms must be a dict")
    for plat_name in ("linux", "macos"):
        if plat_name not in platforms:
            raise ValueError(f"missing platforms.{plat_name}")
        plat = platforms[plat_name]
        status = plat.get("status")
        if status == "skipped":
            if not plat.get("skip_reason"):
                raise ValueError(f"platforms.{plat_name}: skipped platform requires skip_reason")
            continue
        if status != "ok":
            raise ValueError(f"platforms.{plat_name}: unexpected status {status!r}")
        terminals = plat.get("terminals")
        if not isinstance(terminals, dict):
            raise ValueError(f"platforms.{plat_name}.terminals must be a dict")
        for tid, entry in terminals.items():
            t_status = entry.get("status")
            if t_status == "skipped":
                if not entry.get("skip_reason"):
                    raise ValueError(f"platforms.{plat_name}.terminals.{tid}: skipped requires skip_reason")
                continue
            if t_status == "failed":
                if not entry.get("skip_reason"):
                    raise ValueError(f"platforms.{plat_name}.terminals.{tid}: failed requires skip_reason")
                continue
            if t_status != "ok":
                raise ValueError(f"platforms.{plat_name}.terminals.{tid}: unexpected status {t_status!r}")
            validate_distribution(entry["startup_cold"], f"{plat_name}.{tid}.startup_cold")
            validate_distribution(entry["startup_warm"], f"{plat_name}.{tid}.startup_warm")
            for wl_name, wl in (entry.get("vt_throughput") or {}).items():
                validate_distribution(wl, f"{plat_name}.{tid}.vt_throughput.{wl_name}")

    json.dumps(report, allow_nan=False)


def merge_platform_reports(
    *,
    linux_report: dict[str, Any] | None = None,
    macos_report: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Combine per-OS Schema 3.0.0 reports without averaging metrics across OSes."""
    if linux_report is None and macos_report is None:
        raise ValueError("at least one of linux_report or macos_report is required")

    primary = linux_report or macos_report
    assert primary is not None
    primary_meta = dict(primary.get("metadata") or {})

    linux_plat = (
        linux_report["platforms"]["linux"]
        if linux_report is not None
        else {
            "status": "skipped",
            "skip_reason": "Linux benchmark artifact not provided",
            "terminals": {},
        }
    )
    macos_plat = (
        macos_report["platforms"]["macos"]
        if macos_report is not None
        else {
            "status": "skipped",
            "skip_reason": "macOS benchmark artifact not provided",
            "terminals": {},
        }
    )

    caveats: list[str] = []
    seen_caveats: set[str] = set()
    for src in (linux_report, macos_report):
        if src is None:
            continue
        for c in src.get("caveats") or []:
            if c not in seen_caveats:
                seen_caveats.add(c)
                caveats.append(c)
    cross_os_note = (
        "Linux and macOS results are reported in strictly separate OS sections and are never averaged."
    )
    if cross_os_note not in seen_caveats:
        caveats.append(cross_os_note)

    merged = {
        "schema_version": SCHEMA_VERSION,
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "metadata": primary_meta,
        "platforms": {
            "linux": linux_plat,
            "macos": macos_plat,
        },
        "caveats": caveats,
    }
    validate_schema_v3(merged)
    return merged


def _one_line(val: Any) -> str:
    return " ".join(str(val).split())


def _fmt_ms(val: float | None) -> str:
    return f"{val:.3f}" if isinstance(val, (int, float)) else "n/a"


def _fmt_mib(val: float | None) -> str:
    return f"{val:.3f}" if isinstance(val, (int, float)) else "n/a"


def _fmt_bytes(val: int | None) -> str:
    if not isinstance(val, int):
        return "n/a"
    return f"{val:,} ({val / (1024 * 1024):.2f} MiB)"


def _render_platform_section(plat_name: str, plat: dict[str, Any]) -> list[str]:
    title = "Linux (`ubuntu-26.04`)" if plat_name == "linux" else "macOS (`macos-15`)"
    lines: list[str] = [f"## Platform: {title}", ""]

    if plat.get("status") != "ok":
        lines.append(f"- **Status:** `{plat.get('status', 'skipped')}` ({plat.get('skip_reason', 'no reason')})")
        lines.append("")
        return lines

    env = plat.get("environment") or {}
    disp = env.get("display") or {}
    lines.extend(
        [
            f"- **Host / OS:** `{env.get('os', '')} {env.get('os_release', '')}` (`{env.get('arch', '')}`)",
            f"- **CPU / RAM:** `{env.get('cpu_model') or 'unknown'}` ({env.get('cpu_count')} cores) | `{env.get('ram_total_mib')} MiB`",
            f"- **Display / Renderer:** `{disp.get('kind') or 'none'}` (`gl_renderer={disp.get('gl_renderer') or 'n/a'}`, `software_gl={disp.get('software_gl')}`)",
            "",
        ]
    )

    for cav in plat.get("caveats") or []:
        lines.append(f"> Caveat: {cav}")
    if plat.get("caveats"):
        lines.append("")

    terminals = plat.get("terminals") or {}
    lines.extend(
        [
            "### Startup Latency (ms)",
            "",
            "| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |",
            "|---|---|---|---:|---:|---:|---:|---:|---:|---:|",
        ]
    )
    for tid in terminal_bench.TERMINAL_ORDER:
        entry = terminals.get(tid)
        if not entry:
            continue
        if entry.get("status") != "ok":
            lines.append(
                f"| `{tid}` | `{entry.get('status')}` ({_one_line(entry.get('skip_reason') or '')}) | "
                f"`{entry.get('version') or 'n/a'}` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |"
            )
            continue
        cold = entry["startup_cold"]
        warm = entry["startup_warm"]
        lines.append(
            f"| `{tid}` | `ok` | `{entry.get('version') or 'unknown'}` | "
            f"{_fmt_ms(cold.get('p50_ms'))} | {warm.get('n', 0)} | "
            f"{_fmt_ms(warm.get('min_ms'))} | {_fmt_ms(warm.get('p50_ms'))} | "
            f"{_fmt_ms(warm.get('p95_ms'))} | {_fmt_ms(warm.get('max_ms'))} | {_fmt_ms(warm.get('stdev_ms'))} |"
        )

    lines.extend(
        [
            "",
            "### Live-PTY VT Throughput (MiB/s and median ms)",
            "",
            "| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |",
            "|---|---:|---:|---:|---:|",
        ]
    )
    for tid in terminal_bench.TERMINAL_ORDER:
        entry = terminals.get(tid)
        if not entry:
            continue
        if entry.get("status") != "ok":
            lines.append(f"| `{tid}` | skipped | skipped | skipped | skipped |")
            continue
        vt = entry.get("vt_throughput") or {}
        cells: list[str] = []
        for wl_name in ("dense_ascii", "sgr_color_flood", "unicode_grapheme", "alt_screen_tui"):
            wl = vt.get(wl_name)
            if not wl or not wl.get("n"):
                cells.append("n/a")
            else:
                cells.append(
                    f"{_fmt_mib(wl.get('median_mib_per_sec'))} MiB/s ({_fmt_ms(wl.get('p50_ms'))} ms)"
                )
        lines.append(f"| `{tid}` | " + " | ".join(cells) + " |")

    lines.extend(
        [
            "",
            "### Process-Tree Memory Footprint (MiB)",
            "",
            "| Terminal | Method | Idle RSS | Idle PSS | Post-100k RSS | Post-100k PSS | 100k Delta RSS |",
            "|---|---|---:|---:|---:|---:|---:|",
        ]
    )
    for tid in terminal_bench.TERMINAL_ORDER:
        entry = terminals.get(tid)
        if not entry:
            continue
        mem = entry.get("memory") or {}
        if entry.get("status") != "ok" or mem.get("status") != "ok":
            reason = _one_line(entry.get("skip_reason") or mem.get("skip_reason") or "skipped")
            lines.append(f"| `{tid}` | `{reason}` | n/a | n/a | n/a | n/a | n/a |")
            continue
        idle = mem.get("idle") or {}
        post = mem.get("post_100k_scrollback") or {}
        delta_rss = mem.get("scrollback_delta_rss_kb")
        delta_str = f"{delta_rss / 1024.0:+.3f}" if isinstance(delta_rss, int) else "n/a"
        lines.append(
            f"| `{tid}` | `{idle.get('method', 'n/a')}` | "
            f"{_fmt_mib(idle.get('total_rss_mib'))} | {_fmt_mib(idle.get('total_pss_mib'))} | "
            f"{_fmt_mib(post.get('total_rss_mib'))} | {_fmt_mib(post.get('total_pss_mib'))} | {delta_str} |"
        )

    lines.extend(
        [
            "",
            "### Artifact Sizes",
            "",
            "| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |",
            "|---|---:|---:|---:|",
        ]
    )
    for tid in terminal_bench.TERMINAL_ORDER:
        entry = terminals.get(tid)
        if not entry:
            continue
        sz = entry.get("size") or {}
        lines.append(
            f"| `{tid}` | {_fmt_bytes(sz.get('binary_bytes'))} | "
            f"{_fmt_bytes(sz.get('bundle_or_prefix_bytes'))} | {_fmt_bytes(sz.get('tarball_bytes'))} |"
        )

    internal = plat.get("witty_internal_bench") or {}
    if internal.get("status") == "ok" and internal.get("benchmarks"):
        lines.extend(
            [
                "",
                "### Supplementary Witty Internal Microbenchmarks (`witty-bench`)",
                "",
                "| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |",
                "|---|---:|---:|---:|---:|---:|",
            ]
        )
        for name, row in internal["benchmarks"].items():
            if row.get("status") != "ok":
                lines.append(f"| `{name}` | 0 | failed | failed | failed | n/a |")
                continue
            lines.append(
                f"| `{name}` | {row.get('n', 0)} | {_fmt_ms(row.get('min_ms'))} | "
                f"{_fmt_ms(row.get('p50_ms'))} | {_fmt_ms(row.get('p95_ms'))} | "
                f"{_fmt_mib(row.get('median_mib_per_sec'))} |"
            )

    lines.append("")
    return lines


def render_benchmarks_markdown(report: dict[str, Any]) -> str:
    """Render BENCHMARKS.md deterministically from a validated Schema 3.0.0 report."""
    validate_schema_v3(report)
    meta = report.get("metadata") or {}
    lines: list[str] = [
        "# Witty Terminal Benchmarks",
        "",
        "Generated directly from [`results/latest.json`](results/latest.json) "
        f"(`schema_version: {report['schema_version']}`). No hand-edited or fabricated numbers.",
        "",
        "## Run Metadata",
        "",
        f"- **Generated (UTC):** `{report.get('generated_at', 'unknown')}`",
        f"- **Witty Source:** `{meta.get('witty_repo', 'witty-terminal/witty')}@{meta.get('witty_ref', 'master')}` (commit `{meta.get('witty_commit') or 'unknown'}`)",
        f"- **Payload Seed / Scale:** `{meta.get('payload_seed')}` (scale `{meta.get('payload_scale')}`)",
        "",
    ]

    payloads = meta.get("payloads") or {}
    if payloads:
        lines.extend(
            [
                "### Deterministic VT Payloads",
                "",
                "| Workload | Bytes | MiB | SHA-256 |",
                "|---|---:|---:|---|",
            ]
        )
        for name, p in payloads.items():
            lines.append(
                f"| `{name}` | {p['bytes']:,} | {p['mib']:.3f} | `{p['sha256']}` |"
            )
        lines.append("")

    platforms = report.get("platforms") or {}
    for plat_name in ("linux", "macos"):
        if plat_name in platforms:
            lines.extend(_render_platform_section(plat_name, platforms[plat_name]))

    caveats = report.get("caveats") or []
    if caveats:
        lines.extend(["## Methodology Caveats", ""])
        for c in caveats:
            lines.append(f"- {c}")
        lines.append("")

    return "\n".join(lines)


def render_empty_benchmarks_markdown() -> str:
    """Render BENCHMARKS.md honestly when no CI measurement artifact exists yet."""
    return "\n".join(
        [
            "# Witty Terminal Benchmarks",
            "",
            "No CI benchmark run has been committed to `results/latest.json` yet.",
            "",
            "All published metrics in this repository come strictly from real executions on "
            "GitHub Actions CI (`ubuntu-26.04` and `macos-15`) via `.github/workflows/benchmark.yml`. "
            "Run the Benchmark workflow or invoke `terminal_bench.py` and `generate_report.py` "
            "to populate `results/latest.json` and regenerate this report.",
            "",
        ]
    )


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--linux", type=Path, default=None, help="Linux terminal_bench JSON path")
    ap.add_argument("--macos", type=Path, default=None, help="macOS terminal_bench JSON path")
    ap.add_argument("--input", type=Path, default=None, help="Existing consolidated JSON path")
    ap.add_argument("--output", type=Path, default=DEFAULT_LATEST_JSON, help="Consolidated JSON output")
    ap.add_argument("--md-out", type=Path, default=DEFAULT_BENCHMARKS_MD, help="Markdown output")
    ap.add_argument("--csv-out", type=Path, default=None, help="Optional CSV output")
    ap.add_argument(
        "--check",
        action="store_true",
        help="Verify BENCHMARKS.md matches results/latest.json (or empty placeholder)",
    )
    a = ap.parse_args(argv)

    if a.check:
        if DEFAULT_LATEST_JSON.is_file():
            report = json.loads(DEFAULT_LATEST_JSON.read_text(encoding="utf-8"))
            expected_md = render_benchmarks_markdown(report)
        else:
            expected_md = render_empty_benchmarks_markdown()
        if not DEFAULT_BENCHMARKS_MD.is_file():
            print(f"error: {DEFAULT_BENCHMARKS_MD} is missing", file=sys.stderr)
            return 1
        actual_md = DEFAULT_BENCHMARKS_MD.read_text(encoding="utf-8")
        if actual_md != expected_md:
            print(
                f"error: {DEFAULT_BENCHMARKS_MD} is out of sync; run generate_report.py",
                file=sys.stderr,
            )
            return 1
        return 0

    if a.linux or a.macos:
        linux_data = (
            json.loads(a.linux.read_text(encoding="utf-8"))
            if a.linux and a.linux.is_file()
            else None
        )
        macos_data = (
            json.loads(a.macos.read_text(encoding="utf-8"))
            if a.macos and a.macos.is_file()
            else None
        )
        report = merge_platform_reports(linux_report=linux_data, macos_report=macos_data)
    elif a.input and a.input.is_file():
        report = json.loads(a.input.read_text(encoding="utf-8"))
        validate_schema_v3(report)
    elif DEFAULT_LATEST_JSON.is_file():
        report = json.loads(DEFAULT_LATEST_JSON.read_text(encoding="utf-8"))
        validate_schema_v3(report)
    else:
        a.md_out.parent.mkdir(parents=True, exist_ok=True)
        a.md_out.write_text(render_empty_benchmarks_markdown(), encoding="utf-8")
        return 0

    text = json.dumps(report, indent=2, allow_nan=False) + "\n"
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(text, encoding="utf-8")
    a.md_out.parent.mkdir(parents=True, exist_ok=True)
    a.md_out.write_text(render_benchmarks_markdown(report), encoding="utf-8")
    if a.csv_out:
        terminal_bench.write_csv_summary(report, a.csv_out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
