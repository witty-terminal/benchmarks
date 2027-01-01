module benchlib

import encoding.csv
import json2
import os
import strings

const dist_keys_v3 = [
	'n',
	'min_ms',
	'median_ms',
	'p50_ms',
	'p95_ms',
	'max_ms',
	'mean_ms',
	'stdev_ms',
	'samples_ms',
]

const dist_keys_v4 = [
	'n',
	'min_ms',
	'median_ms',
	'p50_ms',
	'p95_ms',
	'p99_ms',
	'max_ms',
	'mean_ms',
	'stdev_ms',
	'ci95_low_ms',
	'ci95_high_ms',
	'samples_ms',
]

pub fn validate_distribution(dist map[string]json2.Any, label string, require_v4 bool) ! {
	req := if require_v4 { dist_keys_v4 } else { dist_keys_v3 }
	for key in req {
		if key !in dist {
			return error('${label}: missing distribution key ${key}')
		}
	}
	n := (dist['n'] or { json2.Any(-1) }).int()
	samples := (dist['samples_ms'] or { json2.Any([]json2.Any{}) }).as_array()
	if samples.len != n {
		return error('${label}: samples_ms length (${samples.len}) does not match n=${n}')
	}
	med := dist['median_ms'] or { json2.Any(json2.Null{}) }
	p50 := dist['p50_ms'] or { json2.Any(json2.Null{}) }
	if med is json2.Null != (p50 is json2.Null) {
		return error('${label}: median_ms != p50_ms')
	}
	if !(med is json2.Null) && med.f64() != p50.f64() {
		return error('${label}: median_ms (${med.f64()}) != p50_ms (${p50.f64()})')
	}
	if require_v4 && n > 0 {
		ci_lo := dist['ci95_low_ms'] or { json2.Any(json2.Null{}) }
		ci_hi := dist['ci95_high_ms'] or { json2.Any(json2.Null{}) }
		if ci_lo is json2.Null || ci_hi is json2.Null {
			return error('${label}: non-empty distribution missing ci95 bounds')
		}
		if ci_lo.f64() > ci_hi.f64() {
			return error('${label}: ci95_low_ms (${ci_lo.f64()}) > ci95_high_ms (${ci_hi.f64()})')
		}
	}
}

fn check_classification_field(m map[string]json2.Any, ctx string) ! {
	cls := (m['classification'] or { json2.Any('') }).str()
	if !is_valid_classification(cls) {
		return error('${ctx}: invalid classification ${cls}')
	}
}

