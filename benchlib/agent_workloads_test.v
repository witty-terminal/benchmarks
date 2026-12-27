module benchlib

import json2
import os

fn repo_root_dir() string {
	return os.dir(os.dir(@FILE))
}

fn test_agent_workloads_tokenizers_and_estimation_separation() {
	sample := "error: don't assign `u32` (1000000) to `u8` at line 142 test \x1b[31mFAIL\x1b[0m\r\n"
	toks_arr := bpe_encode_tokens(sample)
	assert toks_arr.join('') == sample
	assert toks_arr.len < sample.len
	assert 'error' in toks_arr
	assert 'test' in toks_arr || ' test' in toks_arr
	assert 'line' in toks_arr || ' line' in toks_arr
	assert pretokenize_bpe_chunks('1000000') == ['100', '000', '0']
	assert '100' in toks_arr
	assert '000' in toks_arr

	toks := count_measured_text_tokens(sample)
	assert toks == toks_arr.len
	assert count_measured_text_tokens('') == 0
	assert count_bpe_tokens('') == 0

	// Arbitrary unseen ASCII + multi-byte UTF-8 preserves exact bytes lossless via byte fallback
	utf8_sample := 'zzzzqqq 🚀 日本語'
	assert bpe_encode_tokens(utf8_sample).join('') == utf8_sample

	img_toks, tiles := estimate_vision_tile_tokens(960, 640)
	assert tiles == 4
	assert img_toks == 85 + 170 * 4
}

fn test_agent_workloads_fixtures_and_full_eval() {
	fixtures_dir := os.join_path(repo_root_dir(), 'agent-workloads', 'fixtures')
	fixtures := load_agent_fixtures(fixtures_dir) or {
		assert false, err.msg()
		return
	}
	assert fixtures.len == 8

	// Absent witty binary -> NOT_RUN
	absent_probe := probe_witty_agent_capabilities('/nonexistent/witty-binary')
	assert (absent_probe['classification'] or { json2.Any('') }).str() == 'NOT_RUN'

	// Mock witty binary without --headless/--agent/session -> UNSUPPORTED
	tmp := os.join_path(os.temp_dir(), 'mock_witty_agent_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		os.rmdir_all(tmp) or {}
	}
	mock_witty := os.join_path(tmp, 'witty')
	os.write_file(mock_witty, '#!/bin/sh\necho "witty 0.1.0 usage: witty [config]"\n') or {
		assert false
	}
	os.chmod(mock_witty, 0o755) or { assert false }
	unsupported_probe := probe_witty_agent_capabilities(mock_witty)
	assert (unsupported_probe['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'

	rep := evaluate_agent_workloads(AgentWorkloadConfig{
		fixtures_dir: fixtures_dir
		witty_bin:    mock_witty
	}) or {
		assert false, err.msg()
		return
	}
	assert (rep['schema_version'] or { json2.Any('') }).str() == '4.0.0'
	assert (rep['architecture_category'] or { json2.Any('') }).str() == 'ai_agent_workload'

	wls := (rep['workloads'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert wls.len == 8

	// Verify spinner noise collapse & dual BPE vs lexical reporting with is_estimated=false
	spinner := (wls['progress_spinner'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	eff := (spinner['efficiency_ratios'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (eff['raw_pty_vs_event_token_ratio'] or { json2.Any(0.0) }).f64() > 1.0
	sp_modes := (spinner['modes'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	sp_raw := (sp_modes['C_raw_pty'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	sp_snap := (sp_modes['E_full_plain_text_snapshot'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (sp_raw['is_estimated'] or { json2.Any(true) }).bool() == false
	assert (sp_snap['is_estimated'] or { json2.Any(true) }).bool() == false
	raw_bpe := (sp_raw['measured_bpe_tokens'] or { json2.Any(0) }).int()
	raw_lex := (sp_raw['measured_lexical_tokens'] or { json2.Any(0) }).int()
	raw_txt := (sp_raw['measured_text_tokens'] or { json2.Any(-1) }).int()
	assert raw_bpe == raw_txt
	assert raw_lex > 0
	assert raw_bpe != raw_lex

	// Interactive CLI wizard marks D_direct_shell as UNSUPPORTED
	wiz := (wls['synthetic_cli_wizard'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	wiz_modes := (wiz['modes'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	wiz_d := (wiz_modes['D_direct_shell'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (wiz_d['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'

	// Screenshot modes explicitly marked is_estimated: true
	wiz_a := (wiz_modes['A_screenshot'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (wiz_a['is_estimated'] or { json2.Any(false) }).bool() == true

	tm := (rep['token_methodology'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	assert (tm['text_tokenizer'] or { json2.Any('') }).str().contains('byte_bpe')
	assert (tm['bpe_rank_merges'] or { json2.Any(0) }).int() > 50

	md := render_agent_workloads_markdown(rep)
	assert md.contains('Observation Mode Totals')
	assert md.contains('UNSUPPORTED')
	assert !md.contains('\u2014')
	assert !md.contains('\u2013')
}
