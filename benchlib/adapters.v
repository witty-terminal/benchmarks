module benchlib

import json2
import math
import os
import time

$if !windows {
	#include <time.h>
}

$if windows {
	#include <windows.h>
	fn C.QueryPerformanceCounter(&u64) C.BOOL
	fn C.QueryPerformanceFrequency(&u64) C.BOOL
}

const clock_helper_win_c = '#include <stdio.h>
#include <windows.h>

int main(int argc, char **argv) {
    LARGE_INTEGER c, f;
    if (!QueryPerformanceFrequency(&f) || !QueryPerformanceCounter(&c) || f.QuadPart <= 0) {
        return 1;
    }
    long long q = c.QuadPart / f.QuadPart;
    long long r = c.QuadPart % f.QuadPart;
    long long ns = q * 1000000000LL + (r * 1000000000LL) / f.QuadPart;
    FILE *out = argc > 1 ? fopen(argv[1], "w") : stdout;
    if (!out) {
        return 2;
    }
    fprintf(out, "%lld\\n", ns);
    if (argc > 1) {
        fclose(out);
    }
    return 0;
}
'

const clock_helper_posix_c = '#include <stdio.h>
#include <time.h>

int main(int argc, char **argv) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 1;
    }
    long long ns = (long long)ts.tv_sec * 1000000000LL + (long long)ts.tv_nsec;
    FILE *out = argc > 1 ? fopen(argv[1], "w") : stdout;
    if (!out) {
        return 2;
    }
    fprintf(out, "%lld\\n", ns);
    if (argc > 1) {
        fclose(out);
    }
    return 0;
}
'

pub fn monotonic_now_ns() i64 {
	$if windows {
		mut c := u64(0)
		mut f := u64(0)
		if C.QueryPerformanceFrequency(&f) != 0 && C.QueryPerformanceCounter(&c) != 0 && f > 0 {
			q := c / f
			r := c % f
			return i64(q * 1_000_000_000 + (r * 1_000_000_000) / f)
		}
		return time.now().unix_nano()
	} $else {
		return time.sys_mono_now()
	}
}

pub struct ScheduleBlock {
pub:
	block int
	phase string
	order []string
}

pub fn (s ScheduleBlock) to_any() json2.Any {
	mut m := map[string]json2.Any{}
	m['block'] = json2.Any(s.block)
	m['phase'] = json2.Any(s.phase)
	mut arr := []json2.Any{cap: s.order.len}
	for o in s.order {
		arr << json2.Any(o)
	}
	m['order'] = json2.Any(arr)
	return json2.Any(m)
}

// generate_counterbalanced_schedule produces deterministic Latin-square trial blocks.
pub fn generate_counterbalanced_schedule(terminals []string, blocks int, seed u32, phase string) []ScheduleBlock {
	if terminals.len == 0 || blocks <= 0 {
		return []ScheduleBlock{}
	}
	mut rng := make_pcg32(seed)
	mut base := terminals.clone()
	for i := base.len - 1; i > 0; i-- {
		j := rng_bounded(mut rng, u32(i + 1))
		tmp := base[i]
		base[i] = base[j]
		base[j] = tmp
	}
	k := base.len
	mut schedule := []ScheduleBlock{cap: blocks}
	mut block_idx := 0
	for block_idx < blocks {
		mut cycle_rows := [][]string{cap: k}
		for shift in 0 .. k {
			mut row := []string{cap: k}
			for pos in 0 .. k {
				row << base[(shift + pos) % k]
			}
			cycle_rows << row
		}
		for i := cycle_rows.len - 1; i > 0; i-- {
			j := rng_bounded(mut rng, u32(i + 1))
			tmp := cycle_rows[i]
			cycle_rows[i] = cycle_rows[j]
			cycle_rows[j] = tmp
		}
		for row in cycle_rows {
			if block_idx >= blocks {
				break
			}
			schedule << ScheduleBlock{
				block: block_idx
				phase: phase
				order: row
			}
			block_idx++
		}
	}
	return schedule
}

pub struct TerminalAdapter {
pub:
	terminal_id           string
	display_name          string
	binary_path           ?string
	raw_binary_path       ?string
	bundle_or_prefix_path ?string
	tarball_path          ?string
	competitor_bin_dir    ?string
	version               ?string
	skip_reason           ?string
}

fn shell_quote_arg(s string) string {
	return "'" + s.replace("'", "'\"'\"'") + "'"
}

pub fn (a &TerminalAdapter) build_launch_env(config_path string) map[string]string {
	mut env := map[string]string{}
	if a.terminal_id == 'rio' && config_path != '' {
		env['RIO_CONFIG_HOME'] = os.dir(config_path)
	}
	if cdir := a.competitor_bin_dir {
		if a.terminal_id != 'witty' && cdir != '' {
			sep := $if windows { ';' } $else { ':' }
			cur_path := os.getenv('PATH')
			if cur_path == '' {
				env['PATH'] = cdir
			} else if cur_path != cdir && !cur_path.starts_with('${cdir}${sep}') {
				env['PATH'] = '${cdir}${sep}${cur_path}'
			}
		}
	}
	return env
}

fn apply_adapter_env(mut p os.Process, adapter &TerminalAdapter, config_path string) {
	extra := adapter.build_launch_env(config_path)
	if extra.len == 0 {
		return
	}
	mut env := os.environ()
	for k, v in extra {
		env[k] = v
	}
	p.set_environment(env)
}

pub fn (a &TerminalAdapter) supports_screenshot() bool {
	return a.terminal_id == 'witty'
}

