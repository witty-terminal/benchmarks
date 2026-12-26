#!/usr/bin/env -S v run

import flag
import json2
import os
import benchlib

fn main() {
	mut fp := flag.new_flag_parser(os.args)
	fp.application('agent_workloads.vsh')
	fp.version('4.0.0')
	fp.description('Evaluate deterministic AI-agent observation workloads (Schema 4.0.0, modes A through I).')
	fp.skip_executable()

	root_dir := os.dir(os.real_path(os.args[0]))
	default_fixtures := os.join_path(root_dir, 'agent-workloads', 'fixtures')

	fixtures_dir := fp.string('fixtures-dir', 0, default_fixtures, 'Directory containing workload fixture JSON files')
	witty_bin := fp.string('witty-bin', 0, '', 'Optional witty binary to probe for --headless/--agent/session')
	viewport_w := fp.int('viewport-width', 0, 960, 'Logical screenshot width in px for estimated vision tile cost')
	viewport_h := fp.int('viewport-height', 0, 640, 'Logical screenshot height in px for estimated vision tile cost')
	out_path := fp.string('output', `o`, '', 'Write Schema 4.0.0 JSON output to path')
	md_path := fp.string('markdown', 0, '', 'Optional Markdown summary output path')

	_ := fp.finalize() or {
		eprintln(err.msg())
		println(fp.usage())
		exit(2)
	}

	report := benchlib.evaluate_agent_workloads(benchlib.AgentWorkloadConfig{
		fixtures_dir: fixtures_dir
		witty_bin: if witty_bin.len > 0 { witty_bin } else { none }
		viewport_width: viewport_w
		viewport_height: viewport_h
		output_path: if out_path.len > 0 { out_path } else { none }
		md_output_path: if md_path.len > 0 { md_path } else { none }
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
