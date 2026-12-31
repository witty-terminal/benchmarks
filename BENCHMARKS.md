# Witty Terminal Benchmarks

Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: 4.0.0`). No hand-edited or fabricated numbers.

## Run Metadata

- **Generated (UTC):** `2026-12-31T00:17:39+00:00`
- **Witty Source:** `witty-terminal/witty@0.0.15` (commit `74b1512`)
- **Payload Seed / Scale:** `20260401` (scale `1.0`)
- **Witty Dirty State:** `true` | **Compiler:** `Ubuntu clang version 21.1.8 (6ubuntu1)` | **V:** `V 0.5.3 bab8291`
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
| `witty` | `PASS` | `Witty 0.0.15` | 48.225 | 10 | 14.541 | 15.877 | 15.877 | [14.076, 14.975] | 277.875 |
| `ghostty` | `PASS` | `Ghostty 1.4.0` | 1212.358 | 10 | 385.579 | 392.339 | 392.339 | [384.174, 389.289] | `UNSUPPORTED` |
| `kitty` | `PASS` | `kitty 0.45.0 created by Kovid Goyal` | 1352.823 | 10 | 862.527 | 890.673 | 890.673 | [852.776, 871.708] | `UNSUPPORTED` |
| `alacritty` | `PASS` | `alacritty 0.16.1` | 124.006 | 10 | 81.849 | 93.395 | 93.395 | [80.195, 85.645] | `UNSUPPORTED` |
| `wezterm` | `SKIPPED` (wezterm executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `foot` | `PASS` | `foot version: 1.25.0 +pgo +ime +graphemes -assertions` | 29.352 | 10 | 12.304 | 13.301 | 13.301 | [12.122, 12.644] | `UNSUPPORTED` |
| `footclient` | `PASS` | `footclient version: 1.25.0 +pgo +ime +graphemes -assertions` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |
| `xterm` | `PASS` | `XTerm(407)` | 198.716 | 10 | 26.071 | 27.200 | 27.200 | [25.429, 26.633] | `UNSUPPORTED` |
| `st` | `PASS` | `/usr/bin/st 0.9.3` | 39.090 | 10 | 23.383 | 24.011 | 24.011 | [23.172, 23.712] | `UNSUPPORTED` |
| `rio` | `SKIPPED` (rio executable not found on PATH or standard install paths) | `n/a` | n/a | 0 | n/a | n/a | n/a | n/a | `NOT_RUN` |
| `tmux` | `PASS` | `tmux 3.6` | n/a | 0 | n/a | n/a | n/a | [n/a, n/a] | `NOT_RUN` |

### Live-PTY VT Throughput (MiB/s and median ms)

| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |
|---|---:|---:|---:|---:|
| `witty` | 81.872 MiB/s (244.285 ms) | 54.080 MiB/s (184.911 ms) | 34.408 MiB/s (145.315 ms) | 51.640 MiB/s (96.824 ms) |
| `ghostty` | 68.113 MiB/s (293.631 ms) | 29.177 MiB/s (342.735 ms) | 21.330 MiB/s (234.414 ms) | 26.087 MiB/s (191.664 ms) |
| `kitty` | 24.367 MiB/s (820.797 ms) | 27.960 MiB/s (357.656 ms) | 18.234 MiB/s (274.216 ms) | 25.937 MiB/s (192.778 ms) |
| `alacritty` | 32.202 MiB/s (621.079 ms) | 45.173 MiB/s (221.371 ms) | 38.871 MiB/s (128.629 ms) | 46.393 MiB/s (107.775 ms) |
| `wezterm` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `foot` | 64.474 MiB/s (310.202 ms) | 68.018 MiB/s (147.020 ms) | 37.358 MiB/s (133.839 ms) | 78.408 MiB/s (63.769 ms) |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 23.547 MiB/s (849.368 ms) | 4.208 MiB/s (2376.571 ms) | 20.680 MiB/s (241.775 ms) | 4.971 MiB/s (1005.913 ms) |
| `st` | 37.460 MiB/s (533.903 ms) | 42.643 MiB/s (234.507 ms) | 41.590 MiB/s (120.222 ms) | 34.313 MiB/s (145.717 ms) |
| `rio` | SKIPPED | SKIPPED | SKIPPED | SKIPPED |
| `tmux` | n/a | n/a | n/a | n/a |

### Idle CPU, Wakeups, and Process-Tree Memory Footprint

| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |
|---|---:|---:|---:|---:|---:|---:|
| `witty` | 0.000 | 12.333 | 189.656 | 159.005 | 197.148 | 166.306 |
| `ghostty` | 10.666 | 89.997 | 249.090 | 211.890 | 267.137 | 229.937 |
| `kitty` | 0.000 | 11.333 | 185.633 | 148.320 | 552.930 | 515.566 |
| `alacritty` | 0.000 | 10.000 | 127.012 | 95.884 | 409.668 | 378.540 |
| `wezterm` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `foot` | 0.000 | 10.000 | 21.844 | 14.896 | 273.809 | 266.861 |
| `footclient` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `xterm` | 0.000 | 10.000 | 12.945 | 6.920 | 341.840 | 335.814 |
| `st` | 0.000 | 10.000 | 13.930 | 7.692 | 14.902 | 8.665 |
| `rio` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |
| `tmux` | `NOT_RUN` | n/a | n/a | n/a | n/a | n/a |

### Scrollback Scaling (1k to 10M lines)

| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |
|---|---:|---:|---:|---:|
| `witty` | 193.520 MiB | 197.684 MiB | 198.676 MiB | n/a |
| `ghostty` | 258.789 MiB | 263.590 MiB | 266.375 MiB | n/a |
| `kitty` | 189.020 MiB | 552.555 MiB | 3849.434 MiB | n/a |
| `alacritty` | 132.703 MiB | 409.684 MiB | `UNSUPPORTED` | n/a |
| `wezterm` | n/a | n/a | n/a | n/a |
| `foot` | 25.152 MiB | 274.184 MiB | 2533.094 MiB | n/a |
| `footclient` | n/a | n/a | n/a | n/a |
| `xterm` | 17.039 MiB | 341.855 MiB | 3294.449 MiB | n/a |
| `st` | `UNSUPPORTED` | `UNSUPPORTED` | `UNSUPPORTED` | n/a |
| `rio` | n/a | n/a | n/a | n/a |
| `tmux` | n/a | n/a | n/a | n/a |

### Artifact Sizes

| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |
|---|---:|---:|---:|
| `witty` | 27,493,112 (26.22 MiB) | 0 (0.00 MiB) | 18,783,494 (17.91 MiB) |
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
| `witty` | `PASS` | 36.048 | 107.784 | 23.862 | 195.398 | 12.102 | 207.500 | 189.676 |
| `footclient` | `PASS` | 31.069 | 2.629 | 2.590 | 21.980 | 1.496 | 23.477 | 15.020 |
| `tmux` | `PASS` | 20.275 | 10.124 | 9.108 | 4.508 | 7.695 | 12.203 | 0.063 |

### Supplementary Witty Internal Microbenchmarks (`witty-bench`)

| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |
|---|---|---:|---:|---:|---:|---:|
| `codepoint-width:simd` | `PASS` | 5 | 22.673 | 22.744 | 22.744 | 220.527 |
| `screen-clone:clone` | `PASS` | 5 | 91.993 | 92.460 | 92.460 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 168.844 | 358.489 | 358.489 | 118.453 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 37.053 | 38.117 | 38.117 | 134.942 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 36.948 | 38.286 | 38.286 | 135.325 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 37.302 | 38.300 | 38.300 | 134.041 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 38.142 | 38.352 | 38.352 | 131.089 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 62.607 | 63.551 | 63.551 | 319.453 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 48.103 | 49.058 | 49.058 | 415.774 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 63.593 | 63.703 | 63.703 | 314.500 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 62.282 | 65.421 | 65.421 | 321.120 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 77.786 | 79.982 | 79.982 | 128.558 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 89.650 | 93.255 | 93.255 | 111.545 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 77.597 | 78.577 | 78.577 | 128.871 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 77.433 | 78.480 | 78.480 | 129.144 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 74.976 | 77.136 | 77.136 | 66.688 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 77.076 | 77.631 | 77.631 | 64.871 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 75.453 | 75.834 | 75.834 | 66.266 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 75.503 | 77.514 | 77.514 | 66.223 |

## Platform: macOS (`macos-15`)

- **Status:** `skipped` / `SKIPPED` (macOS benchmark artifact not provided)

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
| `witty` | `PASS` | `Witty 0.0.15` | 58.971 | 10 | 60.708 | 61.685 | 61.685 | [60.244, 61.050] | 879.939 |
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
| `witty` | n/a | n/a | n/a | n/a |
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
| `witty` | 14.060 | n/a | 178.266 | n/a | 196.406 | n/a |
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
| `witty` | 180.172 MiB | 192.531 MiB | `FAIL` | n/a |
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
| `witty` | 31,803,904 (30.33 MiB) | 0 (0.00 MiB) | 45,050,639 (42.96 MiB) |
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
| `codepoint-width:simd` | `PASS` | 5 | 24.863 | 25.252 | 25.252 | 201.102 |
| `screen-clone:clone` | `PASS` | 5 | 85.389 | 94.407 | 94.407 | n/a |
| `terminal-parser:dense_ascii` | `PASS` | 5 | 240.307 | 441.969 | 441.969 | 83.227 |
| `terminal-stream:alt_screen_tui` | `PASS` | 5 | 41.021 | 41.210 | 41.210 | 121.889 |
| `terminal-stream:alt_screen_tui:max_scrollback=0` | `PASS` | 5 | 41.095 | 42.748 | 42.748 | 121.669 |
| `terminal-stream:alt_screen_tui:max_scrollback=100000` | `PASS` | 5 | 41.048 | 41.632 | 41.632 | 121.809 |
| `terminal-stream:alt_screen_tui:max_scrollback=1000000` | `PASS` | 5 | 41.569 | 42.024 | 42.024 | 120.282 |
| `terminal-stream:dense_ascii` | `PASS` | 5 | 59.372 | 64.455 | 64.455 | 336.859 |
| `terminal-stream:dense_ascii:max_scrollback=0` | `PASS` | 5 | 53.355 | 53.595 | 53.595 | 374.848 |
| `terminal-stream:dense_ascii:max_scrollback=100000` | `PASS` | 5 | 58.996 | 59.251 | 59.251 | 339.006 |
| `terminal-stream:dense_ascii:max_scrollback=1000000` | `PASS` | 5 | 58.559 | 59.154 | 59.154 | 341.536 |
| `terminal-stream:sgr_color_flood` | `PASS` | 5 | 74.106 | 74.391 | 74.391 | 134.942 |
| `terminal-stream:sgr_color_flood:max_scrollback=0` | `PASS` | 5 | 89.099 | 90.387 | 90.387 | 112.235 |
| `terminal-stream:sgr_color_flood:max_scrollback=100000` | `PASS` | 5 | 73.632 | 79.720 | 79.720 | 135.811 |
| `terminal-stream:sgr_color_flood:max_scrollback=1000000` | `PASS` | 5 | 74.530 | 77.128 | 77.128 | 134.174 |
| `terminal-stream:unicode_grapheme` | `PASS` | 5 | 76.873 | 77.653 | 77.653 | 65.042 |
| `terminal-stream:unicode_grapheme:max_scrollback=0` | `PASS` | 5 | 81.760 | 82.350 | 82.350 | 61.155 |
| `terminal-stream:unicode_grapheme:max_scrollback=100000` | `PASS` | 5 | 77.455 | 78.931 | 78.931 | 64.554 |
| `terminal-stream:unicode_grapheme:max_scrollback=1000000` | `PASS` | 5 | 76.953 | 77.073 | 77.073 | 64.975 |

## Methodology Caveats

- Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.
- Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.
- Windows display uses software Mesa WGL (Mesa llvmpipe (WGL)); GPU rasterization numbers are software-emulated.
- Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.
- Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.
