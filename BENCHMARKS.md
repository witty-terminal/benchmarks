# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-30T16:28:55+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.14` (commit `5b48ae8`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `true` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 74023a6`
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
| `witty` | `PASS` | `Witty 0.0.14` | 46.059 | 10 | 10.941 | 11.404 | 11.404 | [10.630, 11.167] | 189.910 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 861.752 | 10 | 265.240 | 274.765 | 274.765 | [257.035, 269.252] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 684.077 | 10 | 530.328 | 540.395 | 540.395 | [520.663, 535.949] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 98.397 | 10 | 56.544 | 58.648 | 58.648 | [55.799, 57.656] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 24.490 | 10 | 8.509 | 8.749 | 8.749 | [8.381, 8.659] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 74.965 | 10 | 17.185 | 18.150 | 18.150 | [16.830, 17.463] | `UNSUPPORTED` |
| `st` | `PASS` | `/usr/bin/st 0.9.3` | 55.709 | 10 | 15.350 | 16.024 | 16.024 | [15.101, 15.674] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 79.199 MiB/s (252.529 ms) | 54.137 MiB/s (184.716 ms) | 28.641 MiB/s (174.572 ms) | 94.272 MiB/s (53.038 ms) |
| `ghostty` | 85.964 MiB/s (232.656 ms) | 33.054 MiB/s (302.534 ms) | 26.074 MiB/s (191.761 ms) | 81.959 MiB/s (61.006 ms) |
| `kitty` | 45.436 MiB/s (440.180 ms) | 51.511 MiB/s (194.134 ms) | 31.884 MiB/s (156.817 ms) | 46.869 MiB/s (106.681 ms) |
| `alacritty` | 59.236 MiB/s (337.634 ms) | 91.845 MiB/s (108.879 ms) | 66.782 MiB/s (74.871 ms) | 89.842 MiB/s (55.653 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 115.760 MiB/s (172.771 ms) | 134.745 MiB/s (74.214 ms) | 70.033 MiB/s (71.395 ms) | 170.149 MiB/s (29.386 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 43.835 MiB/s (456.259 ms) | 7.922 MiB/s (1262.242 ms) | 40.641 MiB/s (123.028 ms) | 9.279 MiB/s (538.880 ms) |
| `st` | 66.038 MiB/s (302.855 ms) | 74.164 MiB/s (134.836 ms) | 70.727 MiB/s (70.694 ms) | 62.004 MiB/s (80.640 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 189.719 | 159.271 | 195.566 | 164.919 |
| `ghostty` | 6.000 | 91.998 | 245.723 | 208.656 | 258.641 | 221.574 |
| `kitty` | 0.000 | 11.333 | 184.805 | 147.570 | 552.109 | 514.823 |
| `alacritty` | 0.000 | 10.000 | 126.668 | 95.672 | 409.336 | 378.340 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 21.914 | 15.085 | 273.898 | 267.069 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 13.035 | 7.018 | 341.930 | 335.912 |
| `st` | 0.000 | 10.000 | 14.258 | 7.913 | 15.227 | 8.882 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 193.504 MiB | 195.703 MiB | 198.500 MiB | n/a |
| `ghostty` | 254.938 MiB | 265.176 MiB | 266.035 MiB | n/a |
| `kitty` | 189.301 MiB | 552.871 MiB | 3849.480 MiB | n/a |
| `alacritty` | 132.895 MiB | 409.184 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.551 MiB | 274.184 MiB | 2533.297 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 17.004 MiB | 341.805 MiB | 3294.383 MiB | n/a |
| `st` | `UNSUPPORTED` | `UNSUPPORTED` | `UNSUPPORTED` | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 27,456,480 (26.18 MiB) | 0 (0.00 MiB) | 18,745,135 (17.88 MiB) |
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
| `witty` | `PASS` | 35.822 | 79.483 | 16.579 | 195.391 | 11.938 | 207.328 | 189.855 |
| `footclient` | `PASS` | 25.740 | 1.876 | 1.830 | 22.125 | 1.496 | 23.621 | 15.000 |
| `tmux` | `PASS` | 16.809 | 7.663 | 6.378 | 4.480 | 7.281 | 11.762 | -0.352 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 10.515 | 10.758 | 10.758 | 475.511 |
| `screen-clone:clone` | `PASS` | 5 | 57.301 | 58.275 | 58.275 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 102.835 | 232.826 | 232.826 | 194.486 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 20.201 | 20.519 | 20.519 | 247.512 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 20.103 | 20.370 | 20.370 | 248.719 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 19.549 | 20.351 | 20.351 | 255.768 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 19.588 | 20.795 | 20.795 | 255.258 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 27.333 | 27.708 | 27.708 | 731.716 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 21.996 | 22.203 | 22.203 | 909.256 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 26.272 | 26.375 | 26.375 | 761.267 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 26.811 | 34.250 | 34.250 | 745.962 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 59.938 | 61.270 | 61.270 | 166.839 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 53.539 | 55.034 | 55.034 | 186.780 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 58.555 | 58.771 | 58.771 | 170.780 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 58.629 | 62.044 | 62.044 | 170.564 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 80.581 | 81.657 | 81.657 | 62.049 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 226.655 | 249.476 | 249.476 | 22.060 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 88.735 | 102.618 | 102.618 | 56.348 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 82.414 | 86.410 | 86.410 | 60.669 |

## Platform: macOS (`macos-15`)

- **Status:** `skipped` / `SKIPPED` (macOS benchmark artifact not provided)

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
| `witty` | `PASS` | `Witty 0.0.14` | 47.170 | 10 | 47.817 | 50.772 | 50.772 | [46.508, 49.163] | 583.917 |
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
| `witty` | 2.396 MiB/s (8346.824 ms) | 6.051 MiB/s (1652.707 ms) | 2.265 MiB/s (2207.384 ms) | 8.698 MiB/s (574.813 ms) |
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
| `witty` | 9.896 | n/a | 174.758 | n/a | 176.684 | n/a |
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
| `witty` | 176.652 MiB | 176.266 MiB | 176.949 MiB | n/a |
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
| `witty` | 31,875,584 (30.40 MiB) | 0 (0.00 MiB) | 45,059,864 (42.97 MiB) |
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
| `codepoint-width:simd` | `PASS` | 5 | 13.668 | 14.229 | 14.229 | 365.818 |
| `screen-clone:clone` | `PASS` | 5 | 58.392 | 62.040 | 62.040 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 128.875 | 248.348 | 248.348 | 155.189 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 23.903 | 24.226 | 24.226 | 209.179 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 24.021 | 24.314 | 24.314 | 208.151 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 24.624 | 25.309 | 25.309 | 203.054 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 23.779 | 24.115 | 24.115 | 210.270 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 31.425 | 31.846 | 31.846 | 636.436 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 29.974 | 30.112 | 30.112 | 667.245 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 31.910 | 33.264 | 33.264 | 626.763 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 31.241 | 32.219 | 32.219 | 640.184 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 54.362 | 54.937 | 54.937 | 183.952 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 56.814 | 58.132 | 58.132 | 176.013 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 54.843 | 55.810 | 55.810 | 182.339 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 55.175 | 59.448 | 59.448 | 181.242 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 73.107 | 73.808 | 73.808 | 68.393 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 230.183 | 235.807 | 235.807 | 21.722 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 72.618 | 73.542 | 73.542 | 68.853 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 73.676 | 76.878 | 76.878 | 67.865 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
