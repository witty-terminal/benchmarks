# Witty Terminal Benchmarks

Reproducible, cross-platform pure-V (`.vsh` + `benchlib/`) benchmark suite comparing **Witty**
(`witty-terminal/witty`) against **Ghostty**, **Kitty**, **Alacritty**, **WezTerm**, **Foot**
(standalone `foot` AND daemonized `foot --server` / `footclient`), **XTerm**, **Rio**, and
**tmux** on Linux (`ubuntu-26.04`), macOS (`macos-26`), and Windows (`windows-2022`).

Track upcoming benchmark gates and Witty milestones on the
[Witty Roadmap](https://github.com/orgs/witty-terminal/projects/1).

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
4. **Strict Architecture, Backend, Cold/Warm, and Per-OS Separation:**
   - Linux, macOS, and Windows measurements live under `platforms.linux`, `platforms.macos`, and
     `platforms.windows` and are never averaged across operating systems.
   - Standalone terminals (`cold_standalone`, `warm_standalone`) are strictly separated from
     server/client architectures (`server_cold_init`, `client_first_window`,
     `client_subsequent_window`, `server_total_rss`, and `1/5/10/25` window scalability sweeps).
   - Every terminal records explicit `display_backend` (`native_wayland`, `headless_wayland`,
     `nested_wayland`, `xwayland`, `xvfb`, `xvnc`, `native_x11`, `native_macos`,
     `native_windows`) and `architecture_category` metadata, with isolated `--wayland-backend`
     (`auto|weston-headless|cage-headless`) and `--x11-backend` (`auto|xvnc`) hooks.
   - Cold runs use `posix_fadvise(..., POSIX_FADV_DONTNEED)` on Linux and record per-OS cache
     semantics.
5. **Throttled Environment Guards:** `environment.cgroup` records cgroup v1/v2 CPU quotas and
   memory limits (`cgroup_throttled`). Throttled runs carry explicit caveats and are rejected
   (`INVALID_MEASUREMENT`) when compared against unrestricted native baselines.
6. **Full Statistical Distributions:** Every distribution retains raw `samples_ms` alongside `n`,
   `min_ms`, `median_ms` (`p50_ms`), `p95_ms`, `p99_ms`, `max_ms`, `mean_ms`, `stdev_ms`, and
   95% Student-t confidence intervals (`ci95_low_ms`, `ci95_high_ms`). Baseline comparisons use
   Mann-Whitney U, Welch's t-test, and deterministic bootstrap confidence intervals.

## Measured Dimensions

- **Cold and Warm Startup (`startup_cold`, `startup_warm`) & Server/Client (`server_client`):**
  Spawns each terminal in interleaved counterbalanced trial blocks to record a monotonic child
  ready-sentinel timestamp, plus dedicated `foot --server` / `footclient` lifecycle tracking.
- **First Usable Frame (`first_frame`) and Frame Pacing (`frame_pacing`):**
  Measures `--screenshot` PNG capture latency where supported (`witty` on Linux Xvfb/Wayland,
  macOS offscreen Metal via `macos_hidden_window`, and Windows WGL). Reports `p50`/`p95`/`p99`
  frame intervals and jank % when a native frame trace hook is present, or `UNSUPPORTED`/`BLOCKED`
  when running under software GL or without compositor hooks.
- **Live-PTY VT Throughput (`vt_throughput`) & Cold-Scrollback Compression (`witty-bench`):**
  Streams deterministic PRNG payloads (`dense_ascii`, `sgr_color_flood`, `unicode_grapheme`,
  `alt_screen_tui`) into a live PTY/ConPTY fenced by DSR (`\033[5n` -> `\033[0n`). Supports
  `--max-scrollback` tiers (`0` hot-only vs `100000,1000000` cold tiers) in `vte_bench.vsh`.
- **Idle CPU & Wakeups (`idle_power`):**
  Measures steady-state idle CPU % and context-switch wakeups/sec over a quiet window.
- **Scrollback Scaling (`scrollback_scaling`) & Memory Footprint (`memory`):**
  Measures RSS/PSS and drain latency from `1,000` to `10,000,000` lines with explicit host RAM
  and cgroup memory-limit safety checks (`BLOCKED` if unsafe) across Linux `smaps_rollup`, macOS
  `ps`, and Windows `GetProcessMemoryInfo`.
- **Deterministic AI-Agent Workloads (`agent_workloads.vsh` + `agent-workloads/`):**
  Compares 9 observation modes (`A_screenshot` through `I_hybrid`) across 8 fixture workloads,
  separating exact measured embedded byte-level BPE text tokens (`is_estimated: false`) from
  estimated vision tile token costs (`is_estimated: true`), and gating live `witty --headless` /
  `--agent` / `session` runs until the target `witty` binary exposes headless and agent CLI flags.

## Repository Layout

- `bench.vsh`: CLI runner for single-target Schema `4.0.0` startup/RSS benchmarking.
- `vte_bench.vsh`: Deterministic VT payload generator, scrollback writer, `witty-bench` runner.
- `terminal_bench.vsh`: Counterbalanced multi-terminal suite runner (Linux, macOS, Windows).
- `generate_report.vsh`: Schema `3.0.0`/`4.0.0` validator, baseline comparator, Markdown/CSV tool.
- `agent_workloads.vsh`: Deterministic AI-agent observation mode evaluator (`A` through `I`).
- `benchlib/`: Reusable pure-V library modules and `*_test.v` unit tests.
- `agent-workloads/`: 8 deterministic fixture workloads and observation mode documentation.
- `.github/workflows/ci.yml`: V typecheck, `v test benchlib`, report check, SHA/dash verification.
- `.github/workflows/benchmark.yml`: Multi-OS CI workflow (`ubuntu-26.04`, `macos-26`, `windows-2022`).

## Usage

Run all V unit tests locally:

```bash
v -stats test benchlib
```

Probe host environment, cgroups, and terminal availability without running terminals:

```bash
v run terminal_bench.vsh --probe-only --output /tmp/probe.json
```

Evaluate deterministic AI-agent observation workloads:

```bash
v run agent_workloads.vsh --output /tmp/agent-workloads.json --markdown /tmp/agent-workloads.md
```

Merge Linux, macOS, and Windows CI artifacts into Schema `4.0.0` output:

```bash
v run generate_report.vsh --linux results/linux.json --macos results/macos.json \
  --windows results/windows.json --output results/latest.json \
  --md-out BENCHMARKS.md --csv-out results/latest.csv
```
