# Witty Terminal Benchmarks

Reproducible, cross-platform benchmark suite comparing **Witty** (`witty-terminal/witty`) against **Ghostty**, **Kitty**, and **Alacritty** on Linux (`ubuntu-26.04`) and macOS (`macos-15`).

## Methodology

Every published result in this repository adheres to strict reproducibility rules:

1. **Zero fabricated metrics:** Every number in `results/` and [`BENCHMARKS.md`](BENCHMARKS.md) comes from real executions on a recorded host or GitHub Actions CI runner. Missing terminals or display servers record `status: "skipped"` with an explicit `skip_reason`.
2. **Per-OS separation:** Linux and macOS measurements are stored under `platforms.linux` and `platforms.macos` and are never averaged across operating systems. Linux CI measurements explicitly record Xvfb + Mesa `llvmpipe` software OpenGL caveats.
3. **Raw distributions (Schema `3.0.0`):** Every latency and throughput measurement retains raw `samples_ms` alongside `n`, `min_ms`, `median_ms` (`p50_ms`), `p95_ms`, `max_ms`, `mean_ms`, and `stdev_ms`.
4. **Equal work:** All four terminals (`witty`, `ghostty`, `kitty`, `alacritty`) are configured with an identical `120x40` terminal grid, disabled shell integration, disabled close-confirmation prompts, and identical deterministic payloads.

## Measured Dimensions

- **Cold and Warm Startup (`startup_cold`, `startup_warm`):**
  Spawns each terminal via `-e /bin/sh -c ...` to record a `CLOCK_MONOTONIC` child ready-sentinel timestamp. On Linux cold runs, `posix_fadvise(..., POSIX_FADV_DONTNEED)` evicts the target binary and its resolved shared libraries from page cache before measurement. Warm runs execute after warmup with `>= 10` measured runs.
- **Live-PTY VT Throughput (`vt_throughput`):**
  Launches each terminal into a live PTY session, waits for an initial DSR (`\033[5n` -> `\033[0n`) readiness handshake, then streams deterministic PRNG payloads (with saved SHA-256 digests) followed by a trailing DSR `\033[5n` fence so process startup and teardown are strictly excluded from steady-state throughput:
  - `dense_ascii`: 20 MiB printable ASCII lines (scroll-heavy)
  - `sgr_color_flood`: 10 MiB 24-bit RGB and 256-color SGR escape-heavy output
  - `unicode_grapheme`: 5 MiB CJK wide glyphs, combining marks, and ZWJ emoji clusters
  - `alt_screen_tui`: 5 MiB alternate-screen cursor-jump and partial-line redraw loop
- **Supplementary Internal Microbenchmarks (`witty-bench`):**
  Runs Witty's internal `+terminal-stream`, `+terminal-parser`, `+codepoint-width`, and `+screen-clone` benchmarks against the same deterministic payloads.
- **Process-Tree Memory Footprint (`memory`):**
  - **Linux:** Walks `/proc/<pid>` descendants and sums `/proc/<pid>/smaps_rollup` (`Pss:` and `Rss:`, falling back to `/proc/<pid>/status` `VmRSS:`) at idle and after retaining 100,000 lines of scrollback.
  - **macOS:** Uses unprivileged `ps -axo pid=,ppid=,rss=,comm=` summed across the descendant process tree at idle and post-100k scrollback.
- **Artifact Sizes (`size`):**
  Measures executable binary bytes, app bundle or install prefix bytes, and release tarball bytes.

## Repository Layout

- `bench.py`: Core statistics, `posix_fadvise` cache eviction, process-tree memory collectors, artifact sizing, and display detection.
- `vte_bench.py`: Deterministic VT payload generator (SHA-256 verified) and `witty-bench` runner.
- `terminal_bench.py`: Per-terminal CLI adapters (`witty`, `ghostty`, `kitty`, `alacritty`) and end-to-end suite runner.
- `generate_report.py`: Merges per-OS JSON artifacts into Schema `3.0.0` `results/latest.json` and renders `BENCHMARKS.md`.
- `tests/`: Python `unittest` suite covering payload determinism, statistics, Schema `3.0.0` validation, report invariants, and mock adapter execution.
- `.github/workflows/ci.yml`: Unit tests, syntax checks, Schema `3.0.0` smoke checks, and Action SHA pinning verification.
- `.github/workflows/benchmark.yml`: Multi-OS CI benchmark workflow targeting `ubuntu-26.04` and `macos-15` (accepting `witty_repo` and `witty_ref` inputs).
- [`BENCHMARKS.md`](BENCHMARKS.md) & [`results/latest.json`](results/latest.json): Latest verified multi-OS measurements from GitHub Actions CI run [`51472287334`](https://github.com/witty-terminal/benchmarks/actions/runs/51472287334).

## Usage

Run the unit test suite locally:

```bash
python3 -m unittest discover -s tests -v
```

Probe terminal availability without executing benchmarks:

```bash
python3 terminal_bench.py --probe-only --output /tmp/probe.json
```

Run the benchmark suite on a host with a display server (or under `xvfb-run` on Linux):

```bash
python3 terminal_bench.py --runs 10 --vt-runs 5 --output results/host.json --md-out BENCHMARKS.md
```

Merge Linux and macOS CI artifacts into `results/latest.json` and `BENCHMARKS.md`:

```bash
python3 generate_report.py --linux results/linux.json --macos results/macos.json \
  --output results/latest.json --md-out BENCHMARKS.md --csv-out results/latest.csv
```
