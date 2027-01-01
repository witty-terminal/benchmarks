module benchlib

import json2
import os

fn make_sample_terminal_entry(tid string, name string, base_ms f64, arch_cat string) json2.Any {
	dist_cold := summarize_ms([base_ms + 12.0, base_ms + 14.0, base_ms + 11.0]).to_any()
	dist_warm := summarize_ms([base_ms, base_ms + 1.0, base_ms + 0.5]).to_any()
	dist_vt := summarize_ms([10.0, 10.5, 11.0]).to_map()
	mut vt_case := dist_vt.clone()
	vt_case['status'] = json2.Any('ok')
	vt_case['classification'] = json2.Any('PASS')
	vt_case['bytes'] = json2.Any(i64(1048576))
	vt_case['mib'] = json2.Any(1.0)
	vt_case['median_mib_per_sec'] = json2.Any(95.0)

	mut entry := map[string]json2.Any{}
	entry['id'] = json2.Any(tid)
	entry['name'] = json2.Any(name)
	entry['architecture_mode'] = json2.Any(if tid == 'footclient' { 'server_client' } else { 'standalone' })
	entry['architecture_category'] = json2.Any(arch_cat)
	entry['status'] = json2.Any('ok')
	entry['classification'] = json2.Any('PASS')
	entry['version'] = json2.Any('1.0.0')
	entry['binary'] = json2.Any('/usr/bin/${tid}')
	entry['size'] = json2.Any({
		'binary_bytes':           json2.Any(i64(2097152))
		'binary_mib':             json2.Any(2.0)
		'bundle_or_prefix_bytes': json2.Any(json2.Null{})
		'bundle_or_prefix_mib':   json2.Any(json2.Null{})
	})
	entry['startup_cold'] = dist_cold
	entry['startup_warm'] = dist_warm
	entry['cold_standalone'] = if tid == 'footclient' { json2.Any(json2.Null{}) } else { dist_cold }
	entry['warm_standalone'] = if tid == 'footclient' { json2.Any(json2.Null{}) } else { dist_warm }
	if tid == 'footclient' {
		entry['server_client'] = json2.Any({
			'server_cold_init':         summarize_ms([9.0, 9.5]).to_any()
			'client_first_window':      dist_warm
			'client_subsequent_window': summarize_ms([4.0, 4.5, 4.2]).to_any()
			'server_total_rss': json2.Any({
				'status':                          json2.Any('ok')
				'classification':                  json2.Any('PASS')
				'daemon_rss_mib':                  json2.Any(8.0)
				'client_rss_mib':                  json2.Any(1.5)
				'amortized_marginal_rss_per_win':  json2.Any(1.6)
				'window_scalability_sweep':        json2.Any(map[string]json2.Any{})
			})
		})
	} else {
		entry['server_client'] = json2.Any(json2.Null{})
	}
	entry['first_frame'] = json2.Any({
		'status':         json2.Any('unsupported')
		'classification': json2.Any('UNSUPPORTED')
		'distribution':   summarize_ms([]f64{}).to_any()
	})
	entry['frame_pacing'] = json2.Any({
		'status':         json2.Any('unsupported')
		'classification': json2.Any('UNSUPPORTED')
	})
	entry['vt_throughput'] = json2.Any({
		'dense_ascii':      json2.Any(vt_case)
		'sgr_color_flood':  json2.Any(vt_case)
		'unicode_grapheme': json2.Any(vt_case)
		'alt_screen_tui':   json2.Any(vt_case)
	})
	entry['idle_power'] = json2.Any({
		'status':          json2.Any('ok')
		'classification':  json2.Any('PASS')
		'cpu_pct':         json2.Any(0.2)
		'wakeups_per_sec': json2.Any(1.5)
	})
	entry['scrollback_scaling'] = json2.Any({
		'1000': json2.Any({
			'status':         json2.Any('ok')
			'classification': json2.Any('PASS')
			'rss_mib':        json2.Any(22.0)
		})
	})
	entry['memory'] = json2.Any({
		'idle': json2.Any({
			'total_rss_mib': json2.Any(24.0)
			'total_pss_mib': json2.Any(18.0)
		})
		'post_100k_scrollback': json2.Any({
			'total_rss_mib': json2.Any(40.0)
			'total_pss_mib': json2.Any(34.0)
		})
	})
	return json2.Any(entry)
}

