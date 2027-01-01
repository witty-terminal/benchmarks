# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2027-01-01T18:57:33+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.16` (commit `abce64a`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `true` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 07bc9bb`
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
| `witty` | `PASS` | `Witty 0.0.16` | 44.446 | 10 | 10.574 | 11.266 | 11.266 | [10.335, 10.859] | 195.651 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 828.647 | 10 | 265.205 | 271.979 | 271.979 | [256.809, 267.867] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 768.982 | 10 | 535.009 | 569.011 | 569.011 | [528.280, 545.295] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 89.335 | 10 | 55.957 | 57.263 | 57.263 | [55.521, 56.630] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 26.715 | 10 | 9.189 | 9.483 | 9.483 | [8.904, 9.372] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 81.930 | 10 | 16.955 | 17.540 | 17.540 | [16.707, 17.270] | `UNSUPPORTED` |
| `st` | `PASS` | `/usr/bin/st 0.9.3` | 30.394 | 10 | 15.402 | 15.862 | 15.862 | [15.268, 15.579] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 78.745 MiB/s (253.984 ms) | 122.151 MiB/s (81.866 ms) | 51.534 MiB/s (97.024 ms) | 109.328 MiB/s (45.734 ms) |
| `ghostty` | 119.747 MiB/s (167.019 ms) | 44.422 MiB/s (225.116 ms) | 28.662 MiB/s (174.448 ms) | 70.259 MiB/s (71.165 ms) |
| `kitty` | 43.597 MiB/s (458.747 ms) | 50.244 MiB/s (199.029 ms) | 32.630 MiB/s (153.233 ms) | 44.827 MiB/s (111.541 ms) |
| `alacritty` | 61.552 MiB/s (324.927 ms) | 89.069 MiB/s (112.272 ms) | 64.584 MiB/s (77.419 ms) | 83.296 MiB/s (60.027 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 108.905 MiB/s (183.647 ms) | 124.162 MiB/s (80.540 ms) | 63.982 MiB/s (78.147 ms) | 152.388 MiB/s (32.811 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 38.497 MiB/s (519.517 ms) | 7.533 MiB/s (1327.407 ms) | 39.952 MiB/s (125.150 ms) | 9.359 MiB/s (534.246 ms) |
| `st` | 64.148 MiB/s (311.781 ms) | 76.964 MiB/s (129.931 ms) | 67.508 MiB/s (74.065 ms) | 64.552 MiB/s (77.457 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 186.652 | 157.216 | 193.367 | 163.738 |
| `ghostty` | 7.000 | 93.997 | 249.609 | 212.339 | 260.273 | 223.003 |
| `kitty` | 0.000 | 11.333 | 183.895 | 146.715 | 551.188 | 513.955 |
| `alacritty` | 0.000 | 10.000 | 126.352 | 95.340 | 409.063 | 378.051 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 22.145 | 15.171 | 274.133 | 267.159 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 12.879 | 6.912 | 341.773 | 335.807 |
| `st` | 0.000 | 10.000 | 14.016 | 7.776 | 14.996 | 8.757 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 190.191 MiB | 193.691 MiB | 195.949 MiB | n/a |
| `ghostty` | 258.828 MiB | 263.703 MiB | 266.098 MiB | n/a |
| `kitty` | 189.059 MiB | 553.098 MiB | 3848.617 MiB | n/a |
| `alacritty` | 132.785 MiB | 409.262 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.473 MiB | 273.914 MiB | 2533.012 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 17.047 MiB | 341.816 MiB | 3294.395 MiB | n/a |
| `st` | `UNSUPPORTED` | `UNSUPPORTED` | `UNSUPPORTED` | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 28,120,408 (26.82 MiB) | 0 (0.00 MiB) | 19,113,783 (18.23 MiB) |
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
| `witty` | `PASS` | 35.879 | 94.738 | 27.124 | 190.926 | 12.008 | 202.934 | 186.977 |
| `footclient` | `PASS` | 25.937 | 2.287 | 1.969 | 21.844 | 1.492 | 23.336 | 15.031 |
| `tmux` | `PASS` | 15.790 | 7.904 | 6.872 | 4.480 | 7.527 | 12.008 | 0.145 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 10.719 | 10.812 | 10.812 | 466.461 |
| `screen-clone:clone` | `PASS` | 5 | 60.442 | 61.013 | 61.013 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 98.725 | 103.970 | 103.970 | 202.583 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 22.211 | 22.379 | 22.379 | 225.114 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 22.221 | 22.264 | 22.264 | 225.012 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 22.172 | 22.855 | 22.855 | 225.510 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 22.004 | 23.094 | 23.094 | 227.231 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 26.643 | 27.652 | 27.652 | 750.666 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 23.474 | 25.276 | 25.276 | 852.006 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 27.069 | 27.624 | 27.624 | 738.853 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 26.750 | 27.555 | 27.555 | 747.664 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 42.926 | 44.592 | 44.592 | 232.959 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 54.213 | 56.313 | 56.313 | 184.458 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 43.297 | 43.939 | 43.939 | 230.963 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 42.944 | 43.620 | 43.620 | 232.861 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 41.572 | 42.621 | 42.621 | 120.273 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 44.876 | 45.828 | 45.828 | 111.418 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 42.396 | 43.226 | 43.226 | 117.936 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 42.351 | 43.878 | 43.878 | 118.061 |

## Platform: macOS (`macos-26`)

- **Host / OS:** `Darwin 25.6.0` (`arm64`)
- **CPU / RAM:** `Apple M1 (Virtual)` (3 cores) | `7168.0 MiB`
- **Display / Renderer:** `cocoa_metal` (`display_backend=native_macos`, `gl_renderer=Apple Metal`, `software_gl=false`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: witty startup timed out after 30.0s) | `Witty 0.0.16` | n/a | 0 | n/a | n/a | n/a | n/a | 756.658 |
| `ghostty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: ghostty startup timed out after 30.0s) | `Ghostty 1.4.0` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
| `kitty` | `BLOCKED` (headless macOS WindowServer/NSGL unavailable: kitty exited 1: [0.643] [glfw error 65545]: NSGL: Failed to find a suitable pixel format [0.667] Traceback (most recent call last): File "lib/python3.14/kitty/main.py", line 698, in main File "lib/python3.14/kitty/main.py", line 682, in kitty_main Fi) | `kitty 0.51.1 created by Kovid Goyal` | n/a | 0 | n/a | n/a | n/a | n/a | `UNSUPPORTED` |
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
| `witty` | 27,977,088 (26.68 MiB) | 0 (0.00 MiB) | 26,684,719 (25.45 MiB) |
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
| `codepoint-width:simd` | `PASS` | 5 | 36.510 | 37.870 | 37.870 | 136.949 |
| `screen-clone:clone` | `PASS` | 5 | 84.019 | 87.157 | 87.157 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 210.438 | 236.954 | 236.954 | 95.040 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 42.429 | 46.421 | 46.421 | 117.844 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 42.529 | 43.755 | 43.755 | 117.567 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 42.604 | 44.179 | 44.179 | 117.360 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 43.569 | 48.867 | 48.867 | 114.760 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 66.579 | 70.803 | 70.803 | 300.395 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 51.213 | 64.373 | 64.373 | 390.526 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 64.387 | 66.657 | 66.657 | 310.622 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 63.453 | 68.286 | 68.286 | 315.194 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 65.894 | 69.192 | 69.192 | 151.759 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 88.828 | 95.502 | 95.502 | 112.577 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 79.474 | 84.663 | 84.663 | 125.827 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 71.245 | 79.103 | 79.103 | 140.361 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 75.577 | 79.364 | 79.364 | 66.158 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 82.996 | 97.945 | 97.945 | 60.244 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 82.147 | 96.096 | 96.096 | 60.866 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 80.870 | 101.847 | 101.847 | 61.828 |

## Platform: Windows (`windows-2022`)

- **Host / OS:** `Windows 10.0` (`AMD64`)
- **CPU / RAM:** `INTEL(R) XEON(R) PLATINUM 8573C` (4 cores) | `16378.7 MiB`
- **Display / Renderer:** `win32_wgl` (`display_backend=native_windows`, `gl_renderer=Mesa llvmpipe (WGL)`, `software_gl=true`)
- **Cgroup Throttling:** `cgroup_throttled=false` (cpu=`n/a`, mem=`n/a`)

> Caveat: Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
> Caveat: Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.

### Startup Latency and First Frame (ms)

| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |
|---|---|---|---:|---:|---:|---:|---:|---|---:|
| `witty` | `PASS` | `Witty 0.0.16` | 69.191 | 10 | 68.446 | 70.440 | 70.440 | [67.632, 69.374] | 813.277 |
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
| `witty` | FAIL (timeout) | FAIL (timeout) | FAIL (timeout) | FAIL (timeout) |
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
| `witty` | 0.000 | n/a | 178.070 | n/a | 193.539 | n/a |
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
| `witty` | 183.406 MiB | 193.027 MiB | `FAIL` | n/a |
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
| `witty` | 32,827,904 (31.31 MiB) | 0 (0.00 MiB) | 45,868,060 (43.74 MiB) |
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
| `codepoint-width:simd` | `PASS` | 5 | 30.056 | 30.281 | 30.281 | 166.356 |
| `screen-clone:clone` | `PASS` | 5 | 90.668 | 107.138 | 107.138 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 237.567 | 244.154 | 244.154 | 84.187 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 37.557 | 37.844 | 37.844 | 133.131 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 37.639 | 38.306 | 38.306 | 132.841 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 37.305 | 37.829 | 37.829 | 134.030 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 37.355 | 37.601 | 37.601 | 133.851 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 59.226 | 60.228 | 60.228 | 337.690 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 47.474 | 48.012 | 48.012 | 421.283 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 60.657 | 67.555 | 67.555 | 329.723 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 59.610 | 59.927 | 59.927 | 335.514 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 72.410 | 73.140 | 73.140 | 138.102 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 88.006 | 88.297 | 88.297 | 113.629 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 72.089 | 72.952 | 72.952 | 138.717 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 72.598 | 79.561 | 79.561 | 137.745 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 78.956 | 79.053 | 79.053 | 63.326 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 80.324 | 80.986 | 80.986 | 62.248 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 78.855 | 79.357 | 79.357 | 63.408 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 79.032 | 79.174 | 79.174 | 63.266 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
