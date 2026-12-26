module benchlib

import crypto.sha256
import json2
import os
import strings
import time

pub const agent_observation_modes = [
	'A_screenshot',
	'B_screenshot_ocr',
	'C_raw_pty',
	'D_direct_shell',
	'E_full_plain_text_snapshot',
	'F_structured_json_snapshot',
	'G_incremental_text_diff',
	'H_event_driven_structured',
	'I_hybrid',
]

pub const agent_workload_ids = [
	'compiler_error_parse',
	'test_failure_locate',
	'git_diff_inspect',
	'long_build_monitor',
	'dev_server_monitor',
	'synthetic_cli_wizard',
	'confirmation_prompt',
	'progress_spinner',
]

pub struct AgentFixture {
pub:
	id                   string
	title                string
	category             string
	interactive          bool
	expected_signal      string
	raw_pty_chunks       []string
	plain_snapshot_lines []string
	diff_delta_lines     []string
	structured_events    []json2.Any
	sha256               string
	path                 string
}

pub struct AgentWorkloadConfig {
pub:
	fixtures_dir    string
	witty_bin       ?string
	viewport_width  int = 960
	viewport_height int = 640
	output_path     ?string
	md_output_path  ?string
}

pub struct AgentModeCapability {
pub:
	mode           string
	status         string
	classification string
	reason         ?string
}

