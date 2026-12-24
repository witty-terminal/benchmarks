# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 3.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-24T00:38:18.810813+00:00`
- **Witty Source:** `ulises-jeremias/witty@feat/production-witty` (commit `d4baed9`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)

### Deterministic VT Payloads

| Workload | Bytes | MiB | SHA-256 |
|---|---:|---:|---|
| `dense_ascii` | 20,971,520 | 20.000 | `f531fc229509b4fa3e685b8954a2437fe27e0dbf4bd1102b5cbdf5acbd55abbb` |
| `sgr_color_flood` | 10,485,760 | 10.000 | `66609b23cd977d578b4fb7520edcec976ec8c8a9af2ee7b1253aa9a073c91eb9` |
| `unicode_grapheme` | 5,242,880 | 5.000 | `4dbbf495a1ec58abbcf209b5158d7f24175a5be2b8b51415acece182845f38fa` |
| `alt_screen_tui` | 5,242,880 | 5.000 | `bb3a7400c0fdcae736c0f4993f782a1ea9b49cf145981f5b3233b3fe359f8074` |

## Platform: Linux (`ubuntu-26.04`)

- **Host / OS:** `Linux 7.0.0-1024-azure` (`x86_64`)
- **CPU / RAM:** `INTEL(R) XEON(R) PLATINUM 8573C` (4 cores) | `15982.0 MiB`
- **Display / Renderer:** `x11` (`gl_renderer=llvmpipe (LLVM 22.1.2, 256 bits)`, `software_gl=True`)

> Caveat: Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with macOS.

### Startup Latency (ms)

| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `ok` | `Witty 1.3.0-feat-production-witty+d4baed9` | 493.120 | 10 | 116.221 | 118.888 | 121.238 | 121.238 | 1.601 |
| `ghostty` | `ok` | `Ghostty 1.4.0` | 1393.593 | 10 | 365.958 | 372.531 | 393.800 | 393.800 | 8.537 |
| `kitty` | `ok` | `kitty 0.45.0 created by Kovid Goyal` | 1133.437 | 10 | 802.103 | 804.960 | 817.146 | 817.146 | 4.654 |
| `alacritty` | `ok` | `alacritty 0.16.1` | 263.692 | 10 | 72.017 | 73.387 | 75.674 | 75.674 | 1.323 |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 26.489 MiB/s (755.029 ms) | 10.292 MiB/s (971.669 ms) | 7.481 MiB/s (668.334 ms) | 15.317 MiB/s (326.439 ms) |
| `ghostty` | 97.974 MiB/s (204.136 ms) | 36.073 MiB/s (277.216 ms) | 20.530 MiB/s (243.551 ms) | 48.523 MiB/s (103.043 ms) |
| `kitty` | 26.755 MiB/s (747.534 ms) | 30.704 MiB/s (325.693 ms) | 20.863 MiB/s (239.661 ms) | 29.091 MiB/s (171.877 ms) |
| `alacritty` | 28.134 MiB/s (710.877 ms) | 56.264 MiB/s (177.735 ms) | 35.032 MiB/s (142.726 ms) | 58.259 MiB/s (85.824 ms) |

### Process-Tree Memory Footprint (MiB)

| Terminal | Method | Idle RSS | Idle PSS | Post-100k RSS | Post-100k PSS | 100k Delta RSS |
|---|---|---:|---:|---:|---:|---:|
| `witty` | `linux_proc_smaps_rollup` | 209.477 | 176.058 | 239.660 | 206.129 | +30.184 |
| `ghostty` | `linux_proc_smaps_rollup` | 256.535 | 216.400 | 277.680 | 237.545 | +21.145 |
| `kitty` | `linux_proc_smaps_rollup` | 191.453 | 151.149 | 565.613 | 525.250 | +374.160 |
| `alacritty` | `linux_proc_smaps_rollup` | 133.871 | 99.951 | 423.379 | 389.459 | +289.508 |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |
|---|---:|---:|---:|
| `witty` | 26,174,912 (24.96 MiB) | 29,845,059 (28.46 MiB) | 17,935,430 (17.10 MiB) |
| `ghostty` | 29,374,944 (28.01 MiB) | 35,415,090 (33.77 MiB) | n/a |
| `kitty` | 84,432 (0.08 MiB) | 34,669,270 (33.06 MiB) | n/a |
| `alacritty` | 8,734,232 (8.33 MiB) | 8,807,459 (8.40 MiB) | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |
|---|---:|---:|---:|---:|---:|
| `terminal-stream:dense_ascii` | 5 | 63.608 | 67.565 | 69.299 | 296.011 |
| `terminal-parser:dense_ascii` | 5 | 359.368 | 360.364 | 402.157 | 55.499 |
| `terminal-stream:sgr_color_flood` | 5 | 345.584 | 351.113 | 363.114 | 28.481 |
| `codepoint-width:simd` | 5 | 53.040 | 53.187 | 53.291 | 94.008 |
| `screen-clone:clone` | 5 | 169.386 | 170.250 | 171.046 | n/a |

## Platform: macOS (`macos-15`)

- **Host / OS:** `Darwin 24.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`gl_renderer=Apple Metal`, `software_gl=False`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency (ms)

| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `skipped` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 1.3.0-feat-production-witty+d4baed9` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
| `ghostty` | `skipped` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `skipped` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.521] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.539] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |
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
| `kitty` | `headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.521] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.539] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi` | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `alacritty executable not found on PATH or standard install paths` | n/a | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |
|---|---:|---:|---:|
| `witty` | 25,746,672 (24.55 MiB) | 35,566,959 (33.92 MiB) | 37,660,257 (35.92 MiB) |
| `ghostty` | 45,165,232 (43.07 MiB) | 67,299,065 (64.18 MiB) | n/a |
| `kitty` | 473,632 (0.45 MiB) | 257,172,482 (245.26 MiB) | n/a |
| `alacritty` | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |
|---|---:|---:|---:|---:|---:|
| `terminal-stream:dense_ascii` | 5 | 85.415 | 105.600 | 150.982 | 189.394 |
| `terminal-parser:dense_ascii` | 5 | 308.567 | 330.605 | 335.916 | 60.495 |
| `terminal-stream:sgr_color_flood` | 5 | 234.000 | 269.792 | 314.274 | 37.066 |
| `codepoint-width:simd` | 5 | 68.023 | 73.826 | 79.158 | 67.727 |
| `screen-clone:clone` | 5 | 153.632 | 159.077 | 199.763 | n/a |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with macOS.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Linux and macOS results are reported in strictly separate OS sections and are never averaged.