pub fn validate_schema_v3(report map[string]json2.Any) ! {
	if (report['schema_version'] or { json2.Any('') }).str() != '3.0.0' {
		return error('schema_version must be 3.0.0')
	}
	for key in ['metadata', 'platforms', 'caveats'] {
		if key !in report {
			return error('missing top-level key ${key}')
		}
	}
	platforms := (report['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for plat_name in ['linux', 'macos'] {
		plat := (platforms[plat_name] or { return error('missing platforms.${plat_name}') }).as_map()
		status := (plat['status'] or { json2.Any('') }).str()
		if status == 'skipped' {
			if (plat['skip_reason'] or { json2.Any('') }).str() == '' {
				return error('platforms.${plat_name}: skipped platform requires skip_reason')
			}
			continue
		}
		if status != 'ok' {
			return error('platforms.${plat_name}: unexpected status ${status}')
		}
		terminals := (plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		for tid, entry_any in terminals {
			entry := entry_any.as_map()
			t_status := (entry['status'] or { json2.Any('') }).str()
			if t_status in ['skipped', 'failed'] {
				if (entry['skip_reason'] or { json2.Any('') }).str() == '' {
					return error('platforms.${plat_name}.terminals.${tid}: ${t_status} requires skip_reason')
				}
				continue
			}
			if t_status != 'ok' {
				return error('platforms.${plat_name}.terminals.${tid}: unexpected status ${t_status}')
			}
			validate_distribution((entry['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
				'${plat_name}.${tid}.startup_cold', false)!
			validate_distribution((entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
				'${plat_name}.${tid}.startup_warm', false)!
			vt := (entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			for wl_name, wl_any in vt {
				validate_distribution(wl_any.as_map(), '${plat_name}.${tid}.vt_throughput.${wl_name}',
					false)!
			}
		}
	}
}

pub fn validate_schema_v4(report map[string]json2.Any) ! {
	if (report['schema_version'] or { json2.Any('') }).str() != schema_version {
		return error('schema_version must be ${schema_version}')
	}
	for key in ['metadata', 'platforms', 'caveats'] {
		if key !in report {
			return error('missing top-level key ${key}')
		}
	}
	meta := (report['metadata'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	exp := (meta['experimental_design'] or { return error('metadata.experimental_design missing') }).as_map()
	for k in ['order_method', 'order_seed', 'trial_schedule'] {
		if k !in exp {
			return error('metadata.experimental_design missing ${k}')
		}
	}

	platforms := (report['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for plat_name in ['linux', 'macos', 'windows'] {
		plat := (platforms[plat_name] or { return error('missing platforms.${plat_name}') }).as_map()
		check_classification_field(plat, 'platforms.${plat_name}')!
		status := (plat['status'] or { json2.Any('') }).str()
		if status in ['skipped', 'not_run', 'blocked'] {
			if (plat['skip_reason'] or { json2.Any('') }).str() == '' {
				return error('platforms.${plat_name}: ${status} platform requires skip_reason')
			}
			continue
		}
		if status != 'ok' {
			return error('platforms.${plat_name}: unexpected status ${status}')
		}
		env := (plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		if 'cgroup' !in env || 'cgroup_throttled' !in env {
			return error('platforms.${plat_name}.environment missing cgroup metadata')
		}
		terminals := (plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		for tid, entry_any in terminals {
			entry := entry_any.as_map()
			check_classification_field(entry, 'platforms.${plat_name}.terminals.${tid}')!
			t_status := (entry['status'] or { json2.Any('') }).str()
			if t_status in ['skipped', 'failed', 'blocked', 'unsupported', 'not_run'] {
				if (entry['skip_reason'] or { json2.Any('') }).str() == '' {
					return error('platforms.${plat_name}.terminals.${tid}: ${t_status} requires skip_reason')
				}
				continue
			}
			if t_status != 'ok' {
				return error('platforms.${plat_name}.terminals.${tid}: unexpected status ${t_status}')
			}
			validate_distribution((entry['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
				'${plat_name}.${tid}.startup_cold', true)!
			validate_distribution((entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
				'${plat_name}.${tid}.startup_warm', true)!
			vt := (entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			for wl_name, wl_any in vt {
				wl := wl_any.as_map()
				check_classification_field(wl, '${plat_name}.${tid}.vt_throughput.${wl_name}')!
				validate_distribution(wl, '${plat_name}.${tid}.vt_throughput.${wl_name}', true)!
			}
			if ff_any := entry['first_frame'] {
				ff := ff_any.as_map()
				if ff.len > 0 {
					check_classification_field(ff, '${plat_name}.${tid}.first_frame')!
					if (ff['status'] or { json2.Any('') }).str() == 'ok' {
						validate_distribution((ff['distribution'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
							'${plat_name}.${tid}.first_frame.distribution', true)!
					}
				}
			}
			if fp_any := entry['frame_pacing'] {
				fp := fp_any.as_map()
				if fp.len > 0 {
					check_classification_field(fp, '${plat_name}.${tid}.frame_pacing')!
				}
			}
			if ip_any := entry['idle_power'] {
				ip := ip_any.as_map()
				if ip.len > 0 {
					check_classification_field(ip, '${plat_name}.${tid}.idle_power')!
				}
			}
			sb := (entry['scrollback_scaling'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			for tk, tv_any in sb {
				check_classification_field(tv_any.as_map(), '${plat_name}.${tid}.scrollback_scaling.${tk}')!
			}
		}
	}

	if comps_any := report['comparisons'] {
		for plat_name, comp_any in comps_any.as_map() {
			comp := comp_any.as_map()
			check_classification_field(comp, 'comparisons.${plat_name}')!
			for tid, metrics_any in (comp['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map() {
				for m_name, m_any in metrics_any.as_map() {
					check_classification_field(m_any.as_map(), 'comparisons.${plat_name}.${tid}.${m_name}')!
				}
			}
		}
	}
}

pub fn validate_report(report map[string]json2.Any) ! {
	ver := (report['schema_version'] or { json2.Any('') }).str()
	if ver == '3.0.0' {
		validate_schema_v3(report)!
	} else {
		validate_schema_v4(report)!
	}
}

fn any_samples_f64(m map[string]json2.Any) []f64 {
	arr := (m['samples_ms'] or { json2.Any([]json2.Any{}) }).as_array()
	mut out := []f64{cap: arr.len}
	for item in arr {
		out << item.f64()
	}
	return out
}

pub fn compare_reports(baseline map[string]json2.Any, candidate map[string]json2.Any, allow_throttled bool, alpha f64, min_effect_pct f64) map[string]json2.Any {
	mut comparisons := map[string]json2.Any{}
	base_plats := (baseline['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	cand_plats := (candidate['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	for plat_name in ['linux', 'macos', 'windows'] {
		b_plat := (base_plats[plat_name] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_plat := (cand_plats[plat_name] or { json2.Any(map[string]json2.Any{}) }).as_map()
		b_st := (b_plat['status'] or { json2.Any('missing') }).str()
		c_st := (c_plat['status'] or { json2.Any('missing') }).str()
		if c_st != 'ok' || b_st != 'ok' {
			mut pcomp := map[string]json2.Any{}
			pcomp['classification'] = json2.Any(if c_st != 'ok' {
				Classification.not_run.code()
			} else {
				Classification.blocked.code()
			})
			pcomp['reason'] = json2.Any('baseline=${b_st}, candidate=${c_st}')
			pcomp['terminals'] = json2.Any(map[string]json2.Any{})
			comparisons[plat_name] = json2.Any(pcomp)
			continue
		}

		b_env := (b_plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_env := (c_plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		b_os := (b_env['os'] or { json2.Any('') }).str()
		c_os := (c_env['os'] or { json2.Any('') }).str()
		b_throt := (b_env['cgroup_throttled'] or {
			(b_env['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()['cgroup_throttled'] or { json2.Any(false) }
		}).bool()
		c_throt := (c_env['cgroup_throttled'] or {
			(c_env['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()['cgroup_throttled'] or { json2.Any(false) }
		}).bool()

		b_terms := (b_plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_terms := (c_plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		mut term_comps := map[string]json2.Any{}

		for tid, c_any in c_terms {
			c_entry := c_any.as_map()
			b_entry := (b_terms[tid] or { json2.Any(map[string]json2.Any{}) }).as_map()
			cs := (c_entry['status'] or { json2.Any('not_run') }).str()
			bs := (b_entry['status'] or { json2.Any('not_run') }).str()

			mut metrics := map[string]json2.Any{}
			b_warm := any_samples_f64((b_entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map())
			c_warm := any_samples_f64((c_entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map())
			metrics['startup_warm'] = json2.Any(compare_distributions(b_warm, c_warm,
				higher_is_better: false
				alpha:            alpha
				min_effect_pct:   min_effect_pct
				baseline_os:      b_os
				candidate_os:     c_os
				baseline_throt:   b_throt
				candidate_throt:  c_throt
				allow_throttled:  allow_throttled
				baseline_status:  bs
				candidate_status: cs
			))

			b_vt := (b_entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			c_vt := (c_entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			for wl in ['dense_ascii', 'sgr_color_flood', 'unicode_grapheme', 'alt_screen_tui'] {
				bw := any_samples_f64((b_vt[wl] or { json2.Any(map[string]json2.Any{}) }).as_map())
				cw := any_samples_f64((c_vt[wl] or { json2.Any(map[string]json2.Any{}) }).as_map())
				metrics['vt_${wl}'] = json2.Any(compare_distributions(bw, cw,
					higher_is_better: false
					alpha:            alpha
					min_effect_pct:   min_effect_pct
					baseline_os:      b_os
					candidate_os:     c_os
					baseline_throt:   b_throt
					candidate_throt:  c_throt
					allow_throttled:  allow_throttled
					baseline_status:  bs
					candidate_status: cs
				))
			}
			term_comps[tid] = json2.Any(metrics)
		}

		mut pcomp := map[string]json2.Any{}
		pcomp['classification'] = json2.Any(Classification.pass.code())
		pcomp['terminals'] = json2.Any(term_comps)
		comparisons[plat_name] = json2.Any(pcomp)
	}
	return comparisons
}

pub fn merge_platform_reports(linux_report ?map[string]json2.Any, macos_report ?map[string]json2.Any, windows_report ?map[string]json2.Any, baseline_report ?map[string]json2.Any, allow_throttled bool) !map[string]json2.Any {
	return merge_platform_reports_with_wayland(linux_report, none, macos_report, windows_report,
		baseline_report, allow_throttled)
}

pub fn merge_platform_reports_with_wayland(linux_report ?map[string]json2.Any, linux_wayland_report ?map[string]json2.Any, macos_report ?map[string]json2.Any, windows_report ?map[string]json2.Any, baseline_report ?map[string]json2.Any, allow_throttled bool) !map[string]json2.Any {
	mut provided := []map[string]json2.Any{}
	if lr := linux_report {
		provided << lr
	}
	if lwr := linux_wayland_report {
		provided << lwr
	}
	if mr := macos_report {
		provided << mr
	}
	if wr := windows_report {
		provided << wr
	}
	if provided.len == 0 {
		return error('at least one of linux_report, linux_wayland_report, macos_report, or windows_report is required')
	}

	primary_meta := (provided[0]['metadata'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	pick_platform := fn (src ?map[string]json2.Any, key string, label string) json2.Any {
		if s := src {
			plats := (s['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			if val := plats[key] {
				return val
			}
		}
		mut m := map[string]json2.Any{}
		m['status'] = json2.Any('skipped')
		m['classification'] = json2.Any(Classification.skipped.code())
		m['skip_reason'] = json2.Any('${label} benchmark artifact not provided')
		m['terminals'] = json2.Any(map[string]json2.Any{})
		return json2.Any(m)
	}

	mut plats := map[string]json2.Any{}
	effective_linux := if lr := linux_report {
		?map[string]json2.Any(lr)
	} else {
		linux_wayland_report
	}
	plats['linux'] = pick_platform(effective_linux, 'linux', 'Linux')
	plats['macos'] = pick_platform(macos_report, 'macos', 'macOS')
	plats['windows'] = pick_platform(windows_report, 'windows', 'Windows')

	mut hydrated_wayland := false
	if linux_report != none {
		if lwr := linux_wayland_report {
			lw_plats := (lwr['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			if lw_lin_any := lw_plats['linux'] {
				lw_lin := lw_lin_any.as_map()
				lw_env := (lw_lin['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
				lw_disp := (lw_env['display'] or { json2.Any(map[string]json2.Any{}) }).as_map()
				lw_backend := (lw_disp['display_backend'] or { json2.Any('headless_wayland') }).str()
				lw_terms := (lw_lin['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()

				mut lin_map := (plats['linux'] or { json2.Any(map[string]json2.Any{}) }).as_map().clone()
				mut lin_terms := (lin_map['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map().clone()

				for tid in ['foot', 'footclient'] {
					if lw_entry_any := lw_terms[tid] {
						cur_ok := if cur_any := lin_terms[tid] {
							(cur_any.as_map()['status'] or { json2.Any('') }).str() == 'ok'
						} else {
							false
						}
						if !cur_ok {
							mut hydrated := lw_entry_any.as_map().clone()
							if (hydrated['display_backend'] or { json2.Any('') }).str() == '' {
								hydrated['display_backend'] = json2.Any(if lw_backend != '' {
									lw_backend
								} else {
									'headless_wayland'
								})
							}
							lin_terms[tid] = json2.Any(hydrated)
							hydrated_wayland = true
						}
					}
				}
				if hydrated_wayland {
					lin_map['terminals'] = json2.Any(lin_terms)
					lin_map['wayland_environment'] = json2.Any(lw_env)
					plats['linux'] = json2.Any(lin_map)
				}
			}
		}
	}

	mut caveats := []json2.Any{}
	mut seen := map[string]bool{}
	for src in provided {
		for c_any in (src['caveats'] or { json2.Any([]json2.Any{}) }).as_array() {
			cs := c_any.str()
			if !seen[cs] {
				seen[cs] = true
				caveats << c_any
			}
		}
	}
	if hydrated_wayland {
		wl_note := 'Linux Foot (foot) and Foot Client (foot --server + footclient) measurements were hydrated from the isolated headless Wayland lane into platforms.linux.terminals.'
		if !seen[wl_note] {
			seen[wl_note] = true
			caveats << json2.Any(wl_note)
		}
	}
	cross_os := 'Linux, macOS, and Windows results are reported in strictly separate OS sections and are never averaged.'
	if !seen[cross_os] {
		caveats << json2.Any(cross_os)
	}

	mut merged := map[string]json2.Any{}
	merged['schema_version'] = json2.Any(schema_version)
	merged['generated_at'] = json2.Any(utc_iso_now())
	merged['metadata'] = json2.Any(primary_meta)
	merged['platforms'] = json2.Any(plats)
	merged['caveats'] = json2.Any(caveats)
	if br := baseline_report {
		merged['comparisons'] = json2.Any(compare_reports(br, merged, allow_throttled, 0.05, 5.0))
	}
	validate_schema_v4(merged)!
	return merged
}

fn one_line(s string) string {
	return s.fields().join(' ')
}

fn fmt_commas(v i64) string {
	neg := v < 0
	s := if neg { (-v).str() } else { v.str() }
	mut parts := []string{}
	mut i := s.len
	for i > 3 {
		parts << s[i - 3..i]
		i -= 3
	}
	parts << s[..i]
	mut sb := strings.new_builder(s.len + parts.len)
	if neg {
		sb.write_u8(`-`)
	}
	for j := parts.len - 1; j >= 0; j-- {
		sb.write_string(parts[j])
		if j > 0 {
			sb.write_u8(`,`)
		}
	}
	return sb.str()
}

fn fmt_3(m map[string]json2.Any, key string) string {
	val := m[key] or { return 'n/a' }
	if val is json2.Null {
		return 'n/a'
	}
	return '${val.f64():.3f}'
}

fn fmt_bytes_mib(m map[string]json2.Any, key string) string {
	val := m[key] or { return 'n/a' }
	if val is json2.Null {
		return 'n/a'
	}
	b := val.i64()
	return '${fmt_commas(b)} (${f64(b) / f64(1024 * 1024):.2f} MiB)'
}

fn get_str(m map[string]json2.Any, key string, fallback string) string {
	val := m[key] or { return fallback }
	if val is json2.Null {
		return fallback
	}
	s := val.str()
	return if s == '' { fallback } else { s }
}

fn fmt_py_float(m map[string]json2.Any, key string, fallback string) string {
	val := m[key] or { return fallback }
	if val is json2.Null {
		return fallback
	}
	f := val.f64()
	s := val.str()
	if !s.contains('.') && !s.contains('e') && !s.contains('E') {
		return '${f:.1f}'
	}
	return s
}

fn render_platform_section_v3(plat_name string, plat map[string]json2.Any) []string {
	title := if plat_name == 'linux' { 'Linux (`ubuntu-26.04`)' } else { 'macOS (`macos-26`)' }
	mut lines := ['## Platform: ${title}', '']
	if (plat['status'] or { json2.Any('') }).str() != 'ok' {
		lines << '- **Status:** `${get_str(plat, "status", "skipped")}` (${get_str(plat, "skip_reason", "no reason")})'
		lines << ''
		return lines
	}
	env := (plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	disp := (env['display'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lines << '- **Host / OS:** `${get_str(env, "os", "")} ${get_str(env, "os_release", "")}` (`${get_str(env, "arch", "")}`)'
	lines << '- **CPU / RAM:** `${get_str(env, "cpu_model", "unknown")}` (${get_str(env, "cpu_count", "")} cores) | `${fmt_py_float(env, "ram_total_mib", "")} MiB`'
	lines << '- **Display / Renderer:** `${get_str(disp, "kind", "none")}` (`gl_renderer=${get_str(disp, "gl_renderer", "n/a")}`, `software_gl=${if (disp["software_gl"] or { json2.Any(false) }).bool() { "True" } else { "False" }}`)'
	lines << ''

	plat_caveats := (plat['caveats'] or { json2.Any([]json2.Any{}) }).as_array()
	for cav in plat_caveats {
		lines << '> Caveat: ${cav.str()}'
	}
	if plat_caveats.len > 0 {
		lines << ''
	}

	terminals := (plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lines << '### Startup Latency (ms)'
	lines << ''
	lines << '| Terminal | Status | Version | Cold p50 | Warm n | Warm min | Warm p50 | Warm p95 | Warm max | Warm stdev |'
	lines << '|---|---|---|---:|---:|---:|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		if (entry['status'] or { json2.Any('') }).str() != 'ok' {
			lines << '| `${tid}` | `${get_str(entry, "status", "")}` (${one_line(get_str(entry, "skip_reason", ""))}) | `${get_str(entry, "version", "n/a")}` | n/a | 0 | n/a | n/a | n/a | n/a | n/a |'
			continue
		}
		cold := (entry['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		warm := (entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		wn := (warm['n'] or { json2.Any(0) }).int()
		lines << '| `${tid}` | `ok` | `${get_str(entry, "version", "unknown")}` | ${fmt_3(cold, "p50_ms")} | ${wn} | ${fmt_3(warm, "min_ms")} | ${fmt_3(warm, "p50_ms")} | ${fmt_3(warm, "p95_ms")} | ${fmt_3(warm, "max_ms")} | ${fmt_3(warm, "stdev_ms")} |'
	}

	lines << ''
	lines << '### Live-PTY VT Throughput (MiB/s and median ms)'
	lines << ''
	lines << '| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |'
	lines << '|---|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		if (entry['status'] or { json2.Any('') }).str() != 'ok' {
			lines << '| `${tid}` | skipped | skipped | skipped | skipped |'
			continue
		}
		vt := (entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		vt_status := get_str(entry, 'vt_throughput_status', '')
		vt_cls := get_str(entry, 'vt_throughput_classification', '')
		vt_reason := get_str(entry, 'vt_throughput_skip_reason', '')
		vt_empty_cell := if vt_status == 'failed' || vt_cls in ['FAIL', 'BLOCKED'] {
			label := if vt_cls == 'BLOCKED' { 'BLOCKED' } else { 'FAIL' }
			reason_l := vt_reason.to_lower()
			if reason_l.contains('timed out') || reason_l.contains('timeout') {
				'${label} (timeout)'
			} else {
				label
			}
		} else {
			'n/a'
		}
		mut cells := []string{}
		for wl_name in ['dense_ascii', 'sgr_color_flood', 'unicode_grapheme', 'alt_screen_tui'] {
			wl_any := vt[wl_name] or {
				cells << vt_empty_cell
				continue
			}
			wl := wl_any.as_map()
			if (wl['n'] or { json2.Any(0) }).int() == 0 {
				cells << vt_empty_cell
			} else {
				cells << '${fmt_3(wl, "median_mib_per_sec")} MiB/s (${fmt_3(wl, "p50_ms")} ms)'
			}
		}
		lines << '| `${tid}` | ${cells.join(" | ")} |'
	}

	lines << ''
	lines << '### Process-Tree Memory Footprint (MiB)'
	lines << ''
	lines << '| Terminal | Method | Idle RSS | Idle PSS | Post-100k RSS | Post-100k PSS | 100k Delta RSS |'
	lines << '|---|---|---:|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		mem := (entry['memory'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		if (entry['status'] or { json2.Any('') }).str() != 'ok' || (mem['status'] or { json2.Any('') }).str() != 'ok' {
			rsn := one_line(get_str(entry, 'skip_reason', get_str(mem, 'skip_reason', 'skipped')))
			lines << '| `${tid}` | `${rsn}` | n/a | n/a | n/a | n/a | n/a |'
			continue
		}
		idle := (mem['idle'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		post := (mem['post_100k_scrollback'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		dr_val := mem['scrollback_delta_rss_kb'] or { json2.Any(json2.Null{}) }
		delta_str := if dr_val is json2.Null {
			'n/a'
		} else {
			'${f64(dr_val.i64()) / 1024.0:+.3f}'
		}
		lines << '| `${tid}` | `${get_str(idle, "method", "n/a")}` | ${fmt_3(idle, "total_rss_mib")} | ${fmt_3(idle, "total_pss_mib")} | ${fmt_3(post, "total_rss_mib")} | ${fmt_3(post, "total_pss_mib")} | ${delta_str} |'
	}

	lines << ''
	lines << '### Artifact Sizes'
	lines << ''
	lines << '| Terminal | Binary Size | Bundle / Prefix Size | Tarball Size |'
	lines << '|---|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		sz := (entry['size'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		lines << '| `${tid}` | ${fmt_bytes_mib(sz, "binary_bytes")} | ${fmt_bytes_mib(sz, "bundle_or_prefix_bytes")} | ${fmt_bytes_mib(sz, "tarball_bytes")} |'
	}
	if 'kitty' in terminals {
		kitty_sz := (terminals['kitty'] or { json2.Any(map[string]json2.Any{}) }).as_map()['size'] or {
			json2.Any(map[string]json2.Any{})
		}
		kitty_bin := kitty_sz.as_map()['binary_bytes'] or { json2.Any(json2.Null{}) }
		if kitty_bin !is json2.Null && kitty_bin.i64() > 0 {
			lines << ''
			lines << '> Note: `kitty` Binary Size reflects its thin Python launcher stub (excluding the Python runtime, frameworks, and bundled libraries), unlike self-contained native executables such as `witty` and `ghostty`.'
		}
	}

	mut sc_rows := []string{}
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		sc_any := entry['server_client'] or { continue }
		if sc_any is json2.Null {
			continue
		}
		sc := sc_any.as_map()
		if sc.len == 0 {
			continue
		}
		sc_cls := get_str(sc, 'classification', 'NOT_RUN')
		s_init := (sc['server_cold_init'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_first := (sc['client_first_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_sub := (sc['client_subsequent_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		srss := (sc['server_total_rss'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		sc_rows << '| `${tid}` | `${sc_cls}` | ${fmt_3(s_init, "p50_ms")} | ${fmt_3(c_first, "p50_ms")} | ${fmt_3(c_sub, "p50_ms")} | ${fmt_3(srss, "daemon_rss_mib")} | ${fmt_3(srss, "clients_rss_mib")} | ${fmt_3(srss, "total_rss_mib")} | ${fmt_3(srss, "amortized_marginal_rss_mib")} |'
	}
	if sc_rows.len > 0 {
		lines << ''
		lines << '### Server / Client Architecture (Separated from Standalone)'
		lines << ''
		lines << '| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |'
		lines << '|---|---|---:|---:|---:|---:|---:|---:|---:|'
		lines << sc_rows
	}

	internal := (plat['witty_internal_bench'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	bms := (internal['benchmarks'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if (internal['status'] or { json2.Any('') }).str() == 'ok' && bms.len > 0 {
		lines << ''
		lines << '### Supplementary Witty Internal Microbenchmarks (`witty-bench`)'
		lines << ''
		lines << '| Benchmark | n | min (ms) | p50 (ms) | p95 (ms) | Throughput (MiB/s) |'
		lines << '|---|---:|---:|---:|---:|---:|'
		for name, row_any in bms {
			row := row_any.as_map()
			if (row['status'] or { json2.Any('') }).str() != 'ok' {
				lines << '| `${name}` | 0 | failed | failed | failed | n/a |'
				continue
			}
			lines << '| `${name}` | ${(row["n"] or { json2.Any(0) }).int()} | ${fmt_3(row, "min_ms")} | ${fmt_3(row, "p50_ms")} | ${fmt_3(row, "p95_ms")} | ${fmt_3(row, "median_mib_per_sec")} |'
		}
	}
	lines << ''
	return lines
}

fn render_platform_section_v4(plat_name string, plat map[string]json2.Any) []string {
	title := match plat_name {
		'linux' { 'Linux (`ubuntu-26.04`)' }
		'macos' { 'macOS (`macos-26`)' }
		'windows' { 'Windows (`windows-2022`)' }
		else { plat_name }
	}
	mut lines := ['## Platform: ${title}', '']
	if (plat['status'] or { json2.Any('') }).str() != 'ok' {
		lines << '- **Status:** `${get_str(plat, "status", "skipped")}` / `${get_str(plat, "classification", "SKIPPED")}` (${get_str(plat, "skip_reason", "no reason")})'
		lines << ''
		return lines
	}
	env := (plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	disp := (env['display'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	cg := (env['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lines << '- **Host / OS:** `${get_str(env, "os", "")} ${get_str(env, "os_release", "")}` (`${get_str(env, "arch", "")}`)'
	lines << '- **CPU / RAM:** `${get_str(env, "cpu_model", "unknown")}` (${get_str(env, "cpu_count", "")} cores) | `${fmt_py_float(env, "ram_total_mib", "")} MiB`'
	lines << '- **Display / Renderer:** `${get_str(disp, "kind", "none")}` (`display_backend=${get_str(disp, "display_backend", "n/a")}`, `gl_renderer=${get_str(disp, "gl_renderer", "n/a")}`, `software_gl=${(disp["software_gl"] or { json2.Any(false) }).bool()}`)'
	lines << '- **Cgroup Throttling:** `cgroup_throttled=${(cg["cgroup_throttled"] or { json2.Any(false) }).bool()}` (cpu=`${get_str(cg, "cpu_max", "n/a")}`, mem=`${get_str(cg, "memory_max", "n/a")}`)'
	lines << ''

	plat_caveats := (plat['caveats'] or { json2.Any([]json2.Any{}) }).as_array()
	for cav in plat_caveats {
		lines << '> Caveat: ${cav.str()}'
	}
	if plat_caveats.len > 0 {
		lines << ''
	}

	terminals := (plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	lines << '### Startup Latency and First Frame (ms)'
	lines << ''
	lines << '| Terminal | Classification | Version | Cold p50 | Warm n | Warm p50 | Warm p95 | Warm p99 | Warm 95% CI | First Frame p50 |'
	lines << '|---|---|---|---:|---:|---:|---:|---:|---|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		cls := get_str(entry, 'classification', 'NOT_RUN')
		ff := (entry['first_frame'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		ff_dist := (ff['distribution'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		ff_str := if (ff['status'] or { json2.Any('') }).str() == 'ok' {
			fmt_3(ff_dist, 'p50_ms')
		} else {
			'`${get_str(ff, "classification", "NOT_RUN")}`'
		}
		if (entry['status'] or { json2.Any('') }).str() != 'ok' {
			lines << '| `${tid}` | `${cls}` (${one_line(get_str(entry, "skip_reason", ""))}) | `${get_str(entry, "version", "n/a")}` | n/a | 0 | n/a | n/a | n/a | n/a | ${ff_str} |'
			continue
		}
		cold := (entry['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		warm := (entry['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		ci_str := '[${fmt_3(warm, "ci95_low_ms")}, ${fmt_3(warm, "ci95_high_ms")}]'
		wn := (warm['n'] or { json2.Any(0) }).int()
		lines << '| `${tid}` | `${cls}` | `${get_str(entry, "version", "unknown")}` | ${fmt_3(cold, "p50_ms")} | ${wn} | ${fmt_3(warm, "p50_ms")} | ${fmt_3(warm, "p95_ms")} | ${fmt_3(warm, "p99_ms")} | ${ci_str} | ${ff_str} |'
	}

	lines << ''
	lines << '### Live-PTY VT Throughput (MiB/s and median ms)'
	lines << ''
	lines << '| Terminal | `dense_ascii` | `sgr_color_flood` | `unicode_grapheme` | `alt_screen_tui` |'
	lines << '|---|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		cls := get_str(entry, 'classification', 'SKIPPED')
		if (entry['status'] or { json2.Any('') }).str() != 'ok' {
			lines << '| `${tid}` | ${cls} | ${cls} | ${cls} | ${cls} |'
			continue
		}
		vt := (entry['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		vt_status := get_str(entry, 'vt_throughput_status', '')
		vt_cls := get_str(entry, 'vt_throughput_classification', '')
		vt_reason := get_str(entry, 'vt_throughput_skip_reason', '')
		vt_empty_cell := if vt_status == 'failed' || vt_cls in ['FAIL', 'BLOCKED'] {
			label := if vt_cls == 'BLOCKED' { 'BLOCKED' } else { 'FAIL' }
			reason_l := vt_reason.to_lower()
			if reason_l.contains('timed out') || reason_l.contains('timeout') {
				'${label} (timeout)'
			} else {
				label
			}
		} else {
			'n/a'
		}
		mut cells := []string{}
		for wl_name in ['dense_ascii', 'sgr_color_flood', 'unicode_grapheme', 'alt_screen_tui'] {
			wl_any := vt[wl_name] or {
				cells << vt_empty_cell
				continue
			}
			wl := wl_any.as_map()
			if (wl['n'] or { json2.Any(0) }).int() == 0 {
				cells << vt_empty_cell
			} else {
				cells << '${fmt_3(wl, "median_mib_per_sec")} MiB/s (${fmt_3(wl, "p50_ms")} ms)'
			}
		}
		lines << '| `${tid}` | ${cells.join(" | ")} |'
	}

	lines << ''
	lines << '### Idle CPU, Wakeups, and Process-Tree Memory Footprint'
	lines << ''
	lines << '| Terminal | Idle CPU % | Wakeups/s | Idle RSS (MiB) | Idle PSS (MiB) | Post-100k RSS (MiB) | Post-100k PSS (MiB) |'
	lines << '|---|---:|---:|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		ip := (entry['idle_power'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		mem := (entry['memory'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		idle := (mem['idle'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		post := (mem['post_100k_scrollback'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		cpu_str := if (ip['status'] or { json2.Any('') }).str() == 'ok' {
			fmt_3(ip, 'cpu_pct')
		} else {
			'`${get_str(ip, "classification", "NOT_RUN")}`'
		}
		wk_str := fmt_3(ip, 'wakeups_per_sec')
		lines << '| `${tid}` | ${cpu_str} | ${wk_str} | ${fmt_3(idle, "total_rss_mib")} | ${fmt_3(idle, "total_pss_mib")} | ${fmt_3(post, "total_rss_mib")} | ${fmt_3(post, "total_pss_mib")} |'
	}

	lines << ''
	lines << '### Scrollback Scaling (1k to 10M lines)'
	lines << ''
	lines << '| Terminal | 1k RSS | 100k RSS | 1M RSS | 10M RSS |'
	lines << '|---|---:|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		sb := (entry['scrollback_scaling'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		mut tcells := []string{}
		for t in ['1000', '100000', '1000000', '10000000'] {
			tv_any := sb[t] or {
				tcells << 'n/a'
				continue
			}
			tv := tv_any.as_map()
			if (tv['status'] or { json2.Any('') }).str() == 'ok' {
				tcells << '${fmt_3(tv, "rss_mib")} MiB'
			} else {
				tcells << '`${get_str(tv, "classification", "SKIPPED")}`'
			}
		}
		lines << '| `${tid}` | ${tcells.join(" | ")} |'
	}

	lines << ''
	lines << '### Artifact Sizes'
	lines << ''
	lines << '| Terminal | Binary Size | Bundle / Prefix Size | Archive Size |'
	lines << '|---|---:|---:|---:|'
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		sz := (entry['size'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		lines << '| `${tid}` | ${fmt_bytes_mib(sz, "binary_bytes")} | ${fmt_bytes_mib(sz, "bundle_or_prefix_bytes")} | ${fmt_bytes_mib(sz, "tarball_bytes")} |'
	}
	if 'kitty' in terminals {
		kitty_sz := (terminals['kitty'] or { json2.Any(map[string]json2.Any{}) }).as_map()['size'] or {
			json2.Any(map[string]json2.Any{})
		}
		kitty_bin := kitty_sz.as_map()['binary_bytes'] or { json2.Any(json2.Null{}) }
		if kitty_bin !is json2.Null && kitty_bin.i64() > 0 {
			lines << ''
			lines << '> Note: `kitty` Binary Size reflects its thin Python launcher stub (excluding the Python runtime, frameworks, and bundled libraries), unlike self-contained native executables such as `witty` and `ghostty`.'
		}
	}

	mut sc_rows := []string{}
	for tid in terminal_order {
		entry_any := terminals[tid] or { continue }
		entry := entry_any.as_map()
		sc_any := entry['server_client'] or { continue }
		if sc_any is json2.Null {
			continue
		}
		sc := sc_any.as_map()
		if sc.len == 0 {
			continue
		}
		sc_cls := get_str(sc, 'classification', 'NOT_RUN')
		s_init := (sc['server_cold_init'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_first := (sc['client_first_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		c_sub := (sc['client_subsequent_window'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		srss := (sc['server_total_rss'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		sc_rows << '| `${tid}` | `${sc_cls}` | ${fmt_3(s_init, "p50_ms")} | ${fmt_3(c_first, "p50_ms")} | ${fmt_3(c_sub, "p50_ms")} | ${fmt_3(srss, "daemon_rss_mib")} | ${fmt_3(srss, "clients_rss_mib")} | ${fmt_3(srss, "total_rss_mib")} | ${fmt_3(srss, "amortized_marginal_rss_mib")} |'
	}
	if sc_rows.len > 0 {
		lines << ''
		lines << '### Server / Client Architecture (Separated from Standalone)'
		lines << ''
		lines << '| Terminal | Classification | Server Cold Init (ms) | Client First Window (ms) | Client Subsequent p50 (ms) | Daemon RSS (MiB) | Clients RSS (MiB) | Total RSS (MiB) | Marginal/Window RSS (MiB) |'
		lines << '|---|---|---:|---:|---:|---:|---:|---:|---:|'
		lines << sc_rows
	}

	internal := (plat['witty_internal_bench'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	bms := (internal['benchmarks'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if (internal['status'] or { json2.Any('') }).str() == 'ok' && bms.len > 0 {
		lines << ''
		lines << '### Supplementary Witty Internal Microbenchmarks (`witty-bench`)'
		lines << ''
		lines << '| Benchmark | Classification | n | p50 (ms) | p95 (ms) | p99 (ms) | Throughput (MiB/s) |'
		lines << '|---|---|---:|---:|---:|---:|---:|'
		for name, row_any in bms {
			row := row_any.as_map()
			if (row['status'] or { json2.Any('') }).str() != 'ok' {
				lines << '| `${name}` | `${get_str(row, "classification", "FAIL")}` | 0 | n/a | n/a | n/a | n/a |'
				continue
			}
			lines << '| `${name}` | `${get_str(row, "classification", "PASS")}` | ${(row["n"] or { json2.Any(0) }).int()} | ${fmt_3(row, "p50_ms")} | ${fmt_3(row, "p95_ms")} | ${fmt_3(row, "p99_ms")} | ${fmt_3(row, "median_mib_per_sec")} |'
		}
	}
	lines << ''
	return lines
}

pub fn render_benchmarks_markdown(report map[string]json2.Any) !string {
	validate_report(report)!
	ver := (report['schema_version'] or { json2.Any('') }).str()
	is_v3 := ver == '3.0.0'
	meta := (report['metadata'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	mut lines := [
		'# Witty Terminal Benchmarks',
		'',
		'Generated directly from [`results/latest.json`](results/latest.json) (`schema_version: ${ver}`). No hand-edited or fabricated numbers.',
		'',
		'## Run Metadata',
		'',
		'- **Generated (UTC):** `${get_str(report, "generated_at", "unknown")}`',
		'- **Witty Source:** `${get_str(meta, "witty_repo", "witty-terminal/witty")}@${get_str(meta, "witty_ref", "master")}` (commit `${get_str(meta, "witty_commit", "unknown")}`)',
		'- **Payload Seed / Scale:** `${get_str(meta, "payload_seed", "")}` (scale `${fmt_py_float(meta, "payload_scale", "")}`)',
	]
	if !is_v3 {
		exp := (meta['experimental_design'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		lines << '- **Witty Dirty State:** `${get_str(meta, "witty_git_dirty", "n/a")}` | **Compiler:** `${get_str(meta, "compiler", "n/a")}` | **V:** `${get_str(meta, "v_version", "n/a")}`'
		lines << '- **Experimental Order:** `${get_str(exp, "order_method", "")}` (seed `${get_str(exp, "order_seed", "")}`)'
	}
	lines << ''

	payloads := (meta['payloads'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if payloads.len > 0 {
		lines << '### Deterministic VT Payloads'
		lines << ''
		lines << '| Workload | Bytes | MiB | SHA-256 |'
		lines << '|---|---:|---:|---|'
		for name, p_any in payloads {
			p := p_any.as_map()
			b := (p['bytes'] or { json2.Any(0) }).i64()
			lines << '| `${name}` | ${fmt_commas(b)} | ${fmt_3(p, "mib")} | `${get_str(p, "sha256", "")}` |'
		}
		lines << ''
	}

	platforms := (report['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if is_v3 {
		for plat_name in ['linux', 'macos'] {
			if p_any := platforms[plat_name] {
				lines << render_platform_section_v3(plat_name, p_any.as_map())
			}
		}
	} else {
		for plat_name in ['linux', 'macos', 'windows'] {
			if p_any := platforms[plat_name] {
				lines << render_platform_section_v4(plat_name, p_any.as_map())
			}
		}
	}

	if comps_any := report['comparisons'] {
		comps := comps_any.as_map()
		if comps.len > 0 {
			lines << '## Baseline Comparisons'
			lines << ''
			lines << '| Platform | Terminal | Metric | Classification | Delta % | Reason |'
			lines << '|---|---|---|---|---:|---|'
			for plat_name, c_any in comps {
				for tid, metrics_any in (c_any.as_map()['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map() {
					for m_name, mv_any in metrics_any.as_map() {
						mv := mv_any.as_map()
						pct_str := if pval := mv['pct_change'] {
							if pval is json2.Null { 'n/a' } else { '${pval.f64():+.2f}%' }
						} else {
							'n/a'
						}
						lines << '| `${plat_name}` | `${tid}` | `${m_name}` | `${get_str(mv, "classification", "")}` | ${pct_str} | ${one_line(get_str(mv, "reason", ""))} |'
					}
				}
			}
			lines << ''
		}
	}

	caveats := (report['caveats'] or { json2.Any([]json2.Any{}) }).as_array()
	if caveats.len > 0 {
		lines << '## Methodology Caveats'
		lines << ''
		for c in caveats {
			lines << '- ${c.str()}'
		}
		lines << ''
	}
	return lines.join('\n')
}

pub fn render_empty_benchmarks_markdown() string {
	return [
		'# Witty Terminal Benchmarks',
		'',
		'No CI benchmark run has been committed to `results/latest.json` yet.',
		'',
		'All published metrics in this repository come strictly from real executions on GitHub Actions CI (`ubuntu-26.04`, `macos-26`, and `windows-2022`) via `.github/workflows/benchmark.yml`. Run the Benchmark workflow or invoke `terminal_bench.vsh` and `generate_report.vsh` to populate `results/latest.json` and regenerate this report.',
		'',
	].join('\n')
}

fn any_str_or_empty(m map[string]json2.Any, key string) string {
	val := m[key] or { return '' }
	if val is json2.Null {
		return ''
	}
	return val.str()
}

pub fn write_csv_summary(report map[string]json2.Any, csv_path string) ! {
	os.mkdir_all(os.dir(csv_path))!
	mut w := csv.new_writer()
	w.write([
		'platform',
		'terminal',
		'status',
		'classification',
		'cgroup_throttled',
		'version',
		'binary_bytes',
		'bundle_or_prefix_bytes',
		'startup_cold_p50_ms',
		'startup_warm_p50_ms',
		'startup_warm_p95_ms',
		'startup_warm_p99_ms',
		'startup_warm_ci95_low_ms',
		'startup_warm_ci95_high_ms',
		'first_frame_p50_ms',
		'vt_dense_ascii_mib_s',
		'vt_sgr_color_flood_mib_s',
		'vt_unicode_grapheme_mib_s',
		'vt_alt_screen_tui_mib_s',
		'idle_cpu_pct',
		'idle_wakeups_per_sec',
		'mem_idle_rss_mib',
		'mem_idle_pss_mib',
		'mem_100k_rss_mib',
		'mem_100k_pss_mib',
		'scrollback_1m_rss_mib',
		'scrollback_10m_rss_mib',
	])!

	plats := (report['platforms'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for plat_name, p_any in plats {
		plat := p_any.as_map()
		env := (plat['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		throt := any_str_or_empty(env, 'cgroup_throttled')
		terms := (plat['terminals'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		for tid, e_any in terms {
			e := e_any.as_map()
			sz := (e['size'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			vt := (e['vt_throughput'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			mem := (e['memory'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			idle := (mem['idle'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			post := (mem['post_100k_scrollback'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			cold := (e['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			warm := (e['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			ff_dist := ((e['first_frame'] or { json2.Any(map[string]json2.Any{}) }).as_map()['distribution'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			ip := (e['idle_power'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			sb := (e['scrollback_scaling'] or { json2.Any(map[string]json2.Any{}) }).as_map()
			w.write([
				plat_name,
				tid,
				any_str_or_empty(e, 'status'),
				any_str_or_empty(e, 'classification'),
				throt,
				any_str_or_empty(e, 'version'),
				any_str_or_empty(sz, 'binary_bytes'),
				any_str_or_empty(sz, 'bundle_or_prefix_bytes'),
				any_str_or_empty(cold, 'p50_ms'),
				any_str_or_empty(warm, 'p50_ms'),
				any_str_or_empty(warm, 'p95_ms'),
				any_str_or_empty(warm, 'p99_ms'),
				any_str_or_empty(warm, 'ci95_low_ms'),
				any_str_or_empty(warm, 'ci95_high_ms'),
				any_str_or_empty(ff_dist, 'p50_ms'),
				any_str_or_empty((vt['dense_ascii'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'median_mib_per_sec'),
				any_str_or_empty((vt['sgr_color_flood'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'median_mib_per_sec'),
				any_str_or_empty((vt['unicode_grapheme'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'median_mib_per_sec'),
				any_str_or_empty((vt['alt_screen_tui'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'median_mib_per_sec'),
				any_str_or_empty(ip, 'cpu_pct'),
				any_str_or_empty(ip, 'wakeups_per_sec'),
				any_str_or_empty(idle, 'total_rss_mib'),
				any_str_or_empty(idle, 'total_pss_mib'),
				any_str_or_empty(post, 'total_rss_mib'),
				any_str_or_empty(post, 'total_pss_mib'),
				any_str_or_empty((sb['1000000'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'rss_mib'),
				any_str_or_empty((sb['10000000'] or { json2.Any(map[string]json2.Any{}) }).as_map(),
					'rss_mib'),
			])!
		}
	}
	os.write_file(csv_path, w.str())!
}