// count_measured_text_tokens counts exact deterministic lexical tokens over UTF-8 text:
// alphanumeric/underscore runs, individual punctuation runs, and newlines.
pub fn count_measured_text_tokens(text string) int {
	if text.len == 0 {
		return 0
	}
	mut tokens := 0
	mut in_word := false
	mut in_punct := false
	for b in text.bytes() {
		is_word := (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`) || (b >= `0` && b <= `9`)
			|| b == `_` || b >= 0x80
		is_ws := b == ` ` || b == `\t` || b == `\r` || b == `\n`
		if is_word {
			if !in_word {
				tokens++
				in_word = true
			}
			in_punct = false
		} else if is_ws {
			in_word = false
			in_punct = false
		} else {
			in_word = false
			if !in_punct {
				tokens++
				in_punct = true
			}
		}
	}
	return tokens
}

// estimate_vision_tile_tokens computes documented high-detail image tile tokens (explicitly marked estimated).
// Formula: tiles = ceil(w / 512) * ceil(h / 512); tokens = 85 + 170 * tiles.
pub fn estimate_vision_tile_tokens(width int, height int) (int, int) {
	w := if width > 0 { width } else { 960 }
	h := if height > 0 { height } else { 640 }
	tx := (w + 511) / 512
	ty := (h + 511) / 512
	tiles := tx * ty
	return 85 + 170 * tiles, tiles
}

pub fn load_agent_fixtures(fixtures_dir string) ![]AgentFixture {
	mut out := []AgentFixture{cap: agent_workload_ids.len}
	for fid in agent_workload_ids {
		fpath := os.join_path(fixtures_dir, '${fid}.json')
		if !os.is_file(fpath) {
			return error('missing agent workload fixture: ${fpath}')
		}
		raw_bytes := os.read_file(fpath)!
		digest := sha256.hexhash(raw_bytes)
		parsed := json2.decode[json2.Any](raw_bytes)!
		obj := parsed.as_map()
		id := (obj['id'] or { json2.Any('') }).str()
		if id != fid {
			return error('fixture ${fpath} id mismatch: got ${id}, expected ${fid}')
		}
		raw_arr := (obj['raw_pty_chunks'] or { json2.Any([]json2.Any{}) }).as_array()
		mut raw_chunks := []string{cap: raw_arr.len}
		for item in raw_arr {
			raw_chunks << item.str()
		}
		plain_arr := (obj['plain_snapshot_lines'] or { json2.Any([]json2.Any{}) }).as_array()
		mut plain_lines := []string{cap: plain_arr.len}
		for item in plain_arr {
			plain_lines << item.str()
		}
		diff_arr := (obj['diff_delta_lines'] or { json2.Any([]json2.Any{}) }).as_array()
		mut diff_lines := []string{cap: diff_arr.len}
		for item in diff_arr {
			diff_lines << item.str()
		}
		events_arr := (obj['structured_events'] or { json2.Any([]json2.Any{}) }).as_array()
		out << AgentFixture{
			id: id
			title: (obj['title'] or { json2.Any(fid) }).str()
			category: (obj['category'] or { json2.Any('general') }).str()
			interactive: (obj['interactive'] or { json2.Any(false) }).bool()
			expected_signal: (obj['expected_signal'] or { json2.Any('') }).str()
			raw_pty_chunks: raw_chunks
			plain_snapshot_lines: plain_lines
			diff_delta_lines: diff_lines
			structured_events: events_arr
			sha256: digest
			path: fpath
		}
	}
	return out
}

pub fn probe_witty_agent_capabilities(witty_bin ?string) map[string]json2.Any {
	mut m := map[string]json2.Any{}
	mut bpath := ''
	if wb := witty_bin {
		if wb != '' {
			if os.exists(wb) {
				bpath = os.real_path(wb)
			}
		} else {
			bpath = os.find_abs_path_of_executable('witty') or { '' }
		}
	} else {
		bpath = os.find_abs_path_of_executable('witty') or { '' }
	}
	if bpath == '' {
		m['binary_found'] = json2.Any(false)
		m['binary_path'] = json2.Any(json2.Null{})
		m['supports_headless'] = json2.Any(false)
		m['supports_agent_flag'] = json2.Any(false)
		m['supports_session_cmd'] = json2.Any(false)
		m['status'] = json2.Any('not_run')
		m['classification'] = json2.Any(Classification.not_run.code())
		m['reason'] = json2.Any('witty binary not configured or not found on PATH')
		return m
	}
	m['binary_found'] = json2.Any(true)
	m['binary_path'] = json2.Any(bpath)
	_, help_out := run_cmd_capture([bpath, '--help'])
	help_text := help_out.to_lower()
	has_headless := help_text.contains('--headless')
	has_agent := help_text.contains('--agent')
	has_session := help_text.contains('session')
	m['supports_headless'] = json2.Any(has_headless)
	m['supports_agent_flag'] = json2.Any(has_agent)
	m['supports_session_cmd'] = json2.Any(has_session)
	if !has_headless && !has_agent && !has_session {
		m['status'] = json2.Any('unsupported')
		m['classification'] = json2.Any(Classification.unsupported.code())
		m['reason'] = json2.Any('witty binary does not expose --headless, --agent, or session yet (Wave-3 target)')
	} else {
		m['status'] = json2.Any('not_run')
		m['classification'] = json2.Any(Classification.not_run.code())
		m['reason'] = json2.Any('live witty agent harness requires explicit opt-in Wave-3 runner execution')
	}
	return m
}

fn encode_json_compact(v json2.Any) string {
	return json2.encode(v)
}

fn make_mode_measurement(mode string, text_payload string, est_img_tokens int, tiles int, supported bool, unsupported_reason string, live_witty_status string) map[string]json2.Any {
	mut m := map[string]json2.Any{}
	m['mode'] = json2.Any(mode)
	if !supported {
		m['status'] = json2.Any('unsupported')
		m['classification'] = json2.Any(Classification.unsupported.code())
		m['reason'] = json2.Any(unsupported_reason)
		m['live_execution_status'] = json2.Any(live_witty_status)
		m['is_estimated'] = json2.Any(false)
		m['token_measurement_type'] = json2.Any('unavailable')
		return m
	}
	m['status'] = json2.Any('ok')
	m['classification'] = json2.Any(Classification.pass.code())
	m['live_execution_status'] = json2.Any(live_witty_status)

	text_bytes := text_payload.len
	text_lines := if text_payload.len == 0 { 0 } else { text_payload.split_into_lines().len }
	text_tokens := count_measured_text_tokens(text_payload)

	if mode == 'A_screenshot' {
		m['token_measurement_type'] = json2.Any('estimated_vision_tile_model')
		m['is_estimated'] = json2.Any(true)
		m['measured_text_bytes'] = json2.Any(0)
		m['measured_text_lines'] = json2.Any(0)
		m['measured_text_tokens'] = json2.Any(0)
		m['estimated_image_tokens'] = json2.Any(est_img_tokens)
		m['vision_tiles_512'] = json2.Any(tiles)
		m['total_tokens_effective'] = json2.Any(est_img_tokens)
	} else if mode == 'B_screenshot_ocr' {
		m['token_measurement_type'] = json2.Any('hybrid_estimated_vision_plus_measured_ocr_text')
		m['is_estimated'] = json2.Any(true)
		m['measured_text_bytes'] = json2.Any(text_bytes)
		m['measured_text_lines'] = json2.Any(text_lines)
		m['measured_text_tokens'] = json2.Any(text_tokens)
		m['estimated_image_tokens'] = json2.Any(est_img_tokens)
		m['vision_tiles_512'] = json2.Any(tiles)
		m['total_tokens_effective'] = json2.Any(est_img_tokens + text_tokens)
	} else {
		m['token_measurement_type'] = json2.Any('measured_exact_tokens')
		m['is_estimated'] = json2.Any(false)
		m['measured_text_bytes'] = json2.Any(text_bytes)
		m['measured_text_lines'] = json2.Any(text_lines)
		m['measured_text_tokens'] = json2.Any(text_tokens)
		m['estimated_image_tokens'] = json2.Any(0)
		m['vision_tiles_512'] = json2.Any(0)
		m['total_tokens_effective'] = json2.Any(text_tokens)
	}
	return m
}

pub fn evaluate_agent_workloads(cfg AgentWorkloadConfig) !map[string]json2.Any {
	fixtures := load_agent_fixtures(cfg.fixtures_dir)!
	env_info := collect_environment(EnvParams{})
	witty_probe := probe_witty_agent_capabilities(cfg.witty_bin)
	live_status := (witty_probe['classification'] or { json2.Any('NOT_RUN') }).str()
	est_img_tokens, tiles := estimate_vision_tile_tokens(cfg.viewport_width, cfg.viewport_height)

	mut workloads_map := map[string]json2.Any{}
	mut mode_text_totals := map[string]int{}
	mut mode_est_img_totals := map[string]int{}
	mut mode_bytes_totals := map[string]int{}
	mut mode_supported_counts := map[string]int{}
	mut mode_unsupported_counts := map[string]int{}
	for mode in agent_observation_modes {
		mode_text_totals[mode] = 0
		mode_est_img_totals[mode] = 0
		mode_bytes_totals[mode] = 0
		mode_supported_counts[mode] = 0
		mode_unsupported_counts[mode] = 0
	}

	for fx in fixtures {
		raw_pty := fx.raw_pty_chunks.join('')
		plain_snap := fx.plain_snapshot_lines.join('\n')
		diff_text := fx.diff_delta_lines.join('\n')

		mut snap_obj := map[string]json2.Any{}
		snap_obj['workload_id'] = json2.Any(fx.id)
		snap_obj['interactive'] = json2.Any(fx.interactive)
		mut lines_any := []json2.Any{cap: fx.plain_snapshot_lines.len}
		for l in fx.plain_snapshot_lines {
			lines_any << json2.Any(l)
		}
		snap_obj['rows'] = json2.Any(lines_any)
		snap_obj['events'] = json2.Any(fx.structured_events)
		structured_snap_json := encode_json_compact(json2.Any(snap_obj))

		mut evt_obj := map[string]json2.Any{}
		evt_obj['workload_id'] = json2.Any(fx.id)
		evt_obj['events'] = json2.Any(fx.structured_events)
		event_stream_json := encode_json_compact(json2.Any(evt_obj))

		tail_start := if fx.plain_snapshot_lines.len > 3 { fx.plain_snapshot_lines.len - 3 } else { 0 }
		tail_lines := fx.plain_snapshot_lines[tail_start..]
		mut hybrid_obj := map[string]json2.Any{}
		hybrid_obj['events'] = json2.Any(fx.structured_events)
		mut tail_any := []json2.Any{cap: tail_lines.len}
		for l in tail_lines {
			tail_any << json2.Any(l)
		}
		hybrid_obj['tail'] = json2.Any(tail_any)
		hybrid_json := encode_json_compact(json2.Any(hybrid_obj))

		direct_supported := !fx.interactive
		direct_reason := if fx.interactive {
			'interactive TUI/prompt workload cannot be captured cleanly by non-PTY direct shell execution'
		} else {
			''
		}

		mut mode_results := map[string]json2.Any{}
		mode_results['A_screenshot'] = json2.Any(make_mode_measurement('A_screenshot', '', est_img_tokens, tiles, true, '', live_status))
		mode_results['B_screenshot_ocr'] = json2.Any(make_mode_measurement('B_screenshot_ocr', plain_snap, est_img_tokens, tiles, true, '', live_status))
		mode_results['C_raw_pty'] = json2.Any(make_mode_measurement('C_raw_pty', raw_pty, 0, 0, true, '', live_status))
		mode_results['D_direct_shell'] = json2.Any(make_mode_measurement('D_direct_shell', plain_snap, 0, 0, direct_supported, direct_reason, live_status))
		mode_results['E_full_plain_text_snapshot'] = json2.Any(make_mode_measurement('E_full_plain_text_snapshot', plain_snap, 0, 0, true, '', live_status))
		mode_results['F_structured_json_snapshot'] = json2.Any(make_mode_measurement('F_structured_json_snapshot', structured_snap_json, 0, 0, true, '', live_status))
		mode_results['G_incremental_text_diff'] = json2.Any(make_mode_measurement('G_incremental_text_diff', diff_text, 0, 0, true, '', live_status))
		mode_results['H_event_driven_structured'] = json2.Any(make_mode_measurement('H_event_driven_structured', event_stream_json, 0, 0, true, '', live_status))
		mode_results['I_hybrid'] = json2.Any(make_mode_measurement('I_hybrid', hybrid_json, 0, 0, true, '', live_status))

		for mode in agent_observation_modes {
			mr := (mode_results[mode] or { json2.Any(map[string]json2.Any{}) }).as_map()
			if (mr['status'] or { json2.Any('') }).str() == 'ok' {
				mode_supported_counts[mode] = mode_supported_counts[mode] + 1
				mode_text_totals[mode] = mode_text_totals[mode] + (mr['measured_text_tokens'] or { json2.Any(0) }).int()
				mode_est_img_totals[mode] = mode_est_img_totals[mode] + (mr['estimated_image_tokens'] or { json2.Any(0) }).int()
				mode_bytes_totals[mode] = mode_bytes_totals[mode] + (mr['measured_text_bytes'] or { json2.Any(0) }).int()
			} else {
				mode_unsupported_counts[mode] = mode_unsupported_counts[mode] + 1
			}
		}

		raw_toks := count_measured_text_tokens(raw_pty)
		evt_toks := count_measured_text_tokens(event_stream_json)
		diff_toks := count_measured_text_tokens(diff_text)

		mut fx_entry := map[string]json2.Any{}
		fx_entry['id'] = json2.Any(fx.id)
		fx_entry['title'] = json2.Any(fx.title)
		fx_entry['category'] = json2.Any(fx.category)
		fx_entry['interactive'] = json2.Any(fx.interactive)
		fx_entry['fixture_sha256'] = json2.Any(fx.sha256)
		fx_entry['architecture_category'] = json2.Any('ai_agent_workload')
		fx_entry['modes'] = json2.Any(mode_results)
		mut cmp := map[string]json2.Any{}
		cmp['raw_pty_vs_event_token_ratio'] = if evt_toks > 0 {
			json2.Any(round3(f64(raw_toks) / f64(evt_toks)))
		} else {
			json2.Any(json2.Null{})
		}
		cmp['raw_pty_vs_diff_token_ratio'] = if diff_toks > 0 {
			json2.Any(round3(f64(raw_toks) / f64(diff_toks)))
		} else {
			json2.Any(json2.Null{})
		}
		fx_entry['efficiency_ratios'] = json2.Any(cmp)
		workloads_map[fx.id] = json2.Any(fx_entry)
	}

	mut mode_summaries := map[string]json2.Any{}
	for mode in agent_observation_modes {
		mut ms := map[string]json2.Any{}
		ms['mode'] = json2.Any(mode)
		ms['workloads_measured'] = json2.Any(mode_supported_counts[mode])
		ms['workloads_unsupported'] = json2.Any(mode_unsupported_counts[mode])
		ms['total_measured_text_tokens'] = json2.Any(mode_text_totals[mode])
		ms['total_measured_text_bytes'] = json2.Any(mode_bytes_totals[mode])
		ms['total_estimated_image_tokens'] = json2.Any(mode_est_img_totals[mode])
		ms['contains_estimated_vision_cost'] = json2.Any(mode_est_img_totals[mode] > 0)
		ms['live_witty_classification'] = json2.Any(live_status)
		mode_summaries[mode] = json2.Any(ms)
	}

	mut token_method := map[string]json2.Any{}
	token_method['text_tokenizer'] = json2.Any('deterministic lexical tokenizer (alnum/underscore runs + punctuation runs over UTF-8)')
	token_method['text_measurement_kind'] = json2.Any('measured_exact_tokens')
	token_method['vision_cost_model'] = json2.Any('85 + 170 * ceil(width/512) * ceil(height/512)')
	token_method['vision_measurement_kind'] = json2.Any('estimated_vision_tile_model')
	token_method['viewport_width'] = json2.Any(cfg.viewport_width)
	token_method['viewport_height'] = json2.Any(cfg.viewport_height)
	token_method['estimated_tokens_per_screenshot'] = json2.Any(est_img_tokens)

	mut root := map[string]json2.Any{}
	root['schema_version'] = json2.Any(schema_version)
	root['benchmark_type'] = json2.Any('agent_workloads')
	root['architecture_category'] = json2.Any('ai_agent_workload')
	root['generated_at'] = json2.Any(time.utc().format_rfc3339())
	root['fixtures_dir'] = json2.Any(cfg.fixtures_dir)
	root['environment'] = json2.Any(env_info)
	root['token_methodology'] = json2.Any(token_method)
	root['witty_agent_probe'] = json2.Any(witty_probe)
	root['workloads'] = json2.Any(workloads_map)
	root['mode_summaries'] = json2.Any(mode_summaries)
	return root
}

pub fn render_agent_workloads_markdown(report map[string]json2.Any) string {
	mut sb := strings.new_builder(4096)
	sb.writeln('# Agent Workloads Observation Benchmark (Schema ${schema_version})')
	sb.writeln('')
	sb.writeln('Architecture Category: `ai_agent_workload`')
	sb.writeln('')
	probe := (report['witty_agent_probe'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	sb.writeln('## Live Witty Agent Mode Probe')
	sb.writeln('')
	sb.writeln('- Classification: `${(probe['classification'] or { json2.Any('NOT_RUN') }).str()}`')
	sb.writeln('- Reason: ${(probe['reason'] or { json2.Any('n/a') }).str()}')
	sb.writeln('')
	sb.writeln('## Observation Mode Totals (8 Deterministic Fixtures)')
	sb.writeln('')
	sb.writeln('| Mode | Measured Workloads | Unsupported | Measured Text Tokens | Measured Bytes | Est. Image Tokens (Vision Tile Model) | Live Witty |')
	sb.writeln('| --- | ---: | ---: | ---: | ---: | ---: | --- |')
	summaries := (report['mode_summaries'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	for mode in agent_observation_modes {
		ms := (summaries[mode] or { json2.Any(map[string]json2.Any{}) }).as_map()
		wm := (ms['workloads_measured'] or { json2.Any(0) }).int()
		wu := (ms['workloads_unsupported'] or { json2.Any(0) }).int()
		mt := (ms['total_measured_text_tokens'] or { json2.Any(0) }).int()
		mb := (ms['total_measured_text_bytes'] or { json2.Any(0) }).int()
		ei := (ms['total_estimated_image_tokens'] or { json2.Any(0) }).int()
		lw := (ms['live_witty_classification'] or { json2.Any('NOT_RUN') }).str()
		ei_str := if ei > 0 { '${ei} (est.)' } else { '0' }
		sb.writeln('| `${mode}` | ${wm} | ${wu} | ${mt} | ${mb} | ${ei_str} | `${lw}` |')
	}
	sb.writeln('')
	sb.writeln('Note: Measured text tokens come directly from the deterministic lexical tokenizer over fixture streams (`is_estimated: false`). Image tokens use the documented 512px tile model (`is_estimated: true`) and are never blended into measured text metrics.')
	return sb.str()
}
