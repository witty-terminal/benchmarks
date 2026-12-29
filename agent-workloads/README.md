# Agent Workloads Benchmark Fixtures (`agent-workloads/`)

Deterministic AI-agent observation benchmark fixtures and observation-mode taxonomy for `agent_workloads.vsh` (Schema `4.0.0`, `architecture_category: "ai_agent_workload"`).

## Observation Modes (`A` through `I`)

1. `A_screenshot`: Full graphical framebuffer capture passed to a multimodal model. Image tokens are explicitly marked `is_estimated: true` (`estimated_vision_tile_model`: `85 + 170 * ceil(w/512) * ceil(h/512)` at `960x640` logical viewport).
2. `B_screenshot_ocr`: Graphical capture plus OCR text extraction. Combines estimated vision cost (`is_estimated: true`) and exact measured OCR-recovered text tokens (`is_estimated: false`).
3. `C_raw_pty`: Unfiltered raw PTY byte stream including ANSI CSI/SGR sequences, carriage-return (`\r`) spinner redraws, and cursor positioning escapes. Exact measured byte and token counts.
4. `D_direct_shell`: Non-interactive subprocess stdout/stderr capture (`NO_COLOR` / batch command output without interactive TUI framing). Exact measured counts where batch-applicable; `UNSUPPORTED` for interactive TUI state (`synthetic_cli_wizard`, `confirmation_prompt`) without terminal emulation.
5. `E_full_plain_text_snapshot`: Settled plain-text screen grid + scrollback dump after ANSI escape/carriage-return resolution. Exact measured counts.
6. `F_structured_json_snapshot`: Full structured JSON snapshot (`rows`, `cursor`, `prompts`, `diagnostics`, `status`) representing settled terminal state. Exact measured counts.
7. `G_incremental_text_diff`: Unified/line-delta plain-text diff relative to the previous observation frame. Exact measured counts.
8. `H_event_driven_structured`: Typed JSON event delta stream emitting only semantic state changes (errors, status transitions, prompts, final result). Exact measured counts.
9. `I_hybrid`: Compact event-driven delta header paired with a bounded tail snippet around the cursor/error region. Exact measured counts.

## Witty Live Agent Mode Gating

`agent_workloads.vsh` probes the configured `witty` binary (`--help`) for `--headless`, `--agent`, and `session` subcommands. When those headless and agent capabilities are absent, live Witty execution entries record `UNSUPPORTED` or `NOT_RUN` cleanly without fabricating execution timings.

## Fixture Workloads (`fixtures/*.json`)

- `compiler_error_parse`: Multi-error V compiler output with ANSI color codes and file:line:col spans.
- `test_failure_locate`: Multi-suite unit test failure log with assertion diff and backtrace.
- `git_diff_inspect`: Multi-file unified diff with hunks and hunk headers.
- `long_build_monitor`: 120-line build log with warnings, noisy progress lines, and link failure.
- `dev_server_monitor`: Long-running HTTP/WebSocket server log with health pings, request logs, and runtime error.
- `synthetic_cli_wizard`: Interactive TUI step-by-step configuration menu with cursor redraws (`CSI 2J`, `\r`).
- `confirmation_prompt`: Pre-flight destructive summary waiting on `[y/N]` user confirmation.
- `progress_spinner`: Heavy `\r` / `CSI 2K` spinner frame stream collapsing down to 3 semantic lines.
