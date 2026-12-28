#!/usr/bin/env -S v run

import flag
import json2
import os
import benchlib

fn parse_session_counts(raw string) ![]int {
	mut vals := []int{}
	for tok in raw.split(',') {
		t := tok.trim_space()
		if t != '' {
			v := t.int()
			if v <= 0 {
				return error('session counts must be positive integers')
			}
			vals << v
		}
	}
	if vals.len == 0 {
		return error('session counts must not be empty')
	}
	return vals
}

fn main() {
	mut fp := flag.new_flag_parser(os.args)
	fp.application('agent_workloads.vsh')
	fp.version('4.0.0')
	fp.description('Evaluate deterministic AI-agent observation workloads (Schema 4.0.0, modes A through I).')
	fp.skip_executable()

	root_dir := os.dir(os.real_path(os.args[0]))
	default_fixtures := os.join_path(root_dir, 'agent-workloads', 'fixtures')

	fixtures_dir := fp.string('fixtures-dir', 0, default_fixtures, 'Directory containing workload fixture JSON files')
	witty_bin := fp.string('witty-bin', 0, '', 'Optional witty binary to probe or run with --live')
	competitor_bin_dir := fp.string('competitor-bin-dir', 0, '', 'Optional directory for bash/tmux/xterm/Xvnc fallback lookup')
	live := fp.bool('live', 0, false, 'Execute live agent workloads across witty/bash/tmux/Xvnc+xterm + session scaling')
	iterations := fp.int('iterations', 0, 3, 'Live workload iterations per benchmark when --live is enabled')
	session_counts_raw := fp.string('session-counts', 0, '1,5,10,25,50,100', 'Comma-separated headless session counts for high-density scaling')
	x11_backend := fp.string('x11-backend', 0, 'auto', 'Isolated X11 server backend for live xterm baseline (none|auto|xvnc|xvfb)')
	viewport_w := fp.int('viewport-width', 0, 960, 'Logical screenshot width in px for estimated vision tile cost')
	viewport_h := fp.int('viewport-height', 0, 640, 'Logical screenshot height in px for estimated vision tile cost')
	out_path := fp.string('output', `o`, '', 'Write Schema 4.0.0 JSON output to path')
	md_path := fp.string('markdown', 0, '', 'Optional Markdown summary output path')

	_ := fp.finalize() or {
		eprintln(err.msg())
		println(fp.usage())
		exit(2)
	}

	if competitor_bin_dir != '' && !os.is_dir(competitor_bin_dir) {
		eprintln('error: --competitor-bin-dir is not a directory: ${competitor_bin_dir}')
		exit(2)
	}
	sess_counts := parse_session_counts(session_counts_raw) or {
		eprintln('error: ${err}')
		exit(2)
	}

	report := benchlib.evaluate_agent_workloads(benchlib.AgentWorkloadConfig{
		fixtures_dir:       fixtures_dir
		witty_bin:          if witty_bin.len > 0 { witty_bin } else { none }
		competitor_bin_dir: competitor_bin_dir
		live:               live
		iterations:         iterations
		session_counts:     sess_counts
		x11_backend:        x11_backend
		viewport_width:     viewport_w
		viewport_height:    viewport_h
		output_path:        if out_path.len > 0 { out_path } else { none }
		md_output_path:     if md_path.len > 0 { md_path } else { none }
	}) or {
		eprintln('agent_workloads evaluation failed: ${err}')
		exit(1)
	}

	encoded := json2.encode(json2.Any(report), prettify: true, indent_string: '  ')
	if out_path.len > 0 {
		parent := os.dir(out_path)
		if parent.len > 0 && !os.is_dir(parent) {
			os.mkdir_all(parent) or {
				eprintln('failed creating parent directory ${parent}: ${err}')
				exit(1)
			}
		}
		os.write_file(out_path, encoded + '\n') or {
			eprintln('failed writing ${out_path}: ${err}')
			exit(1)
		}
		println('Wrote Schema ${benchlib.schema_version} agent-workloads report to ${out_path}')
	} else {
		println(encoded)
	}

	if md_path.len > 0 {
		md := benchlib.render_agent_workloads_markdown(report)
		os.write_file(md_path, md) or {
			eprintln('failed writing markdown ${md_path}: ${err}')
			exit(1)
		}
	}
}
