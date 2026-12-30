#!/usr/bin/env -S v run
module main

import benchlib
import flag
import json2
import os

fn parse_tiers(raw string) ![]int {
	mut vals := []int{}
	for tok in raw.split(',') {
		t := tok.trim_space()
		if t != '' {
			v := t.int()
			if v < 0 {
				return error('scrollback tiers must be non-negative integers')
			}
			vals << v
		}
	}
	if vals.len == 0 {
		return error('scrollback tiers must not be empty')
	}
	return vals
}

fn handle_internal_subcommand() bool {
	if os.args.len < 2 {
		return false
	}
	mode := os.args[1]
	if mode == '--internal-clock-ns' {
		ns := benchlib.monotonic_now_ns()
		if os.args.len > 2 {
			os.write_file(os.args[2], '${ns}\n') or { exit(2) }
		} else {
			println('${ns}')
		}
		exit(0)
	}
	if mode == '--internal-pty-vt' && os.args.len >= 6 {
		benchlib.run_pty_vt_driver(os.args[2], os.args[3], os.args[4].int(), os.args[5].int()) or {
			eprintln(err)
			exit(1)
		}
		exit(0)
	}
	if mode == '--internal-pty-mem' && os.args.len >= 5 {
		benchlib.run_pty_memory_driver(os.args[2], os.args[3], os.args[4].int()) or {
			eprintln(err)
			exit(1)
		}
		exit(0)
	}
	if mode == '--internal-pty-idle' && os.args.len >= 4 {
		benchlib.run_pty_idle_driver(os.args[2], os.args[3].int()) or {
			eprintln(err)
			exit(1)
		}
		exit(0)
	}
	return false
}

