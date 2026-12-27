module benchlib

import crypto.sha256
import json2
import math
import os
import strings
import time

pub struct PayloadSpec {
pub:
	name          string
	default_bytes int
	description   string
}

pub const payload_specs = [
	PayloadSpec{
		name:          'dense_ascii'
		default_bytes: 20 * 1024 * 1024
		description:   '20 MiB printable ASCII lines (120-column scroll-heavy workload)'
	},
	PayloadSpec{
		name:          'sgr_color_flood'
		default_bytes: 10 * 1024 * 1024
		description:   '10 MiB 24-bit RGB and 256-color SGR escape-heavy stream'
	},
	PayloadSpec{
		name:          'unicode_grapheme'
		default_bytes: 5 * 1024 * 1024
		description:   '5 MiB CJK wide glyphs, combining diacritics, and ZWJ emoji clusters'
	},
	PayloadSpec{
		name:          'alt_screen_tui'
		default_bytes: 5 * 1024 * 1024
		description:   '5 MiB alternate-screen cursor-jump and partial-line redraw loop'
	},
]

const ascii_alphabet = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ!@#$%^&*()-_=+[]{};:,.<>/?|~'

const unicode_tokens = [
	'漢',
	'字',
	'日',
	'本',
	'語',
	'端',
	'末',
	'cafe\u0301',
	'na\u00efve',
	'a\u0308\u0323',
	'\U0001f469\u200d\U0001f4bb',
	'\U0001f680',
	'\u2764\ufe0f',
	'┌─┬─┐',
	'│█▓▒│',
	'└─┴─┘',
	'ascii',
	'test',
]

fn fill_to_size(chunks [][]u8, target_bytes int, suffix []u8) []u8 {
	if target_bytes <= 0 {
		return []u8{}
	}
	body_budget := math.max(0, target_bytes - suffix.len)
	mut out := []u8{cap: target_bytes}
	mut written := 0
	mut idx := 0
	total_chunks := chunks.len
	for written < body_budget {
		chunk := chunks[idx % total_chunks]
		idx++
		remaining := body_budget - written
		if chunk.len <= remaining {
			out << chunk
			written += chunk.len
		} else {
			mut nl := -1
			for p := remaining - 1; p >= 0; p-- {
				if chunk[p] == `\n` {
					nl = p
					break
				}
			}
			if nl > 0 {
				out << chunk[..nl + 1]
				written += nl + 1
			} else {
				for _ in 0 .. remaining {
					out << u8(` `)
				}
				written += remaining
			}
		}
	}
	if suffix.len > 0 {
		take := math.min(suffix.len, target_bytes - out.len)
		out << suffix[..take]
	}
	for out.len < target_bytes {
		out << u8(` `)
	}
	if out.len > target_bytes {
		return out[..target_bytes].clone()
	}
	return out
}

pub fn generate_dense_ascii(target_bytes int, seed u32, cols int) []u8 {
	mut rng := make_pcg32(seed ^ u32(0x1111))
	line_width := math.max(20, cols - 2)
	mut chunks := [][]u8{cap: 512}
	alpha_len := u32(ascii_alphabet.len)
	for line_no in 0 .. 512 {
		prefix := '${line_no:06d} '
		mut sb := strings.new_builder(line_width + 4)
		sb.write_string(prefix)
		body_len := math.max(1, line_width - prefix.len)
		for _ in 0 .. body_len {
			idx := rng_bounded(mut rng, alpha_len)
			sb.write_u8(ascii_alphabet[idx])
		}
		sb.write_string('\r\n')
		chunks << sb.str().bytes()
	}
	return fill_to_size(chunks, target_bytes, []u8{})
}

pub fn generate_sgr_color_flood(target_bytes int, seed u32) []u8 {
	mut rng := make_pcg32(seed ^ u32(0x2222))
	mut chunks := [][]u8{cap: 512}
	for idx in 0 .. 512 {
		mut sb := strings.new_builder(512)
		for cell in 0 .. 16 {
			r := rng_bounded(mut rng, 256)
			g := rng_bounded(mut rng, 256)
			b := rng_bounded(mut rng, 256)
			bg := 16 + rng_bounded(mut rng, 216)
			ch := ascii_alphabet[(idx + cell) % ascii_alphabet.len].ascii_str()
			sb.write_string('\x1b[38;2;${r};${g};${b};48;5;${bg}m${ch}${ch}${ch}${ch}')
		}
		sb.write_string('\x1b[0m\r\n')
		chunks << sb.str().bytes()
	}
	return fill_to_size(chunks, target_bytes, '\x1b[0m\r\n'.bytes())
}

