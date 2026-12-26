#!/usr/bin/env -S v run
module main

import benchlib
import flag
import json2
import os

fn main() {
	mut raw_args := os.args.clone()
	mut extra_args := []string{}
	sep_idx := raw_args.index('--')
	if sep_idx >= 0 {
		extra_args = raw_args[sep_idx + 1..].clone()
		raw_args = raw_args[..sep_idx].clone()
	}

	mut fp := flag.new_flag_parser(raw_args)
	fp.application('bench.vsh')
	fp.version(benchlib.schema_version)
	fp.description('Core single-binary startup and process-tree memory benchmark (Schema 4.0.0)')
	fp.skip_executable()

	runs := fp.int('runs', 0, 10, 'Warm measured startup runs')
	cold_runs := fp.int('cold-runs', 0, 1, 'Cold startup runs before warmup')
	warmup := fp.int('warmup', 0, 1, 'Unmeasured warmup runs after cold runs')
	rss_runs := fp.int('rss-runs', 0, 3, 'Memory/process-tree measurement runs')
	settle_ms := fp.int('settle-ms', 0, 150, 'Settle window before sampling (ms)')
	terminate_after_ms := fp.int('terminate-after-ms', 0, 0, 'Terminate process after N ms')
	skip_startup := fp.bool('skip-startup', 0, false, 'Skip startup timing')
	skip_direct_rss := fp.bool('skip-direct-rss', 0, false, 'Skip direct child RSS probe')
	label := fp.string('label', 0, '', 'Target label in JSON/Markdown')
	installers := fp.string_multi('installer', 0, 'Optional bundle/tarball path')
	build_flags := fp.string_multi('build-flag', 0, 'Build flag metadata')
	output_path := fp.string('output', 0, '', 'Write JSON report to path')
	md_out := fp.string('md-out', 0, '', 'Write Markdown summary to path')

	additional := fp.finalize() or {
		eprintln(err)
		println(fp.usage())
		exit(2)
	}
	if additional.len < 1 {
		eprintln('error: binary positional argument required')
		println(fp.usage())
		exit(2)
	}
	binary := os.real_path(additional[0])
	if !os.is_file(binary) || !os.is_executable(binary) {
		eprintln('error: binary not executable: ${binary}')
		exit(2)
	}
	for inst in installers {
		if !os.exists(inst) {
			eprintln('error: installer/bundle path not found: ${inst}')
			exit(2)
		}
	}

	result := benchlib.run_single_benchmark(
		binary:             binary
		extra_args:         extra_args
		runs:               runs
		cold_runs:          cold_runs
		warmup:             warmup
		rss_runs:           rss_runs
		settle_ms:          settle_ms
		terminate_after_ms: terminate_after_ms
		skip_startup:       skip_startup
		skip_direct_rss:    skip_direct_rss
		label:              label
		installers:         installers
		build_flags:        build_flags
	) or {
		eprintln('error: ${err}')
		exit(1)
	}

	text := json2.encode(result, prettify: true, indent_string: '  ')
	println(text)
	if output_path != '' {
		os.mkdir_all(os.dir(output_path)) or {}
		os.write_file(output_path, text + '\n') or {
			eprintln('error writing ${output_path}: ${err}')
			exit(1)
		}
	}
	if md_out != '' {
		os.mkdir_all(os.dir(md_out)) or {}
		os.write_file(md_out, benchlib.render_single_markdown(result)) or {
			eprintln('error writing ${md_out}: ${err}')
			exit(1)
		}
	}
}
