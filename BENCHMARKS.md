# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2027-01-02T11:03:06+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.17` (commit `cc3d367`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `true` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 fc4acea`
- **Experimental Order:** `counterbalanced_latin_square` (seed `20260401`)

### Deterministic VT Payloads

| Workload | Bytes | MiB | SHA-256 |
|---|---:|---:|---|
| `alt_screen_tui` | 5,242,880 | 5.000 | `98a7758d5444f3bcf4e3ff26fa15e70c3126401cfd86a15845d595a0331626c2` |
| `dense_ascii` | 20,971,520 | 20.000 | `281a3e9aa4d519a2e6ac1a01094b9b02dbdefe0546fb5092c2a3e8e5c61febeb` |
| `sgr_color_flood` | 10,485,760 | 10.000 | `6208622cb66844f1768e2ee7b1ec7c7c3c0df360b48f01372a30b0835f693be0` |
| `unicode_grapheme` | 5,242,880 | 5.000 | `fd0e3c53bd97d3de274c7a9662a31ea3794fb8090c96b41daf30ab739962a7cd` |

## Platform: Linux (`ubuntu-26.04`)

- **Host / OS:** `Linux 7.0.0-1024-azure` (`x86_64`)
- **CPU / RAM:** `AMD EPYC 9V45 96-Core Processor` (4 cores) | `15983.0 MiB`
- **Display / Renderer:** `x11` (`display_backend=xvfb`, `gl_renderer=llvmpipe (LLVM 22.1.2, 256 bits)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`max 100000`, mem=`max`)

> Caveat: Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.17` | 39.474 | 10 | 11.350 | 12.349 | 12.349 | [10.960, 11.996] | 241.067 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 902.364 | 10 | 274.661 | 281.361 | 281.361 | [268.531, 278.158] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 734.734 | 10 | 577.592 | 603.103 | 603.103 | [558.939, 585.906] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 132.170 | 10 | 59.342 | 62.455 | 62.455 | [57.713, 60.798] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 22.101 | 10 | 9.355 | 9.736 | 9.736 | [9.251, 9.488] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 57.430 | 10 | 17.870 | 18.689 | 18.689 | [17.668, 18.353] | `UNSUPPORTED` |
| `st` | `PASS` | `/usr/bin/st 0.9.3` | 32.412 | 10 | 16.048 | 16.858 | 16.858 | [15.715, 16.482] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 82.526 MiB/s (242.348 ms) | 60.544 MiB/s (165.170 ms) | 50.490 MiB/s (99.030 ms) | 57.440 MiB/s (87.047 ms) |
| `ghostty` | 65.139 MiB/s (307.036 ms) | 47.393 MiB/s (211.000 ms) | 27.623 MiB/s (181.006 ms) | 141.784 MiB/s (35.265 ms) |
| `kitty` | 40.558 MiB/s (493.122 ms) | 47.293 MiB/s (211.448 ms) | 30.399 MiB/s (164.477 ms) | 42.238 MiB/s (118.378 ms) |
| `alacritty` | 55.832 MiB/s (358.220 ms) | 87.493 MiB/s (114.295 ms) | 63.674 MiB/s (78.525 ms) | 81.531 MiB/s (61.326 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 83.132 MiB/s (240.581 ms) | 121.754 MiB/s (82.133 ms) | 63.877 MiB/s (78.276 ms) | 154.794 MiB/s (32.301 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 43.985 MiB/s (454.699 ms) | 7.258 MiB/s (1377.820 ms) | 38.552 MiB/s (129.694 ms) | 9.022 MiB/s (554.218 ms) |
| `st` | 62.953 MiB/s (317.696 ms) | 69.423 MiB/s (144.044 ms) | 69.333 MiB/s (72.116 ms) | 58.165 MiB/s (85.963 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 185.734 | 156.323 | 193.996 | 164.475 |
| `ghostty` | 8.000 | 90.665 | 248.813 | 211.857 | 254.609 | 217.654 |
| `kitty` | 0.000 | 11.333 | 183.977 | 146.893 | 551.281 | 514.147 |
| `alacritty` | 0.000 | 10.000 | 126.449 | 95.474 | 409.152 | 378.177 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 22.086 | 15.127 | 274.090 | 267.131 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 12.980 | 6.929 | 341.867 | 335.815 |
| `st` | 0.000 | 10.000 | 14.191 | 7.843 | 15.172 | 8.823 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 189.906 MiB | 192.664 MiB | 196.301 MiB | n/a |
| `ghostty` | 258.113 MiB | 257.977 MiB | 265.617 MiB | n/a |
| `kitty` | 188.738 MiB | 551.668 MiB | 3849.250 MiB | n/a |
| `alacritty` | 132.973 MiB | 409.391 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.496 MiB | 273.852 MiB | 2533.195 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 16.758 MiB | 341.863 MiB | 3294.262 MiB | n/a |
| `st` | `UNSUPPORTED` | `UNSUPPORTED` | `UNSUPPORTED` | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 28,149,080 (26.85 MiB) | 0 (0.00 MiB) | 19,139,182 (18.25 MiB) |
| `ghostty` | 29,374,944 (28.01 MiB) | 35,415,090 (33.77 MiB) | n/a |
| `kitty` | 84,432 (0.08 MiB) | 31,224,388 (29.78 MiB) | n/a |
| `alacritty` | 8,734,232 (8.33 MiB) | 8,807,459 (8.40 MiB) | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | 491,208 (0.47 MiB) | 622,953 (0.59 MiB) | n/a |
| `footclient` | 31,176 (0.03 MiB) | 622,953 (0.59 MiB) | n/a |
| `xterm` | 927,568 (0.88 MiB) | 2,585,333 (2.47 MiB) | n/a |
| `st` | 95,776 (0.09 MiB) | 108,463 (0.10 MiB) | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | 1,209,016 (1.15 MiB) | 1,276,491 (1.22 MiB) | n/a |

> Note: `kitty` Binary Size reflects its thin Python launcher stub (excluding the Python runtime, frameworks, and bundled libraries), unlike self-contained native executables such as `witty` and `ghostty`.

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `PASS` | 36.040 | 103.549 | 34.527 | 190.340 | 12.023 | 202.363 | 185.121 |
| `footclient` | `PASS` | 20.740 | 2.632 | 2.225 | 21.863 | 1.496 | 23.359 | 14.906 |
| `tmux` | `PASS` | 14.565 | 7.837 | 6.805 | 4.457 | 7.477 | 11.934 | -0.199 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 10.481 | 10.695 | 10.695 | 477.054 |
| `screen-clone:clone` | `PASS` | 5 | 63.209 | 69.914 | 69.914 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 103.370 | 138.748 | 138.748 | 193.480 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 22.846 | 23.598 | 23.598 | 218.857 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 22.967 | 23.576 | 23.576 | 217.704 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 23.110 | 23.885 | 23.885 | 216.357 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 22.970 | 24.667 | 24.667 | 217.675 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 29.193 | 29.669 | 29.669 | 685.096 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 24.566 | 24.954 | 24.954 | 814.133 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 29.507 | 29.568 | 29.568 | 677.805 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 29.217 | 29.685 | 29.685 | 684.533 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 44.958 | 45.173 | 45.173 | 222.430 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 54.629 | 55.204 | 55.204 | 183.053 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 44.349 | 45.380 | 45.380 | 225.484 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 45.329 | 46.199 | 46.199 | 220.609 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 42.931 | 43.298 | 43.298 | 116.466 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 45.020 | 46.549 | 46.549 | 111.062 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 42.602 | 43.515 | 43.515 | 117.365 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 43.039 | 45.153 | 45.153 | 116.174 |

## Platform: macOS (`macos-26`)

- **Host / OS:** `Darwin 25.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`display_backend=native_macos`, `gl_renderer=Apple Metal`, `software_gl=false`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 0.0.17` | n/a | 0 | n/a | n/a | n/a | n/a | 847.121 |
| `ghostty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `kitty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.785] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.827] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `alacritty` | `SKIPPED` (alacritty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `UNSUPPORTED` (foot is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `footclient` | `UNSUPPORTED` (footclient is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `xterm` | `SKIPPED` (xterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `st` | `SKIPPED` (st executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `SKIPPED` (tmux executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `ghostty` | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `kitty` | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| `alacritty` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `footclient` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `xterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `st` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | `BLOCKED` | n/a | n/a | n/a | n/a | n/a |
| `ghostty` | `BLOCKED` | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `BLOCKED` | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `st` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | n/a | n/a | n/a | n/a |
| `ghostty` | n/a | n/a | n/a | n/a |
| `kitty` | n/a | n/a | n/a | n/a |
| `alacritty` | n/a | n/a | n/a | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a | n/a |
| `st` | n/a | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 28,009,984 (26.71 MiB) | 0 (0.00 MiB) | 26,708,905 (25.47 MiB) |
| `ghostty` | 45,165,232 (43.07 MiB) | 0 (0.00 MiB) | n/a |
| `kitty` | 473,632 (0.45 MiB) | 0 (0.00 MiB) | n/a |
| `alacritty` | n/a | n/a | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a |
| `st` | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a |

> Note: `kitty` Binary Size reflects its thin Python launcher stub (excluding the Python runtime, frameworks, and bundled libraries), unlike self-contained native executables such as `witty` and `ghostty`.

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 36.339 | 38.775 | 38.775 | 137.593 |
| `screen-clone:clone` | `PASS` | 5 | 69.177 | 89.852 | 89.852 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 204.325 | 253.451 | 253.451 | 97.883 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 43.069 | 45.452 | 45.452 | 116.093 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 50.726 | 55.128 | 55.128 | 98.569 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 43.432 | 48.116 | 48.116 | 115.122 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 43.574 | 44.767 | 44.767 | 114.747 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 96.121 | 163.043 | 163.043 | 208.071 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 84.515 | 90.128 | 90.128 | 236.644 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 61.996 | 69.209 | 69.209 | 322.601 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 60.912 | 62.671 | 62.671 | 328.343 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 75.614 | 95.927 | 95.927 | 132.251 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 106.660 | 118.394 | 118.394 | 93.756 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 87.092 | 108.103 | 108.103 | 114.821 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 74.219 | 75.309 | 75.309 | 134.736 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 90.631 | 117.839 | 117.839 | 55.169 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 78.022 | 82.100 | 82.100 | 64.084 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 87.103 | 103.419 | 103.419 | 57.403 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 77.803 | 85.165 | 85.165 | 64.265 |

## Platform: Windows (`windows-2022`)

- **Host / OS:** `Windows 10.0` (`AMD64`)
- **CPU / RAM:** `AMD EPYC 7763 64-Core Processor` (4 cores) | `16378.7 MiB`
- **Display / Renderer:** `win32_wgl` (`display_backend=native_windows`, `gl_renderer=Mesa llvmpipe (WGL)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
> Caveat: Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.17` | 63.441 | 10 | 61.957 | 63.115 | 63.115 | [61.540, 62.416] | 925.289 |
| `ghostty` | `UNSUPPORTED` (ghostty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `kitty` | `UNSUPPORTED` (kitty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `alacritty` | `FAIL` (alacritty exited 1: Error: Render(Other("OpenGL error requesting shader version: invalid enum"))) | `alacritty 0.17.0 (94e7c88)` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `UNSUPPORTED` (foot is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `footclient` | `UNSUPPORTED` (footclient is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `xterm` | `UNSUPPORTED` (xterm requires an X11 display server (unsupported on Windows)) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `st` | `UNSUPPORTED` (suckless st requires an X11 display server (unsupported on Windows)) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `UNSUPPORTED` (tmux requires a POSIX PTY environment (unsupported on native Windows)) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | FAIL | FAIL | FAIL | FAIL |
| `ghostty` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `kitty` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `alacritty` | FAIL | FAIL | FAIL | FAIL |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `footclient` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `xterm` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `st` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | n/a | 179.023 | n/a | 194.496 | n/a |
| `ghostty` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `FAIL` | n/a | n/a | n/a | n/a | n/a |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `st` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 183.289 MiB | 193.996 MiB | `FAIL` | n/a |
| `ghostty` | n/a | n/a | n/a | n/a |
| `kitty` | n/a | n/a | n/a | n/a |
| `alacritty` | n/a | n/a | n/a | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a | n/a |
| `st` | n/a | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 32,867,840 (31.35 MiB) | 0 (0.00 MiB) | 45,914,240 (43.79 MiB) |
| `ghostty` | n/a | n/a | n/a |
| `kitty` | n/a | n/a | n/a |
| `alacritty` | 6,003,200 (5.73 MiB) | n/a | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a |
| `st` | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a |

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 28.265 | 28.592 | 28.592 | 176.897 |
| `screen-clone:clone` | `PASS` | 5 | 88.681 | 89.389 | 89.389 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 241.589 | 242.003 | 242.003 | 82.785 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 44.360 | 44.686 | 44.686 | 112.714 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 43.896 | 46.091 | 46.091 | 113.906 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 44.480 | 44.602 | 44.602 | 112.410 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 44.245 | 44.440 | 44.440 | 113.007 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 54.880 | 56.916 | 56.916 | 364.431 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 54.549 | 55.193 | 55.193 | 366.643 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 55.239 | 68.297 | 68.297 | 362.063 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 54.331 | 55.986 | 55.986 | 368.114 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 74.153 | 74.949 | 74.949 | 134.856 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 90.816 | 91.555 | 91.555 | 110.113 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 75.325 | 76.122 | 76.122 | 132.758 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 74.946 | 79.965 | 79.965 | 133.429 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 75.853 | 80.984 | 80.984 | 65.917 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 81.988 | 84.969 | 84.969 | 60.985 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 75.711 | 76.144 | 76.144 | 66.041 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 75.798 | 76.902 | 76.902 | 65.965 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