pub fn generate_unicode_grapheme(target_bytes int, seed u32) []u8 {
	mut rng := make_pcg32(seed ^ u32(0x3333))
	mut chunks := [][]u8{cap: 512}
	tok_len := u32(unicode_tokens.len)
	for _ in 0 .. 512 {
		mut sb := strings.new_builder(128)
		for j in 0 .. 14 {
			if j > 0 {
				sb.write_u8(` `)
			}
			idx := rng_bounded(mut rng, tok_len)
			sb.write_string(unicode_tokens[idx])
		}
		sb.write_string('\r\n')
		chunks << sb.str().bytes()
	}
	return fill_to_size(chunks, target_bytes, '\r\n'.bytes())
}

pub fn generate_alt_screen_tui(target_bytes int, seed u32, rows int, cols int) []u8 {
	mut rng := make_pcg32(seed ^ u32(0x4444))
	mut chunks := [][]u8{cap: 513}
	chunks << '\x1b[?1049h\x1b[2J\x1b[H'.bytes()
	max_row := u32(math.max(1, rows))
	max_col := u32(math.max(1, cols / 2))
	alpha_len := u32(ascii_alphabet.len)
	for frame in 0 .. 512 {
		row := 1 + rng_bounded(mut rng, max_row)
		col := 1 + rng_bounded(mut rng, max_col)
		color := 31 + (frame % 7)
		mut txt := strings.new_builder(24)
		for _ in 0 .. 24 {
			txt.write_u8(ascii_alphabet[rng_bounded(mut rng, alpha_len)])
		}
		chunks << '\x1b[${row};${col}H\x1b[1;${color}m[${frame:04d}] ${txt.str()}\x1b[K\x1b[0m'.bytes()
	}
	return fill_to_size(chunks, target_bytes, '\x1b[0m\x1b[?1049l'.bytes())
}

fn build_scrollback_templates(seed u32) []string {
	mut rng := make_pcg32(seed ^ u32(0x5555))
	alpha_len := u32(ascii_alphabet.len)
	mut templates := []string{cap: 256}
	for _ in 0 .. 256 {
		mut sb := strings.new_builder(64)
		for _ in 0 .. 64 {
			sb.write_u8(ascii_alphabet[rng_bounded(mut rng, alpha_len)])
		}
		templates << sb.str()
	}
	return templates
}

pub fn generate_scrollback_lines(lines int, seed u32) []u8 {
	templates := build_scrollback_templates(seed)
	mut sb := strings.new_builder(math.max(64, lines * 88))
	for i in 0 .. lines {
		color := 31 + (i % 6)
		sb.write_string('\x1b[${color}m${i:06d}\x1b[0m ${templates[i % templates.len]}\r\n')
	}
	return sb.str().bytes()
}

pub fn write_scrollback_lines(out_path string, lines int, seed u32, chunk_lines int) !map[string]json2.Any {
	os.mkdir_all(os.dir(out_path))!
	templates := build_scrollback_templates(seed)
	mut fh := os.create(out_path)!
	defer {
		fh.close()
	}
	mut hasher := sha256.new()
	mut total_bytes := i64(0)
	step := math.max(1, chunk_lines)
	mut start := 0
	for start < lines {
		end := math.min(lines, start + step)
		mut sb := strings.new_builder((end - start) * 90)
		for i in start .. end {
			color := 31 + (i % 6)
			sb.write_string('\x1b[${color}m${i:06d}\x1b[0m ${templates[i % templates.len]}\r\n')
		}
		chunk := sb.str().bytes()
		fh.write(chunk)!
		hasher.write(chunk) or {}
		total_bytes += i64(chunk.len)
		start = end
	}
	digest := hasher.sum([]u8{}).hex()
	mut out := map[string]json2.Any{}
	out['lines'] = json2.Any(lines)
	out['bytes'] = json2.Any(total_bytes)
	out['mib'] = json2.Any(round3(f64(total_bytes) / f64(1024 * 1024)))
	out['sha256'] = json2.Any(digest)
	out['seed'] = json2.Any(i64(seed))
	return out
}

pub fn generate_payload(name string, seed u32, scale f64, rows int, cols int) ![]u8 {
	if scale <= 0.0 {
		return error('scale must be positive')
	}
	for spec in payload_specs {
		if spec.name == name {
			target := math.max(1024, int(f64(spec.default_bytes) * scale))
			return match name {
				'dense_ascii' { generate_dense_ascii(target, seed, cols) }
				'sgr_color_flood' { generate_sgr_color_flood(target, seed) }
				'unicode_grapheme' { generate_unicode_grapheme(target, seed) }
				'alt_screen_tui' { generate_alt_screen_tui(target, seed, rows, cols) }
				else { error('unhandled payload ${name}') }
			}
		}
	}
	return error('unknown payload: ${name}')
}

