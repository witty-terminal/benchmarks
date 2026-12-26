# Witty Terminal Benchmarks

Reproducible, cross-platform benchmark suite comparing **Witty** (`witty-terminal/witty`) against
**Ghostty**, **Kitty**, **Alacritty**, **WezTerm**, and **Foot** (Linux Wayland) on Linux
(`ubuntu-26.04`), macOS (`macos-15`), and Windows (`windows-2022`).

## Methodology (Schema `4.0.0`)

Every published result in this repository adheres to strict reproducibility and statistical rules:

1. **Zero fabricated metrics:** Every number in `results/` and [`BENCHMARKS.md`](BENCHMARKS.md)
   comes from real executions on a recorded host or GitHub Actions CI runner. Missing terminals
   or blocked/unsupported features emit explicit classifications (`SKIPPED`, `BLOCKED`,
   `UNSUPPORTED`, `NOT_RUN`, `INVALID_MEASUREMENT`) instead of synthetic placeholders.
2. **10-Value Classification Enum:** Every benchmark gate and comparison record carries an explicit
   classification from:
   `PASS`, `FAIL`, `REGRESSION`, `IMPROVEMENT`, `STATISTICALLY_EQUIVALENT`, `BLOCKED`, `SKIPPED`,
   `UNSUPPORTED`, `NOT_RUN`, `INVALID_MEASUREMENT`.
3. **Counterbalanced Experimental Rigor:** Trial blocks execute terminals in a deterministic
   counterbalanced Latin-square order seeded by `order_seed`, recording `order_method`,
   `order_seed`, and `trial_schedule` in `metadata.experimental_design` to eliminate order, cache,
   and thermal drift bias.
4. **Strict Cold vs Warm & Per-OS Separation:** Linux, macOS, and Windows measurements are stored
   under `platforms.linux`, `platforms.macos`, and `platforms.windows` and are never averaged across
   operating systems. Cold runs use `posix_fadvise(..., POSIX_FADV_DONTNEED)` on Linux and record
   explicit per-OS cache semantics.
5. **Throttled Environment Guards:** `environment.cgroup` records cgroup v1/v2 CPU quotas and
   memory limits (`cgroup_throttled`). Throttled runs carry explicit caveats and are rejected
   (`INVALID_MEASUREMENT`) when compared against unrestricted native baselines.
6. **Full Statistical Distributions:** Every distribution retains raw `samples_ms` alongside `n`,
   `min_ms`, `median_ms` (`p50_ms`), `p95_ms`, `p99_ms`, `max_ms`, `mean_ms`, `stdev_ms`, and
   95% Student-t confidence intervals (`ci95_low_ms`, `ci95_high_ms`). Baseline comparisons use
   Mann-Whitney U, Welch's t-test, and deterministic bootstrap confidence intervals.

## Measured Dimensions

- **Cold and Warm Startup (`startup_cold`, `startup_warm`):**
  Spawns each terminal in interleaved counterbalanced trial blocks to record a monotonic child
  ready-sentinel timestamp.
- **First Usable Frame (`first_frame`) and Frame Pacing (`frame_pacing`):**
  Measures `--screenshot` PNG capture latency where supported (`witty` on Linux Xvfb, macOS
  offscreen Metal via `macos_hidden_window`, and Windows WGL). Reports `p50`/`p95`/`p99` frame
  intervals and jank % when a native frame trace hook is present, or `UNSUPPORTED`/`BLOCKED` when
  running under software GL or without compositor hooks.
- **Live-PTY VT Throughput (`vt_throughput`):**
  Streams deterministic PRNG payloads (`dense_ascii`, `sgr_color_flood`, `unicode_grapheme`,
  `alt_screen_tui`) into a live PTY/ConPTY fenced by DSR (`\033[5n` -> `\033[0n`).
- **Idle CPU & Wakeups (`idle_power`):**
  Measures steady-state idle CPU % and context-switch wakeups/sec over a quiet window.
- **Scrollback Scaling (`scrollback_scaling`) & Memory Footprint (`memory`):**
  Measures RSS/PSS and drain latency from `1,000` to `10,000,000` lines with explicit host RAM
  and cgroup memory-limit safety checks (`BLOCKED` if unsafe) across Linux `smaps_rollup`, macOS
  `ps`, and Windows `GetProcessMemoryInfo`.
- **Artifact Sizes (`size`) & Internal `witty-bench`:**
  Measures binary, bundle/prefix, and archive sizes alongside Witty's internal microbenchmarks.

## Repository Layout

- `bench.py`: Schema `4.0.0` distributions, 10-value enum, statistical tests, cgroup/idle/OS collectors.
- `vte_bench.py`: Deterministic VT payloads, streaming 1M-10M scrollback writer, `witty-bench` runner.
- `terminal_bench.py`: Counterbalanced suite runner across Linux, macOS, and Windows ConPTY.
- `generate_report.py`: Merges per-OS JSON artifacts into Schema `4.0.0` and renders Markdown/CSV.
- `tests/`: Python `unittest` suite covering Schema `4.0.0`, stats, cgroups, adapters, and reports.
- `.github/workflows/ci.yml`: Unit tests, bytecode compile, report sync check, SHA/dash verification.
- `.github/workflows/benchmark.yml`: Multi-OS CI workflow (`ubuntu-26.04`, `macos-15`, `windows-2022`).

## Usage

Run unit tests locally:

```bash
python3 -m unittest discover -s tests -v
```

Probe host environment, cgroups, and terminal availability without running terminals:

```bash
python3 terminal_bench.py --probe-only --output /tmp/probe.json
```

Merge Linux, macOS, and Windows CI artifacts into Schema `4.0.0` output:

```bash
python3 generate_report.py --linux results/linux.json --macos results/macos.json \
  --windows results/windows.json --output results/latest.json \
  --md-out BENCHMARKS.md --csv-out results/latest.csv
```
