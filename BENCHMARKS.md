# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 3.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-24T03:16:40.132482+00:00`
- **Witty Source:** `witty-terminal/witty@master` (commit `1882343`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)

### Deterministic VT Payloads

| Workload | Bytes | MiB | SHA-256 |
|---|---:|---:|---|
| `dense_ascii` | 20,971,520 | 20.000 | `f531fc229509b4fa3e685b8954a2437fe27e0dbf4bd1102b5cbdf5acbd55abbb` |
| `sgr_color_flood` | 10,485,760 | 10.000 | `66609b23cd977d578b4fb7520edcec976ec8c8a9af2ee7b1253aa9a073c91eb9` |
| `unicode_grapheme` | 5,242,880 | 5.000 | `4dbbf495a1ec58abbcf209b5158d7f24175a5be2b8b51415acece182845f38fa` |
| `alt_screen_tui` | 5,242,880 | 5.000 | `bb3a7400c0fdcae736c0f4993f782a1ea9b49cf145981f5b3233b3fe359f8074` |

## Platform: Linux (`ubuntu-26.04`)

- **Host / OS:** `Linux 7.0.0-1021-aws` (`x86_64`)
- **CPU / RAM:** `Intel(R) Xeon(R) 6975P-C` (4 cores) | `15700.7 MiB`
- **Display / Renderer:** `x11` (`gl_renderer=llvmpipe (LLVM 22.1.2, 256 bits)`, `software_gl=True`)

> Caveat: Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with macOS.

### Startup Latency (ms)

| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `ok` | `Witty 1.3.0-master+1882343` | 634.544 | 10 | 85.615 | 88.124 | 93.383 | 93.383 | 2.966 |
| `ghostty` | `ok` | `Ghostty 1.4.0` | 975.669 | 10 | 291.818 | 293.464 | 296.842 | 296.842 | 1.771 |
| `kitty` | `ok` | `kitty 0.45.0 created by Kovid Goyal` | 880.331 | 10 | 590.324 | 596.170 | 598.936 | 598.936 | 2.483 |
| `alacritty` | `ok` | `alacritty 0.16.1` | 94.389 | 10 | 51.955 | 54.632 | 55.818 | 55.818 | 1.223 |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 33.561 MiB/s (595.935 ms) | 15.250 MiB/s (655.727 ms) | 10.598 MiB/s (471.802 ms) | 18.556 MiB/s (269.449 ms) |
| `ghostty` | 115.388 MiB/s (173.328 ms) | 49.455 MiB/s (202.202 ms) | 30.352 MiB/s (164.735 ms) | 47.659 MiB/s (104.911 ms) |
| `kitty` | 39.243 MiB/s (509.640 ms) | 43.277 MiB/s (231.069 ms) | 29.102 MiB/s (171.811 ms) | 40.017 MiB/s (124.948 ms) |
| `alacritty` | 51.482 MiB/s (388.489 ms) | 91.241 MiB/s (109.600 ms) | 52.682 MiB/s (94.909 ms) | 88.048 MiB/s (56.787 ms) |

### Process-Tree Memory Footprint (MiB)

| Terminal | Method | Idle RSS | Idle PSS | Post-100k RSS | Post-100k PSS | 100k Delta RSS |
|---|---|---:|---:|---:|---:|---:|
| `witty` | `linux_proc_smaps_rollup` | 210.184 | 177.180 | 240.484 | 207.272 | +30.301 |
| `ghostty` | `linux_proc_smaps_rollup` | 256.559 | 217.064 | 272.520 | 233.025 | +15.961 |
| `kitty` | `linux_proc_smaps_rollup` | 191.926 | 152.106 | 566.062 | 526.213 | +374.137 |
| `alacritty` | `linux_proc_smaps_rollup` | 134.098 | 100.761 | 423.527 | 390.190 | +289.430 |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |
|---|---:|---:|---:|
| `witty` | 26,179,008 (24.97 MiB) | 29,849,155 (28.47 MiB) | 17,935,993 (17.11 MiB) |
| `ghostty` | 29,374,944 (28.01 MiB) | 35,415,090 (33.77 MiB) | n/a |
| `kitty` | 84,432 (0.08 MiB) | 34,669,270 (33.06 MiB) | n/a |
| `alacritty` | 8,734,232 (8.33 MiB) | 8,807,459 (8.40 MiB) | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |
|---|---:|---:|---:|---:|---:|
| `terminal-stream:dense_ascii` | 5 | 52.760 | 53.189 | 56.054 | 376.018 |
| `terminal-parser:dense_ascii` | 5 | 279.349 | 295.373 | 311.190 | 67.711 |
| `terminal-stream:sgr_color_flood` | 5 | 260.962 | 262.119 | 262.863 | 38.151 |
| `codepoint-width:simd` | 5 | 40.220 | 40.436 | 40.899 | 123.652 |
| `screen-clone:clone` | 5 | 124.287 | 126.158 | 128.592 | n/a |

## Platform: macOS (`macos-15`)

- **Host / OS:** `Darwin 24.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`gl_renderer=Apple Metal`, `software_gl=False`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency (ms)

| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `skipped` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 1.3.0-master+1882343` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
| `ghostty` | `skipped` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `skipped` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.593] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.609] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `skipped` (alacritty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | skipped | skipped | skipped | skipped |
| `ghostty` | skipped | skipped | skipped | skipped |
| `kitty` | skipped | skipped | skipped | skipped |
| `alacritty` | skipped | skipped | skipped | skipped |

### Process-Tree Memory Footprint (MiB)

| Terminal | Method | Idle RSS | Idle PSS | Post-100k RSS | Post-100k PSS | 100k Delta RSS |
|---|---|---:|---:|---:|---:|---:|
| `witty` | `headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s` | n/a | n/a | n/a | n/a | n/a |
| `ghostty` | `headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s` | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.593] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.609] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi` | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `alacritty executable not found on PATH or standard install paths` | n/a | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |
|---|---:|---:|---:|
| `witty` | 25,746,672 (24.55 MiB) | 35,566,959 (33.92 MiB) | 37,660,106 (35.92 MiB) |
| `ghostty` | 45,165,232 (43.07 MiB) | 67,299,065 (64.18 MiB) | n/a |
| `kitty` | 473,632 (0.45 MiB) | 257,172,482 (245.26 MiB) | n/a |
| `alacritty` | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |
|---|---:|---:|---:|---:|---:|
| `terminal-stream:dense_ascii` | 5 | 116.116 | 121.707 | 168.613 | 164.329 |
| `terminal-parser:dense_ascii` | 5 | 335.984 | 419.629 | 451.754 | 47.661 |
| `terminal-stream:sgr_color_flood` | 5 | 279.066 | 292.372 | 316.245 | 34.203 |
| `codepoint-width:simd` | 5 | 68.252 | 75.278 | 84.148 | 66.420 |
| `screen-clone:clone` | 5 | 144.791 | 157.279 | 178.667 | n/a |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with macOS.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Linux and macOS results are reported in strictly separate OS sections and are never averaged.
