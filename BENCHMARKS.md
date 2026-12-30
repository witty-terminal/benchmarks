# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-30T08:14:50+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.13` (commit `e5d0cc2`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `false` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 429c846`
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
- **CPU / RAM:** `AMD EPYC 7763 64-Core Processor` (4 cores) | `15983.0 MiB`
- **Display / Renderer:** `x11` (`display_backend=xvfb`, `gl_renderer=llvmpipe (LLVM 22.1.2, 256 bits)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`max 100000`, mem=`max`)

> Caveat: Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.13` | 50.017 | 10 | 13.816 | 14.479 | 14.479 | [13.659, 14.114] | 267.566 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 1296.834 | 10 | 377.458 | 389.367 | 389.367 | [375.677, 382.205] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 1139.521 | 10 | 842.170 | 857.201 | 857.201 | [839.645, 848.945] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 293.751 | 10 | 78.962 | 81.025 | 81.025 | [78.535, 80.131] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 29.296 | 10 | 11.803 | 12.255 | 12.255 | [11.684, 12.052] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 113.063 | 10 | 25.870 | 26.300 | 26.300 | [24.704, 26.070] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 58.554 MiB/s (341.566 ms) | 39.950 MiB/s (250.312 ms) | 16.140 MiB/s (309.793 ms) | 61.000 MiB/s (81.967 ms) |
| `ghostty` | 57.240 MiB/s (349.409 ms) | 27.624 MiB/s (362.003 ms) | 19.857 MiB/s (251.806 ms) | 45.899 MiB/s (108.934 ms) |
| `kitty` | 24.612 MiB/s (812.599 ms) | 27.750 MiB/s (360.362 ms) | 18.771 MiB/s (266.364 ms) | 26.272 MiB/s (190.315 ms) |
| `alacritty` | 31.659 MiB/s (631.724 ms) | 44.170 MiB/s (226.398 ms) | 39.404 MiB/s (126.892 ms) | 46.279 MiB/s (108.040 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 66.733 MiB/s (299.702 ms) | 71.781 MiB/s (139.313 ms) | 39.918 MiB/s (125.258 ms) | 78.858 MiB/s (63.405 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 23.760 MiB/s (841.750 ms) | 4.380 MiB/s (2283.161 ms) | 20.871 MiB/s (239.566 ms) | 4.683 MiB/s (1067.696 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 189.531 | 158.979 | 196.422 | 165.677 |
| `ghostty` | 10.333 | 94.663 | 249.457 | 212.215 | 263.719 | 226.455 |
| `kitty` | 0.000 | 11.333 | 185.398 | 148.271 | 552.699 | 515.520 |
| `alacritty` | 0.000 | 10.000 | 126.465 | 95.448 | 409.117 | 378.101 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 21.813 | 14.985 | 273.809 | 266.981 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 12.918 | 6.969 | 341.801 | 335.852 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 193.598 MiB | 196.289 MiB | 198.621 MiB | n/a |
| `ghostty` | 258.863 MiB | 263.059 MiB | 268.945 MiB | n/a |
| `kitty` | 188.969 MiB | 552.055 MiB | 3849.172 MiB | n/a |
| `alacritty` | 132.648 MiB | 409.242 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.512 MiB | 274.164 MiB | 2533.262 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 17.156 MiB | 341.727 MiB | 3294.395 MiB | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 27,444,176 (26.17 MiB) | 0 (0.00 MiB) | 18,731,408 (17.86 MiB) |
| `ghostty` | 29,374,944 (28.01 MiB) | 35,415,090 (33.77 MiB) | n/a |
| `kitty` | 84,432 (0.08 MiB) | 31,224,388 (29.78 MiB) | n/a |
| `alacritty` | 8,734,232 (8.33 MiB) | 8,807,459 (8.40 MiB) | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | 491,208 (0.47 MiB) | 622,953 (0.59 MiB) | n/a |
| `footclient` | 31,176 (0.03 MiB) | 622,953 (0.59 MiB) | n/a |
| `xterm` | 927,568 (0.88 MiB) | 2,585,333 (2.47 MiB) | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | 1,209,016 (1.15 MiB) | 1,276,491 (1.22 MiB) | n/a |

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |
| `footclient` | `PASS` | 31.037 | 2.696 | 2.528 | 22.301 | 1.492 | 23.793 | 15.266 |
| `tmux` | `PASS` | 20.770 | 9.625 | 8.721 | 4.543 | 7.625 | 12.168 | 0.125 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 22.060 | 23.701 | 23.701 | 226.655 |
| `screen-clone:clone` | `PASS` | 5 | 92.623 | 96.292 | 96.292 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 168.102 | 337.163 | 337.163 | 118.975 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 36.788 | 36.840 | 36.840 | 135.914 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 37.045 | 37.401 | 37.401 | 134.971 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 36.034 | 37.761 | 37.761 | 138.758 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 36.574 | 36.786 | 36.786 | 136.709 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 62.578 | 65.126 | 65.126 | 319.601 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 48.808 | 48.996 | 48.996 | 409.769 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 62.247 | 62.551 | 62.551 | 321.301 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 61.870 | 62.289 | 62.289 | 323.258 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 99.689 | 105.257 | 105.257 | 100.312 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 94.769 | 95.135 | 95.135 | 105.520 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 99.473 | 104.633 | 104.633 | 100.530 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 98.814 | 100.123 | 100.123 | 101.200 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 131.230 | 132.921 | 132.921 | 38.101 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 248.552 | 249.633 | 249.633 | 20.117 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 131.817 | 132.511 | 132.511 | 37.931 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 131.295 | 131.713 | 131.713 | 38.082 |

## Platform: macOS (`macos-15`)

- **Host / OS:** `Darwin 24.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`display_backend=native_macos`, `gl_renderer=Apple Metal`, `software_gl=false`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 0.0.13` | n/a | 0 | n/a | n/a | n/a | n/a | 450.015 |
| `ghostty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `kitty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.470] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.486] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `alacritty` | `SKIPPED` (alacritty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `UNSUPPORTED` (foot is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `footclient` | `UNSUPPORTED` (footclient is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `xterm` | `SKIPPED` (xterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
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
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 27,046,704 (25.79 MiB) | 0 (0.00 MiB) | 26,372,237 (25.15 MiB) |
| `ghostty` | 45,165,232 (43.07 MiB) | 0 (0.00 MiB) | n/a |
| `kitty` | 473,632 (0.45 MiB) | 0 (0.00 MiB) | n/a |
| `alacritty` | n/a | n/a | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a |

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 27.610 | 28.089 | 28.089 | 181.094 |
| `screen-clone:clone` | `PASS` | 5 | 68.763 | 75.650 | 75.650 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 192.042 | 198.631 | 198.631 | 104.144 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 34.258 | 41.324 | 41.324 | 145.951 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 33.093 | 34.482 | 34.482 | 151.089 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 33.057 | 36.275 | 36.275 | 151.254 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 33.208 | 33.720 | 33.720 | 150.566 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 53.548 | 60.823 | 60.823 | 373.497 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 42.972 | 73.652 | 73.652 | 465.419 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 48.555 | 49.308 | 49.308 | 411.904 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 48.207 | 64.016 | 64.016 | 414.878 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 60.156 | 63.642 | 63.642 | 166.234 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 69.554 | 75.050 | 75.050 | 143.773 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 62.132 | 75.631 | 75.631 | 160.948 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 59.533 | 60.297 | 60.297 | 167.974 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 80.976 | 93.987 | 93.987 | 61.747 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 206.073 | 212.932 | 212.932 | 24.263 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 79.133 | 80.332 | 80.332 | 63.185 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 81.470 | 108.805 | 108.805 | 61.372 |

## Platform: Windows (`windows-2022`)

- **Host / OS:** `Windows 10.0` (`AMD64`)
- **CPU / RAM:** `AMD EPYC 9V45 96-Core Processor` (4 cores) | `16378.7 MiB`
- **Display / Renderer:** `win32_wgl` (`display_backend=native_windows`, `gl_renderer=Mesa llvmpipe (WGL)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
> Caveat: Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.13` | 45.887 | 10 | 48.402 | 49.811 | 49.811 | [46.940, 49.224] | 604.754 |
| `ghostty` | `UNSUPPORTED` (ghostty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `kitty` | `UNSUPPORTED` (kitty executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `alacritty` | `FAIL` (alacritty exited 1: Error: Render(Other("OpenGL error requesting shader version: invalid enum"))) | `alacritty 0.17.0 (94e7c88)` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `UNSUPPORTED` (foot is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `footclient` | `UNSUPPORTED` (footclient is a Linux Wayland-only terminal emulator) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `xterm` | `UNSUPPORTED` (xterm requires an X11 display server (unsupported on Windows)) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `UNSUPPORTED` (tmux requires a POSIX PTY environment (unsupported on native Windows)) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 2.290 MiB/s (8734.335 ms) | 5.824 MiB/s (1717.103 ms) | 2.175 MiB/s (2298.664 ms) | 8.487 MiB/s (589.128 ms) |
| `ghostty` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `kitty` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `alacritty` | FAIL | FAIL | FAIL | FAIL |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `footclient` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `xterm` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED | UNSUPPORTED |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 3.125 | n/a | 174.902 | n/a | 176.762 | n/a |
| `ghostty` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `kitty` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `alacritty` | `FAIL` | n/a | n/a | n/a | n/a | n/a |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 176.277 MiB | 176.277 MiB | 178.547 MiB | n/a |
| `ghostty` | n/a | n/a | n/a | n/a |
| `kitty` | n/a | n/a | n/a | n/a |
| `alacritty` | n/a | n/a | n/a | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 31,865,856 (30.39 MiB) | 0 (0.00 MiB) | 45,047,667 (42.96 MiB) |
| `ghostty` | n/a | n/a | n/a |
| `kitty` | n/a | n/a | n/a |
| `alacritty` | 6,003,200 (5.73 MiB) | n/a | n/a |
| `wezterm` | n/a | n/a | n/a |
| `foot` | n/a | n/a | n/a |
| `footclient` | n/a | n/a | n/a |
| `xterm` | n/a | n/a | n/a |
| `rio` | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a |

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 14.971 | 15.033 | 15.033 | 333.979 |
| `screen-clone:clone` | `PASS` | 5 | 66.234 | 68.720 | 68.720 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 134.602 | 136.778 | 136.778 | 148.586 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 25.619 | 25.714 | 25.714 | 195.168 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 26.008 | 26.291 | 26.291 | 192.249 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 26.023 | 26.195 | 26.195 | 192.138 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 24.907 | 26.881 | 26.881 | 200.747 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 33.677 | 35.109 | 35.109 | 593.877 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 32.475 | 32.806 | 32.806 | 615.858 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 33.229 | 34.252 | 34.252 | 601.884 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 33.655 | 34.092 | 34.092 | 594.265 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 56.767 | 57.399 | 57.399 | 176.159 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 60.062 | 61.321 | 61.321 | 166.495 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 57.161 | 59.060 | 59.060 | 174.944 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 56.481 | 57.548 | 57.548 | 177.051 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 76.166 | 78.072 | 78.072 | 65.646 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 240.426 | 242.273 | 242.273 | 20.796 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 77.604 | 77.705 | 77.705 | 64.430 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 75.584 | 76.981 | 76.981 | 66.152 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
