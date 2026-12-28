#!/usr/bin/env -S v run
module main

import benchlib
import flag
import json2
import os

fn load_json_map(path string) !map[string]json2.Any {
	txt := os.read_file(path)!
	raw := json2.decode[json2.Any](txt)!
	return raw.as_map()
}

fn main() {
	repo_dir := os.real_path(os.dir(@FILE))
	default_latest := os.join_path(repo_dir, 'results', 'latest.json')
	default_md := os.join_path(repo_dir, 'BENCHMARKS.md')

	mut fp := flag.new_flag_parser(os.args)
	fp.application('generate_report.vsh')
	fp.version(benchlib.schema_version)
	fp.description('Merge per-OS benchmark JSON artifacts into Schema 4.0.0 and render BENCHMARKS.md')
	fp.skip_executable()

	linux_path := fp.string('linux', 0, '', 'Linux terminal_bench JSON path')
	linux_wayland_path := fp.string('linux-wayland', 0, '', 'Optional Linux Wayland terminal_bench JSON path')
	macos_path := fp.string('macos', 0, '', 'macOS terminal_bench JSON path')
	windows_path := fp.string('windows', 0, '', 'Windows terminal_bench JSON path')
	baseline_path := fp.string('baseline', 0, '', 'Optional baseline JSON path')
	allow_throttled := fp.bool('allow-throttled', 0, false, 'Allow throttled baseline comparison')
	input_path := fp.string('input', 0, '', 'Existing consolidated JSON path')
	output_path := fp.string('output', 0, default_latest, 'Consolidated JSON output path')
	md_out := fp.string('md-out', 0, default_md, 'Markdown output path')
	csv_out := fp.string('csv-out', 0, '', 'Optional CSV output path')
	check_mode := fp.bool('check', 0, false, 'Verify BENCHMARKS.md matches results/latest.json')

	_ = fp.finalize() or {
		eprintln(err)
		println(fp.usage())
		exit(2)
	}

	if check_mode {
		expected_md := if os.is_file(default_latest) {
			rep := load_json_map(default_latest) or {
				eprintln('error loading ${default_latest}: ${err}')
				exit(1)
			}
			benchlib.render_benchmarks_markdown(rep) or {
				eprintln('error validating/rendering ${default_latest}: ${err}')
				exit(1)
			}
		} else {
			benchlib.render_empty_benchmarks_markdown()
		}
		if !os.is_file(default_md) {
			eprintln('error: ${default_md} is missing')
			exit(1)
		}
		actual_md := os.read_file(default_md) or {
			eprintln('error reading ${default_md}: ${err}')
			exit(1)
		}
		if actual_md != expected_md {
			eprintln('error: ${default_md} is out of sync; run generate_report.vsh')
			exit(1)
		}
		exit(0)
	}

	mut report := map[string]json2.Any{}
	if linux_path != '' || linux_wayland_path != '' || macos_path != '' || windows_path != '' {
		lr := if linux_path != '' && os.is_file(linux_path) {
			?map[string]json2.Any(load_json_map(linux_path) or {
				eprintln('error loading ${linux_path}: ${err}')
				exit(1)
			})
		} else {
			none
		}
		lwr := if linux_wayland_path != '' && os.is_file(linux_wayland_path) {
			?map[string]json2.Any(load_json_map(linux_wayland_path) or {
				eprintln('error loading ${linux_wayland_path}: ${err}')
				exit(1)
			})
		} else {
			none
		}
		mr := if macos_path != '' && os.is_file(macos_path) {
			?map[string]json2.Any(load_json_map(macos_path) or {
				eprintln('error loading ${macos_path}: ${err}')
				exit(1)
			})
		} else {
			none
		}
		wr := if windows_path != '' && os.is_file(windows_path) {
			?map[string]json2.Any(load_json_map(windows_path) or {
				eprintln('error loading ${windows_path}: ${err}')
				exit(1)
			})
		} else {
			none
		}
		br := if baseline_path != '' && os.is_file(baseline_path) {
			?map[string]json2.Any(load_json_map(baseline_path) or {
				eprintln('error loading ${baseline_path}: ${err}')
				exit(1)
			})
		} else {
			none
		}
		report = benchlib.merge_platform_reports_with_wayland(lr, lwr, mr, wr, br, allow_throttled) or {
			eprintln('error merging reports: ${err}')
			exit(1)
		}
	} else if input_path != '' && os.is_file(input_path) {
		report = load_json_map(input_path) or {
			eprintln('error loading ${input_path}: ${err}')
			exit(1)
		}
		benchlib.validate_report(report) or {
			eprintln('error validating ${input_path}: ${err}')
			exit(1)
		}
	} else if os.is_file(default_latest) {
		report = load_json_map(default_latest) or {
			eprintln('error loading ${default_latest}: ${err}')
			exit(1)
		}
		benchlib.validate_report(report) or {
			eprintln('error validating ${default_latest}: ${err}')
			exit(1)
		}
	} else {
		os.mkdir_all(os.dir(md_out)) or {}
		os.write_file(md_out, benchlib.render_empty_benchmarks_markdown()) or {
			eprintln('error writing ${md_out}: ${err}')
			exit(1)
		}
		exit(0)
	}

	text := json2.encode(report, prettify: true, indent_string: '  ') + '\n'
	os.mkdir_all(os.dir(output_path)) or {}
	os.write_file(output_path, text) or {
		eprintln('error writing ${output_path}: ${err}')
		exit(1)
	}
	md := benchlib.render_benchmarks_markdown(report) or {
		eprintln('error rendering markdown: ${err}')
		exit(1)
	}
	os.mkdir_all(os.dir(md_out)) or {}
	os.write_file(md_out, md) or {
		eprintln('error writing ${md_out}: ${err}')
		exit(1)
	}
	if csv_out != '' {
		benchlib.write_csv_summary(report, csv_out) or {
			eprintln('error writing CSV ${csv_out}: ${err}')
			exit(1)
		}
	}
}
