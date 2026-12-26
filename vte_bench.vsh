#!/usr/bin/env -S v run
module main

import benchlib
import flag
import json2
import os

fn parse_tiers(raw string) []int {
	mut vals := []int{}
	for tok in raw.split(',') {
		t := tok.trim_space()
		if t != '' {
			vals << t.int()
		}
	}
	return vals
}

fn main() {
	mut fp := flag.new_flag_parser(os.args)
	fp.application('vte_bench.vsh')
	fp.version(benchlib.schema_version)
	fp.description('Deterministic VT payload generator and internal witty-bench runner (hot-only and cold-scrollback tiers)')
	fp.skip_executable()

	out_dir := fp.string('out-dir', 0, '', 'Directory to write payload files')
	seed_val := fp.int('seed', 0, int(benchlib.default_seed), 'Deterministic PRNG seed')
	scale := fp.float('scale', 0, 1.0, 'Payload size scale factor')
	witty_bench_arg := fp.string('witty-bench', 0, '', 'Optional path to witty-bench binary')
	runs := fp.int('runs', 0, 5, 'Internal witty-bench measured runs')
	warmup := fp.int('warmup', 0, 1, 'Internal witty-bench warmup runs')
	rows := fp.int('rows', 0, 40, 'Terminal rows')
	cols := fp.int('cols', 0, 120, 'Terminal cols')
	sb_tiers_raw := fp.string('scrollback-tiers', 0, '0,100000,1000000', 'Comma-separated max-scrollback tiers (0=hot-only, >0=cold compression)')
	output_path := fp.string('output', 0, '', 'Optional JSON output path')

	_ = fp.finalize() or {
		eprintln(err)
		println(fp.usage())
		exit(2)
	}

	mut use_tmp := false
	mut payload_dir := out_dir
	if payload_dir == '' {
		use_tmp = true
		payload_dir = os.join_path(os.temp_dir(), 'witty-vt-payloads-${os.getpid()}-${benchlib.monotonic_now_ns()}')
	}
	defer {
		if use_tmp {
			os.rmdir_all(payload_dir) or {}
		}
	}

	payloads := benchlib.materialize_payloads(payload_dir, u32(seed_val), scale, rows, cols,
		[]string{}) or {
		eprintln('error generating payloads: ${err}')
		exit(1)
	}

	mut wb_path := witty_bench_arg
	if wb_path == '' {
		wb_path = os.find_abs_path_of_executable('witty-bench') or { '' }
	}
	tiers := parse_tiers(sb_tiers_raw)
	internal := benchlib.run_witty_internal_bench(wb_path, payloads, runs, warmup, rows, cols,
		tiers)

	mut payloads_any := map[string]json2.Any{}
	for k, v in payloads {
		payloads_any[k] = json2.Any(v)
	}
	mut doc := map[string]json2.Any{}
	doc['schema_version'] = json2.Any(benchlib.schema_version)
	doc['seed'] = json2.Any(seed_val)
	doc['scale'] = json2.Any(scale)
	doc['scrollback_tiers'] = json2.Any(tiers.map(json2.Any(it)))
	doc['payloads'] = json2.Any(payloads_any)
	doc['witty_internal_bench'] = json2.Any(internal)

	text := json2.encode(doc, prettify: true, indent_string: '  ')
	println(text)
	if output_path != '' {
		os.mkdir_all(os.dir(output_path)) or {}
		os.write_file(output_path, text + '\n') or {
			eprintln('error writing ${output_path}: ${err}')
			exit(1)
		}
	}
}