pub fn materialize_payloads(out_dir string, seed u32, scale f64, rows int, cols int, names []string) !map[string]map[string]json2.Any {
	os.mkdir_all(out_dir)!
	mut selected := names.clone()
	if selected.len == 0 {
		for spec in payload_specs {
			selected << spec.name
		}
	}
	mut records := map[string]map[string]json2.Any{}
	for name in selected {
		data := generate_payload(name, seed, scale, rows, cols)!
		fpath := os.real_path(os.join_path(out_dir, '${name}.bin'))
		os.write_file_array(fpath, data)!
		mut desc := ''
		for spec in payload_specs {
			if spec.name == name {
				desc = spec.description
			}
		}
		mut rec := map[string]json2.Any{}
		rec['name'] = json2.Any(name)
		rec['path'] = json2.Any(fpath)
		rec['bytes'] = json2.Any(i64(data.len))
		rec['mib'] = json2.Any(round3(f64(data.len) / f64(1024 * 1024)))
		rec['sha256'] = json2.Any(sha256.hexhash(data.bytestr()))
		rec['seed'] = json2.Any(i64(seed))
		rec['scale'] = json2.Any(scale)
		rec['description'] = json2.Any(desc)
		records[name] = rec
	}
	return records
}

struct InternalBenchCase {
	label          string
	args           []string
	bytes          ?i64
	scrollback_val ?int
}

pub fn probe_witty_bench_max_scrollback(witty_bench_bin string) bool {
	mut p := os.new_process(witty_bench_bin)
	p.set_args(['+terminal-stream', '--help'])
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	err_txt := p.stderr_slurp()
	p.wait()
	p.close()
	combined := (out + '\n' + err_txt).to_lower()
	return combined.contains('max-scrollback') || combined.contains('max_scrollback')
}

