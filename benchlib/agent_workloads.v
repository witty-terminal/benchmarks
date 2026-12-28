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
	fixtures_dir       string
	witty_bin          ?string
	competitor_bin_dir string
	live               bool
	iterations         int   = 3
	session_counts     []int = [1, 5, 10, 25, 50, 100]
	x11_backend        string = 'auto'
	viewport_width     int = 960
	viewport_height    int = 640
	output_path        ?string
	md_output_path     ?string
	override_env       ?map[string]json2.Any
}

pub struct AgentModeCapability {
pub:
	mode           string
	status         string
	classification string
	reason         ?string
}

// count_measured_text_tokens counts exact deterministic subword tokens using the
// embedded byte-level BPE tokenizer (cl100k-style pre-tokenization + ranked merges + byte fallback).
pub fn count_measured_text_tokens(text string) int {
	return count_bpe_tokens(text)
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
	has_screen := help_text.contains('screen')
	has_screenshot := help_text.contains('--screenshot') || help_text.contains('screenshot')
	m['supports_headless'] = json2.Any(has_headless)
	m['supports_agent_flag'] = json2.Any(has_agent)
	m['supports_session_cmd'] = json2.Any(has_session)
	m['supports_screen_cmd'] = json2.Any(has_screen)
	m['supports_screenshot'] = json2.Any(has_screenshot)
	if !has_headless && !has_agent && !has_session {
		m['status'] = json2.Any('unsupported')
		m['classification'] = json2.Any(Classification.unsupported.code())
		m['reason'] = json2.Any('witty binary does not expose --headless, --agent, or session yet (Wave-3 target)')
	} else {
		m['status'] = json2.Any('not_run')
		m['classification'] = json2.Any(Classification.not_run.code())
		m['reason'] = json2.Any('live witty agent harness requires explicit --live runner execution')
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
	lexical_tokens := count_lexical_text_tokens(text_payload)

	if mode == 'A_screenshot' {
		m['token_measurement_type'] = json2.Any('estimated_vision_tile_model')
		m['is_estimated'] = json2.Any(true)
		m['measured_text_bytes'] = json2.Any(0)
		m['measured_text_lines'] = json2.Any(0)
		m['measured_text_tokens'] = json2.Any(0)
		m['measured_bpe_tokens'] = json2.Any(0)
		m['measured_lexical_tokens'] = json2.Any(0)
		m['estimated_image_tokens'] = json2.Any(est_img_tokens)
		m['vision_tiles_512'] = json2.Any(tiles)
		m['total_tokens_effective'] = json2.Any(est_img_tokens)
	} else if mode == 'B_screenshot_ocr' {
		m['token_measurement_type'] = json2.Any('hybrid_estimated_vision_plus_measured_ocr_text')
		m['is_estimated'] = json2.Any(true)
		m['measured_text_bytes'] = json2.Any(text_bytes)
		m['measured_text_lines'] = json2.Any(text_lines)
		m['measured_text_tokens'] = json2.Any(text_tokens)
		m['measured_bpe_tokens'] = json2.Any(text_tokens)
		m['measured_lexical_tokens'] = json2.Any(lexical_tokens)
		m['estimated_image_tokens'] = json2.Any(est_img_tokens)
		m['vision_tiles_512'] = json2.Any(tiles)
		m['total_tokens_effective'] = json2.Any(est_img_tokens + text_tokens)
	} else {
		m['token_measurement_type'] = json2.Any('measured_exact_tokens')
		m['is_estimated'] = json2.Any(false)
		m['measured_text_bytes'] = json2.Any(text_bytes)
		m['measured_text_lines'] = json2.Any(text_lines)
		m['measured_text_tokens'] = json2.Any(text_tokens)
		m['measured_bpe_tokens'] = json2.Any(text_tokens)
		m['measured_lexical_tokens'] = json2.Any(lexical_tokens)
		m['estimated_image_tokens'] = json2.Any(0)
		m['vision_tiles_512'] = json2.Any(0)
		m['total_tokens_effective'] = json2.Any(text_tokens)
	}
	return m
}

pub fn evaluate_agent_workloads(cfg AgentWorkloadConfig) !map[string]json2.Any {
	fixtures := load_agent_fixtures(cfg.fixtures_dir)!
	env_info := if oe := cfg.override_env {
		oe.clone()
	} else {
		collect_environment(
			extra_bin_dirs: if cfg.competitor_bin_dir != '' {
				[cfg.competitor_bin_dir]
			} else {
				[]string{}
			}
		)
	}
	mut witty_probe := probe_witty_agent_capabilities(cfg.witty_bin)
	mut live_status := (witty_probe['classification'] or { json2.Any('NOT_RUN') }).str()
	mut live_exec := map[string]json2.Any{}
	if cfg.live {
		live_exec = run_live_agent_workloads(cfg, fixtures, env_info, mut witty_probe)
		live_status = (witty_probe['classification'] or { json2.Any(live_status) }).str()
	}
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
	token_method['text_tokenizer'] = json2.Any('embedded_deterministic_byte_bpe_v1 (cl100k-style 3-digit/contraction pre-tokenization + ranked subword merges + 256-byte fallback)')
	token_method['bpe_rank_merges'] = json2.Any(bpe_ranks_cached.len)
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
	if cfg.live {
		root['live_execution'] = json2.Any(live_exec)
	}
	root['workloads'] = json2.Any(workloads_map)
	root['mode_summaries'] = json2.Any(mode_summaries)
	return root
}

pub fn check_headless_session_sweep_safety(session_count int, env_info map[string]json2.Any) (bool, ?string) {
	if session_count <= 0 {
		return false, 'session_count must be positive'
	}
	cg := (env_info['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if pmax_any := cg['pids_max'] {
		pmax_str := pmax_any.str().trim_space()
		if pmax_str != '' && pmax_str != 'max' && is_all_digits(pmax_str) {
			pmax := pmax_str.i64()
			// Each headless PTY session takes ~2 PIDs (session proc + child shell) + 32 headroom
			needed_pids := i64(session_count) * 2 + 32
			if pmax < needed_pids {
				return false, 'cgroup pids_max (${pmax}) insufficient for ${session_count}-session headless sweep (needs >= ${needed_pids})'
			}
		}
	}
	mut ram_avail := ?i64(none)
	if v := env_info['ram_available_bytes'] {
		if !(v is json2.Null) {
			ram_avail = v.i64()
		}
	}
	if ram_avail == none {
		if v := env_info['ram_total_bytes'] {
			if !(v is json2.Null) {
				ram_avail = v.i64()
			}
		}
	}
	mut cg_max := ?i64(none)
	if v := cg['memory_max_bytes'] {
		if !(v is json2.Null) {
			cg_max = v.i64()
		}
	}
	mut eff := ?i64(none)
	if ra := ram_avail {
		if cm := cg_max {
			eff = if ra < cm { ra } else { cm }
		} else {
			eff = ra
		}
	} else if cm := cg_max {
		eff = cm
	}
	// Realistic ~3 MiB headless session budget + 64 MiB headroom
	req_bytes := i64(session_count) * i64(3) * 1024 * 1024 + i64(64) * 1024 * 1024
	if e := eff {
		if e < req_bytes {
			return false, 'effective memory (${round3(f64(e) / f64(1024 * 1024))} MiB) insufficient for ${session_count}-session headless sweep'
		}
	}
	return true, none
}

struct LiveCmdResult {
	exit_code  int
	stdout     string
	stderr     string
	elapsed_ms f64
	timed_out  bool
}

fn run_live_cmd_timeout(argv []string, env_override ?map[string]string, timeout_sec f64) LiveCmdResult {
	if argv.len == 0 {
		return LiveCmdResult{
			exit_code: 127
			stderr:    'empty argv'
		}
	}
	exe := if os.is_file(argv[0]) {
		argv[0]
	} else {
		os.find_abs_path_of_executable(argv[0]) or {
			return LiveCmdResult{
				exit_code: 127
				stderr:    'executable not found: ${argv[0]}'
			}
		}
	}
	t0 := monotonic_now_ns()
	mut p := os.new_process(exe)
	p.use_pgroup = true
	if argv.len > 1 {
		p.set_args(argv[1..])
	}
	if eo := env_override {
		p.set_environment(eo)
	}
	p.set_redirect_stdio()
	mark_extra_fds_cloexec()
	p.run()
	sw := time.new_stopwatch()
	mut timed_out := false
	for p.is_alive() {
		if sw.elapsed().seconds() >= timeout_sec {
			timed_out = true
			break
		}
		time.sleep(2 * time.millisecond)
	}
	if timed_out {
		terminate_process_group(mut p)
		return LiveCmdResult{
			exit_code:  124
			stderr:     'timed out after ${timeout_sec}s'
			elapsed_ms: round3(f64(monotonic_now_ns() - t0) / 1e6)
			timed_out:  true
		}
	}
	out_s := p.stdout_slurp()
	err_s := p.stderr_slurp()
	p.wait()
	rc := p.code
	p.close()
	return LiveCmdResult{
		exit_code:  rc
		stdout:     out_s
		stderr:     err_s
		elapsed_ms: round3(f64(monotonic_now_ns() - t0) / 1e6)
		timed_out:  false
	}
}

fn write_live_payload_script(dir string, fx AgentFixture) !string {
	raw_file := os.join_path(dir, 'payload_${fx.id}.bin')
	script_file := os.join_path(dir, 'run_${fx.id}.sh')
	mut raw_txt := fx.raw_pty_chunks.join('')
	if raw_txt == '' {
		raw_txt = fx.plain_snapshot_lines.join('\n') + '\n'
	}
	os.write_file(raw_file, raw_txt)!
	mut body := '#!/bin/sh\ncat ${shell_quote_arg(raw_file)}\n'
	if fx.interactive {
		body += 'sleep 2\n'
	}
	os.write_file(script_file, body)!
	os.chmod(script_file, 0o755)!
	return script_file
}

fn measure_live_bash_lane(bash_bin ?string, fixtures []AgentFixture, scripts map[string]string, iterations int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	bin := bash_bin or {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('bash binary not found')
		return out
	}
	out['binary'] = json2.Any(bin)
	mut per_workload := map[string]json2.Any{}
	mut total_tokens := 0
	mut total_bytes := 0
	mut total_ms := []f64{}
	mut measured_n := 0

	for fx in fixtures {
		if fx.interactive {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('unsupported')
			entry['classification'] = json2.Any(Classification.unsupported.code())
			entry['skip_reason'] = json2.Any('interactive TUI/prompt workload cannot be driven via non-PTY direct shell')
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		sc := scripts[fx.id] or { continue }
		mut lat := []f64{}
		mut last_out := ''
		mut err_msg := ''
		for _ in 0 .. (if iterations > 0 { iterations } else { 1 }) {
			res := run_live_cmd_timeout([bin, sc], none, 15.0)
			if res.timed_out || res.exit_code != 0 {
				err_msg = 'bash failed rc=${res.exit_code}: ${res.stderr.trim_space()}'
				break
			}
			lat << res.elapsed_ms
			total_ms << res.elapsed_ms
			last_out = res.stdout
		}
		if err_msg != '' {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['skip_reason'] = json2.Any(err_msg)
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		toks := count_measured_text_tokens(last_out)
		total_tokens += toks
		total_bytes += last_out.len
		measured_n++
		mut entry := map[string]json2.Any{}
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		entry['mode'] = json2.Any('D_direct_shell')
		entry['latency_ms'] = summarize_ms(lat).to_any()
		entry['measured_bytes'] = json2.Any(last_out.len)
		entry['measured_bpe_tokens'] = json2.Any(toks)
		entry['is_estimated'] = json2.Any(false)
		per_workload[fx.id] = json2.Any(entry)
	}
	out['status'] = json2.Any(if measured_n > 0 { 'ok' } else { 'failed' })
	out['classification'] = json2.Any(if measured_n > 0 {
		Classification.pass.code()
	} else {
		Classification.fail.code()
	})
	out['workloads_measured'] = json2.Any(measured_n)
	out['total_measured_bytes'] = json2.Any(total_bytes)
	out['total_measured_bpe_tokens'] = json2.Any(total_tokens)
	out['latency_ms'] = summarize_ms(total_ms).to_any()
	out['workloads'] = json2.Any(per_workload)
	return out
}

fn measure_live_tmux_lane(tmux_bin ?string, fixtures []AgentFixture, scripts map[string]string, work_dir string, iterations int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	bin := tmux_bin or {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('tmux binary not found')
		return out
	}
	out['binary'] = json2.Any(bin)
	sock := 'witty-ag-live-${os.getpid()}'
	tcfg := os.join_path(work_dir, 'tmux-agent.conf')
	os.write_file(tcfg, 'set -g status off\nset -g history-limit 10000\nset -g escape-time 0\nset -g remain-on-exit on\n') or {}
	sleep_bin := os.find_abs_path_of_executable('sleep') or { 'sleep' }
	_ = run_cmd_wait_exit([bin, '-f', tcfg, '-L', sock, 'new-session', '-d', '-s', 'keepalive',
		'-x', '120', '-y', '40', '${shell_quote_arg(sleep_bin)} 300'])
	rc_p, spid_out := run_cmd_capture([bin, '-L', sock, 'display-message', '-p', '#{pid}'])
	srv_pid := if rc_p == 0 && is_all_digits(spid_out.trim_space()) {
		spid_out.trim_space().int()
	} else {
		0
	}
	defer {
		stop_tmux_server_clean(bin, sock, srv_pid)
	}
	if srv_pid <= 0 {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('failed to start isolated tmux server')
		return out
	}

	mut per_workload := map[string]json2.Any{}
	mut plain_tokens := 0
	mut ansi_tokens := 0
	mut all_ms := []f64{}
	mut rss_samples := []i64{}
	mut pss_samples := []i64{}
	mut uss_samples := []i64{}
	mut measured_n := 0

	for fx in fixtures {
		sc := scripts[fx.id] or { continue }
		mut lat := []f64{}
		mut cap_plain := ''
		mut cap_ansi := ''
		mut err_msg := ''
		for it in 0 .. (if iterations > 0 { iterations } else { 1 }) {
			sig := 'done_${fx.id}_${it}'
			wname := 'w_${fx.id}_${it}'
			cmd_str := if fx.interactive {
				'${shell_quote_arg(sc)} & p=\$!; sleep 0.12; ${shell_quote_arg(bin)} -L ${shell_quote_arg(sock)} wait-for -S ${sig}; wait \$p 2>/dev/null || true'
			} else {
				'${shell_quote_arg(sc)}; ${shell_quote_arg(bin)} -L ${shell_quote_arg(sock)} wait-for -S ${sig}'
			}
			t0 := monotonic_now_ns()
			rc_w := run_cmd_wait_exit([bin, '-L', sock, 'new-window', '-t', 'keepalive', '-n',
				wname, cmd_str])
			if rc_w != 0 {
				err_msg = 'tmux new-window exited ${rc_w}'
				break
			}
			wres := run_live_cmd_timeout([bin, '-L', sock, 'wait-for', sig], none, 15.0)
			if wres.timed_out || wres.exit_code != 0 {
				err_msg = 'tmux wait-for failed: ${wres.stderr.trim_space()}'
				break
			}
			r_plain := run_live_cmd_timeout([bin, '-L', sock, 'capture-pane', '-t', 'keepalive:${wname}',
				'-p'], none, 5.0)
			r_ansi := run_live_cmd_timeout([bin, '-L', sock, 'capture-pane', '-t', 'keepalive:${wname}',
				'-p', '-e'], none, 5.0)
			elapsed := round3(f64(monotonic_now_ns() - t0) / 1e6)
			lat << elapsed
			all_ms << elapsed
			cap_plain = r_plain.stdout
			cap_ansi = r_ansi.stdout
			if it == 0 && srv_pid > 0 {
				snap := sample_process_tree(srv_pid, '', '/proc')
				if r := snap['total_rss_kb'] {
					if !(r is json2.Null) {
						rss_samples << r.i64()
					}
				}
				if p := snap['total_pss_kb'] {
					if !(p is json2.Null) {
						pss_samples << p.i64()
					}
				}
				if u := snap['total_uss_kb'] {
					if !(u is json2.Null) {
						uss_samples << u.i64()
					}
				}
			}
			_ = run_cmd_wait_exit([bin, '-L', sock, 'kill-window', '-t', 'keepalive:${wname}'])
		}
		if err_msg != '' {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['skip_reason'] = json2.Any(err_msg)
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		ptok := count_measured_text_tokens(cap_plain)
		atok := count_measured_text_tokens(cap_ansi)
		plain_tokens += ptok
		ansi_tokens += atok
		measured_n++
		mut entry := map[string]json2.Any{}
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		entry['latency_ms'] = summarize_ms(lat).to_any()
		entry['plain_bytes'] = json2.Any(cap_plain.len)
		entry['plain_bpe_tokens'] = json2.Any(ptok)
		entry['ansi_bytes'] = json2.Any(cap_ansi.len)
		entry['ansi_bpe_tokens'] = json2.Any(atok)
		entry['is_estimated'] = json2.Any(false)
		per_workload[fx.id] = json2.Any(entry)
	}

	out['status'] = json2.Any(if measured_n > 0 { 'ok' } else { 'failed' })
	out['classification'] = json2.Any(if measured_n > 0 {
		Classification.pass.code()
	} else {
		Classification.fail.code()
	})
	out['workloads_measured'] = json2.Any(measured_n)
	out['total_plain_bpe_tokens'] = json2.Any(plain_tokens)
	out['total_ansi_bpe_tokens'] = json2.Any(ansi_tokens)
	out['latency_ms'] = summarize_ms(all_ms).to_any()
	if rss_samples.len > 0 {
		out['server_rss_kb'] = json2.Any(rss_samples[rss_samples.len - 1])
	}
	if pss_samples.len > 0 {
		out['server_pss_kb'] = json2.Any(pss_samples[pss_samples.len - 1])
	}
	if uss_samples.len > 0 {
		out['server_uss_kb'] = json2.Any(uss_samples[uss_samples.len - 1])
	}
	out['workloads'] = json2.Any(per_workload)
	return out
}

fn measure_live_witty_agent_lane(witty_probe map[string]json2.Any, fixtures []AgentFixture, scripts map[string]string, work_dir string, cfg AgentWorkloadConfig) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	found := (witty_probe['binary_found'] or { json2.Any(false) }).bool()
	wbin := (witty_probe['binary_path'] or { json2.Any('') }).str()
	if !found || wbin == '' {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('witty binary not configured or found on PATH')
		return out
	}
	has_headless := (witty_probe['supports_headless'] or { json2.Any(false) }).bool()
	has_session := (witty_probe['supports_session_cmd'] or { json2.Any(false) }).bool()
	has_screen := (witty_probe['supports_screen_cmd'] or { json2.Any(false) }).bool()
	if !has_headless || !has_session || !has_screen {
		out['status'] = json2.Any('unsupported')
		out['classification'] = json2.Any(Classification.unsupported.code())
		out['skip_reason'] = json2.Any('witty binary does not expose --headless, session, and screen CLI subcommands yet')
		return out
	}

	out['binary'] = json2.Any(wbin)
	short_xr := os.join_path(os.temp_dir(), 'wag_${os.getpid()}_${monotonic_now_ns() % 1000000}')
	os.mkdir_all(short_xr) or {}
	os.chmod(short_xr, 0o700) or {}
	defer {
		os.rmdir_all(short_xr) or {}
	}
	mut wenv := os.environ()
	wenv['XDG_RUNTIME_DIR'] = short_xr

	est_img_tokens, tiles := estimate_vision_tile_tokens(cfg.viewport_width, cfg.viewport_height)
	mut per_workload := map[string]json2.Any{}
	mut mode_tok_totals := {
		'E_full_plain_text_snapshot': 0
		'F_structured_json_snapshot': 0
		'G_incremental_text_diff':    0
		'H_event_driven_structured':  0
	}
	mut all_ms := []f64{}
	mut rss_kb_last := i64(0)
	mut pss_kb_last := i64(0)
	mut uss_kb_last := i64(0)
	mut ok_workloads := 0

	for fx in fixtures {
		sc := scripts[fx.id] or { continue }
		mut lat := []f64{}
		mut text_toks := 0
		mut json_toks := 0
		mut diff_toks := 0
		mut evt_toks := 0
		mut png_bytes := 0
		mut err_msg := ''

		for it in 0 .. (if cfg.iterations > 0 { cfg.iterations } else { 1 }) {
			sid := 'ag_${os.getpid()}_${fx.id}_${it}'
			t0 := monotonic_now_ns()
			cr := run_live_cmd_timeout([wbin, 'session', 'create', '--session=${sid}', '--agent',
				'--detach', '--cols=120', '--rows=40', '-e', '/bin/sh', sc], wenv, 10.0)
			if cr.timed_out || cr.exit_code != 0 {
				err_msg = 'witty session create failed: ${cr.stderr.trim_space()}'
				break
			}

			wait_args := if fx.interactive {
				[wbin, 'session', 'wait', '--session=${sid}', '--idle-ms=80', '--timeout-ms=5000']
			} else {
				[wbin, 'session', 'wait', '--session=${sid}', '--until-exit', '--timeout-ms=5000']
			}
			wr := run_live_cmd_timeout(wait_args, wenv, 8.0)
			if wr.timed_out {
				_ = run_live_cmd_timeout([wbin, 'session', 'close', '--session=${sid}'], wenv, 3.0)
				err_msg = 'witty session wait timed out'
				break
			}

			insp := run_live_cmd_timeout([wbin, 'session', 'inspect', '--session=${sid}'], wenv, 5.0)
			if insp.exit_code == 0 && it == 0 {
				if parsed := json2.decode[json2.Any](insp.stdout) {
					mp := parsed.as_map()
					spid := (mp['pid'] or { json2.Any(0) }).int()
					if spid > 0 {
						ps := sample_process_tree(spid, '', '/proc')
						rss_kb_last = (ps['total_rss_kb'] or { json2.Any(0) }).i64()
						pss_kb_last = (ps['total_pss_kb'] or { json2.Any(0) }).i64()
						uss_kb_last = (ps['total_uss_kb'] or { json2.Any(0) }).i64()
					}
				}
			}

			r_txt := run_live_cmd_timeout([wbin, 'screen', '--session=${sid}', '--text'], wenv, 5.0)
			r_json := run_live_cmd_timeout([wbin, 'screen', '--session=${sid}', '--json'], wenv, 5.0)
			r_diff := run_live_cmd_timeout([wbin, 'screen', '--session=${sid}', '--diff',
				'--since=0'], wenv, 5.0)
			r_evt := run_live_cmd_timeout([wbin, 'session', 'events', '--session=${sid}',
				'--since=0'], wenv, 5.0)
			png_path := os.join_path(work_dir, 'ag_${fx.id}_${it}.png')
			r_ss := run_live_cmd_timeout([wbin, 'session', 'screenshot', '--session=${sid}',
				'--output=${png_path}'], wenv, 8.0)
			if r_ss.exit_code == 0 && os.is_file(png_path) {
				png_bytes = int(os.file_size(png_path))
			}

			_ = run_live_cmd_timeout([wbin, 'session', 'close', '--session=${sid}'], wenv, 3.0)
			elapsed := round3(f64(monotonic_now_ns() - t0) / 1e6)
			lat << elapsed
			all_ms << elapsed

			text_toks = count_measured_text_tokens(r_txt.stdout)
			json_toks = count_measured_text_tokens(r_json.stdout)
			diff_toks = count_measured_text_tokens(r_diff.stdout)
			evt_toks = count_measured_text_tokens(r_evt.stdout)
		}
		if err_msg != '' {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['skip_reason'] = json2.Any(err_msg)
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		ok_workloads++
		mode_tok_totals['E_full_plain_text_snapshot'] += text_toks
		mode_tok_totals['F_structured_json_snapshot'] += json_toks
		mode_tok_totals['G_incremental_text_diff'] += diff_toks
		mode_tok_totals['H_event_driven_structured'] += evt_toks

		mut entry := map[string]json2.Any{}
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		entry['latency_ms'] = summarize_ms(lat).to_any()
		entry['e_plain_text_bpe_tokens'] = json2.Any(text_toks)
		entry['f_structured_json_bpe_tokens'] = json2.Any(json_toks)
		entry['g_diff_bpe_tokens'] = json2.Any(diff_toks)
		entry['h_events_bpe_tokens'] = json2.Any(evt_toks)
		entry['a_screenshot_png_bytes'] = json2.Any(png_bytes)
		entry['a_screenshot_est_image_tokens'] = json2.Any(est_img_tokens)
		entry['a_screenshot_vision_tiles'] = json2.Any(tiles)
		entry['is_estimated_text'] = json2.Any(false)
		entry['is_estimated_screenshot'] = json2.Any(true)
		per_workload[fx.id] = json2.Any(entry)
	}

	out['status'] = json2.Any(if ok_workloads > 0 { 'ok' } else { 'failed' })
	out['classification'] = json2.Any(if ok_workloads > 0 {
		Classification.pass.code()
	} else {
		Classification.fail.code()
	})
	out['workloads_measured'] = json2.Any(ok_workloads)
	out['latency_ms'] = summarize_ms(all_ms).to_any()
	if rss_kb_last > 0 {
		out['session_rss_kb'] = json2.Any(rss_kb_last)
		out['session_pss_kb'] = json2.Any(pss_kb_last)
		out['session_uss_kb'] = json2.Any(uss_kb_last)
	}
	mut mt := map[string]json2.Any{}
	for k, v in mode_tok_totals {
		mt[k] = json2.Any(v)
	}
	out['mode_token_totals'] = json2.Any(mt)
	out['workloads'] = json2.Any(per_workload)
	return out
}

fn measure_live_xvnc_xterm_lane(xterm_bin ?string, extra_dirs []string, x11_backend string, fixtures []AgentFixture, scripts map[string]string, work_dir string, iterations int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	xbin := xterm_bin or {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('xterm binary not found on PATH or --competitor-bin-dir')
		return out
	}
	out['binary'] = json2.Any(xbin)
	if host_platform_key() != 'linux' {
		out['status'] = json2.Any('unsupported')
		out['classification'] = json2.Any(Classification.unsupported.code())
		out['skip_reason'] = json2.Any('Xvnc+xterm requires Linux')
		return out
	}

	if x11_backend.trim_space().to_lower() == 'none' {
		out['status'] = json2.Any('not_run')
		out['classification'] = json2.Any(Classification.not_run.code())
		out['skip_reason'] = json2.Any('x11-backend=none')
		return out
	}
	req := if x11_backend == '' { 'auto' } else { x11_backend }
	mut x_srv := start_xvnc_session_with_dirs(req, extra_dirs)
	defer {
		x_srv.stop()
	}
	if x_srv.status != 'ok' {
		out['status'] = json2.Any(x_srv.status)
		out['classification'] = json2.Any(x_srv.classification)
		out['skip_reason'] = json2.Any(x_srv.reason)
		return out
	}
	out['x11_backend'] = json2.Any(x_srv.backend)
	out['x11_display'] = json2.Any(x_srv.display_name)
	out['x11_server_bin'] = json2.Any(x_srv.server_bin)

	mut xenv := os.environ()
	xenv['DISPLAY'] = x_srv.display_name
	xenv.delete('WAYLAND_DISPLAY')
	xenv.delete('WAYLAND_SOCKET')

	clock_cmd := prepare_clock_helper(work_dir)
	mut quoted_clock := []string{cap: clock_cmd.len}
	for c in clock_cmd {
		quoted_clock << shell_quote_arg(c)
	}
	clock_str := quoted_clock.join(' ')
	mut per_workload := map[string]json2.Any{}
	mut all_ms := []f64{}
	mut rss_samples := []i64{}
	mut ok_n := 0

	for fx in fixtures {
		if fx.interactive {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('unsupported')
			entry['classification'] = json2.Any(Classification.unsupported.code())
			entry['skip_reason'] = json2.Any('xterm lacks programmatic structured/text screen readback for interactive TUI state')
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		sc := scripts[fx.id] or { continue }
		mut lat := []f64{}
		mut err_msg := ''
		for it in 0 .. (if iterations > 0 { iterations } else { 1 }) {
			sent := os.join_path(work_dir, 'xterm_${fx.id}_${it}.ready')
			if os.exists(sent) {
				os.rm(sent) or {}
			}
			cmd_sh := '${shell_quote_arg(sc)} >/dev/null && ${clock_str} ${shell_quote_arg(sent)} && sleep 0.25'
			t0 := monotonic_now_ns()
			mut xp := os.new_process(xbin)
			xp.use_pgroup = true
			xp.set_args(['-display', x_srv.display_name, '-geometry', '120x40', '-e', '/bin/sh',
				'-c', cmd_sh])
			xp.set_environment(xenv)
			xp.set_redirect_stdio()
			mark_extra_fds_cloexec()
			xp.run()
			sw := time.new_stopwatch()
			mut sampled := false
			for xp.is_alive() && sw.elapsed().seconds() < 15.0 {
				if os.is_file(sent) && !sampled {
					sampled = true
					if it == 0 {
						snap := sample_process_tree(xp.pid, '', '/proc')
						if r := snap['total_rss_kb'] {
							if !(r is json2.Null) {
								rss_samples << r.i64()
							}
						}
					}
				}
				time.sleep(10 * time.millisecond)
			}
			if xp.is_alive() {
				terminate_process_group(mut xp)
				err_msg = 'xterm timed out after 15s'
				break
			}
			xp.wait()
			rc := xp.code
			xp.close()
			if rc != 0 || !os.is_file(sent) {
				err_msg = 'xterm exited ${rc} without ready sentinel'
				break
			}
			ms := round3(f64(monotonic_now_ns() - t0) / 1e6)
			lat << ms
			all_ms << ms
		}
		if err_msg != '' {
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['skip_reason'] = json2.Any(err_msg)
			per_workload[fx.id] = json2.Any(entry)
			continue
		}
		ok_n++
		mut entry := map[string]json2.Any{}
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		entry['latency_ms'] = summarize_ms(lat).to_any()
		entry['programmatic_readback'] = json2.Any(false)
		per_workload[fx.id] = json2.Any(entry)
	}
	out['status'] = json2.Any(if ok_n > 0 { 'ok' } else { 'failed' })
	out['classification'] = json2.Any(if ok_n > 0 {
		Classification.pass.code()
	} else {
		Classification.fail.code()
	})
	out['workloads_measured'] = json2.Any(ok_n)
	out['latency_ms'] = summarize_ms(all_ms).to_any()
	if rss_samples.len > 0 {
		out['xterm_rss_kb'] = json2.Any(rss_samples[rss_samples.len - 1])
	}
	out['workloads'] = json2.Any(per_workload)
	return out
}

fn measure_headless_session_scaling(witty_probe map[string]json2.Any, tmux_bin ?string, counts []int, env_info map[string]json2.Any, work_dir string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	has_witty := (witty_probe['binary_found'] or { json2.Any(false) }).bool() &&
		(witty_probe['supports_headless'] or { json2.Any(false) }).bool() &&
		(witty_probe['supports_session_cmd'] or { json2.Any(false) }).bool()
	wbin := (witty_probe['binary_path'] or { json2.Any('') }).str()
	sleep_bin := os.find_abs_path_of_executable('sleep') or { 'sleep' }

	// 1. Witty headless --agent scaling (or UNSUPPORTED pre-w33-agent)
	mut witty_scale := map[string]json2.Any{}
	if !has_witty {
		witty_scale['status'] = json2.Any(witty_probe['status'] or { json2.Any('unsupported') })
		witty_scale['classification'] = json2.Any(witty_probe['classification'] or {
			json2.Any(Classification.unsupported.code())
		})
		witty_scale['skip_reason'] = witty_probe['reason'] or {
			json2.Any('witty headless session CLI unavailable')
		}
	} else {
		short_xr := os.join_path(os.temp_dir(), 'wag_sc_${os.getpid()}_${monotonic_now_ns() % 1000000}')
		os.mkdir_all(short_xr) or {}
		os.chmod(short_xr, 0o700) or {}
		defer {
			os.rmdir_all(short_xr) or {}
		}
		mut wenv := os.environ()
		wenv['XDG_RUNTIME_DIR'] = short_xr

		mut tiers := map[string]json2.Any{}
		for n_sess in counts {
			tkey := '${n_sess}'
			safe, rsn := check_headless_session_sweep_safety(n_sess, env_info)
			if !safe {
				mut te := map[string]json2.Any{}
				te['session_count'] = json2.Any(n_sess)
				te['status'] = json2.Any('blocked')
				te['classification'] = json2.Any(Classification.blocked.code())
				te['skip_reason'] = opt_str_any(rsn)
				tiers[tkey] = json2.Any(te)
				continue
			}
			mut sids := []string{cap: n_sess}
			mut pids := []int{cap: n_sess}
			mut spawn_err := ?string(none)
			t0 := monotonic_now_ns()
			for si in 0 .. n_sess {
				sid := 'sc_${os.getpid()}_${n_sess}_${si}'
				res := run_live_cmd_timeout([wbin, 'session', 'create', '--session=${sid}', '--headless',
					'--agent', '--detach', '--cols=120', '--rows=40', '-e', sleep_bin, '120'],
					wenv, 10.0)
				if res.timed_out || res.exit_code != 0 {
					spawn_err = 'witty session ${si}/${n_sess} failed: ${res.stderr.trim_space()}'
					break
				}
				sids << sid
				if parsed := json2.decode[json2.Any](res.stdout) {
					pid := (parsed.as_map()['pid'] or { json2.Any(0) }).int()
					if pid > 0 {
						pids << pid
					}
				}
			}
			spawn_ms := round3(f64(monotonic_now_ns() - t0) / 1e6)
			mut tot_rss := i64(0)
			mut tot_pss := i64(0)
			mut tot_uss := i64(0)
			for pid in pids {
				snap := sample_process_tree(pid, '', '/proc')
				if r := snap['total_rss_kb'] {
					if !(r is json2.Null) {
						tot_rss += r.i64()
					}
				}
				if p := snap['total_pss_kb'] {
					if !(p is json2.Null) {
						tot_pss += p.i64()
					}
				}
				if u := snap['total_uss_kb'] {
					if !(u is json2.Null) {
						tot_uss += u.i64()
					}
				}
			}
			for sid in sids {
				_ = run_live_cmd_timeout([wbin, 'session', 'close', '--session=${sid}'], wenv, 3.0)
			}
			if se := spawn_err {
				mut te := map[string]json2.Any{}
				te['session_count'] = json2.Any(n_sess)
				te['status'] = json2.Any('failed')
				te['classification'] = json2.Any(Classification.fail.code())
				te['skip_reason'] = json2.Any(se)
				tiers[tkey] = json2.Any(te)
				continue
			}
			mut te := map[string]json2.Any{}
			te['session_count'] = json2.Any(n_sess)
			te['status'] = json2.Any('ok')
			te['classification'] = json2.Any(Classification.pass.code())
			te['spawn_total_ms'] = json2.Any(spawn_ms)
			te['spawn_per_session_ms'] = json2.Any(round3(spawn_ms / f64(n_sess)))
			te['total_rss_kb'] = json2.Any(tot_rss)
			te['total_rss_mib'] = json2.Any(round3(f64(tot_rss) / 1024.0))
			te['total_pss_kb'] = json2.Any(tot_pss)
			te['total_pss_mib'] = json2.Any(round3(f64(tot_pss) / 1024.0))
			te['total_uss_kb'] = json2.Any(tot_uss)
			te['total_uss_mib'] = json2.Any(round3(f64(tot_uss) / 1024.0))
			te['rss_per_session_kb'] = json2.Any(round3(f64(tot_rss) / f64(n_sess)))
			te['uss_per_session_kb'] = json2.Any(round3(f64(tot_uss) / f64(n_sess)))
			tiers[tkey] = json2.Any(te)
		}
		witty_scale['status'] = json2.Any('ok')
		witty_scale['classification'] = json2.Any(Classification.pass.code())
		witty_scale['tiers'] = json2.Any(tiers)
	}
	out['witty_headless'] = json2.Any(witty_scale)

	// 2. tmux headless session scaling (real 1..100+ server/window baseline)
	mut tmux_scale := map[string]json2.Any{}
	if tbin := tmux_bin {
		tcfg := os.join_path(work_dir, 'tmux-scale.conf')
		os.write_file(tcfg, 'set -g status off\nset -g history-limit 2000\nset -g escape-time 0\n') or {}
		mut tiers := map[string]json2.Any{}
		for n_sess in counts {
			tkey := '${n_sess}'
			safe, rsn := check_headless_session_sweep_safety(n_sess, env_info)
			if !safe {
				mut te := map[string]json2.Any{}
				te['session_count'] = json2.Any(n_sess)
				te['status'] = json2.Any('blocked')
				te['classification'] = json2.Any(Classification.blocked.code())
				te['skip_reason'] = opt_str_any(rsn)
				tiers[tkey] = json2.Any(te)
				continue
			}
			sock := 'witty-ag-sc-${os.getpid()}-${n_sess}'
			t0 := monotonic_now_ns()
			rc_0 := run_cmd_wait_exit([tbin, '-f', tcfg, '-L', sock, 'new-session', '-d', '-s',
				'sc', '-x', '120', '-y', '40', '${shell_quote_arg(sleep_bin)} 120'])
			rc_p, spid_out := run_cmd_capture([tbin, '-L', sock, 'display-message', '-p', '#{pid}'])
			spid := if rc_p == 0 && is_all_digits(spid_out.trim_space()) {
				spid_out.trim_space().int()
			} else {
				0
			}
			mut spawn_err := if rc_0 != 0 { ?string('tmux initial session exited ${rc_0}') } else { ?string(none) }
			if spawn_err == none {
				for wi in 1 .. n_sess {
					rc_w := run_cmd_wait_exit([tbin, '-L', sock, 'new-window', '-t', 'sc',
						'${shell_quote_arg(sleep_bin)} 120'])
					if rc_w != 0 {
						spawn_err = 'tmux window ${wi}/${n_sess} failed (${rc_w})'
						break
					}
				}
			}
			spawn_ms := round3(f64(monotonic_now_ns() - t0) / 1e6)
			snap := if spid > 0 { sample_process_tree(spid, '', '/proc') } else { map[string]json2.Any{} }
			stop_tmux_server_clean(tbin, sock, spid)

			if se := spawn_err {
				mut te := map[string]json2.Any{}
				te['session_count'] = json2.Any(n_sess)
				te['status'] = json2.Any('failed')
				te['classification'] = json2.Any(Classification.fail.code())
				te['skip_reason'] = json2.Any(se)
				tiers[tkey] = json2.Any(te)
				continue
			}
			tot_rss := (snap['total_rss_kb'] or { json2.Any(0) }).i64()
			tot_pss := (snap['total_pss_kb'] or { json2.Any(0) }).i64()
			tot_uss := (snap['total_uss_kb'] or { json2.Any(0) }).i64()
			mut te := map[string]json2.Any{}
			te['session_count'] = json2.Any(n_sess)
			te['status'] = json2.Any('ok')
			te['classification'] = json2.Any(Classification.pass.code())
			te['spawn_total_ms'] = json2.Any(spawn_ms)
			te['spawn_per_session_ms'] = json2.Any(round3(spawn_ms / f64(n_sess)))
			te['total_rss_kb'] = json2.Any(tot_rss)
			te['total_rss_mib'] = json2.Any(round3(f64(tot_rss) / 1024.0))
			te['total_pss_kb'] = json2.Any(tot_pss)
			te['total_pss_mib'] = json2.Any(round3(f64(tot_pss) / 1024.0))
			te['total_uss_kb'] = json2.Any(tot_uss)
			te['total_uss_mib'] = json2.Any(round3(f64(tot_uss) / 1024.0))
			te['rss_per_session_kb'] = json2.Any(round3(f64(tot_rss) / f64(n_sess)))
			te['uss_per_session_kb'] = json2.Any(round3(f64(tot_uss) / f64(n_sess)))
			tiers[tkey] = json2.Any(te)
		}
		tmux_scale['status'] = json2.Any('ok')
		tmux_scale['classification'] = json2.Any(Classification.pass.code())
		tmux_scale['tiers'] = json2.Any(tiers)
	} else {
		tmux_scale['status'] = json2.Any('skipped')
		tmux_scale['classification'] = json2.Any(Classification.skipped.code())
		tmux_scale['skip_reason'] = json2.Any('tmux binary not found')
	}
	out['tmux'] = json2.Any(tmux_scale)
	return out
}

pub fn run_live_agent_workloads(cfg AgentWorkloadConfig, fixtures []AgentFixture, env_info map[string]json2.Any, mut witty_probe map[string]json2.Any) map[string]json2.Any {
	extra_dirs := if cfg.competitor_bin_dir != '' {
		[os.real_path(cfg.competitor_bin_dir)]
	} else {
		[]string{}
	}
	work_dir := os.join_path(os.temp_dir(), 'witty-ag-live-${os.getpid()}-${monotonic_now_ns() % 1000000}')
	os.mkdir_all(work_dir) or {}
	defer {
		os.rmdir_all(work_dir) or {}
	}

	mut scripts := map[string]string{}
	for fx in fixtures {
		if sc := write_live_payload_script(work_dir, fx) {
			scripts[fx.id] = sc
		}
	}

	bash_bin := find_executable_with_fallback('bash', extra_dirs)
	tmux_bin := find_executable_with_fallback('tmux', extra_dirs)
	xterm_bin := find_executable_with_fallback('xterm', extra_dirs)

	witty_lane := measure_live_witty_agent_lane(witty_probe, fixtures, scripts, work_dir, cfg)
	witty_probe['status'] = witty_lane['status'] or { json2.Any('unsupported') }
	witty_probe['classification'] = witty_lane['classification'] or {
		json2.Any(Classification.unsupported.code())
	}
	if sr := witty_lane['skip_reason'] {
		witty_probe['reason'] = sr
	} else if (witty_probe['classification'] or { json2.Any('') }).str() == 'PASS' {
		witty_probe['reason'] = json2.Any('live witty headless/agent suite executed')
	}

	bash_lane := measure_live_bash_lane(bash_bin, fixtures, scripts, cfg.iterations)
	tmux_lane := measure_live_tmux_lane(tmux_bin, fixtures, scripts, work_dir, cfg.iterations)
	xterm_lane := measure_live_xvnc_xterm_lane(xterm_bin, extra_dirs, cfg.x11_backend,
		fixtures, scripts, work_dir, cfg.iterations)

	counts := if cfg.session_counts.len > 0 {
		cfg.session_counts
	} else {
		[1, 5, 10, 25, 50, 100]
	}
	scaling := measure_headless_session_scaling(witty_probe, tmux_bin, counts, env_info,
		work_dir)

	mut lanes := map[string]json2.Any{}
	lanes['witty_headless_agent'] = json2.Any(witty_lane)
	lanes['direct_bash'] = json2.Any(bash_lane)
	lanes['tmux_capture'] = json2.Any(tmux_lane)
	lanes['xvnc_xterm'] = json2.Any(xterm_lane)

	mut out := map[string]json2.Any{}
	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['iterations'] = json2.Any(cfg.iterations)
	out['competitor_bin_dir'] = if cfg.competitor_bin_dir != '' {
		json2.Any(os.real_path(cfg.competitor_bin_dir))
	} else {
		json2.Any(json2.Null{})
	}
	out['lanes'] = json2.Any(lanes)
	out['session_scaling'] = json2.Any(scaling)
	return out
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
	sb.writeln('Note: Measured text tokens come from the embedded deterministic byte-level BPE tokenizer (`is_estimated: false`). Image tokens use the documented 512px tile model (`is_estimated: true`) and are never blended into measured text metrics.')
	if le_any := report['live_execution'] {
		le := le_any.as_map()
		sb.writeln('')
		sb.writeln('## Live Execution Lanes')
		sb.writeln('')
		sb.writeln('| Lane | Classification | Workloads Measured |')
		sb.writeln('| --- | --- | ---: |')
		lanes := (le['lanes'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		for lane_id in ['witty_headless_agent', 'direct_bash', 'tmux_capture', 'xvnc_xterm'] {
			lm := (lanes[lane_id] or { json2.Any(map[string]json2.Any{}) }).as_map()
			cls := (lm['classification'] or { json2.Any('NOT_RUN') }).str()
			wm := (lm['workloads_measured'] or { json2.Any(0) }).int()
			sb.writeln('| `${lane_id}` | `${cls}` | ${wm} |')
		}
	}
	return sb.str()
}