fn make_mock_v4_platform_report(plat_key string, base_offset f64) map[string]json2.Any {
	mut env := map[string]json2.Any{}
	env['os'] = json2.Any(if plat_key == 'linux' { 'Linux' } else { 'macOS' })
	env['arch'] = json2.Any('x86_64')
	env['cpu_model'] = json2.Any('Mock CPU')
	env['cpu_count'] = json2.Any(8)
	env['ram_total_mib'] = json2.Any(16384.0)
	env['cgroup_throttled'] = json2.Any(false)
	env['cgroup'] = json2.Any({
		'cgroup_throttled': json2.Any(false)
	})
	env['display'] = json2.Any({
		'display_backend': json2.Any(if plat_key == 'linux' { 'native_wayland' } else { 'native_macos' })
		'software_gl':     json2.Any(false)
		'gl_renderer':     json2.Any('Mock GPU')
	})

	mut terms := map[string]json2.Any{}
	terms['witty'] = make_sample_terminal_entry('witty', 'Witty', 18.0 + base_offset, 'native_wayland')
	terms['foot'] = make_sample_terminal_entry('foot', 'foot', 20.0 + base_offset, 'native_wayland')
	terms['footclient'] = make_sample_terminal_entry('footclient', 'footclient', 5.0 + base_offset,
		'server_client')
	terms['xterm'] = make_sample_terminal_entry('xterm', 'XTerm', 32.0 + base_offset, 'x11')

	mut plat_obj := map[string]json2.Any{}
	plat_obj['status'] = json2.Any('ok')
	plat_obj['classification'] = json2.Any('PASS')
	plat_obj['environment'] = json2.Any(env)
	plat_obj['terminals'] = json2.Any(terms)
	plat_obj['cache_eviction_semantics'] = json2.Any({
		'method': json2.Any('posix_fadvise(POSIX_FADV_DONTNEED)')
	})

	mut plats := map[string]json2.Any{}
	plats[plat_key] = json2.Any(plat_obj)

	mut root := map[string]json2.Any{}
	root['schema_version'] = json2.Any(schema_version)
	root['metadata'] = json2.Any({
		'experimental_design': json2.Any({
			'order_method':   json2.Any('latin_square_counterbalanced')
			'order_seed':     json2.Any(default_order_seed)
			'trial_schedule': json2.Any([]json2.Any{})
		})
	})
	root['platforms'] = json2.Any(plats)
	root['caveats'] = json2.Any([json2.Any('Mock Schema 4.0.0 report fixture')])
	return root
}

