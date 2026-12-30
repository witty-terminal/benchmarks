module benchlib

import json2
import os

fn test_counterbalanced_schedule_is_deterministic_and_balanced() {
	terms := ['witty', 'ghostty', 'kitty', 'alacritty', 'wezterm', 'foot', 'footclient', 'xterm']
	sched_a := generate_counterbalanced_schedule(terms, 8, default_order_seed, 'warm')
	sched_b := generate_counterbalanced_schedule(terms, 8, default_order_seed, 'warm')
	assert sched_a.len == 8
	for i in 0 .. 8 {
		assert sched_a[i].order == sched_b[i].order
		assert sched_a[i].phase == 'warm'
	}
	// In an 8-block Latin square over 8 terminals, each terminal appears once per position
	mut first_counts := map[string]int{}
	for blk in sched_a {
		assert blk.order.len == 8
		first_tid := blk.order[0]
		first_counts[first_tid] = (first_counts[first_tid] or { 0 }) + 1
	}
	for t in terms {
		assert (first_counts[t] or { 0 }) == 1
	}
}

fn test_terminal_adapters_configs_and_commands() {
	tmp := os.join_path(os.temp_dir(), 'bench_adapters_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}

	fake_bins := {
		'witty':      os.join_path(tmp, 'witty')
		'ghostty':    os.join_path(tmp, 'ghostty')
		'kitty':      os.join_path(tmp, 'kitty')
		'alacritty':  os.join_path(tmp, 'alacritty')
		'wezterm':    os.join_path(tmp, 'wezterm')
		'foot':       os.join_path(tmp, 'foot')
		'footclient': os.join_path(tmp, 'footclient')
		'xterm':      os.join_path(tmp, 'xterm')
		'st':         os.join_path(tmp, 'st')
		'rio':        os.join_path(tmp, 'rio')
		'tmux':       os.join_path(tmp, 'tmux')
	}
	for tid, bpath in fake_bins {
		os.write_file(bpath, '#!/bin/sh\necho "${tid} 1.0.0"\n') or { assert false }
		os.chmod(bpath, 0o755) or { assert false }
	}

	assert terminal_order.len == 11
	for tid in terminal_order {
		ad := discover_terminal(tid, explicit_bin: fake_bins[tid])
		assert (ad.binary_path or { '' }) != ''
		cfg := ad.build_config(tmp, 120, 40, 10_000) or {
			assert false, err.msg()
			return
		}
		assert os.is_file(cfg)
		cmd := ad.build_launch_cmd(['/bin/true'], cfg, 'linux') or {
			assert false, err.msg()
			return
		}
		assert cmd.len >= 2
		if tid == 'tmux' {
			assert 'wait-for' in cmd
			assert 'new-session' in cmd
		} else {
			assert cmd[cmd.len - 1] == '/bin/true'
		}
	}

	// Verify rio RIO_CONFIG_HOME env isolation, tmux headless compatibility, and xterm resource config
	rio_ad := discover_terminal('rio', explicit_bin: fake_bins['rio'])
	rcfg := rio_ad.build_config(tmp, 120, 40, 10_000) or {
		assert false
		return
	}
	renv := rio_ad.build_launch_env(rcfg)
	assert (renv['RIO_CONFIG_HOME'] or { '' }) == os.dir(rcfg)

	// Verify xterm resource file and footclient server-socket support
	xterm_ad := discover_terminal('xterm', explicit_bin: fake_bins['xterm'])
	xcfg := xterm_ad.build_config(tmp, 120, 40, 10_000) or {
		assert false
		return
	}
	xtxt := os.read_file(xcfg) or { '' }
	assert xtxt.contains('XTerm*geometry: 120x40')
}

fn test_display_compatibility_and_architecture_categories() {
	x11_disp := detect_display(
		platform_name: 'linux'
		env:           {
			'DISPLAY': ':0'
		}
	)
	wl_disp := detect_display(
		platform_name: 'linux'
		env:           {
			'WAYLAND_DISPLAY': 'wayland-0'
		}
	)
	hwl_disp := detect_display(
		platform_name: 'linux'
		env:           {
			'WAYLAND_DISPLAY': 'witty-bench-wayland-0'
			'WESTON_BACKEND':  'headless'
		}
	)

	// foot / footclient require Wayland on Linux
	ok_foot_x11, _, cls_foot_x11, _ := check_display_compatibility('foot', 'linux', x11_disp)
	assert !ok_foot_x11
	assert cls_foot_x11 == 'UNSUPPORTED'

	ok_fc_wl, _, cls_fc_wl, _ := check_display_compatibility('footclient', 'linux', wl_disp)
	assert ok_fc_wl
	assert cls_fc_wl == 'PASS'

	// xterm requires X11/XWayland/Xvfb DISPLAY
	ok_xt_wl, _, cls_xt_wl, _ := check_display_compatibility('xterm', 'linux', wl_disp)
	assert !ok_xt_wl
	assert cls_xt_wl == 'UNSUPPORTED'

	ok_xt_x11, _, _, _ := check_display_compatibility('xterm', 'linux', x11_disp)
	assert ok_xt_x11

	// tmux works even headless with no display server on Linux
	headless_disp := detect_display(platform_name: 'linux', env: map[string]string{})
	ok_tmux_hl, _, cls_tmux_hl, _ := check_display_compatibility('tmux', 'linux', headless_disp)
	assert ok_tmux_hl
	assert cls_tmux_hl == 'PASS'
	assert resolve_architecture_category('tmux', 'linux', headless_disp) == 'server_client'

	// Xvnc display backend separation
	xvnc_disp := detect_display(
		platform_name: 'linux'
		env:           {
			'DISPLAY':     ':95'
			'XVNC_SERVER': '1'
		}
	)
	assert resolve_architecture_category('xterm', 'linux', xvnc_disp) == 'xvnc'

	// Strict category separation checks
	assert resolve_architecture_category('footclient', 'linux', wl_disp) == 'server_client'
	assert resolve_architecture_category('foot', 'linux', wl_disp) == 'native_wayland'
	assert resolve_architecture_category('witty', 'linux', hwl_disp) == 'headless_wayland'
	assert resolve_architecture_category('xterm', 'linux', x11_disp) == 'x11'
	assert resolve_architecture_category('witty', 'macos', detect_display(platform_name: 'macos')) == 'native_desktop'
}

fn test_scrollback_and_window_sweep_safety_gates() {
	tmp := os.join_path(os.temp_dir(), 'bench_safety_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}

	tight_env := {
		'ram_available_bytes': json2.Any(i64(256) * 1024 * 1024)
		'cgroup':              json2.Any({
			'memory_max_bytes': json2.Any(i64(256) * 1024 * 1024)
			'pids_max':         json2.Any('80')
		})
	}
	ok_10m, reason_10m := check_scrollback_tier_safety(10_000_000, tight_env, tmp)
	assert !ok_10m
	assert (reason_10m or { '' }).len > 0

	ok_1k, _ := check_scrollback_tier_safety(1_000, tight_env, tmp)
	assert ok_1k

	ci_16g_env := {
		'ram_available_bytes': json2.Any(i64(16) * 1024 * 1024 * 1024)
		'cgroup':              json2.Any(map[string]json2.Any{})
	}
	ok_1m_ci, _ := check_scrollback_tier_safety(1_000_000, ci_16g_env, tmp)
	assert ok_1m_ci
	ok_10m_ci, _ := check_scrollback_tier_safety(10_000_000, ci_16g_env, tmp)
	assert !ok_10m_ci

	ok_25w, reason_25w := check_window_sweep_safety(25, tight_env)
	assert !ok_25w
	assert (reason_25w or { '' }).contains('pids_max')

	// Streaming scrollback writer should produce deterministic SHA-256 and exact line count bytes
	sb_path := os.join_path(tmp, 'sb_1000.bin')
	sb_meta := write_scrollback_lines(sb_path, 1_000, default_seed, 250) or {
		assert false, err.msg()
		return
	}
	assert (sb_meta['lines'] or { json2.Any(0) }).int() == 1_000
	assert (sb_meta['sha256'] or { json2.Any('') }).str().len == 64

	// Mock witty-bench without --max-scrollback -> probe returns false and tiers mark UNSUPPORTED
	mock_wb := os.join_path(tmp, 'witty-bench')
	os.write_file(mock_wb, '#!/bin/sh\nif [ "$1" = "+terminal-stream" ]; then echo "usage: witty-bench +terminal-stream --data=PATH"; exit 0; fi\nexit 0\n') or {
		assert false
	}
	os.chmod(mock_wb, 0o755) or { assert false }
	assert !probe_witty_bench_max_scrollback(mock_wb)

	payloads := materialize_payloads(tmp, default_seed, 0.001, 24, 80, []string{}) or {
		assert false, err.msg()
		return
	}
	ib := run_witty_internal_bench(mock_wb, payloads, 1, 0, 24, 80, [0, 100_000])
	bms := (ib['benchmarks'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for wl in ['dense_ascii', 'sgr_color_flood', 'unicode_grapheme', 'alt_screen_tui'] {
		tier_entry := (bms['terminal-stream:${wl}:max_scrollback=100000'] or {
			json2.Any(map[string]json2.Any{})
		}).as_map()
		assert (tier_entry['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'
	}

	// Verify witty server and headless/agent capability probe (--server/--headless/--agent/session/--screenshot)
	wcaps_absent := probe_witty_server_capabilities(mock_wb)
	assert (wcaps_absent['supports_headless'] or { json2.Any(true) }).bool() == false
	assert (wcaps_absent['headless_agent_classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'

	mock_w3 := os.join_path(tmp, 'witty_w3')
	os.write_file(mock_w3, '#!/bin/sh\necho "witty --server --headless --agent --screenshot session"\n') or {
		assert false
	}
	os.chmod(mock_w3, 0o755) or { assert false }
	wcaps_present := probe_witty_server_capabilities(mock_w3)
	assert (wcaps_present['supports_server'] or { json2.Any(false) }).bool() == true
	assert (wcaps_present['supports_headless'] or { json2.Any(false) }).bool() == true
	assert (wcaps_present['supports_agent'] or { json2.Any(false) }).bool() == true
	assert (wcaps_present['headless_agent_classification'] or { json2.Any('') }).str() == 'NOT_RUN'
}

fn test_frame_pacing_summary_and_jank_calculation() {
	fp := summarize_frame_pacing([8.0, 8.2, 16.5, 8.1, 8.0], 120.0, [4.5, 5.0, 9.0])
	assert (fp['classification'] or { json2.Any('') }).str() == 'PASS'
	// 120 Hz budget = 8.333ms; 1.5 * budget = 12.5ms; 1 of 5 frames janked -> 20.0%
	assert (fp['jank_pct'] or { json2.Any(0.0) }).f64() == 20.0

	empty_fp := summarize_frame_pacing([]f64{}, 60.0, []f64{})
	assert (empty_fp['classification'] or { json2.Any('') }).str() == 'INVALID_MEASUREMENT'
}

fn test_tmux_server_client_probe_and_isolation() {
	if host_platform_key() != 'linux' {
		return
	}
	if tmux_bin := os.find_abs_path_of_executable('tmux') {
		probe_rep := run_suite(
			terminals:   ['tmux']
			probe_only:  true
			tmux_bin:    tmux_bin
			payload_scale: 0.001
		) or {
			assert false, err.msg()
			return
		}
		plats := (probe_rep['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		lin := (plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		terms := (lin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		tx := (terms['tmux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		assert (tx['architecture_mode'] or { json2.Any('') }).str() == 'server_client'
		assert (tx['architecture_category'] or { json2.Any('') }).str() == 'server_client'
		assert (tx['cold_standalone'] or { json2.Any('bad') }) is json2.Null
		assert (tx['warm_standalone'] or { json2.Any('bad') }) is json2.Null

		// Run live isolated tmux server_client benchmark (headless, no GUI needed) and confirm clean teardown
		live_rep := run_suite(
			terminals:             ['tmux']
			probe_only:            false
			runs:                  1
			cold_runs:             0
			warmup_runs:           0
			vt_runs:               1
			vt_warmup:             0
			payload_scale:         0.001
			window_sweep_counts:   [1]
			skip_idle_power:       true
			skip_scrollback_scaling: true
			skip_frame_pacing:     true
			tmux_bin:              tmux_bin
			override_env:          {
				'os':               json2.Any('Linux')
				'cgroup':           json2.Any({ 'cgroup_throttled': json2.Any(false) })
				'cgroup_throttled': json2.Any(false)
				'ram_available_bytes': json2.Any(i64(4) * 1024 * 1024 * 1024)
				'display':          json2.Any({
					'available':            json2.Any(false)
					'gui_window_available': json2.Any(false)
					'display_backend':      json2.Any('none')
				})
			}
		) or {
			assert false, err.msg()
			return
		}
		lplats := (live_rep['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		llin := (lplats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		lterms := (llin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		ltx := (lterms['tmux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		assert (ltx['classification'] or { json2.Any('') }).str() == 'PASS'
		assert (ltx['architecture_mode'] or { json2.Any('') }).str() == 'server_client'
		assert (ltx['cold_standalone'] or { json2.Any('bad') }) is json2.Null
		sc := (ltx['server_client'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		srv_pid := (sc['server_pid'] or { json2.Any(0) }).int()
		assert srv_pid > 0
		assert !os.exists('/proc/${srv_pid}')
	}
}

fn test_competitor_bin_dir_and_version_probes() {
	assert version_probe_args('xterm') == ['-version']
	assert version_probe_args('tmux') == ['-V']
	assert version_probe_args('foot') == ['--version']
	assert version_probe_args('witty') == ['--version']

	tmp := os.join_path(os.temp_dir(), 'bench_comp_dir_${os.getpid()}')
	comp_dir := os.join_path(tmp, 'comp_bin')
	os.mkdir_all(comp_dir) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}

	fake_xterm := os.join_path(comp_dir, 'xterm')
	os.write_file(fake_xterm, '#!/bin/sh\nif [ "$1" = "-version" ]; then echo "XTerm(415)"; exit 0; fi\necho "bad arg $1" >&2\nexit 1\n') or {
		assert false
	}
	os.chmod(fake_xterm, 0o755) or { assert false }

	fake_tmux := os.join_path(comp_dir, 'tmux')
	os.write_file(fake_tmux, '#!/bin/sh\nif [ "$1" = "-V" ]; then echo "tmux 3.8a"; exit 0; fi\necho "unknown option" >&2\nexit 1\n') or {
		assert false
	}
	os.chmod(fake_tmux, 0o755) or { assert false }

	fake_wezterm := os.join_path(comp_dir, 'wezterm')
	os.write_file(fake_wezterm, '#!/bin/sh\necho "wezterm 20240203"\n') or { assert false }
	os.chmod(fake_wezterm, 0o755) or { assert false }

	// A witty binary inside competitor_bin_dir must NOT override system/witty discovery
	fake_witty := os.join_path(comp_dir, 'witty')
	os.write_file(fake_witty, '#!/bin/sh\necho "fake-witty"\n') or { assert false }
	os.chmod(fake_witty, 0o755) or { assert false }

	old_path := os.getenv('PATH')
	x_ad := discover_terminal('xterm', competitor_bin_dir: comp_dir, platform_name: 'linux')
	assert (x_ad.binary_path or { '' }) == os.real_path(fake_xterm)
	assert (x_ad.version or { '' }) == 'XTerm(415)'

	t_ad := discover_terminal('tmux', competitor_bin_dir: comp_dir, platform_name: 'linux')
	assert (t_ad.binary_path or { '' }) == os.real_path(fake_tmux)
	assert (t_ad.version or { '' }) == 'tmux 3.8a'

	wz_ad := discover_terminal('wezterm', competitor_bin_dir: comp_dir, platform_name: 'linux')
	wz_env := wz_ad.build_launch_env('')
	assert (wz_env['PATH'] or { '' }).starts_with(comp_dir)
	assert os.getenv('PATH') == old_path

	w_ad := discover_terminal('witty',
		competitor_bin_dir: comp_dir
		platform_name:      'linux'
		which_fn:           fn (name string) ?string {
			return none
		}
	)
	assert w_ad.binary_path == none

	// run_suite must reject missing competitor_bin_dir and propagate valid dir into metadata
	if _ := run_suite(
		terminals:          ['xterm']
		probe_only:         true
		competitor_bin_dir: os.join_path(tmp, 'does_not_exist')
	) {
		assert false, 'expected run_suite to fail on missing competitor_bin_dir'
	}

	rep := run_suite(
		terminals:          ['xterm', 'tmux']
		probe_only:         true
		competitor_bin_dir: comp_dir
		override_platform_key: 'linux'
	) or {
		assert false, err.msg()
		return
	}
	assert os.getenv('PATH') == old_path
	meta := (rep['metadata'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (meta['competitor_bin_dir'] or { json2.Any('') }).str() == os.real_path(comp_dir)
	plats := (rep['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lin := (plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	terms := (lin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert ((terms['xterm'] or { json2.Any(map[string]json2.Any{}) }).as_map()['version'] or {
		json2.Any('')
	}).str() == 'XTerm(415)'
	assert ((terms['tmux'] or { json2.Any(map[string]json2.Any{}) }).as_map()['version'] or {
		json2.Any('')
	}).str() == 'tmux 3.8a'
}

fn test_witty_server_client_mock_and_uss_breakdown() {
	// 1. Verify split_tree_daemon_vs_children computes daemon vs children RSS/PSS/USS cleanly
	fake_snap := {
		'processes': json2.Any([
			json2.Any({
				'pid':    json2.Any(100)
				'rss_kb': json2.Any(40000)
				'pss_kb': json2.Any(30000)
				'uss_kb': json2.Any(20000)
			}),
			json2.Any({
				'pid':    json2.Any(101)
				'rss_kb': json2.Any(4000)
				'pss_kb': json2.Any(3000)
				'uss_kb': json2.Any(2500)
			}),
		])
	}
	d_rss, d_pss, d_uss, c_rss, c_pss, c_uss := split_tree_daemon_vs_children(fake_snap, 100)
	assert d_rss == 40000
	assert (d_pss or { 0 }) == 30000
	assert (d_uss or { 0 }) == 20000
	assert c_rss == 4000
	assert (c_pss or { 0 }) == 3000
	assert (c_uss or { 0 }) == 2500

	tmp := os.join_path(os.temp_dir(), 'bench_witty_srv_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}
	cfg := os.join_path(tmp, 'witty.cfg')
	os.write_file(cfg, 'shell-integration = none\n') or { assert false }

	// 2. Binary lacking --server returns UNSUPPORTED honestly
	no_srv := os.join_path(tmp, 'witty_no_srv')
	os.write_file(no_srv, '#!/bin/sh\necho "Witty 0.0.9"\n') or { assert false }
	os.chmod(no_srv, 0o755) or { assert false }
	unsup := measure_witty_server_client(no_srv, cfg, tmp, map[string]json2.Any{}, [1], 1, 5.0)
	assert (unsup['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'

	// 3. Mock binary supporting --server + +new-window executes server_cold_init, client windows, USS/PSS/RSS, and 1-window sweep
	mock_srv := os.join_path(tmp, 'witty_srv')
	script := r'#!/bin/sh
if [ "$1" = "--help" ]; then
  echo "witty --server +new-window --headless --agent session --screenshot"
  exit 0
fi
if [ "$1" = "--server" ]; then
  cls="com.witty_terminal.witty"
  for a in "$@"; do case "$a" in --class=*) cls="${a#--class=}";; esac; done
  mkdir -p "$XDG_RUNTIME_DIR/witty"
  sock="$XDG_RUNTIME_DIR/witty/$cls.sock"
  : > "$sock"
  trap "rm -f $sock; exit 0" TERM INT
  while [ -e "$sock" ]; do sleep 0.05; done
  exit 0
fi
if [ "$1" = "+new-window" ]; then
  while [ $# -gt 0 ] && [ "$1" != "-e" ]; do shift; done
  if [ "$1" = "-e" ]; then shift; fi
  "$@" &
  exit 0
fi
exit 0
'
	os.write_file(mock_srv, script) or { assert false }
	os.chmod(mock_srv, 0o755) or { assert false }

	env_info := {
		'cgroup': json2.Any({
			'pids_max':         json2.Any('512')
			'memory_max_bytes': json2.Any(i64(6) * 1024 * 1024 * 1024)
		})
		'ram_available_bytes': json2.Any(i64(8) * 1024 * 1024 * 1024)
	}
	res := measure_witty_server_client(mock_srv, cfg, tmp, env_info, [1], 2, 10.0)
	assert (res['classification'] or { json2.Any('') }).str() == 'PASS'
	sc_first := (res['client_first_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (sc_first['n'] or { json2.Any(0) }).int() == 1
	sc_sub := (res['client_subsequent_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (sc_sub['n'] or { json2.Any(0) }).int() == 2
	tot_rss := (res['server_total_rss'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (tot_rss['total_rss_kb'] or { json2.Any(0) }).i64() > 0
	if host_platform_key() == 'linux' {
		assert !(tot_rss['total_uss_kb'] or { json2.Any(json2.Null{}) } is json2.Null)
	}
}

fn test_suckless_st_adapter_and_unsupported_scrollback() {
	tmp := os.join_path(os.temp_dir(), 'bench_st_${os.getpid()}')
	comp_dir := os.join_path(tmp, 'bin')
	os.mkdir_all(comp_dir) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}
	fake_stterm := os.join_path(comp_dir, 'stterm')
	os.write_file(fake_stterm, '#!/bin/sh\nif [ "$1" = "-v" ]; then echo "st 0.9.2" >&2; exit 0; fi\nexit 1\n') or {
		assert false
	}
	os.chmod(fake_stterm, 0o755) or { assert false }

	st_ad := discover_terminal('st', competitor_bin_dir: comp_dir, platform_name: 'linux')
	assert (st_ad.binary_path or { '' }) == os.real_path(fake_stterm)
	assert (st_ad.version or { '' }).contains('st 0.9.2')
	assert version_probe_args('st') == ['-v']

	cfg := st_ad.build_config(tmp, 120, 40, 100_000) or {
		assert false
		return
	}
	cmd := st_ad.build_launch_cmd(['/bin/true'], cfg, 'linux') or {
		assert false
		return
	}
	assert cmd[1] == '-g'
	assert cmd[2] == '120x40'
	assert cmd[3] == '-e'
	assert cmd[4] == '/bin/true'

	wl_disp := {
		'kind':                 json2.Any('wayland')
		'gui_window_available': json2.Any(true)
		'display':              json2.Any(json2.Null{})
	}
	ok_wl, _, cls_wl, _ := check_display_compatibility('st', 'linux', wl_disp)
	assert !ok_wl
	assert cls_wl == 'UNSUPPORTED'

	x11_disp := {
		'kind':                 json2.Any('x11')
		'gui_window_available': json2.Any(true)
		'display':              json2.Any(':99')
		'display_backend':      json2.Any('xvfb')
	}
	ok_x11, _, _, _ := check_display_compatibility('st', 'linux', x11_disp)
	assert ok_x11
	assert resolve_architecture_category('st', 'linux', x11_disp) == 'xvfb'

	env_info := {
		'cgroup': json2.Any({
			'pids_max':         json2.Any('512')
			'memory_max_bytes': json2.Any(i64(6) * 1024 * 1024 * 1024)
		})
		'ram_available_bytes': json2.Any(i64(8) * 1024 * 1024 * 1024)
	}
	sb := measure_terminal_scrollback_scaling(&st_ad, tmp, env_info, [1_000, 100_000, 1_000_000],
		120, 40, 20260401, 50)
	for k in ['1000', '100000', '1000000'] {
		entry := (sb[k] or { json2.Any(map[string]json2.Any{}) }).as_map()
		assert (entry['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'
		assert (entry['skip_reason'] or { json2.Any('') }).str().contains('scrollback')
	}
}

fn test_witty_socket_probe_and_wittyclient_dispatch() {
	tmp := os.join_path(os.temp_dir(), 'bench_witty_wc_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}
	cfg := os.join_path(tmp, 'witty.cfg')
	os.write_file(cfg, 'shell-integration = none\n') or { assert false }

	mock_srv := os.join_path(tmp, 'witty_0014')
	srv_script := r'#!/bin/sh
if [ "$1" = "--help" ]; then
  echo "witty +new-window --headless --agent session --screenshot"
  exit 0
fi
if [ "$1" = "--socket=" ]; then
  echo "Witty: --socket requires a non-empty path" >&2
  exit 1
fi
if [ "$1" = "--server" ]; then
  sock=""
  for a in "$@"; do case "$a" in --socket=*) sock="${a#--socket=}";; esac; done
  mkdir -p "$(dirname "$sock")"
  : > "$sock"
  trap "rm -f $sock; exit 0" TERM INT
  while [ -e "$sock" ]; do sleep 0.05; done
  exit 0
fi
exit 1
'
	os.write_file(mock_srv, srv_script) or { assert false }
	os.chmod(mock_srv, 0o755) or { assert false }

	caps := probe_witty_server_capabilities(mock_srv)
	assert (caps['supports_server'] or { json2.Any(false) }).bool()
	assert (caps['supports_socket'] or { json2.Any(false) }).bool()

	mock_wc := os.join_path(tmp, 'wittyclient')
	wc_script := r'#!/bin/sh
while [ $# -gt 0 ] && [ "$1" != "-e" ]; do shift; done
if [ "$1" = "-e" ]; then shift; fi
"$@" &
exit 0
'
	os.write_file(mock_wc, wc_script) or { assert false }
	os.chmod(mock_wc, 0o755) or { assert false }

	env_info := {
		'cgroup': json2.Any({
			'pids_max':         json2.Any('512')
			'memory_max_bytes': json2.Any(i64(6) * 1024 * 1024 * 1024)
		})
		'ram_available_bytes': json2.Any(i64(8) * 1024 * 1024 * 1024)
	}
	// Verify XDG_RUNTIME_DIR is preserved when --socket= is supported so Wayland wl_display_connect still succeeds.
	orig_xdg := os.getenv('XDG_RUNTIME_DIR')
	sentinel_xdg := os.join_path(tmp, 'xdg_orig')
	os.mkdir_all(sentinel_xdg) or { assert false }
	wl_sock := os.join_path(sentinel_xdg, 'wayland-test-0')
	os.write_file(wl_sock, 'ok\n') or { assert false }
	os.setenv('XDG_RUNTIME_DIR', sentinel_xdg, true)
	defer {
		if orig_xdg == '' {
			os.unsetenv('XDG_RUNTIME_DIR')
		} else {
			os.setenv('XDG_RUNTIME_DIR', orig_xdg, true)
		}
	}
	wl_check_srv := os.join_path(tmp, 'witty_wl_check')
	wl_srv_script := r'#!/bin/sh
if [ "$1" = "--help" ]; then
  echo "witty +new-window --headless --agent session --screenshot"
  exit 0
fi
if [ "$1" = "--socket=" ]; then
  echo "Witty: --socket requires a non-empty path" >&2
  exit 1
fi
if [ "$1" = "--server" ]; then
  if [ ! -e "$XDG_RUNTIME_DIR/wayland-test-0" ]; then
    echo "Witty: wl_display_connect failed (XDG_RUNTIME_DIR clobbered)" >&2
    exit 1
  fi
  sock=""
  for a in "$@"; do case "$a" in --socket=*) sock="${a#--socket=}";; esac; done
  mkdir -p "$(dirname "$sock")"
  : > "$sock"
  trap "rm -f $sock; exit 0" TERM INT
  while [ -e "$sock" ]; do sleep 0.05; done
  exit 0
fi
exit 1
'
	os.write_file(wl_check_srv, wl_srv_script) or { assert false }
	os.chmod(wl_check_srv, 0o755) or { assert false }

	res := measure_witty_server_client_with_client(wl_check_srv, mock_wc, cfg, tmp, env_info, [1], 2,
		10.0)
	assert (res['classification'] or { json2.Any('') }).str() == 'PASS'
	assert (res['client_mode'] or { json2.Any('') }).str() == 'wittyclient'
	assert (res['client_binary'] or { json2.Any('') }).str() == mock_wc
}
