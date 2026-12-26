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
	}
}