pub fn run_witty_internal_bench(witty_bench_bin string, payloads map[string]map[string]json2.Any, runs int, warmup int, rows int, cols int, scrollback_tiers []int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if witty_bench_bin == '' || !os.is_file(witty_bench_bin) {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('witty-bench binary not found')
		out['binary'] = if witty_bench_bin != '' { json2.Any(witty_bench_bin) } else { json2.Any(json2.Null{}) }
		out['benchmarks'] = json2.Any(map[string]json2.Any{})
		return out
	}

	resolved_wb := os.real_path(witty_bench_bin)
	supports_max_sb := probe_witty_bench_max_scrollback(resolved_wb)

	mut cases := []InternalBenchCase{}
	if ascii_meta := payloads['dense_ascii'] {
		apath := (ascii_meta['path'] or { json2.Any('') }).str()
		abytes := (ascii_meta['bytes'] or { json2.Any(0) }).i64()
		cases << InternalBenchCase{
			label: 'terminal-stream:dense_ascii'
			args:  ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--data=${apath}']
			bytes: abytes
		}
		for tier in scrollback_tiers {
			cases << InternalBenchCase{
				label:          'terminal-stream:dense_ascii:max_scrollback=${tier}'
				args:           ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--max-scrollback=${tier}', '--data=${apath}']
				bytes:          abytes
				scrollback_val: tier
			}
		}
		cases << InternalBenchCase{
			label: 'terminal-parser:dense_ascii'
			args:  ['+terminal-parser', '--data=${apath}']
			bytes: abytes
		}
	}
	if sgr_meta := payloads['sgr_color_flood'] {
		spath := (sgr_meta['path'] or { json2.Any('') }).str()
		sbytes := (sgr_meta['bytes'] or { json2.Any(0) }).i64()
		cases << InternalBenchCase{
			label: 'terminal-stream:sgr_color_flood'
			args:  ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--data=${spath}']
			bytes: sbytes
		}
		for tier in scrollback_tiers {
			cases << InternalBenchCase{
				label:          'terminal-stream:sgr_color_flood:max_scrollback=${tier}'
				args:           ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--max-scrollback=${tier}', '--data=${spath}']
				bytes:          sbytes
				scrollback_val: tier
			}
		}
	}
	if uni_meta := payloads['unicode_grapheme'] {
		upath := (uni_meta['path'] or { json2.Any('') }).str()
		ubytes := (uni_meta['bytes'] or { json2.Any(0) }).i64()
		cases << InternalBenchCase{
			label: 'terminal-stream:unicode_grapheme'
			args:  ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--data=${upath}']
			bytes: ubytes
		}
		for tier in scrollback_tiers {
			cases << InternalBenchCase{
				label:          'terminal-stream:unicode_grapheme:max_scrollback=${tier}'
				args:           ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--max-scrollback=${tier}', '--data=${upath}']
				bytes:          ubytes
				scrollback_val: tier
			}
		}
		cases << InternalBenchCase{
			label: 'codepoint-width:simd'
			args:  ['+codepoint-width', '--mode=simd', '--data=${upath}']
			bytes: ubytes
		}
	}
	if tui_meta := payloads['alt_screen_tui'] {
		tpath := (tui_meta['path'] or { json2.Any('') }).str()
		tbytes := (tui_meta['bytes'] or { json2.Any(0) }).i64()
		cases << InternalBenchCase{
			label: 'terminal-stream:alt_screen_tui'
			args:  ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--data=${tpath}']
			bytes: tbytes
		}
		for tier in scrollback_tiers {
			cases << InternalBenchCase{
				label:          'terminal-stream:alt_screen_tui:max_scrollback=${tier}'
				args:           ['+terminal-stream', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--max-scrollback=${tier}', '--data=${tpath}']
				bytes:          tbytes
				scrollback_val: tier
			}
		}
		cases << InternalBenchCase{
			label: 'screen-clone:clone'
			args:  ['+screen-clone', '--mode=clone', '--terminal-rows=${rows}', '--terminal-cols=${cols}', '--data=${tpath}']
			bytes: none
		}
	}

	mut results := map[string]json2.Any{}
	mut any_failed := false
	for c in cases {
		if sb_tier := c.scrollback_val {
			if !supports_max_sb {
				mut entry := map[string]json2.Any{}
				entry['status'] = json2.Any('unsupported')
				entry['classification'] = json2.Any(Classification.unsupported.code())
				entry['scrollback_tier'] = json2.Any(sb_tier)
				entry['scrollback_mode'] = json2.Any(if sb_tier == 0 { 'hot_only' } else { 'cold_scrollback' })
				entry['skip_reason'] = json2.Any('witty-bench +terminal-stream does not expose --max-scrollback')
				results[c.label] = json2.Any(entry)
				continue
			}
		}
		for _ in 0 .. math.max(0, warmup) {
			_, _ = spawn_wait_once(resolved_wb, c.args)
		}
		mut samples_sec := []f64{}
		mut exit_codes := []json2.Any{}
		mut err_msg := ?string(none)
		for _ in 0 .. math.max(1, runs) {
			sw := time.new_stopwatch()
			mut p := os.new_process(resolved_wb)
			p.set_args(c.args)
			p.set_redirect_stdio()
			p.run()
			err_txt := p.stderr_slurp()
			p.wait()
			elapsed := sw.elapsed().seconds()
			code := p.code
			p.close()
			exit_codes << json2.Any(code)
			if code != 0 {
				trimmed := err_txt.trim_space()
				err_msg = if trimmed.len > 240 { trimmed[..240] } else { trimmed }
				break
			}
			samples_sec << elapsed
		}
		if err_msg != none || samples_sec.len == 0 {
			any_failed = true
			mut entry := map[string]json2.Any{}
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['error'] = json2.Any(err_msg or { 'non-zero exit codes' })
			entry['exit_codes'] = json2.Any(exit_codes)
			results[c.label] = json2.Any(entry)
			continue
		}
		summary := summarize_latencies(samples_sec)
		mut entry := summary.to_map()
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		mut args_arr := []json2.Any{cap: c.args.len}
		for a in c.args {
			args_arr << json2.Any(a)
		}
		entry['args'] = json2.Any(args_arr)
		entry['bytes'] = opt_i64_any(c.bytes)
		if sb_tier := c.scrollback_val {
			entry['scrollback_tier'] = json2.Any(sb_tier)
			entry['scrollback_mode'] = json2.Any(if sb_tier == 0 { 'hot_only' } else { 'cold_scrollback' })
		}
		mut mib_per_sec := ?f64(none)
		if bc := c.bytes {
			if med := summary.median_ms {
				if med > 0.0 {
					mib_per_sec = round3((f64(bc) / f64(1024 * 1024)) / (med / 1000.0))
				}
			}
		}
		entry['median_mib_per_sec'] = opt_f64_any(mib_per_sec)
		results[c.label] = json2.Any(entry)
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(if any_failed { Classification.fail.code() } else { Classification.pass.code() })
	out['skip_reason'] = json2.Any(json2.Null{})
	out['binary'] = json2.Any(resolved_wb)
	out['max_scrollback_supported'] = json2.Any(supports_max_sb)
	out['benchmarks'] = json2.Any(results)
	return out
}