fn test_schema_v4_validation_merge_markdown_and_csv() {
	lin := make_mock_v4_platform_report('linux', 0.0)
	cand := make_mock_v4_platform_report('linux', -4.0)
	merged := merge_platform_reports(cand, none, none, lin, false) or {
		assert false, err.msg()
		return
	}
	validate_schema_v4(merged) or {
		assert false, err.msg()
		return
	}

	// Website sync contract: schema_version + platforms.{linux,macos,windows}
	assert (merged['schema_version'] or { json2.Any('') }).str() == '4.0.0'
	plats := (merged['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert 'linux' in plats && 'macos' in plats && 'windows' in plats

	// Markdown generation must never contain em/en dashes and must separate server/client
	md := render_benchmarks_markdown(merged) or {
		assert false, err.msg()
		return
	}
	assert md.contains('`schema_version: 4.0.0`')
	assert md.contains('Server / Client Architecture') || md.contains('footclient')
	assert !md.contains('\u2014')
	assert !md.contains('\u2013')

	tmp := os.join_path(os.temp_dir(), 'bench_rep_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}
	csv_path := os.join_path(tmp, 'summary.csv')
	write_csv_summary(merged, csv_path) or {
		assert false, err.msg()
		return
	}
	csv_txt := os.read_file(csv_path) or { '' }
	assert csv_txt.contains('platform,terminal,status,classification')
	assert csv_txt.contains('footclient')
	assert csv_txt.contains('xterm')
}

fn test_schema_v4_rejects_corrupt_distribution_and_bad_classification() {
	mut bad := make_mock_v4_platform_report('linux', 0.0)
	merged := merge_platform_reports(bad, none, none, none, false) or {
		assert false, err.msg()
		return
	}
	mut plats := (merged['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut lin := (plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lin['classification'] = json2.Any('INVALID_VALUE')
	plats['linux'] = json2.Any(lin)
	mut corrupted := merged.clone()
	corrupted['platforms'] = json2.Any(plats)

	mut threw := false
	validate_schema_v4(corrupted) or { threw = true }
	assert threw
}

fn test_existing_results_latest_json_validates_cleanly() {
	root_dir := os.dir(os.dir(@FILE))
	latest := os.join_path(root_dir, 'results', 'latest.json')
	if os.is_file(latest) {
		raw := os.read_file(latest) or {
			assert false, err.msg()
			return
		}
		parsed := json2.decode[json2.Any](raw) or {
			assert false, err.msg()
			return
		}
		validate_report(parsed.as_map()) or {
			assert false, err.msg()
			return
		}
		md := render_benchmarks_markdown(parsed.as_map()) or {
			assert false, err.msg()
			return
		}
		assert md.contains('thin Python launcher stub')
	}
}

fn test_merge_platform_reports_with_wayland_hydrates_foot_and_footclient() {
	// Simulate Xvfb Linux report where foot and footclient are UNSUPPORTED due to missing WAYLAND_DISPLAY
	mut x11_lin := make_mock_v4_platform_report('linux', 0.0)
	mut x11_plats := (x11_lin['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut x11_p := (x11_plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut x11_terms := (x11_p['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for tid in ['foot', 'footclient'] {
		x11_terms[tid] = json2.Any({
			'id':             json2.Any(tid)
			'name':           json2.Any(tid)
			'status':         json2.Any('unsupported')
			'classification': json2.Any('UNSUPPORTED')
			'skip_reason':    json2.Any('${tid} requires WAYLAND_DISPLAY')
		})
	}
	x11_p['terminals'] = json2.Any(x11_terms)
	x11_plats['linux'] = json2.Any(x11_p)
	x11_lin['platforms'] = json2.Any(x11_plats)

	// Simulate headless Wayland (cage) report where foot and footclient succeeded
	mut wl_lin := make_mock_v4_platform_report('linux', -2.0)
	mut wl_plats := (wl_lin['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut wl_p := (wl_plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut wl_env := (wl_p['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	wl_env['display'] = json2.Any({
		'display_backend': json2.Any('headless_wayland')
		'software_gl':     json2.Any(true)
	})
	wl_p['environment'] = json2.Any(wl_env)
	mut wl_terms := (wl_p['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut foot_e := (wl_terms['foot'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	foot_e['architecture_category'] = json2.Any('headless_wayland')
	wl_terms['foot'] = json2.Any(foot_e)
	wl_p['terminals'] = json2.Any(wl_terms)
	wl_plats['linux'] = json2.Any(wl_p)
	wl_lin['platforms'] = json2.Any(wl_plats)

	merged := merge_platform_reports_with_wayland(x11_lin, wl_lin, none, none, none, false) or {
		assert false, err.msg()
		return
	}
	validate_schema_v4(merged) or {
		assert false, err.msg()
		return
	}
	mplats := (merged['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mlin := (mplats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mterms := (mlin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	// witty/xterm stay from Xvfb report (base_ms=18.0), while foot/footclient hydrate from Wayland
	m_witty := (mterms['witty'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert ((m_witty['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map()['median_ms'] or {
		json2.Any(0.0)
	}).f64() == 18.5

	m_foot := (mterms['foot'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (m_foot['classification'] or { json2.Any('') }).str() == 'PASS'
	assert (m_foot['display_backend'] or { json2.Any('') }).str() == 'headless_wayland'
	assert (m_foot['architecture_category'] or { json2.Any('') }).str() == 'headless_wayland'

	m_fc := (mterms['footclient'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (m_fc['classification'] or { json2.Any('') }).str() == 'PASS'
	assert (m_fc['display_backend'] or { json2.Any('') }).str() == 'headless_wayland'
	assert (m_fc['architecture_category'] or { json2.Any('') }).str() == 'server_client'
	assert !(m_fc['server_client'] or { json2.Any(json2.Null{}) } is json2.Null)
}

fn test_render_benchmarks_markdown_surfaces_failed_vt_throughput() {
	mut report := make_mock_v4_platform_report('linux', 0.0)
	mut plats := (report['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut lin := (plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	mut terms := (lin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	mut witty := (terms['witty'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	witty['vt_throughput'] = json2.Any(map[string]json2.Any{})
	witty['vt_throughput_status'] = json2.Any('failed')
	witty['vt_throughput_classification'] = json2.Any('FAIL')
	witty['vt_throughput_skip_reason'] = json2.Any('vt_throughput timed out after 180s')
	terms['witty'] = json2.Any(witty)

	mut foot := (terms['foot'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	foot['vt_throughput'] = json2.Any(map[string]json2.Any{})
	foot['vt_throughput_status'] = json2.Any('failed')
	foot['vt_throughput_classification'] = json2.Any('FAIL')
	foot['vt_throughput_skip_reason'] = json2.Any('vt_throughput driver exited 1: boom')
	terms['foot'] = json2.Any(foot)

	mut xterm := (terms['xterm'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	xterm['vt_throughput'] = json2.Any(map[string]json2.Any{})
	xterm['vt_throughput_status'] = json2.Any('blocked')
	xterm['vt_throughput_classification'] = json2.Any('BLOCKED')
	xterm['vt_throughput_skip_reason'] = json2.Any('runner blocked')
	terms['xterm'] = json2.Any(xterm)

	lin['terminals'] = json2.Any(terms)
	plats['linux'] = json2.Any(lin)
	report['platforms'] = json2.Any(plats)

	merged := merge_platform_reports(report, none, none, none, false) or {
		assert false, err.msg()
		return
	}
	md := render_benchmarks_markdown(merged) or {
		assert false, err.msg()
		return
	}
	assert md.contains('| `witty` | FAIL (timeout) | FAIL (timeout) | FAIL (timeout) | FAIL (timeout) |')
	assert md.contains('| `foot` | FAIL | FAIL | FAIL | FAIL |')
	assert md.contains('| `xterm` | BLOCKED | BLOCKED | BLOCKED | BLOCKED |')
	assert !md.contains('| `witty` | n/a | n/a | n/a | n/a |')
}