fn main() {
	_ = handle_internal_subcommand()

	mut fp := flag.new_flag_parser(os.args)
	fp.application('terminal_bench.vsh')
	fp.version(benchlib.schema_version)
	fp.description('Head-to-head terminal benchmark suite (Schema 4.0.0: witty, ghostty, kitty, alacritty, wezterm, foot, footclient, xterm, st, rio, tmux)')
	fp.skip_executable()

	terminals := fp.string_multi('terminal', 0, 'Restrict to specific terminal(s); defaults to all configured terminals')
	probe_only := fp.bool('probe-only', 0, false, 'Probe availability without executing terminals')
	runs := fp.int('runs', 0, 10, 'Warm startup runs (>= 10 recommended)')
	cold_runs := fp.int('cold-runs', 0, 1, 'Cold startup runs')
	warmup := fp.int('warmup', 0, 1, 'Startup warmup runs')
	vt_runs := fp.int('vt-runs', 0, 5, 'VT throughput measured runs')
	vt_warmup := fp.int('vt-warmup', 0, 1, 'VT throughput warmup runs')
	payload_scale := fp.float('payload-scale', 0, 1.0, 'Scale factor for VT payloads')
	seed_val := fp.int('seed', 0, int(benchlib.default_seed), 'Deterministic payload PRNG seed')
	order_seed_val := fp.int('order-seed', 0, int(benchlib.default_order_seed), 'Counterbalanced order PRNG seed')
	cols := fp.int('cols', 0, 120, 'Terminal columns')
	rows := fp.int('rows', 0, 40, 'Terminal rows')
	idle_window_sec := fp.float('idle-window-sec', 0, 3.0, 'Idle CPU/wakeup sampling window (sec)')
	scrollback_tiers_raw := fp.string('scrollback-tiers', 0, '1000,100000,1000000,10000000', 'Comma-separated live-PTY scrollback line tiers')
	vte_tiers_raw := fp.string('vte-scrollback-tiers', 0, '0,100000,1000000', 'Comma-separated witty-bench max-scrollback tiers')
	window_sweep_raw := fp.string('window-sweep-counts', 0, '1,5,10,25', 'Comma-separated window counts for server/client scalability sweep')
	wayland_backend := fp.string('wayland-backend', 0, 'none', 'Optional isolated Wayland hook (none|auto|weston-headless|cage-headless)')
	x11_backend := fp.string('x11-backend', 0, 'none', 'Optional isolated X11 server hook (none|auto|xvnc|xvfb)')
	skip_idle_power := fp.bool('skip-idle-power', 0, false, 'Skip idle_power measurement')
	skip_scrollback_scaling := fp.bool('skip-scrollback-scaling', 0, false, 'Skip scrollback_scaling measurement')
	skip_frame_pacing := fp.bool('skip-frame-pacing', 0, false, 'Skip first_frame and frame_pacing measurement')
	witty_bin := fp.string('witty-bin', 0, '', 'Path to witty binary')
	wittyclient_bin := fp.string('wittyclient-bin', 0, '', 'Path to wittyclient binary')
	witty_prefix := fp.string('witty-prefix', 0, '', 'Path to witty install prefix or .app')
	witty_tarball := fp.string('witty-tarball', 0, '', 'Path to witty release archive')
	witty_bench_bin := fp.string('witty-bench-bin', 0, '', 'Path to witty-bench binary')
	witty_repo_dir := fp.string('witty-repo-dir', 0, '', 'Path to witty git checkout')
	witty_dirty_str := fp.string('witty-dirty', 0, 'auto', 'Git dirty override (auto|true|false)')
	build_flags := fp.string_multi('build-flag', 0, 'Build flag metadata')
	competitor_bin_dir := fp.string('competitor-bin-dir', 0, '', 'Optional directory of competitor binaries (resolved before PATH)')
	ghostty_bin := fp.string('ghostty-bin', 0, '', 'Path to ghostty binary')
	kitty_bin := fp.string('kitty-bin', 0, '', 'Path to kitty binary')
	alacritty_bin := fp.string('alacritty-bin', 0, '', 'Path to alacritty binary')
	wezterm_bin := fp.string('wezterm-bin', 0, '', 'Path to wezterm binary')
	foot_bin := fp.string('foot-bin', 0, '', 'Path to foot binary')
	footclient_bin := fp.string('footclient-bin', 0, '', 'Path to footclient binary')
	xterm_bin := fp.string('xterm-bin', 0, '', 'Path to xterm binary')
	st_bin := fp.string('st-bin', 0, '', 'Path to suckless st / stterm binary')
	rio_bin := fp.string('rio-bin', 0, '', 'Path to rio binary')
	tmux_bin := fp.string('tmux-bin', 0, '', 'Path to tmux binary')
	witty_repo := fp.string('witty-repo', 0, 'witty-terminal/witty', 'Witty repository slug')
	witty_ref := fp.string('witty-ref', 0, 'master', 'Witty branch, tag, or commit')
	witty_commit := fp.string('witty-commit', 0, '', 'Witty commit SHA')
	baseline_path := fp.string('baseline', 0, '', 'Optional baseline Schema 4.0.0 JSON')
	allow_throttled := fp.bool('allow-throttled', 0, false, 'Allow throttled baseline comparison')
	output_path := fp.string('output', 0, '', 'Output JSON path')
	md_out := fp.string('md-out', 0, '', 'Output Markdown path')
	csv_out := fp.string('csv-out', 0, '', 'Output CSV path')

	_ = fp.finalize() or {
		eprintln(err)
		println(fp.usage())
		exit(2)
	}

	if competitor_bin_dir != '' && !os.is_dir(competitor_bin_dir) {
		eprintln('error: --competitor-bin-dir is not a directory: ${competitor_bin_dir}')
		exit(2)
	}
	for tid in terminals {
		if tid !in benchlib.terminal_order {
			eprintln('error: invalid --terminal ${tid}; expected one of ${benchlib.terminal_order}')
			exit(2)
		}
	}

	tiers := parse_tiers(scrollback_tiers_raw) or {
		eprintln('error: ${err}')
		exit(2)
	}
	vte_tiers := parse_tiers(vte_tiers_raw) or {
		eprintln('error: ${err}')
		exit(2)
	}
	sweep_counts := parse_tiers(window_sweep_raw) or {
		eprintln('error: ${err}')
		exit(2)
	}
	dirty_flag := match witty_dirty_str {
		'true' { ?bool(true) }
		'false' { ?bool(false) }
		else { ?bool(none) }
	}

	mut report := benchlib.run_suite(
		terminals:               terminals
		probe_only:              probe_only
		runs:                    runs
		cold_runs:               cold_runs
		warmup_runs:             warmup
		vt_runs:                 vt_runs
		vt_warmup:               vt_warmup
		payload_scale:           payload_scale
		payload_seed:            u32(seed_val)
		order_seed:              u32(order_seed_val)
		cols:                    cols
		rows:                    rows
		idle_window_sec:         idle_window_sec
		scrollback_tiers:        tiers
		vte_scrollback_tiers:    vte_tiers
		window_sweep_counts:     sweep_counts
		wayland_backend:         wayland_backend
		x11_backend:             x11_backend
		skip_idle_power:         skip_idle_power
		skip_scrollback_scaling: skip_scrollback_scaling
		skip_frame_pacing:       skip_frame_pacing
		witty_bin:               witty_bin
		wittyclient_bin:         wittyclient_bin
		witty_prefix:            witty_prefix
		witty_tarball:           witty_tarball
		witty_bench_bin:         witty_bench_bin
		witty_repo_dir:          witty_repo_dir
		witty_git_dirty:         dirty_flag
		build_flags:             build_flags
		competitor_bin_dir:      competitor_bin_dir
		ghostty_bin:             ghostty_bin
		kitty_bin:               kitty_bin
		alacritty_bin:           alacritty_bin
		wezterm_bin:             wezterm_bin
		foot_bin:                foot_bin
		footclient_bin:          footclient_bin
		xterm_bin:               xterm_bin
		st_bin:                  st_bin
		rio_bin:                 rio_bin
		tmux_bin:                tmux_bin
		witty_repo:              witty_repo
		witty_ref:               witty_ref
		witty_commit:            witty_commit
	) or {
		eprintln('error running suite: ${err}')
		exit(1)
	}

	if baseline_path != '' && os.is_file(baseline_path) {
		base_txt := os.read_file(baseline_path) or {
			eprintln('error reading baseline ${baseline_path}: ${err}')
			exit(1)
		}
		base_doc := (json2.decode[json2.Any](base_txt) or {
			eprintln('error parsing baseline JSON: ${err}')
			exit(1)
		}).as_map()
		report['comparisons'] = json2.Any(benchlib.compare_reports(base_doc, report, allow_throttled,
			0.05, 5.0))
	}

	text := json2.encode(report, prettify: true, indent_string: '  ')
	println(text)
	if output_path != '' {
		os.mkdir_all(os.dir(output_path)) or {}
		os.write_file(output_path, text + '\n') or {
			eprintln('error writing ${output_path}: ${err}')
			exit(1)
		}
	}
	if csv_out != '' {
		benchlib.write_csv_summary(report, csv_out) or {
			eprintln('error writing CSV ${csv_out}: ${err}')
			exit(1)
		}
	}
	if md_out != '' {
		md := benchlib.render_benchmarks_markdown(report) or {
			eprintln('error rendering markdown: ${err}')
			exit(1)
		}
		os.mkdir_all(os.dir(md_out)) or {}
		os.write_file(md_out, md) or {
			eprintln('error writing ${md_out}: ${err}')
			exit(1)
		}
	}
}