pub fn (a &TerminalAdapter) build_config(work_dir string, cols int, rows int, scrollback_lines int) !string {
	sb_lines := math.max(1000, scrollback_lines)
	if a.terminal_id in ['witty', 'ghostty'] {
		cfg := os.join_path(work_dir, '${a.terminal_id}-${scrollback_lines}.conf')
		os.write_file(cfg, [
			'window-width = ${cols}',
			'window-height = ${rows}',
			'confirm-close-surface = false',
			'quit-after-last-window-closed = true',
			'shell-integration = none',
			'cursor-style-blink = false',
			'scrollback-limit = ${sb_lines}',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'kitty' {
		cfg := os.join_path(work_dir, 'kitty-${scrollback_lines}.conf')
		os.write_file(cfg, [
			'remember_window_size no',
			'initial_window_width ${cols}c',
			'initial_window_height ${rows}c',
			'confirm_os_window_close 0',
			'scrollback_lines ${sb_lines}',
			'shell_integration disabled',
			'cursor_blink_interval 0',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'alacritty' {
		cfg := os.join_path(work_dir, 'alacritty-${scrollback_lines}.toml')
		capped := math.min(100_000, sb_lines)
		os.write_file(cfg, [
			'[window.dimensions]',
			'columns = ${cols}',
			'lines = ${rows}',
			'',
			'[scrolling]',
			'history = ${capped}',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'wezterm' {
		cfg := os.join_path(work_dir, 'wezterm-${scrollback_lines}.lua')
		os.write_file(cfg, [
			"local wezterm = require 'wezterm'",
			'local config = wezterm.config_builder and wezterm.config_builder() or {}',
			'config.initial_cols = ${cols}',
			'config.initial_rows = ${rows}',
			'config.scrollback_lines = ${sb_lines}',
			"config.window_close_confirmation = 'NeverPrompt'",
			'config.enable_tab_bar = false',
			"config.default_cursor_style = 'SteadyBlock'",
			'config.check_for_updates = false',
			'config.automatically_reload_config = false',
			'return config',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id in ['foot', 'footclient'] {
		cfg := os.join_path(work_dir, 'foot-${scrollback_lines}.ini')
		os.write_file(cfg, [
			'[main]',
			'initial-window-size-chars=${cols}x${rows}',
			'',
			'[scrollback]',
			'lines=${sb_lines}',
			'',
			'[cursor]',
			'blink=no',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'xterm' {
		cfg := os.join_path(work_dir, 'xterm-${scrollback_lines}.xresources')
		os.write_file(cfg, [
			'XTerm*geometry: ${cols}x${rows}',
			'XTerm*saveLines: ${sb_lines}',
			'XTerm*cursorBlink: false',
			'XTerm*VT100.utf8: 1',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'st' {
		// Vanilla suckless st has no runtime config file and omits built-in scrollback.
		cfg := os.join_path(work_dir, 'st-${scrollback_lines}.conf')
		os.write_file(cfg, 'geometry=${cols}x${rows}\n')!
		return cfg
	}
	if a.terminal_id == 'rio' {
		rio_dir := os.join_path(work_dir, 'rio_cfg_${scrollback_lines}')
		os.mkdir_all(rio_dir)!
		cfg := os.join_path(rio_dir, 'config.toml')
		os.write_file(cfg, [
			'confirm-before-quit = false',
			'',
			'[window]',
			'columns = ${cols}',
			'rows = ${rows}',
			'mode = "Windowed"',
			'',
			'[renderer]',
			'scrollback-history-limit = ${sb_lines}',
			'',
		].join('\n'))!
		return cfg
	}
	if a.terminal_id == 'tmux' {
		cfg := os.join_path(work_dir, 'tmux-${scrollback_lines}.conf')
		os.write_file(cfg, [
			'# grid=${cols}x${rows}',
			'set -g history-limit ${sb_lines}',
			'set -g status off',
			'set -g escape-time 0',
			'set -g exit-empty on',
			'',
		].join('\n'))!
		return cfg
	}
	return error('unsupported terminal_id ${a.terminal_id}')
}

pub fn (a &TerminalAdapter) build_launch_cmd(child_cmd []string, config_path string, platform_name string) ![]string {
	exe := a.binary_path or { return error('${a.terminal_id} binary missing') }
	plat := if platform_name == '' { host_platform_key() } else { platform_name.to_lower() }
	if a.terminal_id == 'witty' {
		mut cmd := [exe, '--config-default-files=false', '--config-file=${config_path}', '-e']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'ghostty' {
		mut cmd := [exe, '--config-default-files=false', '--config-file=${config_path}']
		if plat.starts_with('linux') {
			cmd << '--gtk-single-instance=false'
		}
		cmd << '-e'
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'kitty' {
		mut cmd := [exe, '--config', config_path]
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'alacritty' {
		mut cmd := [exe, '--config-file', config_path, '-e']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'wezterm' {
		mut cmd := [exe, '--config-file', config_path, 'start', '--always-new-process', '--']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'foot' {
		mut cmd := [exe, '--config=${config_path}']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'footclient' {
		mut cmd := [exe]
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'xterm' {
		// Parse geometry & scrollback from config file and pass directly via XTerm flags.
		mut geom := '120x40'
		mut sl := '100000'
		if txt := os.read_file(config_path) {
			for line in txt.split_into_lines() {
				if line.starts_with('XTerm*geometry:') {
					geom = line.all_after(':').trim_space()
				} else if line.starts_with('XTerm*saveLines:') {
					sl = line.all_after(':').trim_space()
				}
			}
		}
		mut cmd := [exe, '-geometry', geom, '-sl', sl, '+bc', '-e']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'st' {
		mut geom := '120x40'
		if txt := os.read_file(config_path) {
			for line in txt.split_into_lines() {
				if line.starts_with('geometry=') {
					geom = line.all_after('=').trim_space()
				}
			}
		}
		mut cmd := [exe, '-g', geom, '-e']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'rio' {
		mut cmd := [exe, '-e']
		cmd << child_cmd
		return cmd
	}
	if a.terminal_id == 'tmux' {
		mut cols := '120'
		mut rows := '40'
		if txt := os.read_file(config_path) {
			for line in txt.split_into_lines() {
				if line.starts_with('# grid=') {
					dims := line.all_after('=').trim_space().split('x')
					if dims.len == 2 {
						cols = dims[0]
						rows = dims[1]
					}
				}
			}
		}
		sock := 'witty-bench-tmux-${os.getpid()}'
		mut qargs := []string{cap: child_cmd.len}
		for c in child_cmd {
			qargs << shell_quote_arg(c)
		}
		done_sig := 'witty_done_${os.getpid()}'
		pane_cmd := '${qargs.join(" ")}; ${shell_quote_arg(exe)} -L ${sock} wait-for -S ${done_sig}'
		return [exe, '-f', config_path, '-L', sock, 'new-session', '-d', '-x', cols, '-y', rows,
			pane_cmd, ';', 'wait-for', done_sig]
	}
	return error('unsupported terminal_id ${a.terminal_id}')
}

pub fn (a &TerminalAdapter) build_screenshot_cmd(png_path string, child_cmd []string, config_path string) ![]string {
	if !a.supports_screenshot() {
		return error('${a.terminal_id} does not support --screenshot')
	}
	exe := a.binary_path or { return error('${a.terminal_id} binary missing') }
	mut cmd := [exe, '--config-default-files=false', '--config-file=${config_path}',
		'--screenshot=${png_path}', '-e']
	cmd << child_cmd
	return cmd
}

pub fn macos_app_candidates(app_name string, exe_name string) []string {
	home := os.home_dir()
	return [
		'/Applications/${app_name}.app/Contents/MacOS/${exe_name}',
		os.join_path(home, 'Applications', '${app_name}.app', 'Contents', 'MacOS', exe_name),
	]
}

pub fn windows_app_candidates(terminal_id string) []string {
	prog := os.getenv_opt('ProgramFiles') or { r'C:\Program Files' }
	local := os.getenv('LOCALAPPDATA')
	mut cands := []string{}
	match terminal_id {
		'witty' {
			cands << os.join_path(prog, 'Witty', 'bin', 'witty.exe')
		}
		'alacritty' {
			cands << os.join_path(prog, 'Alacritty', 'alacritty.exe')
		}
		'wezterm' {
			cands << os.join_path(prog, 'WezTerm', 'wezterm.exe')
			cands << os.join_path(prog, 'WezTerm', 'wezterm-gui.exe')
		}
		'rio' {
			cands << os.join_path(prog, 'Rio', 'rio.exe')
		}
		else {}
	}
	if local != '' {
		cap := terminal_id.capitalize()
		cands << os.join_path(local, cap, '${terminal_id}.exe')
		cands << os.join_path(local, 'Programs', cap, '${terminal_id}.exe')
	}
	return cands
}

const shared_system_prefixes = [
	'/',
	'/usr',
	'/usr/local',
	'/opt',
	'/opt/homebrew',
	'/home/linuxbrew/.linuxbrew',
]

pub fn infer_bundle_or_prefix(binary_path string, explicit_prefix string) ?string {
	if explicit_prefix != '' && os.exists(explicit_prefix) {
		return os.real_path(explicit_prefix)
	}
	resolved := os.real_path(binary_path)
	if idx := resolved.index('.app/') {
		return resolved[..idx + 4]
	}
	if resolved.ends_with('.app') {
		return resolved
	}
	parent := os.dir(resolved)
	if os.file_name(parent) == 'bin' {
		cand := os.dir(parent)
		home_res := os.real_path(os.home_dir())
		if cand !in shared_system_prefixes && cand != home_res {
			return cand
		}
	}
	return none
}

fn dpkg_query_package(binary_path string) ?string {
	tool := os.find_abs_path_of_executable('dpkg-query') or {
		os.find_abs_path_of_executable('dpkg') or { return none }
	}
	rc, output := run_cmd_capture([tool, '-S', binary_path])
	if rc != 0 {
		return none
	}
	lines := output.trim_space().split_into_lines()
	if lines.len == 0 || !lines[0].contains(':') {
		return none
	}
	return lines[0].all_before(':').all_before(',').trim_space()
}

fn dpkg_list_files(pkg_name string) []string {
	tool := os.find_abs_path_of_executable('dpkg-query') or {
		os.find_abs_path_of_executable('dpkg') or { return []string{} }
	}
	rc, output := run_cmd_capture([tool, '-L', pkg_name])
	if rc != 0 {
		return []string{}
	}
	mut out := []string{}
	for line in output.split_into_lines() {
		p := line.trim_space()
		if p != '' && os.is_file(p) && !os.is_link(p) {
			out << p
		}
	}
	return out
}

pub fn measure_linux_system_package(binary_path string, terminal_id string, raw_binary_path ?string, q_fn ?fn (string) ?string, l_fn ?fn (string) []string) ?map[string]json2.Any {
	mut pkg_name := if q := q_fn { q(binary_path) } else { dpkg_query_package(binary_path) }
	if pkg_name == none {
		if raw := raw_binary_path {
			if raw != binary_path {
				pkg_name = if q := q_fn { q(raw) } else { dpkg_query_package(raw) }
			}
		}
	}
	mut cand_paths := [binary_path]
	mut source := 'binary_and_subdirs'
	if pkg := pkg_name {
		files := if l := l_fn { l(pkg) } else { dpkg_list_files(pkg) }
		if files.len > 0 {
			cand_paths << files
			source = 'dpkg:${pkg}'
		}
	}

	mut prefixes := []string{}
	parent := os.dir(binary_path)
	if os.file_name(parent) == 'bin' {
		prefixes << os.dir(parent)
	}
	if raw := raw_binary_path {
		rp := os.dir(raw)
		if os.file_name(rp) == 'bin' {
			prefixes << os.dir(rp)
		}
	}
	for sp in prefixes {
		for sub in ['lib', 'share'] {
			d := os.join_path(sp, sub, terminal_id)
			if os.is_dir(d) {
				cand_paths << d
			}
		}
	}
	if cand_paths.len <= 1 && source == 'binary_and_subdirs' {
		return none
	}
	measured := measure_package_files(cand_paths)
	mut out := map[string]json2.Any{}
	out['source'] = json2.Any(source)
	out['package'] = opt_str_any(pkg_name)
	out['size_bytes'] = measured['size_bytes'] or { json2.Any(0) }
	out['size_mib'] = measured['size_mib'] or { json2.Any(0.0) }
	out['file_count'] = measured['file_count'] or { json2.Any(0) }
	return out
}

pub fn version_probe_args(terminal_id string) []string {
	return match terminal_id {
		'xterm' { ['-version'] }
		'st' { ['-v'] }
		'tmux' { ['-V'] }
		else { ['--version'] }
	}
}

fn read_terminal_version(binary_path string, terminal_id string) ?string {
	mut p := os.new_process(binary_path)
	p.set_args(version_probe_args(terminal_id))
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	err_txt := p.stderr_slurp()
	p.wait()
	p.close()
	combined := (if out.trim_space() != '' { out } else { err_txt }).trim_space()
	if combined == '' {
		return none
	}
	lines := combined.split_into_lines()
	return if lines.len > 0 { lines[0].trim_space() } else { none }
}

pub fn resolve_macos_wrapper(binary_path string, app_cands []string) string {
	sz := os.file_size(binary_path)
	if sz < 4096 {
		if data := os.read_bytes(binary_path) {
			head := if data.len > 512 { data[..512] } else { data }
			text := head.bytestr()
			if text.starts_with('#!') {
				cleaned := text.replace('"', ' ').replace("'", ' ')
				for tok in cleaned.fields() {
					if tok.contains('.app/Contents/MacOS/') {
						target := os.real_path(tok)
						if os.is_file(target) && os.is_executable(target) {
							return target
						}
					}
				}
			}
		}
	}
	for cand in app_cands {
		if os.is_file(cand) && os.is_executable(cand) {
			return os.real_path(cand)
		}
	}
	return binary_path
}

@[params]
pub struct DiscoverParams {
pub:
	explicit_bin       string
	explicit_prefix    string
	tarball_path       string
	competitor_bin_dir string
	platform_name      string
	which_fn           ?fn (string) ?string
	mac_cands_fn       ?fn (string, string) []string
	win_cands_fn       ?fn (string) []string
}

pub fn discover_terminal(terminal_id string, p DiscoverParams) TerminalAdapter {
	mut plat := if p.platform_name != '' {
		p.platform_name.to_lower()
	} else {
		host_platform_key()
	}
	if plat == 'win32' {
		plat = 'windows'
	}
	display_names := {
		'witty':      'Witty'
		'ghostty':    'Ghostty'
		'kitty':      'Kitty'
		'alacritty':  'Alacritty'
		'wezterm':    'WezTerm'
		'foot':       'Foot'
		'footclient': 'Foot Client'
		'xterm':      'XTerm'
		'st':         'Suckless st'
		'rio':        'Rio'
		'tmux':       'tmux'
	}
	app_bundle_names := {
		'witty':      'Witty'
		'ghostty':    'Ghostty'
		'kitty':      'kitty'
		'alacritty':  'Alacritty'
		'wezterm':    'WezTerm'
		'foot':       'foot'
		'footclient': 'footclient'
		'xterm':      'xterm'
		'st':         'st'
		'rio':        'Rio'
		'tmux':       'tmux'
	}
	exe_names := {
		'witty':      'witty'
		'ghostty':    'ghostty'
		'kitty':      'kitty'
		'alacritty':  'alacritty'
		'wezterm':    'wezterm'
		'foot':       'foot'
		'footclient': 'footclient'
		'xterm':      'xterm'
		'st':         'st'
		'rio':        'rio'
		'tmux':       'tmux'
	}
	display_name := display_names[terminal_id] or { terminal_id }
	app_name := app_bundle_names[terminal_id] or { terminal_id }
	exe_name := exe_names[terminal_id] or { terminal_id }
	tar_opt := if p.tarball_path != '' && os.exists(p.tarball_path) {
		?string(os.real_path(p.tarball_path))
	} else {
		none
	}

	app_cands := if plat == 'darwin' || plat == 'macos' {
		if f := p.mac_cands_fn { f(app_name, exe_name) } else { macos_app_candidates(app_name, exe_name) }
	} else {
		[]string{}
	}
	win_cands := if plat == 'windows' {
		if f := p.win_cands_fn { f(terminal_id) } else { windows_app_candidates(terminal_id) }
	} else {
		[]string{}
	}

	mut resolved := ?string(none)
	mut raw_path := ?string(none)

	if p.explicit_bin != '' {
		if os.is_file(p.explicit_bin) && os.is_executable(p.explicit_bin) {
			raw_path = p.explicit_bin
			resolved = os.real_path(p.explicit_bin)
		} else {
			return TerminalAdapter{
				terminal_id:  terminal_id
				display_name: display_name
				binary_path:  none
				tarball_path: tar_opt
				skip_reason:  'explicit binary not executable: ${p.explicit_bin}'
			}
		}
	} else {
		env_var := '${terminal_id.to_upper()}_BIN'
		env_val := os.getenv(env_var).trim_space()
		if env_val != '' && os.is_file(env_val) && os.is_executable(env_val) {
			raw_path = env_val
			resolved = os.real_path(env_val)
		}
		if resolved == none && terminal_id != 'witty' && p.competitor_bin_dir != '' &&
			os.is_dir(p.competitor_bin_dir) {
			lookup_names := if plat == 'windows' {
				['${terminal_id}.exe', terminal_id]
			} else if terminal_id == 'st' {
				['st', 'stterm']
			} else {
				[terminal_id]
			}
			for cand_name in lookup_names {
				cand := os.join_path(p.competitor_bin_dir, cand_name)
				if os.is_file(cand) && (plat == 'windows' || os.is_executable(cand)) {
					raw_path = cand
					resolved = os.real_path(cand)
					break
				}
			}
		}
		if resolved == none && (plat == 'darwin' || plat == 'macos') {
			for cand in app_cands {
				if os.is_file(cand) && os.is_executable(cand) {
					raw_path = cand
					resolved = os.real_path(cand)
					break
				}
			}
		}
		if resolved == none && plat == 'windows' {
			for cand in win_cands {
				if os.is_file(cand) {
					raw_path = cand
					resolved = os.real_path(cand)
					break
				}
			}
		}
		if resolved == none {
			lookup_name := if plat == 'windows' { '${terminal_id}.exe' } else { terminal_id }
			mut found := ?string(none)
			if wf := p.which_fn {
				found = wf(lookup_name)
				if found == none {
					found = wf(terminal_id)
				}
				if found == none && terminal_id == 'st' {
					found = wf('stterm')
				}
			} else {
				if f := os.find_abs_path_of_executable(lookup_name) {
					found = f
				} else if f2 := os.find_abs_path_of_executable(terminal_id) {
					found = f2
				} else if terminal_id == 'st' {
					if f3 := os.find_abs_path_of_executable('stterm') {
						found = f3
					}
				}
			}
			if f_path := found {
				raw_path = f_path
				resolved = os.real_path(f_path)
			}
		}
	}

	mut final_bin := resolved or {
		reason := if terminal_id in ['foot', 'footclient'] && plat != 'linux' {
			'${terminal_id} is a Linux Wayland-only terminal emulator'
		} else if terminal_id == 'xterm' && plat == 'windows' {
			'xterm requires an X11 display server (unsupported on Windows)'
		} else if terminal_id == 'st' && plat == 'windows' {
			'suckless st requires an X11 display server (unsupported on Windows)'
		} else if terminal_id == 'tmux' && plat == 'windows' {
			'tmux requires a POSIX PTY environment (unsupported on native Windows)'
		} else {
			'${terminal_id} executable not found on PATH or standard install paths'
		}
		return TerminalAdapter{
			terminal_id:  terminal_id
			display_name: display_name
			binary_path:  none
			tarball_path: tar_opt
			skip_reason:  reason
		}
	}

	if plat == 'darwin' || plat == 'macos' {
		final_bin = resolve_macos_wrapper(final_bin, app_cands)
	}
	bundle_or_prefix := infer_bundle_or_prefix(final_bin, p.explicit_prefix)
	comp_dir_opt := if terminal_id != 'witty' && p.competitor_bin_dir != '' &&
		os.is_dir(p.competitor_bin_dir) {
		?string(os.real_path(p.competitor_bin_dir))
	} else {
		none
	}
	version := read_terminal_version(final_bin, terminal_id)
	return TerminalAdapter{
		terminal_id:           terminal_id
		display_name:          display_name
		binary_path:           final_bin
		raw_binary_path:       raw_path
		bundle_or_prefix_path: bundle_or_prefix
		tarball_path:          tar_opt
		competitor_bin_dir:    comp_dir_opt
		version:               version
		skip_reason:           none
	}
}

pub fn check_display_compatibility(terminal_id string, plat_key string, display map[string]json2.Any) (bool, string, string, ?string) {
	if terminal_id in ['foot', 'footclient'] {
		if plat_key != 'linux' {
			return false, 'unsupported', Classification.unsupported.code(), '${terminal_id} is a Linux Wayland-only terminal emulator (host=${plat_key})'
		}
		gui_ok := (display['gui_window_available'] or {
			display['available'] or { json2.Any(false) }
		}).bool()
		if !gui_ok {
			reason := (display['reason'] or { json2.Any('Wayland compositor unavailable for ${terminal_id}') }).str()
			return false, 'blocked', Classification.blocked.code(), reason
		}
		kind := (display['kind'] or { json2.Any('') }).str()
		if kind != 'wayland' {
			return false, 'unsupported', Classification.unsupported.code(), '${terminal_id} requires a Wayland compositor (WAYLAND_DISPLAY unset; current display kind=${kind})'
		}
	}
	if terminal_id in ['xterm', 'st'] {
		if plat_key == 'windows' {
			return false, 'unsupported', Classification.unsupported.code(), '${terminal_id} requires X11 (unsupported on Windows)'
		}
		x11_disp := display['display'] or { json2.Any(json2.Null{}) }
		if x11_disp is json2.Null || x11_disp.str() == '' {
			return false, 'unsupported', Classification.unsupported.code(), '${terminal_id} requires an X11 or XWayland DISPLAY'
		}
	}
	if terminal_id == 'tmux' {
		if plat_key == 'windows' {
			return false, 'unsupported', Classification.unsupported.code(), 'tmux requires a POSIX PTY environment (unsupported on native Windows)'
		}
		return true, 'ok', Classification.pass.code(), none
	}
	return true, 'ok', Classification.pass.code(), none
}

pub fn resolve_architecture_category(terminal_id string, plat_key string, display map[string]json2.Any) string {
	if terminal_id in ['footclient', 'tmux'] {
		return 'server_client'
	}
	be := (display['display_backend'] or { json2.Any('') }).str()
	if terminal_id in ['xterm', 'st'] {
		if be in ['xvfb', 'xvnc', 'xwayland'] {
			return be
		}
		return 'x11'
	}
	if be in ['native_wayland', 'headless_wayland', 'nested_wayland', 'xvfb', 'xvnc', 'xwayland'] {
		return be
	}
	if (display['software_gl'] or { json2.Any(false) }).bool() {
		return 'software_rendered'
	}
	if plat_key == 'linux' && be == 'native_x11' {
		return 'x11'
	}
	return 'native_desktop'
}

pub fn measure_terminal_size(adapter &TerminalAdapter) !map[string]json2.Any {
	bin_path := adapter.binary_path or { return error('missing binary path') }
	bin_art := measure_artifact(bin_path)!
	mut prefix_art := ?map[string]json2.Any(none)
	if bp := adapter.bundle_or_prefix_path {
		prefix_art = measure_artifact(bp)!
	}
	mut pkg_art := ?map[string]json2.Any(none)
	if prefix_art == none && host_platform_key() == 'linux' {
		pkg_art = measure_linux_system_package(bin_path, adapter.terminal_id, adapter.raw_binary_path,
			none, none)
	}
	mut tar_art := ?map[string]json2.Any(none)
	if tp := adapter.tarball_path {
		tar_art = measure_artifact(tp)!
	}

	mut bundle_bytes := json2.Any(json2.Null{})
	mut bundle_mib := json2.Any(json2.Null{})
	mut bundle_src := json2.Any(json2.Null{})
	if pa := prefix_art {
		bundle_bytes = pa['size_bytes'] or { json2.Any(json2.Null{}) }
		bundle_mib = pa['size_mib'] or { json2.Any(json2.Null{}) }
		bundle_src = json2.Any('bundle_or_prefix')
	} else if pka := pkg_art {
		bundle_bytes = pka['size_bytes'] or { json2.Any(json2.Null{}) }
		bundle_mib = pka['size_mib'] or { json2.Any(json2.Null{}) }
		bundle_src = pka['source'] or { json2.Any(json2.Null{}) }
	}

	mut out := map[string]json2.Any{}
	out['binary_bytes'] = bin_art['size_bytes'] or { json2.Any(0) }
	out['binary_mib'] = bin_art['size_mib'] or { json2.Any(0.0) }
	out['binary_sha256'] = bin_art['sha256'] or { json2.Any('') }
	out['bundle_or_prefix_path'] = opt_str_any(adapter.bundle_or_prefix_path)
	out['bundle_or_prefix_source'] = bundle_src
	out['bundle_or_prefix_bytes'] = bundle_bytes
	out['bundle_or_prefix_mib'] = bundle_mib
	out['tarball_path'] = opt_str_any(adapter.tarball_path)
	out['tarball_bytes'] = if ta := tar_art {
		ta['size_bytes'] or { json2.Any(json2.Null{}) }
	} else {
		json2.Any(json2.Null{})
	}
	out['tarball_mib'] = if ta := tar_art {
		ta['size_mib'] or { json2.Any(json2.Null{}) }
	} else {
		json2.Any(json2.Null{})
	}
	return out
}

fn prepare_clock_helper(work_dir string) []string {
	is_win := host_platform_key() == 'windows'
	bin_file := os.join_path(work_dir, if is_win { 'clock_ns.exe' } else { 'clock_ns' })
	if os.is_file(bin_file) {
		return [bin_file]
	}
	c_file := os.join_path(work_dir, 'clock_ns.c')
	os.write_file(c_file, if is_win { clock_helper_win_c } else { clock_helper_posix_c }) or {}
	for cc_name in ['cc', 'clang', 'gcc'] {
		if cc := os.find_abs_path_of_executable(cc_name) {
			rc, _ := run_cmd_capture([cc, '-O2', c_file, '-o', bin_file])
			if rc == 0 && os.is_file(bin_file) {
				return [bin_file]
			}
		}
	}
	mut cmd := prepare_self_driver_cmd(work_dir)
	cmd << '--internal-clock-ns'
	return cmd
}

pub fn prepare_self_driver_cmd(work_dir string) []string {
	exe := os.executable()
	if os.file_name(exe).contains('terminal_bench') {
		return [exe]
	}
	if v_bin := os.find_abs_path_of_executable('v') {
		repo_root := os.real_path(os.dir(os.dir(@FILE)))
		tb_vsh := os.join_path(repo_root, 'terminal_bench.vsh')
		if os.is_file(tb_vsh) {
			out_bin := os.join_path(work_dir, if host_platform_key() == 'windows' {
				'terminal_bench_driver.exe'
			} else {
				'terminal_bench_driver'
			})
			if os.is_file(out_bin) {
				return [out_bin]
			}
			// Copy .vsh -> .v (without shebang) so `v -o` compiles the binary without auto-executing it.
			if raw_src := os.read_file(tb_vsh) {
				src_lines := raw_src.split_into_lines()
				clean_src := if src_lines.len > 0 && src_lines[0].starts_with('#!') {
					src_lines[1..].join('\n') + '\n'
				} else {
					raw_src
				}
				tb_v := os.join_path(work_dir, 'terminal_bench_driver.v')
				os.write_file(tb_v, clean_src) or {}
				if os.is_file(tb_v) {
					rc, _ := run_cmd_capture([v_bin, '-path', '${repo_root}|@vlib|@vmodules', '-o', out_bin, tb_v])
					if rc == 0 && os.is_file(out_bin) {
						return [out_bin]
					}
				}
			}
			return [v_bin, 'run', tb_vsh]
		}
	}
	return [exe]
}

fn run_startup_once(adapter &TerminalAdapter, config_path string, clock_cmd []string, sentinel string, target_paths []string, drop_cache bool, timeout_sec f64) !(f64, f64, ?map[string]json2.Any) {
	if os.exists(sentinel) {
		os.rm(sentinel) or {}
	}
	mut cev := ?map[string]json2.Any(none)
	if drop_cache && target_paths.len > 0 {
		cev = drop_file_page_cache(target_paths)
	}
	mut child_cmd := clock_cmd.clone()
	child_cmd << sentinel
	cmd := adapter.build_launch_cmd(child_cmd, config_path, '')!

	t0_ns := monotonic_now_ns()
	mut p := os.new_process(cmd[0])
	p.set_args(cmd[1..])
	apply_adapter_env(mut p, adapter, config_path)
	p.set_redirect_stdio()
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
		p.signal_kill()
		p.wait()
		p.close()
		return error('${adapter.terminal_id} startup timed out after ${timeout_sec}s')
	}
	err_txt := p.stderr_slurp()
	p.wait()
	t_exit_ns := monotonic_now_ns()
	rc := p.code
	p.close()

	if rc != 0 {
		trimmed := err_txt.trim_space()
		msg := if trimmed.len > 240 { trimmed[..240] } else { trimmed }
		return error('${adapter.terminal_id} exited ${rc}: ${msg}')
	}
	lifecycle_ms := f64(t_exit_ns - t0_ns) / 1e6
	mut ready_ms := lifecycle_ms
	if os.is_file(sentinel) {
		txt := (os.read_file(sentinel) or { '' }).trim_space()
		if is_all_digits(txt) {
			t_ready_ns := txt.i64()
			if t_ready_ns >= t0_ns && t_ready_ns <= t_exit_ns {
				ready_ms = f64(t_ready_ns - t0_ns) / 1e6
			}
		}
	}
	return ready_ms, lifecycle_ms, cev
}

pub fn measure_terminal_startup(adapter &TerminalAdapter, config_path string, work_dir string, cold_runs int, warmup_runs int, warm_runs int, timeout_sec f64) !map[string]json2.Any {
	bin_path := adapter.binary_path or { return error('${adapter.terminal_id} binary missing') }
	clock_cmd := prepare_clock_helper(work_dir)
	target_paths := resolve_binary_and_libs(bin_path)
	mut cache_eviction := json2.Any(json2.Null{})

	mut cold_ready := []f64{}
	mut cold_life := []f64{}
	for i in 0 .. math.max(0, cold_runs) {
		r_ms, l_ms, cev := run_startup_once(adapter, config_path, clock_cmd, os.join_path(work_dir,
			'sentinel-${adapter.terminal_id}-cold-${i}.txt'), target_paths, true, timeout_sec)!
		if c := cev {
			cache_eviction = json2.Any(c)
		}
		cold_ready << r_ms
		cold_life << l_ms
	}
	for i in 0 .. math.max(0, warmup_runs) {
		_, _, _ = run_startup_once(adapter, config_path, clock_cmd, os.join_path(work_dir,
			'sentinel-${adapter.terminal_id}-warmup-${i}.txt'), target_paths, false, timeout_sec)!
	}
	mut warm_ready := []f64{}
	mut warm_life := []f64{}
	for i in 0 .. math.max(0, warm_runs) {
		r_ms, l_ms, _ := run_startup_once(adapter, config_path, clock_cmd, os.join_path(work_dir,
			'sentinel-${adapter.terminal_id}-warm-${i}.txt'), target_paths, false, timeout_sec)!
		warm_ready << r_ms
		warm_life << l_ms
	}

	mut out := map[string]json2.Any{}
	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['method'] = json2.Any('child_ready_sentinel_clock_monotonic')
	out['cache_eviction'] = cache_eviction
	out['startup_cold'] = summarize_ms(cold_ready).to_any()
	out['startup_warm'] = summarize_ms(warm_ready).to_any()
	out['startup_cold_lifecycle'] = summarize_ms(cold_life).to_any()
	out['startup_warm_lifecycle'] = summarize_ms(warm_life).to_any()
	return out
}

fn classify_startup_exception(err_text string, plat_key string) (string, string, string) {
	is_headless_nsgl := plat_key == 'macos' && (err_text.contains('NSGL: Failed to find a suitable pixel format') || err_text.contains('timed out') || err_text.contains('WindowServer'))
	if is_headless_nsgl {
		return 'blocked', Classification.blocked.code(), 'headless macOS WindowServer/NSGL unavailable: ${err_text}'
	}
	return 'failed', Classification.fail.code(), err_text
}

struct StartupFailure {
	status string
	cls    string
	reason string
}

pub fn measure_interleaved_startup(adapters map[string]TerminalAdapter, configs map[string]string, work_dir string, plat_key string, cold_runs int, warmup_runs int, warm_runs int, order_seed u32, timeout_sec f64) (map[string]map[string]json2.Any, []ScheduleBlock) {
	clock_cmd := prepare_clock_helper(work_dir)

	mut active_ids := []string{}
	mut target_paths_map := map[string][]string{}
	mut cold_ready := map[string][]f64{}
	mut cold_life := map[string][]f64{}
	mut warm_ready := map[string][]f64{}
	mut warm_life := map[string][]f64{}
	mut cache_eviction := map[string]json2.Any{}
	mut failures := map[string]StartupFailure{}

	for tid, ad in adapters {
		if bp := ad.binary_path {
			active_ids << tid
			target_paths_map[tid] = resolve_binary_and_libs(bp)
			cold_ready[tid] = []f64{}
			cold_life[tid] = []f64{}
			warm_ready[tid] = []f64{}
			warm_life[tid] = []f64{}
			cache_eviction[tid] = json2.Any(json2.Null{})
		}
	}

	mut schedule_records := []ScheduleBlock{}
	cold_sched := generate_counterbalanced_schedule(active_ids, math.max(0, cold_runs),
		order_seed ^ u32(0x101), 'startup_cold')
	schedule_records << cold_sched
	for blk in cold_sched {
		for tid in blk.order {
			if tid in failures {
				continue
			}
			ad := adapters[tid]
			cfg := configs[tid]
			r_ms, l_ms, cev := run_startup_once(&ad, cfg, clock_cmd, os.join_path(work_dir,
				'sentinel-${tid}-cold-${blk.block}.txt'), target_paths_map[tid], true, timeout_sec) or {
				st, cl, rsn := classify_startup_exception(err.msg(), plat_key)
				failures[tid] = StartupFailure{
					status: st
					cls:    cl
					reason: rsn
				}
				continue
			}
			if c := cev {
				cache_eviction[tid] = json2.Any(c)
			}
			mut cr := cold_ready[tid]
			cr << r_ms
			cold_ready[tid] = cr
			mut cl := cold_life[tid]
			cl << l_ms
			cold_life[tid] = cl
		}
	}

	warmup_sched := generate_counterbalanced_schedule(active_ids, math.max(0, warmup_runs),
		order_seed ^ u32(0x202), 'startup_warmup')
	for blk in warmup_sched {
		for tid in blk.order {
			if tid in failures {
				continue
			}
			ad := adapters[tid]
			cfg := configs[tid]
			_, _, _ = run_startup_once(&ad, cfg, clock_cmd, os.join_path(work_dir,
				'sentinel-${tid}-warmup-${blk.block}.txt'), target_paths_map[tid], false, timeout_sec) or {
				st, cl, rsn := classify_startup_exception(err.msg(), plat_key)
				failures[tid] = StartupFailure{
					status: st
					cls:    cl
					reason: rsn
				}
				continue
			}
		}
	}

	warm_sched := generate_counterbalanced_schedule(active_ids, math.max(0, warm_runs),
		order_seed ^ u32(0x303), 'startup_warm')
	schedule_records << warm_sched
	for blk in warm_sched {
		for tid in blk.order {
			if tid in failures {
				continue
			}
			ad := adapters[tid]
			cfg := configs[tid]
			r_ms, l_ms, _ := run_startup_once(&ad, cfg, clock_cmd, os.join_path(work_dir,
				'sentinel-${tid}-warm-${blk.block}.txt'), target_paths_map[tid], false, timeout_sec) or {
				st, cl, rsn := classify_startup_exception(err.msg(), plat_key)
				failures[tid] = StartupFailure{
					status: st
					cls:    cl
					reason: rsn
				}
				continue
			}
			mut wr := warm_ready[tid]
			wr << r_ms
			warm_ready[tid] = wr
			mut wl := warm_life[tid]
			wl << l_ms
			warm_life[tid] = wl
		}
	}

	mut results := map[string]map[string]json2.Any{}
	for tid in active_ids {
		mut entry := map[string]json2.Any{}
		if f := failures[tid] {
			entry['status'] = json2.Any(f.status)
			entry['classification'] = json2.Any(f.cls)
			entry['skip_reason'] = json2.Any(f.reason)
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['startup_cold_lifecycle'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm_lifecycle'] = summarize_ms([]f64{}).to_any()
			entry['cache_eviction'] = cache_eviction[tid] or { json2.Any(json2.Null{}) }
		} else {
			entry['status'] = json2.Any('ok')
			entry['classification'] = json2.Any(Classification.pass.code())
			entry['method'] = json2.Any('interleaved_counterbalanced_ready_sentinel')
			entry['cache_eviction'] = cache_eviction[tid] or { json2.Any(json2.Null{}) }
			entry['startup_cold'] = summarize_ms(cold_ready[tid]).to_any()
			entry['startup_warm'] = summarize_ms(warm_ready[tid]).to_any()
			entry['startup_cold_lifecycle'] = summarize_ms(cold_life[tid]).to_any()
			entry['startup_warm_lifecycle'] = summarize_ms(warm_life[tid]).to_any()
		}
		results[tid] = entry
	}
	return results, schedule_records
}

pub fn measure_terminal_vt_throughput(adapter &TerminalAdapter, config_path string, payloads map[string]map[string]json2.Any, work_dir string, runs int, warmup int, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	manifest := os.join_path(work_dir, 'payloads_manifest.json')
	os.write_file(manifest, json2.encode(payloads)) or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		out['workloads'] = json2.Any(map[string]json2.Any{})
		return out
	}
	out_file := os.join_path(work_dir, 'vt_${adapter.terminal_id}.json')
	if os.exists(out_file) {
		os.rm(out_file) or {}
	}
	driver_cmd := prepare_self_driver_cmd(work_dir)
	mut child_cmd := driver_cmd.clone()
	child_cmd << ['--internal-pty-vt', manifest, out_file, '${runs}', '${warmup}']
	cmd := adapter.build_launch_cmd(child_cmd, config_path, '') or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		out['workloads'] = json2.Any(map[string]json2.Any{})
		return out
	}

	mut p := os.new_process(cmd[0])
	p.set_args(cmd[1..])
	apply_adapter_env(mut p, adapter, config_path)
	p.set_redirect_stdio()
	p.run()
	sw := time.new_stopwatch()
	mut timed_out := false
	for p.is_alive() {
		if sw.elapsed().seconds() >= timeout_sec {
			timed_out = true
			break
		}
		time.sleep(25 * time.millisecond)
	}
	if timed_out {
		p.signal_kill()
		p.wait()
		p.close()
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('vt_throughput timed out after ${timeout_sec}s')
		out['workloads'] = json2.Any(map[string]json2.Any{})
		return out
	}
	err_txt := p.stderr_slurp()
	p.wait()
	rc := p.code
	p.close()
	if rc != 0 || !os.is_file(out_file) {
		trimmed := err_txt.trim_space()
		msg := if trimmed.len > 240 { trimmed[..240] } else { trimmed }
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('vt_throughput driver exited ${rc}: ${msg}')
		out['workloads'] = json2.Any(map[string]json2.Any{})
		return out
	}

	raw_txt := os.read_file(out_file) or { '{}' }
	raw_any := json2.decode[json2.Any](raw_txt) or { json2.Any(map[string]json2.Any{}) }
	samples_by_name := (raw_any.as_map()['samples_ms'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	mut workloads := map[string]json2.Any{}
	for name, meta in payloads {
		arr := (samples_by_name[name] or { json2.Any([]json2.Any{}) }).as_array()
		mut vals_ms := []f64{cap: arr.len}
		for item in arr {
			vals_ms << item.f64()
		}
		summary := summarize_ms(vals_ms)
		mut mib_per_sec := ?f64(none)
		if med := summary.median_ms {
			if med > 0.0 {
				bytes := (meta['bytes'] or { json2.Any(0) }).i64()
				mib_per_sec = round3((f64(bytes) / f64(1024 * 1024)) / (med / 1000.0))
			}
		}
		cls := if summary.n > 0 {
			Classification.pass.code()
		} else {
			Classification.invalid_measurement.code()
		}
		mut wl := summary.to_map()
		wl['classification'] = json2.Any(cls)
		wl['bytes'] = meta['bytes'] or { json2.Any(0) }
		wl['mib'] = meta['mib'] or { json2.Any(0.0) }
		wl['sha256'] = meta['sha256'] or { json2.Any('') }
		wl['median_mib_per_sec'] = opt_f64_any(mib_per_sec)
		workloads[name] = json2.Any(wl)
	}
	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['method'] = json2.Any('live_pty_dsr_5n_sync')
	out['workloads'] = json2.Any(workloads)
	return out
}

pub fn measure_terminal_memory(adapter &TerminalAdapter, config_path string, scrollback_path string, work_dir string, idle_settle_ms int, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	mem_dir := os.join_path(work_dir, 'mem_${adapter.terminal_id}_${os.file_name(scrollback_path)}')
	os.mkdir_all(mem_dir) or {}
	idle_ready := os.join_path(mem_dir, 'idle.ready')
	go_scroll := os.join_path(mem_dir, 'go.scroll')
	scroll_ready := os.join_path(mem_dir, 'scroll.ready')
	done_flag := os.join_path(mem_dir, 'done.flag')
	for f in [idle_ready, go_scroll, scroll_ready, done_flag] {
		if os.exists(f) {
			os.rm(f) or {}
		}
	}

	driver_cmd := prepare_self_driver_cmd(work_dir)
	mut child_cmd := driver_cmd.clone()
	child_cmd << ['--internal-pty-mem', mem_dir, scrollback_path, '${idle_settle_ms}']
	cmd := adapter.build_launch_cmd(child_cmd, config_path, '') or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		return out
	}

	mut p := os.new_process(cmd[0])
	p.set_args(cmd[1..])
	apply_adapter_env(mut p, adapter, config_path)
	p.set_redirect_stdio()
	p.run()
	defer {
		if p.is_alive() {
			p.signal_kill()
			p.wait()
		}
		p.close()
	}

	sw := time.new_stopwatch()
	for !os.exists(idle_ready) && p.is_alive() && sw.elapsed().seconds() < timeout_sec {
		time.sleep(50 * time.millisecond)
	}
	if !os.exists(idle_ready) {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id} did not reach idle_ready')
		out['idle'] = json2.Any(json2.Null{})
		out['post_100k_scrollback'] = json2.Any(json2.Null{})
		return out
	}
	idle_snap := sample_process_tree(p.pid, '', '/proc')
	os.write_file(go_scroll, 'go\n') or {}

	scroll_deadline := math.max(timeout_sec, 180.0)
	for !os.exists(scroll_ready) && p.is_alive() && sw.elapsed().seconds() < scroll_deadline {
		time.sleep(50 * time.millisecond)
	}
	if !os.exists(scroll_ready) {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id} did not finish scrollback')
		out['idle'] = json2.Any(idle_snap)
		out['post_100k_scrollback'] = json2.Any(json2.Null{})
		return out
	}
	drain_txt := (os.read_file(scroll_ready) or { '' }).trim_space()
	mut drain_ms := ?f64(none)
	if drain_txt != '' {
		drain_ms = round3(drain_txt.f64())
	}
	scroll_snap := sample_process_tree(p.pid, '', '/proc')
	os.write_file(done_flag, 'done\n') or {}
	sw_wait := time.new_stopwatch()
	for p.is_alive() && sw_wait.elapsed().seconds() < 10.0 {
		time.sleep(25 * time.millisecond)
	}
	if p.is_alive() {
		p.signal_term()
	}
	p.wait()

	mut delta_rss := ?i64(none)
	mut delta_pss := ?i64(none)
	ir := idle_snap['total_rss_kb'] or { json2.Any(json2.Null{}) }
	sr := scroll_snap['total_rss_kb'] or { json2.Any(json2.Null{}) }
	if !(ir is json2.Null) && !(sr is json2.Null) {
		delta_rss = sr.i64() - ir.i64()
	}
	ip := idle_snap['total_pss_kb'] or { json2.Any(json2.Null{}) }
	sp := scroll_snap['total_pss_kb'] or { json2.Any(json2.Null{}) }
	if !(ip is json2.Null) && !(sp is json2.Null) {
		delta_pss = sp.i64() - ip.i64()
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['drain_ms'] = opt_f64_any(drain_ms)
	out['idle'] = json2.Any(idle_snap)
	out['post_100k_scrollback'] = json2.Any(scroll_snap)
	out['scrollback_delta_rss_kb'] = opt_i64_any(delta_rss)
	out['scrollback_delta_pss_kb'] = opt_i64_any(delta_pss)
	return out
}

pub fn measure_terminal_idle_power(adapter &TerminalAdapter, config_path string, work_dir string, idle_settle_ms int, window_sec f64, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	idle_dir := os.join_path(work_dir, 'idle_power_${adapter.terminal_id}')
	os.mkdir_all(idle_dir) or {}
	ready_flag := os.join_path(idle_dir, 'idle_power.ready')
	done_flag := os.join_path(idle_dir, 'idle_power.done')
	for f in [ready_flag, done_flag] {
		if os.exists(f) {
			os.rm(f) or {}
		}
	}
	driver_cmd := prepare_self_driver_cmd(work_dir)
	mut child_cmd := driver_cmd.clone()
	child_cmd << ['--internal-pty-idle', idle_dir, '${idle_settle_ms}']
	cmd := adapter.build_launch_cmd(child_cmd, config_path, '') or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		return out
	}

	mut p := os.new_process(cmd[0])
	p.set_args(cmd[1..])
	apply_adapter_env(mut p, adapter, config_path)
	p.set_redirect_stdio()
	p.run()
	defer {
		if p.is_alive() {
			p.signal_kill()
			p.wait()
		}
		p.close()
	}

	sw := time.new_stopwatch()
	for !os.exists(ready_flag) && p.is_alive() && sw.elapsed().seconds() < timeout_sec {
		time.sleep(50 * time.millisecond)
	}
	if !os.exists(ready_flag) {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id} did not reach idle_power ready')
		return out
	}
	activity := measure_idle_activity(p.pid, window_sec)
	os.write_file(done_flag, 'done\n') or {}
	sw_wait := time.new_stopwatch()
	for p.is_alive() && sw_wait.elapsed().seconds() < 10.0 {
		time.sleep(25 * time.millisecond)
	}
	if p.is_alive() {
		p.signal_term()
	}
	p.wait()
	return activity
}

pub fn check_scrollback_tier_safety(lines int, env_info map[string]json2.Any, work_dir string) (bool, ?string) {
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
	cg := (env_info['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if v := cg['memory_max_bytes'] {
		if !(v is json2.Null) {
			cg_max = v.i64()
		}
	}

	mut effective_mem := ?i64(none)
	if ra := ram_avail {
		if cm := cg_max {
			effective_mem = math.min(ra, cm)
		} else {
			effective_mem = ra
		}
	} else if cm := cg_max {
		effective_mem = cm
	}

	// Uncompressed live terminal grids typically retain ~2 KiB/line with cell attributes;
	// keep 10M-line scrollback tiers safely gated to avoid OOM on 16 GiB CI VMs.
	req_bytes := math.max(i64(64) * 1024 * 1024, i64(lines) * 2048)
	if eff := effective_mem {
		if eff < req_bytes {
			eff_mib := round_places(f64(eff) / f64(1024 * 1024), 1)
			req_mib := round_places(f64(req_bytes) / f64(1024 * 1024), 1)
			return false, 'insufficient effective memory (${eff_mib} MiB < required ${req_mib} MiB for ${lines} lines)'
		}
	}
	_ = work_dir
	return true, none
}

pub fn measure_terminal_scrollback_scaling(adapter &TerminalAdapter, work_dir string, env_info map[string]json2.Any, tiers []int, cols int, rows int, seed u32, idle_settle_ms int) map[string]json2.Any {
	mut results := map[string]json2.Any{}
	for lines in tiers {
		key := '${lines}'
		safe, reason := check_scrollback_tier_safety(lines, env_info, work_dir)
		if !safe {
			mut entry := map[string]json2.Any{}
			entry['lines'] = json2.Any(lines)
			entry['status'] = json2.Any('blocked')
			entry['classification'] = json2.Any(Classification.blocked.code())
			entry['skip_reason'] = opt_str_any(reason)
			results[key] = json2.Any(entry)
			continue
		}
		if adapter.terminal_id == 'st' {
			mut entry := map[string]json2.Any{}
			entry['lines'] = json2.Any(lines)
			entry['status'] = json2.Any('unsupported')
			entry['classification'] = json2.Any(Classification.unsupported.code())
			entry['skip_reason'] = json2.Any('suckless st intentionally omits built-in scrollback without patches or tmux')
			results[key] = json2.Any(entry)
			continue
		}
		if adapter.terminal_id == 'alacritty' && lines > 100_000 {
			mut entry := map[string]json2.Any{}
			entry['lines'] = json2.Any(lines)
			entry['status'] = json2.Any('unsupported')
			entry['classification'] = json2.Any(Classification.unsupported.code())
			entry['skip_reason'] = json2.Any('alacritty [scrolling] history is capped at 100000 lines')
			results[key] = json2.Any(entry)
			continue
		}
		cfg := adapter.build_config(work_dir, cols, rows, lines) or {
			mut entry := map[string]json2.Any{}
			entry['lines'] = json2.Any(lines)
			entry['status'] = json2.Any('failed')
			entry['classification'] = json2.Any(Classification.fail.code())
			entry['skip_reason'] = json2.Any(err.msg())
			results[key] = json2.Any(entry)
			continue
		}
		scroll_file := os.join_path(work_dir, 'scrollback_${lines}.bin')
		if !os.exists(scroll_file) {
			_ = write_scrollback_lines(scroll_file, lines, seed, 10_000) or {
				mut entry := map[string]json2.Any{}
				entry['lines'] = json2.Any(lines)
				entry['status'] = json2.Any('failed')
				entry['classification'] = json2.Any(Classification.fail.code())
				entry['skip_reason'] = json2.Any(err.msg())
				results[key] = json2.Any(entry)
				continue
			}
		}
		mem := measure_terminal_memory(adapter, cfg, scroll_file, work_dir, idle_settle_ms,
			if lines >= 1_000_000 { 180.0 } else { 120.0 })
		if (mem['status'] or { json2.Any('') }).str() != 'ok' {
			mut entry := map[string]json2.Any{}
			entry['lines'] = json2.Any(lines)
			entry['status'] = mem['status'] or { json2.Any('failed') }
			entry['classification'] = mem['classification'] or { json2.Any(Classification.fail.code()) }
			entry['skip_reason'] = mem['skip_reason'] or { json2.Any('scrollback failed') }
			results[key] = json2.Any(entry)
			continue
		}

		post := (mem['post_100k_scrollback'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		mut bpl_rss := ?f64(none)
		mut bpl_pss := ?f64(none)
		dr := mem['scrollback_delta_rss_kb'] or { json2.Any(json2.Null{}) }
		dp := mem['scrollback_delta_pss_kb'] or { json2.Any(json2.Null{}) }
		if !(dr is json2.Null) && lines > 0 {
			bpl_rss = round_places((f64(dr.i64()) * 1024.0) / f64(lines), 2)
		}
		if !(dp is json2.Null) && lines > 0 {
			bpl_pss = round_places((f64(dp.i64()) * 1024.0) / f64(lines), 2)
		}
		mut entry := map[string]json2.Any{}
		entry['lines'] = json2.Any(lines)
		entry['status'] = json2.Any('ok')
		entry['classification'] = json2.Any(Classification.pass.code())
		entry['drain_ms'] = mem['drain_ms'] or { json2.Any(json2.Null{}) }
		entry['idle'] = mem['idle'] or { json2.Any(json2.Null{}) }
		entry['post_scrollback'] = json2.Any(post)
		entry['rss_mib'] = post['total_rss_mib'] or { json2.Any(json2.Null{}) }
		entry['pss_mib'] = post['total_pss_mib'] or { json2.Any(json2.Null{}) }
		entry['delta_rss_kb'] = dr
		entry['delta_pss_kb'] = dp
		entry['bytes_per_line_rss'] = opt_f64_any(bpl_rss)
		entry['bytes_per_line_pss'] = opt_f64_any(bpl_pss)
		results[key] = json2.Any(entry)
	}
	return results
}

pub fn measure_terminal_first_frame(adapter &TerminalAdapter, config_path string, work_dir string, runs int, warmup int, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if !adapter.supports_screenshot() {
		out['status'] = json2.Any('unsupported')
		out['classification'] = json2.Any(Classification.unsupported.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id} has no CLI --screenshot first-frame hook')
		out['distribution'] = summarize_ms([]f64{}).to_any()
		return out
	}
	if adapter.binary_path == none {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id} binary missing')
		out['distribution'] = summarize_ms([]f64{}).to_any()
		return out
	}

	clock_cmd := prepare_clock_helper(work_dir)
	prev_settle := os.getenv_opt('SCREENSHOT_SETTLE_SECONDS')
	os.setenv('SCREENSHOT_SETTLE_SECONDS', '0', true)
	defer {
		if ps := prev_settle {
			os.setenv('SCREENSHOT_SETTLE_SECONDS', ps, true)
		} else {
			os.unsetenv('SCREENSHOT_SETTLE_SECONDS')
		}
	}

	mut samples_ms := []f64{}
	total := math.max(0, warmup) + math.max(1, runs)
	for idx in 0 .. total {
		png_path := os.join_path(work_dir, 'first_frame_${adapter.terminal_id}_${idx}.png')
		sentinel := os.join_path(work_dir, 'ff_sentinel_${adapter.terminal_id}_${idx}.txt')
		for p_path in [png_path, sentinel] {
			if os.exists(p_path) {
				os.rm(p_path) or {}
			}
		}
		mut child_cmd := clock_cmd.clone()
		child_cmd << sentinel
		cmd := adapter.build_screenshot_cmd(png_path, child_cmd, config_path) or {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.fail.code())
			out['skip_reason'] = json2.Any(err.msg())
			out['distribution'] = summarize_ms(samples_ms).to_any()
			return out
		}
		sw := time.new_stopwatch()
		mut p := os.new_process(cmd[0])
		p.set_args(cmd[1..])
		p.set_redirect_stdio()
		p.run()
		mut timed_out := false
		for p.is_alive() {
			if sw.elapsed().seconds() >= timeout_sec {
				timed_out = true
				break
			}
			time.sleep(5 * time.millisecond)
		}
		if timed_out {
			p.signal_kill()
			p.wait()
			p.close()
			out['status'] = json2.Any('blocked')
			out['classification'] = json2.Any(Classification.blocked.code())
			out['skip_reason'] = json2.Any('${adapter.terminal_id} --screenshot timed out after ${timeout_sec}s')
			out['distribution'] = summarize_ms(samples_ms).to_any()
			return out
		}
		err_txt := p.stderr_slurp()
		p.wait()
		elapsed_ms := f64(sw.elapsed().microseconds()) / 1000.0
		rc := p.code
		p.close()
		if rc != 0 || !os.is_file(png_path) {
			trimmed := err_txt.trim_space()
			msg := if trimmed.len > 240 { trimmed[..240] } else { trimmed }
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.fail.code())
			out['skip_reason'] = json2.Any('${adapter.terminal_id} --screenshot exited ${rc}: ${msg}')
			out['distribution'] = summarize_ms(samples_ms).to_any()
			return out
		}
		hdr := os.read_bytes(png_path) or { []u8{} }
		png_magic := [u8(0x89), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
		if hdr.len < 8 || hdr[..8] != png_magic {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['skip_reason'] = json2.Any('${adapter.terminal_id} --screenshot output is not a valid PNG')
			out['distribution'] = summarize_ms(samples_ms).to_any()
			return out
		}
		if idx >= math.max(0, warmup) {
			samples_ms << elapsed_ms
		}
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['method'] = json2.Any('witty_screenshot_offscreen_png')
	out['distribution'] = summarize_ms(samples_ms).to_any()
	return out
}

pub fn summarize_frame_pacing(frame_intervals_ms []f64, target_hz f64, input_to_photon_ms []f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if frame_intervals_ms.len == 0 {
		out['status'] = json2.Any('invalid')
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('no frame interval samples provided')
		out['target_hz'] = json2.Any(target_hz)
		out['jank_pct'] = json2.Any(json2.Null{})
		out['frame_intervals'] = summarize_ms([]f64{}).to_any()
		out['input_to_photon'] = summarize_ms([]f64{}).to_any()
		return out
	}
	dist := summarize_ms(frame_intervals_ms)
	budget_ms := 1000.0 / math.max(1.0, target_hz)
	mut jank := 0
	for v in frame_intervals_ms {
		if v > (1.5 * budget_ms) {
			jank++
		}
	}
	jank_pct := round3((f64(jank) / f64(frame_intervals_ms.len)) * 100.0)
	itp := summarize_ms(input_to_photon_ms)
	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['target_hz'] = json2.Any(target_hz)
	out['frame_budget_ms'] = json2.Any(round3(budget_ms))
	out['jank_pct'] = json2.Any(jank_pct)
	out['frame_intervals'] = dist.to_any()
	out['input_to_photon'] = itp.to_any()
	return out
}

pub fn measure_terminal_frame_pacing(adapter &TerminalAdapter, display map[string]json2.Any, frame_trace_path string, target_hz f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if frame_trace_path != '' && os.is_file(frame_trace_path) {
		txt := os.read_file(frame_trace_path) or { '' }
		if parsed := json2.decode[json2.Any](txt) {
			mp := parsed.as_map()
			fi_arr := (mp['frame_intervals_ms'] or { json2.Any([]json2.Any{}) }).as_array()
			mut intervals := []f64{cap: fi_arr.len}
			for item in fi_arr {
				intervals << item.f64()
			}
			itp_arr := (mp['input_to_photon_ms'] or { json2.Any([]json2.Any{}) }).as_array()
			mut itp := []f64{cap: itp_arr.len}
			for item in itp_arr {
				itp << item.f64()
			}
			if intervals.len > 0 {
				hz := if th := mp['target_hz'] { th.f64() } else { target_hz }
				mut res := summarize_frame_pacing(intervals, hz, itp)
				res['method'] = mp['method'] or { json2.Any('frame_trace_hook') }
				return res
			}
		} else {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['skip_reason'] = json2.Any('corrupt frame trace ${frame_trace_path}')
			out['target_hz'] = json2.Any(target_hz)
			out['jank_pct'] = json2.Any(json2.Null{})
			out['frame_intervals'] = summarize_ms([]f64{}).to_any()
			out['input_to_photon'] = summarize_ms([]f64{}).to_any()
			return out
		}
	}

	gui_ok := (display['gui_window_available'] or {
		display['available'] or { json2.Any(false) }
	}).bool()
	if !gui_ok {
		out['status'] = json2.Any('blocked')
		out['classification'] = json2.Any(Classification.blocked.code())
		out['skip_reason'] = display['reason'] or {
			json2.Any('GUI display unavailable for live frame pacing')
		}
		out['target_hz'] = json2.Any(target_hz)
		out['jank_pct'] = json2.Any(json2.Null{})
		out['frame_intervals'] = summarize_ms([]f64{}).to_any()
		out['input_to_photon'] = summarize_ms([]f64{}).to_any()
		return out
	}
	if (display['software_gl'] or { json2.Any(false) }).bool() {
		out['status'] = json2.Any('unsupported')
		out['classification'] = json2.Any(Classification.unsupported.code())
		out['skip_reason'] = json2.Any('${adapter.terminal_id}: software OpenGL / Xvfb lacks hardware vblank/swap timestamps')
		out['target_hz'] = json2.Any(target_hz)
		out['jank_pct'] = json2.Any(json2.Null{})
		out['frame_intervals'] = summarize_ms([]f64{}).to_any()
		out['input_to_photon'] = summarize_ms([]f64{}).to_any()
		return out
	}
	out['status'] = json2.Any('unsupported')
	out['classification'] = json2.Any(Classification.unsupported.code())
	out['skip_reason'] = json2.Any('${adapter.terminal_id} does not expose a native frame-pacing/input-to-photon trace hook')
	out['target_hz'] = json2.Any(target_hz)
	out['jank_pct'] = json2.Any(json2.Null{})
	out['frame_intervals'] = summarize_ms([]f64{}).to_any()
	out['input_to_photon'] = summarize_ms([]f64{}).to_any()
	return out
}

pub fn check_window_sweep_safety(window_count int, env_info map[string]json2.Any) (bool, ?string) {
	if window_count <= 0 {
		return false, 'window_count must be positive'
	}
	cg := (env_info['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if pmax_any := cg['pids_max'] {
		pmax_str := pmax_any.str().trim_space()
		if pmax_str != '' && pmax_str != 'max' && is_all_digits(pmax_str) {
			pmax := pmax_str.i64()
			// Conservative 6 threads/procs per terminal window + headroom
			needed_pids := i64(window_count) * 6 + 64
			if pmax < needed_pids {
				return false, 'cgroup pids_max (${pmax}) insufficient for ${window_count}-window scalability sweep'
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
			eff = math.min(ra, cm)
		} else {
			eff = ra
		}
	} else if cm := cg_max {
		eff = cm
	}
	req_bytes := i64(window_count) * i64(48) * 1024 * 1024 + i64(128) * 1024 * 1024
	if e := eff {
		if e < req_bytes {
			return false, 'effective memory (${round_places(f64(e) / f64(1024 * 1024), 1)} MiB) insufficient for ${window_count}-window sweep'
		}
	}
	return true, none
}

fn measure_footclient_once(footclient_bin string, sock_path string, clock_cmd []string, sentinel string, timeout_sec f64) !f64 {
	if os.exists(sentinel) {
		os.rm(sentinel) or {}
	}
	mut args := ['--server-socket=${sock_path}']
	args << clock_cmd
	args << sentinel
	t0_ns := monotonic_now_ns()
	mut p := os.new_process(footclient_bin)
	p.set_args(args)
	p.set_redirect_stdio()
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
		p.signal_kill()
		p.wait()
		p.close()
		return error('footclient timed out after ${timeout_sec}s')
	}
	err_txt := p.stderr_slurp()
	p.wait()
	t_exit_ns := monotonic_now_ns()
	rc := p.code
	p.close()
	if rc != 0 {
		return error('footclient exited ${rc}: ${err_txt.trim_space()}')
	}
	mut ready_ms := f64(t_exit_ns - t0_ns) / 1e6
	if os.is_file(sentinel) {
		txt := (os.read_file(sentinel) or { '' }).trim_space()
		if is_all_digits(txt) {
			t_ready := txt.i64()
			if t_ready >= t0_ns && t_ready <= t_exit_ns {
				ready_ms = f64(t_ready - t0_ns) / 1e6
			}
		}
	}
	return ready_ms
}

pub fn measure_foot_server_client(foot_bin string, footclient_bin string, config_path string, work_dir string, env_info map[string]json2.Any, sweep_counts []int, sub_runs int, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if foot_bin == '' || !os.is_file(foot_bin) || footclient_bin == '' || !os.is_file(footclient_bin) {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('foot or footclient binary missing for server/client benchmark')
		return out
	}

	sock_path := os.join_path(work_dir, 'foot-bench-${os.getpid()}.sock')
	if os.exists(sock_path) {
		os.rm(sock_path) or {}
	}
	target_paths := resolve_binary_and_libs(foot_bin)
	if target_paths.len > 0 {
		_ = drop_file_page_cache(target_paths)
	}

	t_srv_0 := monotonic_now_ns()
	mut srv := os.new_process(foot_bin)
	srv.set_args(['--server=${sock_path}', '--config=${config_path}'])
	srv.set_redirect_stdio()
	srv.run()
	defer {
		if srv.is_alive() {
			srv.signal_term()
			sw_stop := time.new_stopwatch()
			for srv.is_alive() && sw_stop.elapsed().seconds() < 3.0 {
				time.sleep(25 * time.millisecond)
			}
			if srv.is_alive() {
				srv.signal_kill()
			}
			srv.wait()
		}
		srv.close()
		if os.exists(sock_path) {
			os.rm(sock_path) or {}
		}
	}

	sw_srv := time.new_stopwatch()
	for srv.is_alive() && !os.exists(sock_path) && sw_srv.elapsed().seconds() < timeout_sec {
		time.sleep(5 * time.millisecond)
	}
	if !srv.is_alive() || !os.exists(sock_path) {
		err_out := srv.stderr_slurp()
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('foot --server failed to bind ${sock_path}: ${err_out.trim_space()}')
		return out
	}
	srv_init_ms := f64(monotonic_now_ns() - t_srv_0) / 1e6
	daemon_idle := sample_process_tree(srv.pid, '', '/proc')
	daemon_idle_rss := (daemon_idle['total_rss_kb'] or { json2.Any(0) }).i64()

	clock_cmd := prepare_clock_helper(work_dir)

	first_ms := measure_footclient_once(footclient_bin, sock_path, clock_cmd, os.join_path(work_dir,
		'fc-first.txt'), timeout_sec) or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		return out
	}
	mut sub_ms := []f64{}
	for idx in 0 .. math.max(1, sub_runs) {
		ms := measure_footclient_once(footclient_bin, sock_path, clock_cmd, os.join_path(work_dir,
			'fc-sub-${idx}.txt'), timeout_sec) or {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.fail.code())
			out['skip_reason'] = json2.Any(err.msg())
			return out
		}
		sub_ms << ms
	}

	mut sweep := map[string]json2.Any{}
	mut rep_total_rss := map[string]json2.Any{}
	for n_win in sweep_counts {
		wkey := '${n_win}'
		safe, s_rsn := check_window_sweep_safety(n_win, env_info)
		if !safe {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('blocked')
			sw_entry['classification'] = json2.Any(Classification.blocked.code())
			sw_entry['skip_reason'] = opt_str_any(s_rsn)
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}
		sweep_dir := os.join_path(work_dir, 'sweep_${n_win}')
		os.mkdir_all(sweep_dir) or {}
		done_flag := os.join_path(sweep_dir, 'idle_power.done')
		if os.exists(done_flag) {
			os.rm(done_flag) or {}
		}

		mut clients := []&os.Process{cap: n_win}
		mut spawn_lat := []f64{}
		mut spawn_err := ?string(none)
		driver_cmd := prepare_self_driver_cmd(work_dir)
		for wi in 0 .. n_win {
			win_dir := os.join_path(sweep_dir, 'w${wi}')
			os.mkdir_all(win_dir) or {}
			ready_f := os.join_path(win_dir, 'idle_power.ready')
			mut c_args := ['--server-socket=${sock_path}']
			c_args << driver_cmd
			c_args << ['--internal-pty-idle', win_dir, '150']
			t_w := time.new_stopwatch()
			mut cp := os.new_process(footclient_bin)
			cp.set_args(c_args)
			cp.set_redirect_stdio()
			cp.run()
			clients << cp
			for cp.is_alive() && !os.exists(ready_f) && t_w.elapsed().seconds() < 15.0 {
				time.sleep(10 * time.millisecond)
			}
			spawn_lat << f64(t_w.elapsed().microseconds()) / 1000.0
			if !os.exists(ready_f) {
				spawn_err = 'window ${wi}/${n_win} failed to reach ready state'
				break
			}
		}

		daemon_snap := sample_process_tree(srv.pid, '', '/proc')
		mut clients_rss_kb := i64(0)
		mut clients_pss_kb := i64(0)
		mut has_clients_pss := true
		for cp in clients {
			csnap := sample_process_tree(cp.pid, '', '/proc')
			cr := csnap['total_rss_kb'] or { json2.Any(json2.Null{}) }
			if !(cr is json2.Null) {
				clients_rss_kb += cr.i64()
			}
			cpss := csnap['total_pss_kb'] or { json2.Any(json2.Null{}) }
			if cpss is json2.Null {
				has_clients_pss = false
			} else {
				clients_pss_kb += cpss.i64()
			}
		}
		for wi in 0 .. clients.len {
			os.write_file(os.join_path(sweep_dir, 'w${wi}', 'idle_power.done'), 'done\n') or {}
		}
		for mut cp in clients {
			if cp.is_alive() {
				sw_c := time.new_stopwatch()
				for cp.is_alive() && sw_c.elapsed().seconds() < 5.0 {
					time.sleep(15 * time.millisecond)
				}
				if cp.is_alive() {
					cp.signal_term()
				}
			}
			cp.wait()
			cp.close()
		}

		if se := spawn_err {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('failed')
			sw_entry['classification'] = json2.Any(Classification.fail.code())
			sw_entry['skip_reason'] = json2.Any(se)
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}

		d_rss := (daemon_snap['total_rss_kb'] or { json2.Any(0) }).i64()
		tot_rss := d_rss + clients_rss_kb
		marg_rss := f64(tot_rss - daemon_idle_rss) / f64(n_win)
		d_pss_any := daemon_snap['total_pss_kb'] or { json2.Any(json2.Null{}) }
		mut tot_pss := ?i64(none)
		if !(d_pss_any is json2.Null) && has_clients_pss {
			tot_pss = d_pss_any.i64() + clients_pss_kb
		}

		mut rss_breakdown := map[string]json2.Any{}
		rss_breakdown['daemon_rss_kb'] = json2.Any(d_rss)
		rss_breakdown['daemon_rss_mib'] = json2.Any(round3(f64(d_rss) / 1024.0))
		rss_breakdown['daemon_pss_kb'] = d_pss_any
		rss_breakdown['daemon_pss_mib'] = daemon_snap['total_pss_mib'] or { json2.Any(json2.Null{}) }
		rss_breakdown['clients_rss_kb'] = json2.Any(clients_rss_kb)
		rss_breakdown['clients_rss_mib'] = json2.Any(round3(f64(clients_rss_kb) / 1024.0))
		rss_breakdown['clients_pss_kb'] = if has_clients_pss {
			json2.Any(clients_pss_kb)
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['clients_pss_mib'] = if has_clients_pss {
			json2.Any(round3(f64(clients_pss_kb) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['total_rss_kb'] = json2.Any(tot_rss)
		rss_breakdown['total_rss_mib'] = json2.Any(round3(f64(tot_rss) / 1024.0))
		rss_breakdown['total_pss_kb'] = opt_i64_any(tot_pss)
		rss_breakdown['total_pss_mib'] = if tp := tot_pss {
			json2.Any(round3(f64(tp) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['amortized_marginal_rss_kb'] = json2.Any(round3(marg_rss))
		rss_breakdown['amortized_marginal_rss_mib'] = json2.Any(round3(marg_rss / 1024.0))

		if rep_total_rss.len == 0 || n_win == 1 {
			rep_total_rss = rss_breakdown.clone()
		}
		mut sw_entry := map[string]json2.Any{}
		sw_entry['window_count'] = json2.Any(n_win)
		sw_entry['status'] = json2.Any('ok')
		sw_entry['classification'] = json2.Any(Classification.pass.code())
		sw_entry['server_total_rss'] = json2.Any(rss_breakdown)
		sw_entry['spawn_latency'] = summarize_ms(spawn_lat).to_any()
		sweep[wkey] = json2.Any(sw_entry)
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['server_binary'] = json2.Any(foot_bin)
	out['client_binary'] = json2.Any(footclient_bin)
	out['server_cold_init'] = summarize_ms([srv_init_ms]).to_any()
	out['client_first_window'] = summarize_ms([first_ms]).to_any()
	out['client_subsequent_window'] = summarize_ms(sub_ms).to_any()
	out['server_total_rss'] = json2.Any(rep_total_rss)
	out['window_scalability_sweep'] = json2.Any(sweep)
	return out
}

fn measure_witty_client_once(witty_bin string, wittyclient_bin string, sock_path string, use_socket_flag bool, ipc_class string, xdg_runtime string, xdg_config string, clock_cmd []string, sentinel string, timeout_sec f64) !f64 {
	if os.exists(sentinel) {
		os.rm(sentinel) or {}
	}
	use_wittyclient := wittyclient_bin != '' && os.is_file(wittyclient_bin)
	exec_bin := if use_wittyclient { wittyclient_bin } else { witty_bin }
	mut args := []string{}
	if !use_wittyclient {
		args << '+new-window'
	}
	if use_socket_flag && sock_path != '' {
		args << '--socket=${sock_path}'
	}
	args << '--class=${ipc_class}'
	args << '-e'
	args << clock_cmd
	args << sentinel
	client_label := if use_wittyclient { 'wittyclient' } else { 'witty +new-window' }
	t0_ns := monotonic_now_ns()
	mut p := os.new_process(exec_bin)
	p.use_pgroup = true
	p.set_args(args)
	mut env := os.environ()
	if !use_socket_flag {
		env['XDG_RUNTIME_DIR'] = xdg_runtime
	}
	env['XDG_CONFIG_HOME'] = xdg_config
	p.set_environment(env)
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
		return error('${client_label} client timed out after ${timeout_sec}s')
	}
	err_txt := p.stderr_slurp()
	p.wait()
	rc := p.code
	p.close()
	if rc != 0 {
		return error('${client_label} exited ${rc}: ${err_txt.trim_space()}')
	}
	for !os.exists(sentinel) && sw.elapsed().seconds() < timeout_sec {
		time.sleep(2 * time.millisecond)
	}
	if !os.exists(sentinel) {
		return error('${client_label} child failed to emit ready sentinel ${sentinel}')
	}
	t_exit_ns := monotonic_now_ns()
	mut ready_ms := f64(t_exit_ns - t0_ns) / 1e6
	txt := (os.read_file(sentinel) or { '' }).trim_space()
	if is_all_digits(txt) {
		t_ready := txt.i64()
		if t_ready >= t0_ns && t_ready <= t_exit_ns {
			ready_ms = f64(t_ready - t0_ns) / 1e6
		}
	}
	return ready_ms
}

fn split_tree_daemon_vs_children(snap map[string]json2.Any, daemon_pid int) (i64, ?i64, ?i64, i64, ?i64, ?i64) {
	mut d_rss := i64(0)
	mut d_pss := i64(0)
	mut d_uss := i64(0)
	mut has_d_pss := false
	mut has_d_uss := false
	mut c_rss := i64(0)
	mut c_pss := i64(0)
	mut c_uss := i64(0)
	mut has_c_pss := true
	mut has_c_uss := true
	mut saw_children := false

	for p_any in (snap['processes'] or { json2.Any([]json2.Any{}) }).as_array() {
		pm := p_any.as_map()
		pid := (pm['pid'] or { json2.Any(0) }).int()
		r_val := (pm['rss_kb'] or { json2.Any(0) }).i64()
		pss_any := pm['pss_kb'] or { json2.Any(json2.Null{}) }
		uss_any := pm['uss_kb'] or { json2.Any(json2.Null{}) }
		if pid == daemon_pid {
			d_rss += r_val
			if !(pss_any is json2.Null) {
				d_pss += pss_any.i64()
				has_d_pss = true
			}
			if !(uss_any is json2.Null) {
				d_uss += uss_any.i64()
				has_d_uss = true
			}
		} else {
			saw_children = true
			c_rss += r_val
			if pss_any is json2.Null {
				has_c_pss = false
			} else {
				c_pss += pss_any.i64()
			}
			if uss_any is json2.Null {
				has_c_uss = false
			} else {
				c_uss += uss_any.i64()
			}
		}
	}
	dp := if has_d_pss { ?i64(d_pss) } else { none }
	du := if has_d_uss { ?i64(d_uss) } else { none }
	cp := if saw_children && has_c_pss {
		?i64(c_pss)
	} else if !saw_children {
		?i64(0)
	} else {
		none
	}
	cu := if saw_children && has_c_uss {
		?i64(c_uss)
	} else if !saw_children {
		?i64(0)
	} else {
		none
	}
	return d_rss, dp, du, c_rss, cp, cu
}

pub fn measure_witty_server_client(witty_bin string, config_path string, work_dir string, env_info map[string]json2.Any, sweep_counts []int, sub_runs int, timeout_sec f64) map[string]json2.Any {
	return measure_witty_server_client_with_client(witty_bin, '', config_path, work_dir,
		env_info, sweep_counts, sub_runs, timeout_sec)
}

pub fn measure_witty_server_client_with_client(witty_bin string, wittyclient_bin string, config_path string, work_dir string, env_info map[string]json2.Any, sweep_counts []int, sub_runs int, timeout_sec f64) map[string]json2.Any {
	mut out := probe_witty_server_capabilities(witty_bin)
	if witty_bin == '' || !os.is_file(witty_bin) {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('witty binary missing for server/client benchmark')
		return out
	}
	if !(out['supports_server'] or { json2.Any(false) }).bool() {
		return out
	}
	supports_socket := (out['supports_socket'] or { json2.Any(false) }).bool()
	use_wittyclient := wittyclient_bin != '' && os.is_file(wittyclient_bin)

	short_xr := os.join_path(os.temp_dir(), 'wxr_${os.getpid()}_${monotonic_now_ns() % 1000000}')
	xcfg := os.join_path(work_dir, 'w_xcfg')
	os.mkdir_all(short_xr) or {}
	os.chmod(short_xr, 0o700) or {}
	os.mkdir_all(xcfg) or {}
	os.chmod(xcfg, 0o700) or {}
	defer {
		os.rmdir_all(short_xr) or {}
	}

	ipc_class := 'com.witty_terminal.bench_${os.getpid()}'
	sock_path := os.join_path(short_xr, 'witty', '${ipc_class}.sock')
	os.mkdir_all(os.dir(sock_path)) or {}
	os.chmod(os.dir(sock_path), 0o700) or {}
	if os.exists(sock_path) {
		os.rm(sock_path) or {}
	}

	target_paths := resolve_binary_and_libs(witty_bin)
	if target_paths.len > 0 {
		_ = drop_file_page_cache(target_paths)
	}
	sleep_bin := os.find_abs_path_of_executable('sleep') or { 'sleep' }

	t_srv_0 := monotonic_now_ns()
	mut srv := os.new_process(witty_bin)
	srv.use_pgroup = true
	mut srv_args := ['--server']
	if supports_socket {
		srv_args << '--socket=${sock_path}'
	}
	srv_args << ['--config-default-files=false', '--config-file=${config_path}',
		'--class=${ipc_class}']
	if !supports_socket {
		srv_args << ['-e', '${shell_quote_arg(sleep_bin)} 3600']
	}
	srv.set_args(srv_args)
	mut srv_env := os.environ()
	if !supports_socket {
		srv_env['XDG_RUNTIME_DIR'] = short_xr
	}
	srv_env['XDG_CONFIG_HOME'] = xcfg
	srv.set_environment(srv_env)
	srv.set_redirect_stdio()
	mark_extra_fds_cloexec()
	srv.run()
	defer {
		terminate_process_group(mut srv)
		if os.exists(sock_path) {
			os.rm(sock_path) or {}
		}
	}

	sw_srv := time.new_stopwatch()
	for srv.is_alive() && !os.exists(sock_path) && sw_srv.elapsed().seconds() < timeout_sec {
		time.sleep(5 * time.millisecond)
	}
	if !srv.is_alive() || !os.exists(sock_path) {
		err_out := srv.stderr_slurp()
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('witty --server failed to bind ${sock_path}: ${err_out.trim_space()}')
		return out
	}
	srv_init_ms := f64(monotonic_now_ns() - t_srv_0) / 1e6
	daemon_idle := sample_process_tree(srv.pid, '', '/proc')
	daemon_idle_rss := (daemon_idle['total_rss_kb'] or { json2.Any(0) }).i64()

	clock_cmd := prepare_clock_helper(work_dir)
	first_ms := measure_witty_client_once(witty_bin, wittyclient_bin, sock_path, supports_socket,
		ipc_class, short_xr, xcfg, clock_cmd, os.join_path(work_dir, 'witty-first.txt'),
		timeout_sec) or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		return out
	}

	mut sub_ms := []f64{}
	for idx in 0 .. math.max(1, sub_runs) {
		ms := measure_witty_client_once(witty_bin, wittyclient_bin, sock_path, supports_socket,
			ipc_class, short_xr, xcfg, clock_cmd, os.join_path(work_dir, 'witty-sub-${idx}.txt'),
			timeout_sec) or {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.fail.code())
			out['skip_reason'] = json2.Any(err.msg())
			return out
		}
		sub_ms << ms
	}

	mut sweep := map[string]json2.Any{}
	mut rep_total_rss := map[string]json2.Any{}
	driver_cmd := prepare_self_driver_cmd(work_dir)
	for n_win in sweep_counts {
		wkey := '${n_win}'
		safe, s_rsn := check_window_sweep_safety(n_win, env_info)
		if !safe {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('blocked')
			sw_entry['classification'] = json2.Any(Classification.blocked.code())
			sw_entry['skip_reason'] = opt_str_any(s_rsn)
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}

		sweep_dir := os.join_path(work_dir, 'witty_sweep_${n_win}')
		os.mkdir_all(sweep_dir) or {}
		mut spawn_lat := []f64{}
		mut spawn_err := ?string(none)
		mut launched := 0
		for wi in 0 .. n_win {
			win_dir := os.join_path(sweep_dir, 'w${wi}')
			os.mkdir_all(win_dir) or {}
			ready_f := os.join_path(win_dir, 'idle_power.ready')
			mut c_args := []string{}
			if !use_wittyclient {
				c_args << '+new-window'
			}
			if supports_socket {
				c_args << '--socket=${sock_path}'
			}
			c_args << '--class=${ipc_class}'
			c_args << '-e'
			c_args << driver_cmd
			c_args << ['--internal-pty-idle', win_dir, '150']
			c_exec := if use_wittyclient { wittyclient_bin } else { witty_bin }
			c_label := if use_wittyclient { 'wittyclient' } else { 'witty +new-window' }
			t_w := time.new_stopwatch()
			mut cp := os.new_process(c_exec)
			cp.use_pgroup = true
			cp.set_args(c_args)
			cp.set_environment(srv_env)
			cp.set_redirect_stdio()
			mark_extra_fds_cloexec()
			cp.run()
			for cp.is_alive() && t_w.elapsed().seconds() < 10.0 {
				time.sleep(2 * time.millisecond)
			}
			if cp.is_alive() {
				terminate_process_group(mut cp)
				spawn_err = '${c_label} timed out at window ${wi}/${n_win}'
				break
			}
			cp.wait()
			crc := cp.code
			cp.close()
			if crc != 0 {
				spawn_err = '${c_label} exited ${crc} at window ${wi}/${n_win}'
				break
			}
			launched++
			for !os.exists(ready_f) && t_w.elapsed().seconds() < 15.0 {
				time.sleep(10 * time.millisecond)
			}
			spawn_lat << f64(t_w.elapsed().microseconds()) / 1000.0
			if !os.exists(ready_f) {
				spawn_err = 'witty window ${wi}/${n_win} failed to reach ready state'
				break
			}
		}

		time.sleep(200 * time.millisecond)
		tree_snap := sample_process_tree(srv.pid, '', '/proc')
		for wi in 0 .. launched {
			os.write_file(os.join_path(sweep_dir, 'w${wi}', 'idle_power.done'), 'done\n') or {}
		}
		time.sleep(150 * time.millisecond)

		if se := spawn_err {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('failed')
			sw_entry['classification'] = json2.Any(Classification.fail.code())
			sw_entry['skip_reason'] = json2.Any(se)
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}

		d_rss, d_pss, d_uss, c_rss, c_pss, c_uss := split_tree_daemon_vs_children(tree_snap,
			srv.pid)
		tot_rss := d_rss + c_rss
		marg_rss := f64(tot_rss - daemon_idle_rss) / f64(n_win)
		mut tot_pss := ?i64(none)
		if dp := d_pss {
			if cp := c_pss {
				tot_pss = dp + cp
			}
		}
		mut tot_uss := ?i64(none)
		if du := d_uss {
			if cu := c_uss {
				tot_uss = du + cu
			}
		}

		mut rss_breakdown := map[string]json2.Any{}
		rss_breakdown['daemon_rss_kb'] = json2.Any(d_rss)
		rss_breakdown['daemon_rss_mib'] = json2.Any(round3(f64(d_rss) / 1024.0))
		rss_breakdown['daemon_pss_kb'] = opt_i64_any(d_pss)
		rss_breakdown['daemon_pss_mib'] = if dp := d_pss {
			json2.Any(round3(f64(dp) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['daemon_uss_kb'] = opt_i64_any(d_uss)
		rss_breakdown['daemon_uss_mib'] = if du := d_uss {
			json2.Any(round3(f64(du) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['clients_rss_kb'] = json2.Any(c_rss)
		rss_breakdown['clients_rss_mib'] = json2.Any(round3(f64(c_rss) / 1024.0))
		rss_breakdown['clients_pss_kb'] = opt_i64_any(c_pss)
		rss_breakdown['clients_pss_mib'] = if cp := c_pss {
			json2.Any(round3(f64(cp) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['clients_uss_kb'] = opt_i64_any(c_uss)
		rss_breakdown['clients_uss_mib'] = if cu := c_uss {
			json2.Any(round3(f64(cu) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['total_rss_kb'] = json2.Any(tot_rss)
		rss_breakdown['total_rss_mib'] = json2.Any(round3(f64(tot_rss) / 1024.0))
		rss_breakdown['total_pss_kb'] = opt_i64_any(tot_pss)
		rss_breakdown['total_pss_mib'] = if tp := tot_pss {
			json2.Any(round3(f64(tp) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['total_uss_kb'] = opt_i64_any(tot_uss)
		rss_breakdown['total_uss_mib'] = if tu := tot_uss {
			json2.Any(round3(f64(tu) / 1024.0))
		} else {
			json2.Any(json2.Null{})
		}
		rss_breakdown['amortized_marginal_rss_kb'] = json2.Any(round3(marg_rss))
		rss_breakdown['amortized_marginal_rss_mib'] = json2.Any(round3(marg_rss / 1024.0))

		if rep_total_rss.len == 0 || n_win == 1 {
			rep_total_rss = rss_breakdown.clone()
		}
		mut sw_entry := map[string]json2.Any{}
		sw_entry['window_count'] = json2.Any(n_win)
		sw_entry['status'] = json2.Any('ok')
		sw_entry['classification'] = json2.Any(Classification.pass.code())
		sw_entry['server_total_rss'] = json2.Any(rss_breakdown)
		sw_entry['spawn_latency'] = summarize_ms(spawn_lat).to_any()
		sweep[wkey] = json2.Any(sw_entry)
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['server_binary'] = json2.Any(witty_bin)
	out['client_binary'] = json2.Any(if use_wittyclient { wittyclient_bin } else { witty_bin })
	out['client_mode'] = json2.Any(if use_wittyclient { 'wittyclient' } else { 'witty +new-window' })
	out['ipc_class'] = json2.Any(ipc_class)
	out['server_cold_init'] = summarize_ms([srv_init_ms]).to_any()
	out['client_first_window'] = summarize_ms([first_ms]).to_any()
	out['client_subsequent_window'] = summarize_ms(sub_ms).to_any()
	out['server_total_rss'] = json2.Any(rep_total_rss)
	out['window_scalability_sweep'] = json2.Any(sweep)
	return out
}

fn run_cmd_wait_exit(argv []string) int {
	if argv.len == 0 {
		return 1
	}
	exe := os.find_abs_path_of_executable(argv[0]) or { return 127 }
	mut p := os.new_process(exe)
	if argv.len > 1 {
		p.set_args(argv[1..])
	}
	mark_extra_fds_cloexec()
	p.run()
	p.wait()
	rc := p.code
	p.close()
	return rc
}

fn measure_tmux_window_once(tmux_bin string, sock string, clock_cmd []string, sentinel string, timeout_sec f64) !f64 {
	if os.exists(sentinel) {
		os.rm(sentinel) or {}
	}
	mut child_parts := []string{cap: clock_cmd.len + 1}
	for c in clock_cmd {
		child_parts << shell_quote_arg(c)
	}
	child_parts << shell_quote_arg(sentinel)
	pane_cmd := child_parts.join(' ')

	t0_ns := monotonic_now_ns()
	rc := run_cmd_wait_exit([tmux_bin, '-L', sock, 'new-window', '-t', 'keepalive',
		pane_cmd])
	if rc != 0 {
		return error('tmux new-window exited ${rc}')
	}
	sw := time.new_stopwatch()
	for !os.is_file(sentinel) && sw.elapsed().seconds() < timeout_sec {
		time.sleep(2 * time.millisecond)
	}
	if !os.is_file(sentinel) {
		return error('tmux window sentinel timed out after ${timeout_sec}s')
	}
	txt := (os.read_file(sentinel) or { '' }).trim_space()
	if is_all_digits(txt) {
		t_ns := txt.i64()
		if t_ns >= t0_ns {
			return f64(t_ns - t0_ns) / 1e6
		}
	}
	return sw.elapsed().seconds() * 1000.0
}

fn stop_tmux_server_clean(tmux_bin string, sock string, srv_pid int) {
	desc := if srv_pid > 0 { collect_linux_descendants(srv_pid, '/proc') } else { []int{} }
	_ = run_cmd_wait_exit([tmux_bin, '-L', sock, 'kill-server'])
	if srv_pid > 0 {
		sw := time.new_stopwatch()
		for os.exists('/proc/${srv_pid}') && sw.elapsed().seconds() < 1.0 {
			time.sleep(15 * time.millisecond)
		}
		$if !windows {
			if os.exists('/proc/${srv_pid}') {
				_ = C.kill(srv_pid, C.SIGKILL)
			}
			for dpid in desc {
				if os.exists('/proc/${dpid}') {
					_ = C.kill(dpid, C.SIGKILL)
				}
			}
		}
		sw2 := time.new_stopwatch()
		for os.exists('/proc/${srv_pid}') && sw2.elapsed().seconds() < 0.3 {
			time.sleep(10 * time.millisecond)
		}
	}
}

pub fn measure_tmux_server_client(tmux_bin string, config_path string, work_dir string, env_info map[string]json2.Any, sweep_counts []int, sub_runs int, timeout_sec f64) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if tmux_bin == '' || !os.is_file(tmux_bin) {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['skip_reason'] = json2.Any('tmux binary missing for server/client benchmark')
		return out
	}
	if host_platform_key() == 'windows' {
		out['status'] = json2.Any('unsupported')
		out['classification'] = json2.Any(Classification.unsupported.code())
		out['skip_reason'] = json2.Any('tmux requires a POSIX PTY environment')
		return out
	}

	sock := 'witty-bench-tmux-${os.getpid()}-${monotonic_now_ns()}'
	sleep_bin := os.find_abs_path_of_executable('sleep') or { 'sleep' }
	mut srv_pid := 0
	defer {
		stop_tmux_server_clean(tmux_bin, sock, srv_pid)
	}

	target_paths := resolve_binary_and_libs(tmux_bin)
	if target_paths.len > 0 {
		_ = drop_file_page_cache(target_paths)
	}
	t_srv0 := monotonic_now_ns()
	rc_srv := run_cmd_wait_exit([tmux_bin, '-f', config_path, '-L', sock, 'new-session',
		'-d', '-s', 'keepalive', '-x', '120', '-y', '40', '${shell_quote_arg(sleep_bin)} 600'])
	if rc_srv != 0 {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('tmux start-server exited ${rc_srv}')
		return out
	}
	srv_init_ms := round3(f64(monotonic_now_ns() - t_srv0) / 1e6)

	rc_pid, pid_out := run_cmd_capture([tmux_bin, '-L', sock, 'display-message', '-p', '#{pid}'])
	srv_pid = if rc_pid == 0 && is_all_digits(pid_out.trim_space()) {
		pid_out.trim_space().int()
	} else {
		0
	}
	if srv_pid <= 0 {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any('unable to query tmux server PID via display-message')
		return out
	}

	time.sleep(200 * time.millisecond)
	daemon_idle_snap := sample_process_tree(srv_pid, '', '/proc')
	daemon_idle_rss := (daemon_idle_snap['total_rss_kb'] or { json2.Any(0) }).i64()

	clock_cmd := prepare_clock_helper(work_dir)

	first_ms := measure_tmux_window_once(tmux_bin, sock, clock_cmd, os.join_path(work_dir,
		'tmux-win-first.txt'), timeout_sec) or {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.fail.code())
		out['skip_reason'] = json2.Any(err.msg())
		return out
	}

	mut sub_ms := []f64{}
	for i in 0 .. math.max(1, sub_runs) {
		ms := measure_tmux_window_once(tmux_bin, sock, clock_cmd, os.join_path(work_dir,
			'tmux-win-sub-${i}.txt'), timeout_sec) or {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.fail.code())
			out['skip_reason'] = json2.Any(err.msg())
			return out
		}
		sub_ms << ms
	}

	mut sweep := map[string]json2.Any{}
	mut rep_total_rss := map[string]json2.Any{}
	for n_win in sweep_counts {
		wkey := '${n_win}'
		safe_ok, safe_rsn := check_window_sweep_safety(n_win, env_info)
		if !safe_ok {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('blocked')
			sw_entry['classification'] = json2.Any(Classification.blocked.code())
			sw_entry['skip_reason'] = json2.Any(safe_rsn or { 'window sweep unsafe' })
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}

		sw_sock := 'witty-bench-tmux-sw-${os.getpid()}-${n_win}'
		_ = run_cmd_wait_exit([tmux_bin, '-f', config_path, '-L', sw_sock, 'new-session', '-d',
			'-s', 'sw', '-x', '120', '-y', '40', '${shell_quote_arg(sleep_bin)} 600'])
		rc_swp, swp_out := run_cmd_capture([tmux_bin, '-L', sw_sock, 'display-message', '-p', '#{pid}'])
		sw_pid := if rc_swp == 0 && is_all_digits(swp_out.trim_space()) {
			swp_out.trim_space().int()
		} else {
			0
		}
		mut spawn_lat := []f64{}
		mut spawn_err := ?string(none)
		for wi in 1 .. n_win {
			t_w0 := monotonic_now_ns()
			rc_w := run_cmd_wait_exit([tmux_bin, '-L', sw_sock, 'new-window', '-t', 'sw',
				'${shell_quote_arg(sleep_bin)} 600'])
			if rc_w != 0 {
				spawn_err = 'tmux window ${wi} exited ${rc_w}'
				break
			}
			spawn_lat << round3(f64(monotonic_now_ns() - t_w0) / 1e6)
		}
		time.sleep(250 * time.millisecond)
		tree_snap := if sw_pid > 0 {
			sample_process_tree(sw_pid, '', '/proc')
		} else {
			map[string]json2.Any{}
		}
		stop_tmux_server_clean(tmux_bin, sw_sock, sw_pid)

		if se := spawn_err {
			mut sw_entry := map[string]json2.Any{}
			sw_entry['window_count'] = json2.Any(n_win)
			sw_entry['status'] = json2.Any('failed')
			sw_entry['classification'] = json2.Any(Classification.fail.code())
			sw_entry['skip_reason'] = json2.Any(se)
			sweep[wkey] = json2.Any(sw_entry)
			continue
		}

		// Sum daemon vs pane child processes inside sampled tmux server tree
		mut d_rss_kb := i64(0)
		mut d_pss_kb := i64(0)
		mut c_rss_kb := i64(0)
		mut c_pss_kb := i64(0)
		mut has_pss := true
		for p_any in (tree_snap['processes'] or { json2.Any([]json2.Any{}) }).as_array() {
			pm := p_any.as_map()
			pid_v := (pm['pid'] or { json2.Any(0) }).int()
			r_kb := (pm['rss_kb'] or { json2.Any(0) }).i64()
			p_any_v := pm['pss_kb'] or { json2.Any(json2.Null{}) }
			if pid_v == sw_pid {
				d_rss_kb += r_kb
				if p_any_v is json2.Null {
					has_pss = false
				} else {
					d_pss_kb += p_any_v.i64()
				}
			} else {
				c_rss_kb += r_kb
				if p_any_v is json2.Null {
					has_pss = false
				} else {
					c_pss_kb += p_any_v.i64()
				}
			}
		}
		tot_rss := d_rss_kb + c_rss_kb
		marg_rss := f64(tot_rss - daemon_idle_rss) / f64(n_win)
		mut rss_breakdown := map[string]json2.Any{}
		rss_breakdown['daemon_rss_kb'] = json2.Any(d_rss_kb)
		rss_breakdown['daemon_rss_mib'] = json2.Any(round3(f64(d_rss_kb) / 1024.0))
		rss_breakdown['daemon_pss_kb'] = if has_pss { json2.Any(d_pss_kb) } else { json2.Any(json2.Null{}) }
		rss_breakdown['daemon_pss_mib'] = if has_pss { json2.Any(round3(f64(d_pss_kb) / 1024.0)) } else { json2.Any(json2.Null{}) }
		rss_breakdown['clients_rss_kb'] = json2.Any(c_rss_kb)
		rss_breakdown['clients_rss_mib'] = json2.Any(round3(f64(c_rss_kb) / 1024.0))
		rss_breakdown['clients_pss_kb'] = if has_pss { json2.Any(c_pss_kb) } else { json2.Any(json2.Null{}) }
		rss_breakdown['clients_pss_mib'] = if has_pss { json2.Any(round3(f64(c_pss_kb) / 1024.0)) } else { json2.Any(json2.Null{}) }
		rss_breakdown['total_rss_kb'] = json2.Any(tot_rss)
		rss_breakdown['total_rss_mib'] = json2.Any(round3(f64(tot_rss) / 1024.0))
		rss_breakdown['total_pss_kb'] = if has_pss { json2.Any(d_pss_kb + c_pss_kb) } else { json2.Any(json2.Null{}) }
		rss_breakdown['total_pss_mib'] = if has_pss { json2.Any(round3(f64(d_pss_kb + c_pss_kb) / 1024.0)) } else { json2.Any(json2.Null{}) }
		rss_breakdown['amortized_marginal_rss_kb'] = json2.Any(round3(marg_rss))
		rss_breakdown['amortized_marginal_rss_mib'] = json2.Any(round3(marg_rss / 1024.0))

		if rep_total_rss.len == 0 || n_win == 1 {
			rep_total_rss = rss_breakdown.clone()
		}
		mut sw_entry := map[string]json2.Any{}
		sw_entry['window_count'] = json2.Any(n_win)
		sw_entry['status'] = json2.Any('ok')
		sw_entry['classification'] = json2.Any(Classification.pass.code())
		sw_entry['server_total_rss'] = json2.Any(rss_breakdown)
		sw_entry['spawn_latency'] = summarize_ms(spawn_lat).to_any()
		sweep[wkey] = json2.Any(sw_entry)
	}

	out['status'] = json2.Any('ok')
	out['classification'] = json2.Any(Classification.pass.code())
	out['server_binary'] = json2.Any(tmux_bin)
	out['client_binary'] = json2.Any(tmux_bin)
	out['server_pid'] = json2.Any(srv_pid)
	out['server_cold_init'] = summarize_ms([srv_init_ms]).to_any()
	out['client_first_window'] = summarize_ms([first_ms]).to_any()
	out['client_subsequent_window'] = summarize_ms(sub_ms).to_any()
	out['server_total_rss'] = json2.Any(rep_total_rss)
	out['window_scalability_sweep'] = json2.Any(sweep)
	return out
}

pub fn probe_witty_server_capabilities(witty_bin string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if witty_bin == '' || !os.is_file(witty_bin) {
		out['status'] = json2.Any('skipped')
		out['classification'] = json2.Any(Classification.skipped.code())
		out['supports_server'] = json2.Any(false)
		out['supports_new_window'] = json2.Any(false)
		out['supports_headless'] = json2.Any(false)
		out['supports_agent'] = json2.Any(false)
		out['supports_session'] = json2.Any(false)
		out['supports_screenshot'] = json2.Any(false)
		return out
	}
	_, output := run_cmd_capture([witty_bin, '--help'])
	txt := output.to_lower()
	mut has_srv := txt.contains('--server')
	mut has_socket := false
	if !has_srv {
		_, sock_out := run_cmd_capture([witty_bin, '--socket='])
		if sock_out.to_lower().contains('--socket requires a non-empty path') {
			has_srv = true
			has_socket = true
		}
	} else {
		_, sock_out := run_cmd_capture([witty_bin, '--socket='])
		has_socket = sock_out.to_lower().contains('--socket requires a non-empty path')
	}
	has_nw := txt.contains('+new-window') || txt.contains('new-window')
	has_headless := txt.contains('--headless')
	has_agent := txt.contains('--agent')
	has_session := txt.contains('session')
	has_ss := txt.contains('--screenshot')
	out['status'] = json2.Any(if has_srv { 'ok' } else { 'unsupported' })
	out['classification'] = json2.Any(if has_srv {
		Classification.pass.code()
	} else {
		Classification.unsupported.code()
	})
	out['supports_server'] = json2.Any(has_srv)
	out['supports_socket'] = json2.Any(has_socket)
	out['supports_new_window'] = json2.Any(has_nw)
	out['supports_headless'] = json2.Any(has_headless)
	out['supports_agent'] = json2.Any(has_agent)
	out['supports_session'] = json2.Any(has_session)
	out['supports_screenshot'] = json2.Any(has_ss)
	out['headless_agent_status'] = json2.Any(if has_headless && has_agent { 'not_run' } else { 'unsupported' })
	out['headless_agent_classification'] = json2.Any(if has_headless && has_agent {
		Classification.not_run.code()
	} else {
		Classification.unsupported.code()
	})
	if !has_srv {
		out['skip_reason'] = json2.Any('witty --server daemon mode not exposed in this build')
	}
	return out
}

@[params]
pub struct SuiteConfig {
pub:
	terminals                 []string
	probe_only                bool
	runs                      int   = 10
	cold_runs                 int   = 1
	warmup_runs               int   = 1
	vt_runs                   int   = 5
	vt_warmup                 int   = 1
	payload_scale             f64   = 1.0
	payload_seed              u32   = default_seed
	order_seed                u32   = default_order_seed
	cols                      int   = 120
	rows                      int   = 40
	idle_window_sec           f64   = 3.0
	scrollback_tiers          []int = default_scrollback_tiers
	vte_scrollback_tiers      []int = [0, 100_000, 1_000_000]
	window_sweep_counts       []int = default_window_sweep_counts
	wayland_backend           string = 'none'
	x11_backend               string = 'none'
	skip_idle_power           bool
	skip_scrollback_scaling   bool
	skip_frame_pacing         bool
	witty_bin                 string
	wittyclient_bin           string
	witty_prefix              string
	witty_tarball             string
	witty_bench_bin           string
	witty_repo_dir            string
	witty_git_dirty           ?bool
	competitor_bin_dir        string
	ghostty_bin               string
	kitty_bin                 string
	alacritty_bin             string
	wezterm_bin               string
	foot_bin                  string
	footclient_bin            string
	xterm_bin                 string
	st_bin                    string
	rio_bin                   string
	tmux_bin                  string
	witty_repo                string = 'witty-terminal/witty'
	witty_ref                 string = 'master'
	witty_commit              string
	build_flags               []string
	override_platform_key     string
	override_env              ?map[string]json2.Any
}

pub fn run_suite(cfg SuiteConfig) !map[string]json2.Any {
	selected := if cfg.terminals.len > 0 { cfg.terminals.clone() } else { terminal_order.clone() }
	mut comp_bin_dir := ''
	if cfg.competitor_bin_dir != '' {
		if !os.is_dir(cfg.competitor_bin_dir) {
			return error('competitor-bin-dir is not a directory: ${cfg.competitor_bin_dir}')
		}
		comp_bin_dir = os.real_path(cfg.competitor_bin_dir)
	}

	mut sb_tiers_any := []json2.Any{cap: cfg.scrollback_tiers.len}
	for t in cfg.scrollback_tiers {
		sb_tiers_any << json2.Any(t)
	}
	mut sample_sizes := map[string]json2.Any{}
	sample_sizes['startup_cold_runs'] = json2.Any(cfg.cold_runs)
	sample_sizes['startup_warmup_runs'] = json2.Any(cfg.warmup_runs)
	sample_sizes['startup_warm_runs'] = json2.Any(cfg.runs)
	sample_sizes['vt_runs'] = json2.Any(cfg.vt_runs)
	sample_sizes['vt_warmup_runs'] = json2.Any(cfg.vt_warmup)
	sample_sizes['payload_scale'] = json2.Any(cfg.payload_scale)
	sample_sizes['idle_window_sec'] = json2.Any(cfg.idle_window_sec)
	sample_sizes['scrollback_tiers'] = json2.Any(sb_tiers_any)
	sample_sizes['cols'] = json2.Any(cfg.cols)
	sample_sizes['rows'] = json2.Any(cfg.rows)

	work_dir := os.join_path(os.temp_dir(), 'witty-terminal-bench-${os.getpid()}-${monotonic_now_ns()}')
	os.mkdir_all(work_dir)!
	defer {
		os.rmdir_all(work_dir) or {}
	}

	mut wl_session := HeadlessWaylandSession{
		status:         'not_run'
		classification: Classification.not_run.code()
	}
	extra_dirs := if comp_bin_dir != '' { [comp_bin_dir] } else { []string{} }
	if !cfg.probe_only && cfg.wayland_backend !in ['', 'none'] {
		wl_session = start_headless_wayland_session_with_dirs(work_dir, cfg.wayland_backend,
			extra_dirs)
	}

	mut xvnc_session := XvncSession{
		status:         'not_run'
		classification: Classification.not_run.code()
	}
	if !cfg.probe_only && cfg.x11_backend !in ['', 'none'] {
		xvnc_session = start_xvnc_session_with_dirs(cfg.x11_backend, extra_dirs)
	}

	wl_active := wl_session.status == 'ok'
	xvnc_active := xvnc_session.status == 'ok'
	unset_disp_keys, set_disp_kv := build_x11_wayland_isolation_env(wl_active, wl_session.env_overrides,
		xvnc_active, xvnc_session.display_name, xvnc_session.backend)
	mut saved_disp_env := map[string]?string{}
	for k in unset_disp_keys {
		saved_disp_env[k] = os.getenv_opt(k)
		os.unsetenv(k)
	}
	for k, v in set_disp_kv {
		if k !in saved_disp_env {
			saved_disp_env[k] = os.getenv_opt(k)
		}
		os.setenv(k, v, true)
	}
	defer {
		if wl_session.status == 'ok' {
			wl_session.stop()
		}
		if xvnc_session.status == 'ok' {
			xvnc_session.stop()
		}
		for k, old_v in saved_disp_env {
			if ov := old_v {
				os.setenv(k, ov, true)
			} else {
				os.unsetenv(k)
			}
		}
	}

	env_info := if oe := cfg.override_env {
		oe.clone()
	} else {
		collect_environment(
			build_flags:     cfg.build_flags
			sample_sizes:    sample_sizes
			extra_bin_dirs:  extra_dirs
			witty_repo_dir:  cfg.witty_repo_dir
			witty_commit:    cfg.witty_commit
			witty_git_dirty: cfg.witty_git_dirty
		)
	}
	plat_key := if cfg.override_platform_key != '' {
		cfg.override_platform_key
	} else {
		host_platform_key()
	}
	display := (env_info['display'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	gui_available := (display['gui_window_available'] or {
		display['available'] or { json2.Any(false) }
	}).bool()

	explicit_bins := {
		'witty':      cfg.witty_bin
		'ghostty':    cfg.ghostty_bin
		'kitty':      cfg.kitty_bin
		'alacritty':  cfg.alacritty_bin
		'wezterm':    cfg.wezterm_bin
		'foot':       cfg.foot_bin
		'footclient': cfg.footclient_bin
		'xterm':      cfg.xterm_bin
		'st':         cfg.st_bin
		'rio':        cfg.rio_bin
		'tmux':       cfg.tmux_bin
	}

	mut caveats := []json2.Any{}
	if (env_info['cgroup_throttled'] or { json2.Any(false) }).bool() {
		cg := (env_info['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
		reasons := (cg['throttle_reasons'] or { json2.Any([]json2.Any{}) }).as_array()
		mut rs := []string{cap: reasons.len}
		for r in reasons {
			rs << r.str()
		}
		caveats << json2.Any('Host is running inside a throttled cgroup (${rs.join("; ")}); results must NOT be treated as unrestricted native performance.')
	}
	if plat_key == 'linux' {
		if (display['software_gl'] or { json2.Any(false) }).bool() || !gui_available {
			caveats << json2.Any('Linux CI benchmarks run under Xvfb with Mesa llvmpipe software OpenGL rendering; GPU rasterization numbers on Linux are software-emulated and must not be averaged with other OSes.')
		}
	} else if plat_key == 'macos' {
		caveats << json2.Any('macOS memory measurements use unprivileged `ps -axo pid=,ppid=,rss=,comm=` across the process tree.')
		if !gui_available {
			rsn := (display['reason'] or { json2.Any('display unavailable') }).str()
			caveats << json2.Any('${rsn}; interactive GUI windows are BLOCKED while offscreen Metal screenshot first-frame (witty --screenshot), artifact sizes, and witty-bench run natively.')
		}
	} else if plat_key == 'windows' {
		caveats << json2.Any('Windows memory measurements use Win32 GetProcessMemoryInfo WorkingSetSize/PrivateUsage over ConPTY.')
		if (display['software_gl'] or { json2.Any(false) }).bool() {
			glr := (display['gl_renderer'] or { json2.Any('Mesa') }).str()
			caveats << json2.Any('Windows display uses software Mesa WGL (${glr}); GPU rasterization numbers are software-emulated.')
		}
	}

	mut payloads := map[string]map[string]json2.Any{}
	mut scrollback_100k_path := ''
	if !cfg.probe_only {
		payloads = materialize_payloads(os.join_path(work_dir, 'payloads'), cfg.payload_seed,
			cfg.payload_scale, cfg.rows, cfg.cols, []string{})!
		if gui_available {
			scrollback_100k_path = os.join_path(work_dir, 'scrollback_100000.bin')
			_ = write_scrollback_lines(scrollback_100k_path, 100_000, cfg.payload_seed,
				10_000)!
		}
	}

	mut adapters := map[string]TerminalAdapter{}
	mut sizes := map[string]map[string]json2.Any{}
	mut configs := map[string]string{}
	mut terminal_results := map[string]json2.Any{}
	mut ready_tids := []string{}

	for tid in selected {
		ad := discover_terminal(tid,
			explicit_bin:       explicit_bins[tid] or { '' }
			explicit_prefix:    if tid == 'witty' { cfg.witty_prefix } else { '' }
			tarball_path:       if tid == 'witty' { cfg.witty_tarball } else { '' }
			competitor_bin_dir: comp_bin_dir
			platform_name:      plat_key
		)
		adapters[tid] = ad
		if ad.binary_path == none {
			is_plat_unsupported := (plat_key == 'windows' && tid in ['ghostty', 'kitty', 'foot', 'footclient', 'xterm', 'st', 'tmux']) ||
				(plat_key != 'linux' && tid in ['foot', 'footclient'])
			st := if is_plat_unsupported { 'unsupported' } else { 'skipped' }
			cls := if is_plat_unsupported {
				Classification.unsupported.code()
			} else {
				Classification.skipped.code()
			}
			arch_mode := if tid in ['footclient', 'tmux'] { 'server_client' } else { 'standalone' }
			arch_cat := resolve_architecture_category(tid, plat_key, display)
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any(tid)
			entry['name'] = json2.Any(ad.display_name)
			entry['architecture_mode'] = json2.Any(arch_mode)
			entry['architecture_category'] = json2.Any(arch_cat)
			entry['status'] = json2.Any(st)
			entry['classification'] = json2.Any(cls)
			entry['skip_reason'] = opt_str_any(ad.skip_reason)
			entry['version'] = json2.Any(json2.Null{})
			entry['binary'] = json2.Any(json2.Null{})
			entry['size'] = json2.Any(json2.Null{})
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = if arch_mode == 'standalone' { summarize_ms([]f64{}).to_any() } else { json2.Any(json2.Null{}) }
			entry['warm_standalone'] = if arch_mode == 'standalone' { summarize_ms([]f64{}).to_any() } else { json2.Any(json2.Null{}) }
			entry['server_client'] = json2.Any(json2.Null{})
			mut ff := map[string]json2.Any{}
			ff['status'] = json2.Any('not_run')
			ff['classification'] = json2.Any(Classification.not_run.code())
			ff['distribution'] = summarize_ms([]f64{}).to_any()
			entry['first_frame'] = json2.Any(ff)
			mut fp := map[string]json2.Any{}
			fp['status'] = json2.Any('not_run')
			fp['classification'] = json2.Any(Classification.not_run.code())
			entry['frame_pacing'] = json2.Any(fp)
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			mut ip := map[string]json2.Any{}
			ip['status'] = json2.Any('not_run')
			ip['classification'] = json2.Any(Classification.not_run.code())
			entry['idle_power'] = json2.Any(ip)
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results[tid] = json2.Any(entry)
			continue
		}
		sz := measure_terminal_size(&ad)!
		sizes[tid] = sz

		if !cfg.probe_only {
			compat_ok, compat_st, compat_cls, compat_rsn := check_display_compatibility(tid, plat_key,
				display)
			if !compat_ok {
				arch_mode := if tid in ['footclient', 'tmux'] { 'server_client' } else { 'standalone' }
				arch_cat := resolve_architecture_category(tid, plat_key, display)
				mut entry := map[string]json2.Any{}
				entry['id'] = json2.Any(tid)
				entry['name'] = json2.Any(ad.display_name)
				entry['architecture_mode'] = json2.Any(arch_mode)
				entry['architecture_category'] = json2.Any(arch_cat)
				entry['status'] = json2.Any(compat_st)
				entry['classification'] = json2.Any(compat_cls)
				entry['skip_reason'] = opt_str_any(compat_rsn)
				entry['version'] = opt_str_any(ad.version)
				entry['binary'] = opt_str_any(ad.binary_path)
				entry['size'] = json2.Any(sz)
				entry['startup_cold'] = summarize_ms([]f64{}).to_any()
				entry['startup_warm'] = summarize_ms([]f64{}).to_any()
				entry['cold_standalone'] = if arch_mode == 'standalone' { summarize_ms([]f64{}).to_any() } else { json2.Any(json2.Null{}) }
				entry['warm_standalone'] = if arch_mode == 'standalone' { summarize_ms([]f64{}).to_any() } else { json2.Any(json2.Null{}) }
				entry['server_client'] = json2.Any(json2.Null{})
				mut ff := map[string]json2.Any{}
				ff['status'] = json2.Any('unsupported')
				ff['classification'] = json2.Any(Classification.unsupported.code())
				ff['skip_reason'] = json2.Any('${tid} has no CLI --screenshot first-frame hook')
				ff['distribution'] = summarize_ms([]f64{}).to_any()
				entry['first_frame'] = json2.Any(ff)
				mut fp := map[string]json2.Any{}
				fp['status'] = json2.Any(compat_st)
				fp['classification'] = json2.Any(compat_cls)
				fp['skip_reason'] = opt_str_any(compat_rsn)
				entry['frame_pacing'] = json2.Any(fp)
				entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
				mut ip := map[string]json2.Any{}
				ip['status'] = json2.Any(compat_st)
				ip['classification'] = json2.Any(compat_cls)
				ip['skip_reason'] = opt_str_any(compat_rsn)
				entry['idle_power'] = json2.Any(ip)
				entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
				entry['memory'] = json2.Any(json2.Null{})
				terminal_results[tid] = json2.Any(entry)
				continue
			}
		}
		configs[tid] = ad.build_config(work_dir, cfg.cols, cfg.rows, 100_000)!
		if tid in ['footclient', 'tmux'] {
			// Server/client terminals are measured in dedicated server_client blocks, never standalone startup blocks.
			continue
		}
		ready_tids << tid
	}

	// Separate Foot server/client measurement when footclient is selected and discovered.
	if 'footclient' in selected && 'footclient' !in terminal_results {
		fc_ad := adapters['footclient']
		foot_ad := adapters['foot'] or {
			discover_terminal('foot',
				explicit_bin:       cfg.foot_bin
				competitor_bin_dir: comp_bin_dir
				platform_name:      plat_key
			)
		}
		fc_bin := fc_ad.binary_path or { '' }
		ft_bin := foot_ad.binary_path or { '' }
		if cfg.probe_only {
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any('footclient')
			entry['name'] = json2.Any(fc_ad.display_name)
			entry['architecture_mode'] = json2.Any('server_client')
			entry['architecture_category'] = json2.Any('server_client')
			entry['status'] = json2.Any('not_run')
			entry['classification'] = json2.Any(Classification.not_run.code())
			entry['skip_reason'] = json2.Any('probe-only mode (--probe-only)')
			entry['version'] = opt_str_any(fc_ad.version)
			entry['binary'] = opt_str_any(fc_ad.binary_path)
			entry['size'] = json2.Any(sizes['footclient'])
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = json2.Any(json2.Null{})
			entry['warm_standalone'] = json2.Any(json2.Null{})
			entry['server_client'] = json2.Any(json2.Null{})
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results['footclient'] = json2.Any(entry)
		} else {
			eprintln('[bench] footclient: measuring foot --server/footclient (sweeps=${cfg.window_sweep_counts})')
			sc := measure_foot_server_client(ft_bin, fc_bin, configs['footclient'], work_dir,
				env_info, cfg.window_sweep_counts, math.max(1, cfg.runs), 30.0)
			sc_st := (sc['status'] or { json2.Any('failed') }).str()
			sc_cls := (sc['classification'] or { json2.Any(Classification.fail.code()) }).str()
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any('footclient')
			entry['name'] = json2.Any(fc_ad.display_name)
			entry['architecture_mode'] = json2.Any('server_client')
			entry['architecture_category'] = json2.Any('server_client')
			entry['status'] = json2.Any(sc_st)
			entry['classification'] = json2.Any(sc_cls)
			entry['skip_reason'] = sc['skip_reason'] or { json2.Any(json2.Null{}) }
			entry['version'] = opt_str_any(fc_ad.version)
			entry['binary'] = opt_str_any(fc_ad.binary_path)
			entry['size'] = json2.Any(sizes['footclient'])
			// Never conflate server/client with cold/warm standalone!
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = json2.Any(json2.Null{})
			entry['warm_standalone'] = json2.Any(json2.Null{})
			entry['server_client'] = json2.Any(sc)
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results['footclient'] = json2.Any(entry)
		}
	}

	// Separate tmux server/client measurement when tmux is selected and discovered (works headless too).
	if 'tmux' in selected && 'tmux' !in terminal_results {
		tx_ad := adapters['tmux']
		tx_bin := tx_ad.binary_path or { '' }
		if cfg.probe_only {
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any('tmux')
			entry['name'] = json2.Any(tx_ad.display_name)
			entry['architecture_mode'] = json2.Any('server_client')
			entry['architecture_category'] = json2.Any('server_client')
			entry['status'] = json2.Any('not_run')
			entry['classification'] = json2.Any(Classification.not_run.code())
			entry['skip_reason'] = json2.Any('probe-only mode (--probe-only)')
			entry['version'] = opt_str_any(tx_ad.version)
			entry['binary'] = opt_str_any(tx_ad.binary_path)
			entry['size'] = json2.Any(sizes['tmux'])
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = json2.Any(json2.Null{})
			entry['warm_standalone'] = json2.Any(json2.Null{})
			entry['server_client'] = json2.Any(json2.Null{})
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results['tmux'] = json2.Any(entry)
		} else {
			eprintln('[bench] tmux: measuring tmux server/client (sweeps=${cfg.window_sweep_counts})')
			sc := measure_tmux_server_client(tx_bin, configs['tmux'], work_dir, env_info,
				cfg.window_sweep_counts, math.max(1, cfg.runs), 30.0)
			sc_st := (sc['status'] or { json2.Any('failed') }).str()
			sc_cls := (sc['classification'] or { json2.Any(Classification.fail.code()) }).str()
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any('tmux')
			entry['name'] = json2.Any(tx_ad.display_name)
			entry['architecture_mode'] = json2.Any('server_client')
			entry['architecture_category'] = json2.Any('server_client')
			entry['status'] = json2.Any(sc_st)
			entry['classification'] = json2.Any(sc_cls)
			entry['skip_reason'] = sc['skip_reason'] or { json2.Any(json2.Null{}) }
			entry['version'] = opt_str_any(tx_ad.version)
			entry['binary'] = opt_str_any(tx_ad.binary_path)
			entry['size'] = json2.Any(sizes['tmux'])
			// Never conflate server/client with cold/warm standalone!
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = json2.Any(json2.Null{})
			entry['warm_standalone'] = json2.Any(json2.Null{})
			entry['server_client'] = json2.Any(sc)
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results['tmux'] = json2.Any(entry)
		}
	}

	mut trial_schedule := []ScheduleBlock{}
	if cfg.probe_only {
		for tid in ready_tids {
			ad := adapters[tid]
			mut entry := map[string]json2.Any{}
			entry['id'] = json2.Any(tid)
			entry['name'] = json2.Any(ad.display_name)
			entry['architecture_mode'] = json2.Any('standalone')
			entry['architecture_category'] = json2.Any(resolve_architecture_category(tid, plat_key, display))
			entry['status'] = json2.Any('not_run')
			entry['classification'] = json2.Any(Classification.not_run.code())
			entry['skip_reason'] = json2.Any('probe-only mode (--probe-only)')
			entry['version'] = opt_str_any(ad.version)
			entry['binary'] = opt_str_any(ad.binary_path)
			entry['size'] = json2.Any(sizes[tid])
			entry['startup_cold'] = summarize_ms([]f64{}).to_any()
			entry['startup_warm'] = summarize_ms([]f64{}).to_any()
			entry['cold_standalone'] = summarize_ms([]f64{}).to_any()
			entry['warm_standalone'] = summarize_ms([]f64{}).to_any()
			if tid == 'witty' {
				wbin := ad.binary_path or { '' }
				entry['server_client'] = json2.Any(probe_witty_server_capabilities(wbin))
			} else {
				entry['server_client'] = json2.Any(json2.Null{})
			}
			mut ff := map[string]json2.Any{}
			ff['status'] = json2.Any('not_run')
			ff['classification'] = json2.Any(Classification.not_run.code())
			ff['distribution'] = summarize_ms([]f64{}).to_any()
			entry['first_frame'] = json2.Any(ff)
			mut fp := map[string]json2.Any{}
			fp['status'] = json2.Any('not_run')
			fp['classification'] = json2.Any(Classification.not_run.code())
			entry['frame_pacing'] = json2.Any(fp)
			entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
			mut ip := map[string]json2.Any{}
			ip['status'] = json2.Any('not_run')
			ip['classification'] = json2.Any(Classification.not_run.code())
			entry['idle_power'] = json2.Any(ip)
			entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
			entry['memory'] = json2.Any(json2.Null{})
			terminal_results[tid] = json2.Any(entry)
		}
	} else {
		mut first_frames := map[string]map[string]json2.Any{}
		ff_sched := generate_counterbalanced_schedule(ready_tids, 1, cfg.order_seed ^ u32(0x404),
			'first_frame')
		trial_schedule << ff_sched
		if ff_sched.len > 0 {
			for tid in ff_sched[0].order {
				if cfg.skip_frame_pacing {
					mut ff := map[string]json2.Any{}
					ff['status'] = json2.Any('not_run')
					ff['classification'] = json2.Any(Classification.not_run.code())
					ff['distribution'] = summarize_ms([]f64{}).to_any()
					first_frames[tid] = ff
				} else if plat_key == 'macos' &&
					!(display['offscreen_metal_supported'] or { json2.Any(false) }).bool() && !gui_available {
					mut ff := map[string]json2.Any{}
					ff['status'] = json2.Any('blocked')
					ff['classification'] = json2.Any(Classification.blocked.code())
					ff['skip_reason'] = display['reason'] or { json2.Any('display blocked') }
					ff['distribution'] = summarize_ms([]f64{}).to_any()
					first_frames[tid] = ff
				} else {
					ad := adapters[tid]
					first_frames[tid] = measure_terminal_first_frame(&ad, configs[tid], work_dir,
						math.min(3, math.max(1, cfg.runs)), math.min(1, cfg.warmup_runs), 30.0)
				}
			}
		}

		if !gui_available {
			rsn := (display['reason'] or { json2.Any('no display') }).str()
			reason := 'display unavailable (${rsn})'
			for tid in ready_tids {
				ad := adapters[tid]
				mut entry := map[string]json2.Any{}
				entry['id'] = json2.Any(tid)
				entry['name'] = json2.Any(ad.display_name)
				entry['architecture_mode'] = json2.Any('standalone')
				entry['architecture_category'] = json2.Any(resolve_architecture_category(tid, plat_key, display))
				entry['status'] = json2.Any('blocked')
				entry['classification'] = json2.Any(Classification.blocked.code())
				entry['skip_reason'] = json2.Any(reason)
				entry['version'] = opt_str_any(ad.version)
				entry['binary'] = opt_str_any(ad.binary_path)
				entry['size'] = json2.Any(sizes[tid])
				entry['startup_cold'] = summarize_ms([]f64{}).to_any()
				entry['startup_warm'] = summarize_ms([]f64{}).to_any()
				entry['cold_standalone'] = summarize_ms([]f64{}).to_any()
				entry['warm_standalone'] = summarize_ms([]f64{}).to_any()
				entry['server_client'] = json2.Any(json2.Null{})
				entry['first_frame'] = json2.Any(first_frames[tid] or { map[string]json2.Any{} })
				entry['frame_pacing'] = json2.Any(measure_terminal_frame_pacing(&ad, display, '', 60.0))
				entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
				mut ip := map[string]json2.Any{}
				ip['status'] = json2.Any('blocked')
				ip['classification'] = json2.Any(Classification.blocked.code())
				ip['skip_reason'] = json2.Any(reason)
				entry['idle_power'] = json2.Any(ip)
				entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
				entry['memory'] = json2.Any(json2.Null{})
				terminal_results[tid] = json2.Any(entry)
			}
		} else {
			mut ready_adapters := map[string]TerminalAdapter{}
			for tid in ready_tids {
				ready_adapters[tid] = adapters[tid]
			}
			eprintln('[bench] startup: interleaved cold/warm for ${ready_tids}')
			startup_map, startup_sched := measure_interleaved_startup(ready_adapters, configs,
				work_dir, plat_key, cfg.cold_runs, cfg.warmup_runs, cfg.runs, cfg.order_seed, 30.0)
			trial_schedule << startup_sched

			vt_sched := generate_counterbalanced_schedule(ready_tids, 1, cfg.order_seed ^ u32(0x505),
				'vt_throughput')
			idle_sched := generate_counterbalanced_schedule(ready_tids, 1, cfg.order_seed ^ u32(0x606),
				'idle_power')
			mem_sched := generate_counterbalanced_schedule(ready_tids, 1, cfg.order_seed ^ u32(0x707),
				'memory_and_scrollback')
			trial_schedule << vt_sched
			trial_schedule << idle_sched
			trial_schedule << mem_sched

			mut vt_results := map[string]map[string]json2.Any{}
			if vt_sched.len > 0 {
				for tid in vt_sched[0].order {
					st := startup_map[tid]
					if (st['status'] or { json2.Any('') }).str() != 'ok' {
						mut r := map[string]json2.Any{}
						r['status'] = st['status'] or { json2.Any('failed') }
						r['classification'] = st['classification'] or { json2.Any(Classification.fail.code()) }
						r['skip_reason'] = st['skip_reason'] or { json2.Any('startup failed') }
						r['workloads'] = json2.Any(map[string]json2.Any{})
						vt_results[tid] = r
					} else {
						ad := adapters[tid]
						eprintln('[bench] vt_throughput: ${tid}')
						vt_results[tid] = measure_terminal_vt_throughput(&ad, configs[tid], payloads,
							work_dir, cfg.vt_runs, cfg.vt_warmup, 300.0)
					}
				}
			}

			mut idle_results := map[string]map[string]json2.Any{}
			if idle_sched.len > 0 {
				for tid in idle_sched[0].order {
					st := startup_map[tid]
					if cfg.skip_idle_power {
						mut r := map[string]json2.Any{}
						r['status'] = json2.Any('not_run')
						r['classification'] = json2.Any(Classification.not_run.code())
						idle_results[tid] = r
					} else if (st['status'] or { json2.Any('') }).str() != 'ok' {
						mut r := map[string]json2.Any{}
						r['status'] = st['status'] or { json2.Any('failed') }
						r['classification'] = st['classification'] or { json2.Any(Classification.fail.code()) }
						r['skip_reason'] = st['skip_reason'] or { json2.Any('startup failed') }
						idle_results[tid] = r
					} else {
						ad := adapters[tid]
						eprintln('[bench] idle_power: ${tid}')
						idle_results[tid] = measure_terminal_idle_power(&ad, configs[tid], work_dir,
							800, cfg.idle_window_sec, 60.0)
					}
				}
			}

			mut mem_results := map[string]map[string]json2.Any{}
			mut scaling_results := map[string]map[string]json2.Any{}
			if mem_sched.len > 0 {
				for tid in mem_sched[0].order {
					st := startup_map[tid]
					if (st['status'] or { json2.Any('') }).str() != 'ok' {
						mut r := map[string]json2.Any{}
						r['status'] = st['status'] or { json2.Any('failed') }
						r['classification'] = st['classification'] or { json2.Any(Classification.fail.code()) }
						r['skip_reason'] = st['skip_reason'] or { json2.Any('startup failed') }
						mem_results[tid] = r
						scaling_results[tid] = map[string]json2.Any{}
						continue
					}
					ad := adapters[tid]
					eprintln('[bench] memory: ${tid}')
					mem_results[tid] = measure_terminal_memory(&ad, configs[tid], scrollback_100k_path,
						work_dir, 1200, 120.0)
					if cfg.skip_scrollback_scaling {
						scaling_results[tid] = map[string]json2.Any{}
					} else {
						eprintln('[bench] scrollback_scaling: ${tid} tiers=${cfg.scrollback_tiers}')
						scaling_results[tid] = measure_terminal_scrollback_scaling(&ad, work_dir,
							env_info, cfg.scrollback_tiers, cfg.cols, cfg.rows, cfg.payload_seed, 800)
					}
				}
			}

			for tid in ready_tids {
				ad := adapters[tid]
				st := startup_map[tid]
				mut entry := map[string]json2.Any{}
				entry['id'] = json2.Any(tid)
				entry['name'] = json2.Any(ad.display_name)
				entry['architecture_mode'] = json2.Any('standalone')
				entry['architecture_category'] = json2.Any(resolve_architecture_category(tid, plat_key, display))
				entry['version'] = opt_str_any(ad.version)
				entry['binary'] = opt_str_any(ad.binary_path)
				entry['size'] = json2.Any(sizes[tid])
				scold := st['startup_cold'] or { summarize_ms([]f64{}).to_any() }
				swarm := st['startup_warm'] or { summarize_ms([]f64{}).to_any() }
				entry['startup_cold'] = scold
				entry['startup_warm'] = swarm
				entry['cold_standalone'] = scold
				entry['warm_standalone'] = swarm
				if tid == 'witty' {
					wbin := ad.binary_path or { '' }
					if plat_key != 'linux' {
						mut wsc := map[string]json2.Any{}
						wsc['status'] = json2.Any('unsupported')
						wsc['classification'] = json2.Any(Classification.unsupported.code())
						wsc['supports_server'] = json2.Any(false)
						wsc['skip_reason'] = json2.Any('witty --server Unix socket daemon mode is currently Linux-only (host=${plat_key})')
						entry['server_client'] = json2.Any(wsc)
					} else {
						wcaps := probe_witty_server_capabilities(wbin)
						if (wcaps['supports_server'] or { json2.Any(false) }).bool() {
							client_desc := if cfg.wittyclient_bin != '' && os.is_file(cfg.wittyclient_bin) {
								'wittyclient'
							} else {
								'+new-window'
							}
							eprintln('[bench] witty: measuring witty --server/${client_desc} (sweeps=${cfg.window_sweep_counts})')
							entry['server_client'] = json2.Any(measure_witty_server_client_with_client(wbin,
								cfg.wittyclient_bin, configs[tid], work_dir, env_info,
								cfg.window_sweep_counts, math.max(1, cfg.runs), 30.0))
						} else {
							entry['server_client'] = json2.Any(wcaps)
						}
					}
				} else {
					entry['server_client'] = json2.Any(json2.Null{})
				}
				entry['first_frame'] = json2.Any(first_frames[tid] or { map[string]json2.Any{} })

				if (st['status'] or { json2.Any('') }).str() != 'ok' {
					entry['status'] = st['status'] or { json2.Any('failed') }
					entry['classification'] = st['classification'] or { json2.Any(Classification.fail.code()) }
					entry['skip_reason'] = st['skip_reason'] or { json2.Any('startup failed') }
					entry['frame_pacing'] = json2.Any(measure_terminal_frame_pacing(&ad, display, '', 60.0))
					entry['vt_throughput'] = json2.Any(map[string]json2.Any{})
					entry['idle_power'] = json2.Any(idle_results[tid] or { map[string]json2.Any{} })
					entry['scrollback_scaling'] = json2.Any(map[string]json2.Any{})
					entry['memory'] = json2.Any(json2.Null{})
				} else {
					vt_entry := (vt_results[tid] or { map[string]json2.Any{} }).clone()
					fp_entry := if cfg.skip_frame_pacing {
						{
							'status':         json2.Any('not_run')
							'classification': json2.Any(Classification.not_run.code())
						}
					} else {
						measure_terminal_frame_pacing(&ad, display, '', 60.0)
					}
					entry['status'] = json2.Any('ok')
					entry['classification'] = json2.Any(Classification.pass.code())
					entry['skip_reason'] = json2.Any(json2.Null{})
					entry['startup_cold_lifecycle'] = st['startup_cold_lifecycle'] or { summarize_ms([]f64{}).to_any() }
					entry['startup_warm_lifecycle'] = st['startup_warm_lifecycle'] or { summarize_ms([]f64{}).to_any() }
					entry['cache_eviction'] = st['cache_eviction'] or { json2.Any(json2.Null{}) }
					entry['frame_pacing'] = json2.Any(fp_entry)
					entry['vt_throughput'] = vt_entry['workloads'] or { json2.Any(map[string]json2.Any{}) }
					entry['vt_throughput_status'] = vt_entry['status'] or { json2.Any('ok') }
					if vt_cls := vt_entry['classification'] {
						entry['vt_throughput_classification'] = vt_cls
					}
					if vt_reason := vt_entry['skip_reason'] {
						entry['vt_throughput_skip_reason'] = vt_reason
					}
					entry['idle_power'] = json2.Any(idle_results[tid] or { map[string]json2.Any{} })
					entry['scrollback_scaling'] = json2.Any(scaling_results[tid] or { map[string]json2.Any{} })
					entry['memory'] = json2.Any(mem_results[tid] or { map[string]json2.Any{} })
				}
				terminal_results[tid] = json2.Any(entry)
			}
		}
	}

	mut resolved_bench_bin := cfg.witty_bench_bin
	if resolved_bench_bin == '' {
		if found_wb := os.find_abs_path_of_executable('witty-bench') {
			resolved_bench_bin = found_wb
		} else if cfg.witty_prefix != '' {
			cand := os.join_path(cfg.witty_prefix, 'bin', 'witty-bench')
			if os.is_file(cand) {
				resolved_bench_bin = cand
			}
		}
	}

	mut internal_bench := map[string]json2.Any{}
	if cfg.probe_only {
		internal_bench['status'] = json2.Any('not_run')
		internal_bench['classification'] = json2.Any(Classification.not_run.code())
		internal_bench['skip_reason'] = json2.Any('probe-only mode (--probe-only)')
		internal_bench['binary'] = if resolved_bench_bin != '' {
			json2.Any(resolved_bench_bin)
		} else {
			json2.Any(json2.Null{})
		}
		internal_bench['benchmarks'] = json2.Any(map[string]json2.Any{})
	} else {
		internal_bench = run_witty_internal_bench(resolved_bench_bin, payloads, cfg.vt_runs, cfg.vt_warmup,
			cfg.rows, cfg.cols, cfg.vte_scrollback_tiers)
	}

	mut payload_manifest := map[string]json2.Any{}
	for k, v in payloads {
		mut pm := map[string]json2.Any{}
		pm['bytes'] = v['bytes'] or { json2.Any(0) }
		pm['mib'] = v['mib'] or { json2.Any(0.0) }
		pm['sha256'] = v['sha256'] or { json2.Any('') }
		pm['seed'] = v['seed'] or { json2.Any(0) }
		pm['description'] = v['description'] or { json2.Any('') }
		payload_manifest[k] = json2.Any(pm)
	}

	mut sched_arr := []json2.Any{cap: trial_schedule.len}
	for blk in trial_schedule {
		sched_arr << blk.to_any()
	}
	mut sel_arr := []json2.Any{cap: selected.len}
	for s in selected {
		sel_arr << json2.Any(s)
	}
	mut exp_design := map[string]json2.Any{}
	exp_design['order_method'] = json2.Any('counterbalanced_latin_square')
	exp_design['order_seed'] = json2.Any(i64(cfg.order_seed))
	exp_design['terminals'] = json2.Any(sel_arr)
	exp_design['trial_schedule'] = json2.Any(sched_arr)
	exp_design['cold_cache_semantics'] = env_info['cache_semantics'] or {
		json2.Any(cache_eviction_semantics(plat_key))
	}

	mut wl_meta := map[string]json2.Any{}
	wl_meta['requested_backend'] = json2.Any(cfg.wayland_backend)
	wl_meta['status'] = json2.Any(wl_session.status)
	wl_meta['classification'] = json2.Any(wl_session.classification)
	if wl_session.compositor != '' {
		wl_meta['compositor'] = json2.Any(wl_session.compositor)
	}
	if wl_session.compositor_name != '' {
		wl_meta['compositor_name'] = json2.Any(wl_session.compositor_name)
	}
	if wl_session.reason != '' {
		wl_meta['reason'] = json2.Any(wl_session.reason)
	}

	mut xvnc_meta := map[string]json2.Any{}
	xvnc_meta['requested_backend'] = json2.Any(cfg.x11_backend)
	xvnc_meta['status'] = json2.Any(xvnc_session.status)
	xvnc_meta['classification'] = json2.Any(xvnc_session.classification)
	if xvnc_session.backend != '' {
		xvnc_meta['backend'] = json2.Any(xvnc_session.backend)
	}
	if xvnc_session.server_bin != '' {
		xvnc_meta['server_bin'] = json2.Any(xvnc_session.server_bin)
	}
	if xvnc_session.display_name != '' {
		xvnc_meta['display'] = json2.Any(xvnc_session.display_name)
	}
	if xvnc_session.reason != '' {
		xvnc_meta['reason'] = json2.Any(xvnc_session.reason)
	}

	mut plat_entry := map[string]json2.Any{}
	plat_entry['status'] = json2.Any('ok')
	plat_entry['classification'] = json2.Any(Classification.pass.code())
	plat_entry['skip_reason'] = json2.Any(json2.Null{})
	plat_entry['environment'] = json2.Any(env_info)
	plat_entry['headless_wayland_hook'] = json2.Any(wl_meta)
	plat_entry['headless_x11_hook'] = json2.Any(xvnc_meta)
	plat_entry['experimental_design'] = json2.Any(exp_design)
	plat_entry['terminals'] = json2.Any(terminal_results)
	plat_entry['witty_internal_bench'] = json2.Any(internal_bench)
	plat_entry['caveats'] = json2.Any(caveats)

	mut platforms := map[string]json2.Any{}
	for name in ['linux', 'macos', 'windows'] {
		if name == plat_key {
			platforms[name] = json2.Any(plat_entry)
		} else {
			mut other := map[string]json2.Any{}
			other['status'] = json2.Any(if cfg.probe_only { 'not_run' } else { 'skipped' })
			other['classification'] = json2.Any(if cfg.probe_only {
				Classification.not_run.code()
			} else {
				Classification.skipped.code()
			})
			other['skip_reason'] = json2.Any('not measured on host OS (${plat_key})')
			other['terminals'] = json2.Any(map[string]json2.Any{})
			platforms[name] = json2.Any(other)
		}
	}

	mut grid := map[string]json2.Any{}
	grid['cols'] = json2.Any(cfg.cols)
	grid['rows'] = json2.Any(cfg.rows)

	mut commit_val := env_info['witty_commit'] or { json2.Any(json2.Null{}) }
	if commit_val is json2.Null && cfg.witty_commit != '' {
		commit_val = json2.Any(cfg.witty_commit)
	}

	mut metadata := map[string]json2.Any{}
	metadata['generator'] = json2.Any('witty-terminal/benchmarks')
	metadata['witty_repo'] = json2.Any(cfg.witty_repo)
	metadata['witty_ref'] = json2.Any(cfg.witty_ref)
	metadata['witty_commit'] = commit_val
	metadata['witty_git_dirty'] = env_info['witty_git_dirty'] or { json2.Any(json2.Null{}) }
	metadata['compiler'] = env_info['compiler'] or { json2.Any(json2.Null{}) }
	metadata['v_version'] = env_info['v_version'] or { json2.Any(json2.Null{}) }
	metadata['build_flags'] = env_info['build_flags'] or { json2.Any([]json2.Any{}) }
	metadata['payload_seed'] = json2.Any(i64(cfg.payload_seed))
	metadata['payload_scale'] = json2.Any(cfg.payload_scale)
	metadata['grid'] = json2.Any(grid)
	metadata['payloads'] = json2.Any(payload_manifest)
	metadata['sample_sizes'] = env_info['sample_sizes'] or { json2.Any(sample_sizes) }
	metadata['experimental_design'] = json2.Any(exp_design)
	if comp_bin_dir != '' {
		metadata['competitor_bin_dir'] = json2.Any(comp_bin_dir)
	}

	mut root := map[string]json2.Any{}
	root['schema_version'] = json2.Any(schema_version)
	root['generated_at'] = env_info['timestamp_utc'] or { json2.Any(utc_iso_now()) }
	root['metadata'] = json2.Any(metadata)
	root['platforms'] = json2.Any(platforms)
	root['caveats'] = json2.Any(caveats)
	return root
}
