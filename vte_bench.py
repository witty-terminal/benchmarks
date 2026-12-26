#!/usr/bin/env python3
"""Deterministic VT payload generator and internal witty-bench runner.

Generates reproducible VT workloads from a fixed PRNG seed with SHA-256 digests:
  - dense_ascii:      20 MiB printable ASCII lines (scroll-heavy)
  - sgr_color_flood:  10 MiB 24-bit RGB and 256-color SGR escape-heavy output
  - unicode_grapheme:  5 MiB CJK wide chars, combining marks, and ZWJ emoji clusters
  - alt_screen_tui:    5 MiB alternate-screen cursor-jump and partial-line redraw loop

Also supports running Witty's internal `witty-bench` binary (+terminal-stream,
+terminal-parser, +codepoint-width, +screen-clone) as supplementary internal metrics.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

import bench

DEFAULT_SEED = 20260401

PAYLOAD_SPECS: dict[str, dict[str, Any]] = {
    "dense_ascii": {
        "default_bytes": 20 * 1024 * 1024,
        "description": "20 MiB printable ASCII lines (120-column scroll-heavy workload)",
    },
    "sgr_color_flood": {
        "default_bytes": 10 * 1024 * 1024,
        "description": "10 MiB 24-bit RGB and 256-color SGR escape-heavy stream",
    },
    "unicode_grapheme": {
        "default_bytes": 5 * 1024 * 1024,
        "description": "5 MiB CJK wide glyphs, combining diacritics, and ZWJ emoji clusters",
    },
    "alt_screen_tui": {
        "default_bytes": 5 * 1024 * 1024,
        "description": "5 MiB alternate-screen cursor-jump and partial-line redraw loop",
    },
}

_ASCII_ALPHABET = (
    "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
    "!@#$%^&*()-_=+[]{};:,.<>/?|~"
)

_UNICODE_TOKENS = [
    "漢",
    "字",
    "日",
    "本",
    "語",
    "端",
    "末",
    "cafe\u0301",
    "na\u00efve",
    "a\u0308\u0323",
    "\U0001f469\u200d\U0001f4bb",
    "\U0001f680",
    "\u2764\ufe0f",
    "┌─┬─┐",
    "│█▓▒│",
    "└─┴─┘",
    "ascii",
    "test",
]


def _fill_to_size(chunks: list[bytes], target_bytes: int, suffix: bytes = b"") -> bytes:
    """Concatenate deterministic chunks up to target_bytes, ending cleanly with suffix."""
    if target_bytes <= 0:
        return b""
    body_budget = max(0, target_bytes - len(suffix))
    parts: list[bytes] = []
    written = 0
    idx = 0
    total_chunks = len(chunks)
    while written < body_budget:
        chunk = chunks[idx % total_chunks]
        idx += 1
        remaining = body_budget - written
        if len(chunk) <= remaining:
            parts.append(chunk)
            written += len(chunk)
        else:
            # Trim on newline or ASCII-safe boundary if possible, else pad with spaces.
            nl = chunk.rfind(b"\n", 0, remaining)
            if nl > 0:
                parts.append(chunk[: nl + 1])
                written += nl + 1
            else:
                parts.append(b" " * remaining)
                written += remaining
    if suffix:
        parts.append(suffix[: target_bytes - written])
    data = b"".join(parts)
    if len(data) < target_bytes:
        data += b" " * (target_bytes - len(data))
    return data[:target_bytes]


def generate_dense_ascii(target_bytes: int, seed: int = DEFAULT_SEED, cols: int = 120) -> bytes:
    """Generate deterministic scroll-heavy printable ASCII lines."""
    rng = random.Random(seed ^ 0x1111)
    line_width = max(20, cols - 2)
    chunks: list[bytes] = []
    for line_no in range(512):
        prefix = f"{line_no:06d} ".encode("ascii")
        body = "".join(rng.choice(_ASCII_ALPHABET) for _ in range(line_width - len(prefix)))
        chunks.append(prefix + body.encode("ascii") + b"\r\n")
    return _fill_to_size(chunks, target_bytes)


def generate_sgr_color_flood(target_bytes: int, seed: int = DEFAULT_SEED) -> bytes:
    """Generate deterministic 24-bit RGB and 256-color SGR escape-heavy output."""
    rng = random.Random(seed ^ 0x2222)
    chunks: list[bytes] = []
    for idx in range(512):
        segs: list[str] = []
        for cell in range(16):
            r = rng.randint(0, 255)
            g = rng.randint(0, 255)
            b = rng.randint(0, 255)
            bg = rng.randint(16, 231)
            ch = _ASCII_ALPHABET[(idx + cell) % len(_ASCII_ALPHABET)]
            segs.append(f"\x1b[38;2;{r};{g};{b};48;5;{bg}m{ch * 4}")
        segs.append("\x1b[0m\r\n")
        chunks.append("".join(segs).encode("ascii"))
    return _fill_to_size(chunks, target_bytes, suffix=b"\x1b[0m\r\n")


def generate_unicode_grapheme(target_bytes: int, seed: int = DEFAULT_SEED) -> bytes:
    """Generate deterministic CJK, combining mark, and ZWJ emoji grapheme output."""
    rng = random.Random(seed ^ 0x3333)
    chunks: list[bytes] = []
    for _ in range(512):
        tokens = [rng.choice(_UNICODE_TOKENS) for _ in range(14)]
        chunks.append((" ".join(tokens) + "\r\n").encode("utf-8"))
    return _fill_to_size(chunks, target_bytes, suffix=b"\r\n")


def generate_alt_screen_tui(
    target_bytes: int, seed: int = DEFAULT_SEED, rows: int = 40, cols: int = 120
) -> bytes:
    """Generate deterministic alternate-screen cursor-jump and partial redraw TUI stream."""
    rng = random.Random(seed ^ 0x4444)
    chunks: list[bytes] = [b"\x1b[?1049h\x1b[2J\x1b[H"]
    for frame in range(512):
        row = rng.randint(1, max(1, rows))
        col = rng.randint(1, max(1, cols // 2))
        color = 31 + (frame % 7)
        text = "".join(rng.choice(_ASCII_ALPHABET) for _ in range(24))
        seq = f"\x1b[{row};{col}H\x1b[1;{color}m[{frame:04d}] {text}\x1b[K\x1b[0m"
        chunks.append(seq.encode("ascii"))
    return _fill_to_size(chunks, target_bytes, suffix=b"\x1b[0m\x1b[?1049l")


def generate_scrollback_lines(lines: int = 100_000, seed: int = DEFAULT_SEED) -> bytes:
    """Generate deterministic N-line scrollback burst for memory footprint measurements."""
    rng = random.Random(seed ^ 0x5555)
    templates = [
        "".join(rng.choice(_ASCII_ALPHABET) for _ in range(64))
        for _ in range(256)
    ]
    out: list[bytes] = []
    for i in range(lines):
        color = 31 + (i % 6)
        out.append(f"\x1b[{color}m{i:06d}\x1b[0m {templates[i % len(templates)]}\r\n".encode("ascii"))
    return b"".join(out)


def write_scrollback_lines(
    out_path: Path,
    lines: int = 100_000,
    seed: int = DEFAULT_SEED,
    *,
    chunk_lines: int = 10_000,
) -> dict[str, Any]:
    """Stream deterministic N-line scrollback burst directly to disk in O(1) memory."""
    rng = random.Random(seed ^ 0x5555)
    templates = [
        "".join(rng.choice(_ASCII_ALPHABET) for _ in range(64))
        for _ in range(256)
    ]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256()
    total_bytes = 0
    step = max(1, chunk_lines)
    with out_path.open("wb") as fh:
        for start in range(0, max(0, lines), step):
            end = min(lines, start + step)
            chunk = b"".join(
                f"\x1b[{31 + (i % 6)}m{i:06d}\x1b[0m {templates[i % len(templates)]}\r\n".encode(
                    "ascii"
                )
                for i in range(start, end)
            )
            fh.write(chunk)
            digest.update(chunk)
            total_bytes += len(chunk)
    return {
        "lines": lines,
        "bytes": total_bytes,
        "mib": round(total_bytes / (1024 * 1024), 3),
        "sha256": digest.hexdigest(),
        "seed": seed,
    }


def generate_payload(
    name: str,
    *,
    seed: int = DEFAULT_SEED,
    scale: float = 1.0,
    rows: int = 40,
    cols: int = 120,
) -> bytes:
    """Generate a named VT payload with deterministic seed and size scale."""
    if name not in PAYLOAD_SPECS:
        raise ValueError(f"unknown payload: {name}")
    if scale <= 0:
        raise ValueError("scale must be positive")
    target = max(1024, int(PAYLOAD_SPECS[name]["default_bytes"] * scale))
    if name == "dense_ascii":
        return generate_dense_ascii(target, seed=seed, cols=cols)
    if name == "sgr_color_flood":
        return generate_sgr_color_flood(target, seed=seed)
    if name == "unicode_grapheme":
        return generate_unicode_grapheme(target, seed=seed)
    if name == "alt_screen_tui":
        return generate_alt_screen_tui(target, seed=seed, rows=rows, cols=cols)
    raise AssertionError(f"unhandled payload {name}")


def materialize_payloads(
    out_dir: Path,
    *,
    seed: int = DEFAULT_SEED,
    scale: float = 1.0,
    rows: int = 40,
    cols: int = 120,
    names: list[str] | None = None,
) -> dict[str, dict[str, Any]]:
    """Write deterministic payloads to out_dir and return metadata + SHA-256 digests."""
    out_dir.mkdir(parents=True, exist_ok=True)
    selected = names or list(PAYLOAD_SPECS.keys())
    records: dict[str, dict[str, Any]] = {}
    for name in selected:
        data = generate_payload(name, seed=seed, scale=scale, rows=rows, cols=cols)
        path = out_dir / f"{name}.bin"
        path.write_bytes(data)
        records[name] = {
            "name": name,
            "path": str(path.resolve()),
            "bytes": len(data),
            "mib": round(len(data) / (1024 * 1024), 3),
            "sha256": hashlib.sha256(data).hexdigest(),
            "seed": seed,
            "scale": scale,
            "description": PAYLOAD_SPECS[name]["description"],
        }
    return records


def run_witty_internal_bench(
    witty_bench_bin: Path | None,
    payloads: dict[str, dict[str, Any]],
    *,
    runs: int = 5,
    warmup: int = 1,
    rows: int = 40,
    cols: int = 120,
) -> dict[str, Any]:
    """Run Witty's internal `witty-bench` subcommands as supplementary metrics."""
    if witty_bench_bin is None or not witty_bench_bin.is_file():
        return {
            "status": "skipped",
            "classification": bench.Classification.SKIPPED.value,
            "skip_reason": "witty-bench binary not found",
            "binary": str(witty_bench_bin) if witty_bench_bin else None,
            "benchmarks": {},
        }

    ascii_meta = payloads.get("dense_ascii")
    sgr_meta = payloads.get("sgr_color_flood")
    uni_meta = payloads.get("unicode_grapheme")
    tui_meta = payloads.get("alt_screen_tui")

    cases: list[tuple[str, list[str], int | None]] = []
    if ascii_meta:
        cases.append(
            (
                "terminal-stream:dense_ascii",
                [
                    "+terminal-stream",
                    f"--terminal-rows={rows}",
                    f"--terminal-cols={cols}",
                    f"--data={ascii_meta['path']}",
                ],
                ascii_meta["bytes"],
            )
        )
        cases.append(
            (
                "terminal-parser:dense_ascii",
                ["+terminal-parser", f"--data={ascii_meta['path']}"],
                ascii_meta["bytes"],
            )
        )
    if sgr_meta:
        cases.append(
            (
                "terminal-stream:sgr_color_flood",
                [
                    "+terminal-stream",
                    f"--terminal-rows={rows}",
                    f"--terminal-cols={cols}",
                    f"--data={sgr_meta['path']}",
                ],
                sgr_meta["bytes"],
            )
        )
    if uni_meta:
        cases.append(
            (
                "codepoint-width:simd",
                ["+codepoint-width", "--mode=simd", f"--data={uni_meta['path']}"],
                uni_meta["bytes"],
            )
        )
    if tui_meta:
        cases.append(
            (
                "screen-clone:clone",
                [
                    "+screen-clone",
                    "--mode=clone",
                    f"--terminal-rows={rows}",
                    f"--terminal-cols={cols}",
                    f"--data={tui_meta['path']}",
                ],
                None,
            )
        )

    results: dict[str, Any] = {}
    for label, cmd_args, byte_count in cases:
        for _ in range(max(0, warmup)):
            subprocess.run(
                [str(witty_bench_bin), *cmd_args],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=120,
                check=False,
            )
        samples_sec: list[float] = []
        exit_codes: list[int] = []
        error_msg: str | None = None
        for _ in range(max(1, runs)):
            start = time.perf_counter()
            res = subprocess.run(
                [str(witty_bench_bin), *cmd_args],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=120,
                check=False,
            )
            elapsed = time.perf_counter() - start
            exit_codes.append(res.returncode)
            if res.returncode != 0:
                error_msg = (res.stderr or "").strip()[:240]
                break
            samples_sec.append(elapsed)

        if error_msg is not None or not samples_sec:
            results[label] = {
                "status": "failed",
                "classification": bench.Classification.FAIL.value,
                "error": error_msg or f"non-zero exit codes {exit_codes}",
                "exit_codes": exit_codes,
            }
            continue

        summary = bench.summarize_latencies(samples_sec)
        mib_per_sec: float | None = None
        if byte_count and summary["median_ms"] and summary["median_ms"] > 0:
            mib_per_sec = round(
                (byte_count / (1024 * 1024)) / (summary["median_ms"] / 1000.0), 3
            )
        results[label] = {
            "status": "ok",
            "classification": bench.Classification.PASS.value,
            "args": cmd_args,
            "bytes": byte_count,
            "median_mib_per_sec": mib_per_sec,
            **summary,
        }

    any_failed = any(v.get("status") == "failed" for v in results.values())
    return {
        "status": "ok",
        "classification": bench.Classification.FAIL.value if any_failed else bench.Classification.PASS.value,
        "skip_reason": None,
        "binary": str(witty_bench_bin.resolve()),
        "benchmarks": results,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out-dir", default=None, help="Directory to write payload files")
    ap.add_argument("--seed", type=int, default=DEFAULT_SEED, help="Deterministic PRNG seed")
    ap.add_argument("--scale", type=float, default=1.0, help="Payload size scale factor")
    ap.add_argument("--witty-bench", default=None, help="Optional path to witty-bench binary")
    ap.add_argument("--runs", type=int, default=5, help="Internal witty-bench runs")
    ap.add_argument("--warmup", type=int, default=1, help="Internal witty-bench warmup runs")
    ap.add_argument("--output", default=None, help="Optional JSON output path")
    args = ap.parse_args(argv)

    tmp_ctx: tempfile.TemporaryDirectory[str] | None = None
    if args.out_dir:
        payload_dir = Path(args.out_dir)
    else:
        tmp_ctx = tempfile.TemporaryDirectory(prefix="witty-vt-payloads-")
        payload_dir = Path(tmp_ctx.name)

    try:
        payloads = materialize_payloads(payload_dir, seed=args.seed, scale=args.scale)
        witty_bench_path: Path | None = None
        if args.witty_bench:
            witty_bench_path = Path(args.witty_bench)
        else:
            found = shutil.which("witty-bench")
            if found:
                witty_bench_path = Path(found)

        internal = (
            run_witty_internal_bench(
                witty_bench_path, payloads, runs=args.runs, warmup=args.warmup
            )
            if witty_bench_path
            else {
                "status": "skipped",
                "classification": bench.Classification.SKIPPED.value,
                "skip_reason": "witty-bench not specified or not on PATH",
                "binary": None,
                "benchmarks": {},
            }
        )
        doc = {
            "schema_version": bench.SCHEMA_VERSION,
            "seed": args.seed,
            "scale": args.scale,
            "payloads": payloads,
            "witty_internal_bench": internal,
        }
        text = json.dumps(doc, indent=2, allow_nan=False)
        print(text)
        if args.output:
            out_path = Path(args.output)
            out_path.parent.mkdir(parents=True, exist_ok=True)
            out_path.write_text(text + "\n", encoding="utf-8")
        return 0
    finally:
        if tmp_ctx is not None:
            tmp_ctx.cleanup()


if __name__ == "__main__":
    raise SystemExit(main())
