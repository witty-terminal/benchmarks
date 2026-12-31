# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-31T03:32:02+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.15` (commit `74b1512`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `true` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 ba2ab97`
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
| `witty` | `PASS` | `Witty 0.0.15` | 49.042 | 10 | 13.503 | 14.093 | 14.093 | [13.357, 13.725] | 265.944 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 1275.240 | 10 | 376.525 | 380.095 | 380.095 | [374.763, 377.864] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 1175.453 | 10 | 832.345 | 846.076 | 846.076 | [829.657, 838.398] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 127.619 | 10 | 78.146 | 78.722 | 78.722 | [77.590, 78.409] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 28.617 | 10 | 11.618 | 11.914 | 11.914 | [11.550, 11.776] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 138.443 | 10 | 25.627 | 26.571 | 26.571 | [24.482, 26.038] | `UNSUPPORTED` |
| `st` | `PASS` | `/usr/bin/st 0.9.3` | 36.641 | 10 | 22.432 | 23.284 | 23.284 | [22.243, 22.823] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 66.192 MiB/s (302.151 ms) | 70.284 MiB/s (142.279 ms) | 38.071 MiB/s (131.333 ms) | 49.290 MiB/s (101.440 ms) |
| `ghostty` | 57.820 MiB/s (345.904 ms) | 34.874 MiB/s (286.748 ms) | 17.916 MiB/s (279.073 ms) | 33.396 MiB/s (149.720 ms) |
| `kitty` | 24.574 MiB/s (813.864 ms) | 28.131 MiB/s (355.482 ms) | 18.791 MiB/s (266.091 ms) | 26.275 MiB/s (190.296 ms) |
| `alacritty` | 31.286 MiB/s (639.267 ms) | 45.028 MiB/s (222.086 ms) | 38.684 MiB/s (129.252 ms) | 47.292 MiB/s (105.726 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 66.001 MiB/s (303.025 ms) | 70.678 MiB/s (141.487 ms) | 39.313 MiB/s (127.184 ms) | 79.821 MiB/s (62.640 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 23.745 MiB/s (842.297 ms) | 4.327 MiB/s (2311.056 ms) | 21.274 MiB/s (235.025 ms) | 4.885 MiB/s (1023.540 ms) |
| `st` | 37.813 MiB/s (528.912 ms) | 41.962 MiB/s (238.311 ms) | 40.786 MiB/s (122.591 ms) | 34.653 MiB/s (144.289 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 189.219 | 158.602 | 195.836 | 165.162 |
| `ghostty` | 11.000 | 90.330 | 249.109 | 212.107 | 256.168 | 219.166 |
| `kitty` | 0.000 | 11.333 | 184.340 | 147.210 | 551.637 | 514.459 |
| `alacritty` | 0.000 | 10.000 | 126.594 | 95.680 | 409.203 | 378.289 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 21.777 | 14.927 | 273.781 | 266.931 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 12.984 | 6.906 | 341.879 | 335.801 |
| `st` | 0.000 | 10.000 | 14.086 | 7.749 | 15.066 | 8.729 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 193.051 MiB | 195.898 MiB | 198.230 MiB | n/a |
| `ghostty` | 258.570 MiB | 269.730 MiB | 261.711 MiB | n/a |
| `kitty` | 189.523 MiB | 551.488 MiB | 3850.043 MiB | n/a |
| `alacritty` | 133.195 MiB | 409.434 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.484 MiB | 273.945 MiB | 2532.996 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 17.063 MiB | 341.820 MiB | 3294.387 MiB | n/a |
| `st` | `UNSUPPORTED` | `UNSUPPORTED` | `UNSUPPORTED` | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 27,493,112 (26.22 MiB) | 0 (0.00 MiB) | 18,783,504 (17.91 MiB) |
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

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `PASS` | 41.050 | 107.875 | 22.903 | 194.383 | 12.020 | 206.402 | 187.910 |
| `footclient` | `PASS` | 31.039 | 2.579 | 2.462 | 21.855 | 1.492 | 23.348 | 14.871 |
| `tmux` | `PASS` | 18.943 | 9.476 | 8.578 | 4.500 | 7.422 | 11.922 | -0.211 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 21.906 | 21.978 | 21.978 | 228.248 |
| `screen-clone:clone` | `PASS` | 5 | 88.215 | 91.956 | 91.956 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 167.675 | 167.888 | 167.888 | 119.278 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 37.027 | 37.738 | 37.738 | 135.037 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 36.159 | 36.602 | 36.602 | 138.278 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 36.414 | 36.522 | 36.522 | 137.310 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 36.780 | 37.386 | 37.386 | 135.943 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 61.264 | 62.358 | 62.358 | 326.456 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 47.493 | 48.154 | 48.154 | 421.115 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 61.233 | 61.604 | 61.604 | 326.621 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 62.122 | 63.031 | 63.031 | 321.947 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 77.733 | 81.686 | 81.686 | 128.645 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 89.272 | 89.998 | 89.998 | 112.017 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 76.442 | 76.750 | 76.750 | 130.818 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 76.870 | 77.707 | 77.707 | 130.090 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 73.565 | 73.616 | 73.616 | 67.967 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 75.637 | 75.724 | 75.724 | 66.105 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 73.207 | 73.561 | 73.561 | 68.299 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 72.940 | 73.603 | 73.603 | 68.549 |

## Platform: macOS (`macos-26`)

- **Host / OS:** `Darwin 25.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`display_backend=native_macos`, `gl_renderer=Apple Metal`, `software_gl=false`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 0.0.15` | n/a | 0 | n/a | n/a | n/a | n/a | 951.324 |
| `ghostty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `kitty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.891] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.921] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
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
| `witty` | 27,549,056 (26.27 MiB) | 0 (0.00 MiB) | 26,428,666 (25.20 MiB) |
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

### Server / Client Architecture (Separated from Standalone)

| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `witty` | `UNSUPPORTED` | n/a | n/a | n/a | n/a | n/a | n/a | n/a |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 51.879 | 74.127 | 74.127 | 96.378 |
| `screen-clone:clone` | `PASS` | 5 | 98.023 | 107.722 | 107.722 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 251.740 | 271.883 | 271.883 | 79.447 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 65.156 | 77.226 | 77.226 | 76.739 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 88.596 | 104.566 | 104.566 | 56.436 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 64.092 | 70.861 | 70.861 | 78.013 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 69.723 | 72.631 | 72.631 | 71.712 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 66.028 | 67.312 | 67.312 | 302.902 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 51.556 | 53.822 | 53.822 | 387.928 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 61.274 | 62.101 | 62.101 | 326.403 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 57.645 | 62.300 | 62.300 | 346.951 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 122.367 | 131.963 | 131.963 | 81.721 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 127.499 | 152.505 | 152.505 | 78.432 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 134.114 | 151.605 | 151.605 | 74.563 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 108.772 | 130.170 | 130.170 | 91.935 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 97.901 | 136.480 | 136.480 | 51.072 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 105.790 | 112.874 | 112.874 | 47.263 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 105.553 | 106.623 | 106.623 | 47.370 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 102.366 | 114.300 | 114.300 | 48.844 |

## Platform: Windows (`windows-2022`)

- **Host / OS:** `Windows 10.0` (`AMD64`)
- **CPU / RAM:** `AMD EPYC 9V74 80-Core Processor` (4 cores) | `16378.7 MiB`
- **Display / Renderer:** `win32_wgl` (`display_backend=native_windows`, `gl_renderer=Mesa llvmpipe (WGL)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
> Caveat: Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.15` | 53.519 | 10 | 58.318 | 60.874 | 60.874 | [57.666, 59.676] | 729.954 |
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
| `witty` | 22.395 | n/a | 177.438 | n/a | 193.051 | n/a |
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
| `witty` | 180.523 MiB | 191.707 MiB | `FAIL` | n/a |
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
| `witty` | 31,803,904 (30.33 MiB) | 0 (0.00 MiB) | 45,050,641 (42.96 MiB) |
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
| `codepoint-width:simd` | `PASS` | 5 | 24.026 | 25.351 | 25.351 | 208.108 |
| `screen-clone:clone` | `PASS` | 5 | 81.770 | 87.154 | 87.154 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 248.890 | 452.628 | 452.628 | 80.357 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 35.651 | 36.448 | 36.448 | 140.249 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 33.557 | 34.831 | 34.831 | 149.000 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 33.964 | 35.525 | 35.525 | 147.215 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 33.353 | 33.844 | 33.844 | 149.912 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 57.478 | 59.824 | 59.824 | 347.959 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 48.540 | 48.953 | 48.953 | 412.031 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 53.090 | 59.260 | 59.260 | 376.719 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 58.447 | 58.886 | 58.886 | 342.190 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 71.407 | 73.623 | 73.623 | 140.042 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 84.291 | 86.379 | 86.379 | 118.637 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 72.680 | 78.055 | 78.055 | 137.589 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 71.711 | 72.685 | 72.685 | 139.449 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 70.840 | 71.867 | 71.867 | 70.582 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 74.437 | 75.890 | 75.890 | 67.171 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 73.150 | 74.909 | 74.909 | 68.353 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 69.728 | 72.578 | 72.578 | 71.707 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
