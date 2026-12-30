module benchlib

import crypto.sha256
import json2
import os
import runtime
import time

$if !windows {
	#include <fcntl.h>
	#include <signal.h>
	fn C.fcntl(fd int, cmd int, arg ...voidptr) int
	fn C.kill(pid int, sig int) int
}

$if linux {
	fn C.posix_fadvise(fd int, offset i64, len i64, advice int) int
}

$if macos {
	#flag darwin -framework CoreGraphics
	#include <CoreGraphics/CoreGraphics.h>
	fn C.CGGetActiveDisplayList(max_displays u32, active_displays voidptr, display_count &u32) int
}

$if windows {
	#flag windows -luser32
	#include <windows.h>
	@[typedef]
	struct C.MEMORYSTATUSEX {
	mut:
		dwLength                u32
		dwMemoryLoad            u32
		ullTotalPhys            u64
		ullAvailPhys            u64
		ullTotalPageFile        u64
		ullAvailPageFile        u64
		ullTotalVirtual         u64
		ullAvailVirtual         u64
		ullAvailExtendedVirtual u64
	}
	fn C.GlobalMemoryStatusEx(lpBuffer &C.MEMORYSTATUSEX) bool
	fn C.GetSystemMetrics(nIndex int) int
}

pub fn host_platform_key() string {
	$if macos {
		return 'macos'
	} $else $if windows {
		return 'windows'
	} $else $if linux {
		return 'linux'
	} $else {
		return os.user_os()
	}
}

pub fn host_os_name() string {
	$if macos {
		return 'Darwin'
	} $else $if windows {
		return 'Windows'
	} $else $if linux {
		return 'Linux'
	} $else {
		return os.user_os()
	}
}

pub fn cache_eviction_semantics(platform_name string) map[string]json2.Any {
	plat := if platform_name == '' { host_platform_key() } else { platform_name.to_lower() }
	mut m := map[string]json2.Any{}
	if plat == 'linux' {
		m['os'] = json2.Any('linux')
		m['method'] = json2.Any('posix_fadvise(POSIX_FADV_DONTNEED)')
		m['notes'] = json2.Any('Evicts clean page-cache pages for executable and ldd-resolved shared libraries before cold runs; shared pages actively mapped by other processes may remain resident.')
		return m
	}
	if plat == 'macos' || plat == 'darwin' {
		m['os'] = json2.Any('macos')
		m['method'] = json2.Any('unprivileged_first_run_no_purge')
		m['notes'] = json2.Any('Unprivileged macOS cannot invoke purge(8); cold run reflects first launch without root VM cache flush.')
		return m
	}
	if plat == 'windows' || plat.starts_with('win') {
		m['os'] = json2.Any('windows')
		m['method'] = json2.Any('unprivileged_first_run_no_standby_purge')
		m['notes'] = json2.Any('Unprivileged Windows cannot flush the OS standby list; cold run reflects first launch without elevated cache purge.')
		return m
	}
	m['os'] = json2.Any(plat)
	m['method'] = json2.Any('none')
	m['notes'] = json2.Any('no cache eviction defined for ${plat}')
	return m
}

pub fn run_cmd_capture(argv []string) (int, string) {
	if argv.len == 0 {
		return 1, ''
	}
	exe := os.find_abs_path_of_executable(argv[0]) or { return 127, '' }
	mut p := os.new_process(exe)
	if argv.len > 1 {
		p.set_args(argv[1..])
	}
	p.set_redirect_stdio()
	p.run()
	out := p.stdout_slurp()
	err_txt := p.stderr_slurp()
	p.wait()
	code := p.code
	p.close()
	combined := if out.trim_space() != '' { out } else { err_txt }
	return code, combined
}

pub fn resolve_binary_and_libs(binary string) []string {
	mut paths := []string{}
	mut seen := map[string]bool{}
	resolved_bin := os.real_path(binary)
	if os.is_file(resolved_bin) {
		paths << resolved_bin
		seen[resolved_bin] = true
	}
	$if linux {
		rc, output := run_cmd_capture(['ldd', resolved_bin])
		if rc == 0 {
			for line in output.split_into_lines() {
				mut candidate := ''
				if line.contains('=>') {
					rhs := line.all_after('=>').trim_space()
					candidate = rhs.all_before('(').trim_space()
				} else {
					candidate = line.trim_space().all_before('(').trim_space()
				}
				if candidate.starts_with('/') {
					lib_path := os.real_path(candidate)
					if os.is_file(lib_path) && !seen[lib_path] {
						seen[lib_path] = true
						paths << lib_path
					}
				}
			}
		}
	}
	return paths
}

pub fn drop_file_page_cache(paths []string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	$if !linux {
		out['supported'] = json2.Any(false)
		out['method'] = json2.Any('none')
		out['files_evicted'] = json2.Any(0)
		out['reason'] = json2.Any('posix_fadvise not applicable on ${host_platform_key()}')
		return out
	} $else {
		mut evicted := 0
		mut errors := []json2.Any{}
		for path in paths {
			mut f := os.open_file(path, 'r') or {
				if errors.len < 5 {
					errors << json2.Any('${path}: ${err.msg()}')
				}
				continue
			}
			rc := C.posix_fadvise(f.fd, i64(0), i64(0), posix_fadv_dontneed)
			f.close()
			if rc == 0 {
				evicted++
			} else if errors.len < 5 {
				errors << json2.Any('${path}: errno=${rc}')
			}
		}
		out['supported'] = json2.Any(true)
		out['method'] = json2.Any('posix_fadvise(POSIX_FADV_DONTNEED)')
		out['files_targeted'] = json2.Any(paths.len)
		out['files_evicted'] = json2.Any(evicted)
		out['errors'] = json2.Any(errors)
		return out
	}
}

fn read_trimmed_if_file(path string) ?string {
	if !os.is_file(path) {
		return none
	}
	txt := os.read_file(path) or { return none }
	return txt.trim_space()
}

fn ancestor_dirs(leaf string, root string) []string {
	mut dirs := []string{}
	mut cur := os.real_path(leaf)
	root_res := os.real_path(root)
	for {
		dirs << cur
		if cur == root_res {
			break
		}
		parent := os.dir(cur)
		if parent == cur || parent == '' {
			break
		}
		cur = parent
	}
	return dirs
}

fn is_all_digits(s string) bool {
	if s.len == 0 {
		return false
	}
	for ch in s.bytes() {
		if ch < `0` || ch > `9` {
			return false
		}
	}
	return true
}

@[params]
pub struct CgroupParams {
pub:
	proc_self_cgroup string = '/proc/self/cgroup'
	sys_fs_cgroup    string = '/sys/fs/cgroup'
	ram_total_bytes  ?i64
	platform_name    string
}

pub fn collect_cgroup_info(p CgroupParams) map[string]json2.Any {
	plat := if p.platform_name == '' { host_platform_key() } else { p.platform_name.to_lower() }
	mut out := map[string]json2.Any{}
	if !plat.starts_with('linux') {
		out['cgroup_version'] = json2.Any(json2.Null{})
		out['cgroup_path'] = json2.Any(json2.Null{})
		out['cgroup_throttled'] = json2.Any(false)
		out['cpu_max'] = json2.Any(json2.Null{})
		out['cpu_quota'] = json2.Any(json2.Null{})
		out['cpu_quota_us'] = json2.Any(json2.Null{})
		out['cpu_period_us'] = json2.Any(json2.Null{})
		out['memory_max'] = json2.Any(json2.Null{})
		out['memory_max_bytes'] = json2.Any(json2.Null{})
		out['memory_high'] = json2.Any(json2.Null{})
		out['memory_high_bytes'] = json2.Any(json2.Null{})
		out['pids_max'] = json2.Any(json2.Null{})
		out['throttle_reasons'] = json2.Any([]json2.Any{})
		return out
	}

	cg_text := read_trimmed_if_file(p.proc_self_cgroup) or {
		out['cgroup_version'] = json2.Any(json2.Null{})
		out['cgroup_path'] = json2.Any(json2.Null{})
		out['cgroup_throttled'] = json2.Any(false)
		out['cpu_max'] = json2.Any(json2.Null{})
		out['cpu_quota'] = json2.Any(json2.Null{})
		out['cpu_quota_us'] = json2.Any(json2.Null{})
		out['cpu_period_us'] = json2.Any(json2.Null{})
		out['memory_max'] = json2.Any(json2.Null{})
		out['memory_max_bytes'] = json2.Any(json2.Null{})
		out['memory_high'] = json2.Any(json2.Null{})
		out['memory_high_bytes'] = json2.Any(json2.Null{})
		out['pids_max'] = json2.Any(json2.Null{})
		out['throttle_reasons'] = json2.Any([]json2.Any{})
		return out
	}

	mut v2_rel := ?string(none)
	mut v1_ctrls := map[string]string{}
	for line in cg_text.split_into_lines() {
		parts := line.split_nth(':', 3)
		if parts.len != 3 {
			continue
		}
		if parts[0] == '0' && parts[1] == '' {
			v2_rel = parts[2]
		} else {
			for ctrl in parts[1].split(',') {
				if ctrl != '' {
					v1_ctrls[ctrl] = parts[2]
				}
			}
		}
	}

	mut cg_ver := ?int(none)
	mut cg_path := ?string(none)
	mut cpu_max_raw := ?string(none)
	mut cpu_quota_us := ?i64(none)
	mut cpu_period_us := ?i64(none)
	mut cpu_quota_pct := ?f64(none)
	mut mem_max_raw := ?string(none)
	mut mem_max_bytes := ?i64(none)
	mut mem_high_raw := ?string(none)
	mut mem_high_bytes := ?i64(none)
	mut pids_max_raw := ?string(none)
	mut reasons := []string{}

	if rel := v2_rel {
		if os.exists(p.sys_fs_cgroup) {
			cg_ver = 2
			cg_path = rel
			mut leaf := os.join_path(p.sys_fs_cgroup, rel.trim_left('/'))
			if !os.exists(leaf) {
				leaf = p.sys_fs_cgroup
			}
			dirs := ancestor_dirs(leaf, p.sys_fs_cgroup)
			mut best_ratio := ?f64(none)
			for d in dirs {
				if txt := read_trimmed_if_file(os.join_path(d, 'cpu.max')) {
					if cpu_max_raw == none {
						cpu_max_raw = txt
					}
					toks := txt.split(' ')
					if toks.len >= 2 && toks[0] != 'max' {
						q_us := toks[0].i64()
						p_us := toks[1].i64()
						if p_us > 0 && q_us > 0 {
							ratio := f64(q_us) / f64(p_us)
							if br := best_ratio {
								if ratio < br {
									best_ratio = ratio
									cpu_quota_us = q_us
									cpu_period_us = p_us
									cpu_max_raw = txt
								}
							} else {
								best_ratio = ratio
								cpu_quota_us = q_us
								cpu_period_us = p_us
								cpu_max_raw = txt
							}
						}
					}
				}
				if mmax := read_trimmed_if_file(os.join_path(d, 'memory.max')) {
					if mem_max_raw == none {
						mem_max_raw = mmax
					}
					if mmax != 'max' && is_all_digits(mmax) {
						val := mmax.i64()
						if cur := mem_max_bytes {
							if val < cur {
								mem_max_bytes = val
								mem_max_raw = mmax
							}
						} else {
							mem_max_bytes = val
							mem_max_raw = mmax
						}
					}
				}
				if mhigh := read_trimmed_if_file(os.join_path(d, 'memory.high')) {
					if mem_high_raw == none {
						mem_high_raw = mhigh
					}
					if mhigh != 'max' && is_all_digits(mhigh) {
						val := mhigh.i64()
						if cur := mem_high_bytes {
							if val < cur {
								mem_high_bytes = val
								mem_high_raw = mhigh
							}
						} else {
							mem_high_bytes = val
							mem_high_raw = mhigh
						}
					}
				}
				if pmax := read_trimmed_if_file(os.join_path(d, 'pids.max')) {
					if pids_max_raw == none {
						pids_max_raw = pmax
					}
				}
			}
			if br := best_ratio {
				pct := round_places(br * 100.0, 2)
				cpu_quota_pct = pct
				raw_lbl := cpu_max_raw or { '' }
				reasons << 'cgroup v2 cpu.max=${raw_lbl} (${pct}%)'
			}
		}
	} else if v1_ctrls.len > 0 && os.exists(p.sys_fs_cgroup) {
		cg_ver = 1
		cpu_rel := v1_ctrls['cpu'] or { v1_ctrls['cpu,cpuacct'] or { '' } }
		mem_rel := v1_ctrls['memory'] or { '' }
		if cpu_rel != '' {
			cg_path = cpu_rel
			mut cpu_dir := os.join_path(p.sys_fs_cgroup, 'cpu', cpu_rel.trim_left('/'))
			if !os.exists(cpu_dir) {
				cpu_dir = os.join_path(p.sys_fs_cgroup, 'cpu,cpuacct', cpu_rel.trim_left('/'))
			}
			if q_txt := read_trimmed_if_file(os.join_path(cpu_dir, 'cpu.cfs_quota_us')) {
				if p_txt := read_trimmed_if_file(os.join_path(cpu_dir, 'cpu.cfs_period_us')) {
					cpu_max_raw = '${q_txt} ${p_txt}'
					q_us := q_txt.i64()
					p_us := p_txt.i64()
					if q_us > 0 && p_us > 0 {
						cpu_quota_us = q_us
						cpu_period_us = p_us
						pct := round_places((f64(q_us) / f64(p_us)) * 100.0, 2)
						cpu_quota_pct = pct
						reasons << 'cgroup v1 cpu quota=${pct}%'
					}
				}
			}
		}
		if mem_rel != '' {
			if cg_path == none {
				cg_path = mem_rel
			}
			mem_dir := os.join_path(p.sys_fs_cgroup, 'memory', mem_rel.trim_left('/'))
			if lim_txt := read_trimmed_if_file(os.join_path(mem_dir, 'memory.limit_in_bytes')) {
				if is_all_digits(lim_txt) {
					mem_max_raw = lim_txt
					val := lim_txt.i64()
					if val < (i64(1) << 60) {
						mem_max_bytes = val
					}
				}
			}
		}
	}

	mem_cap_thresh := if rtb := p.ram_total_bytes { rtb } else { i64(1) << 60 }
	if mmb := mem_max_bytes {
		if mmb < mem_cap_thresh {
			reasons << 'memory.max=${mmb} bytes (${round_places(f64(mmb) / f64(i64(1) << 30), 2)} GiB)'
		}
	}
	if mhb := mem_high_bytes {
		if mhb < mem_cap_thresh {
			reasons << 'memory.high=${mhb} bytes (${round_places(f64(mhb) / f64(i64(1) << 30), 2)} GiB)'
		}
	}

	mut reason_arr := []json2.Any{cap: reasons.len}
	for r in reasons {
		reason_arr << json2.Any(r)
	}
	out['cgroup_version'] = opt_int_any(cg_ver)
	out['cgroup_path'] = opt_str_any(cg_path)
	out['cgroup_throttled'] = json2.Any(reasons.len > 0)
	out['cpu_max'] = opt_str_any(cpu_max_raw)
	out['cpu_quota'] = if pct := cpu_quota_pct {
		json2.Any('${pct}%')
	} else {
		json2.Any(json2.Null{})
	}
	out['cpu_quota_us'] = opt_i64_any(cpu_quota_us)
	out['cpu_period_us'] = opt_i64_any(cpu_period_us)
	out['memory_max'] = opt_str_any(mem_max_raw)
	out['memory_max_bytes'] = opt_i64_any(mem_max_bytes)
	out['memory_high'] = opt_str_any(mem_high_raw)
	out['memory_high_bytes'] = opt_i64_any(mem_high_bytes)
	out['pids_max'] = opt_str_any(pids_max_raw)
	out['throttle_reasons'] = json2.Any(reason_arr)
	return out
}

pub fn measure_artifact(path string) !map[string]json2.Any {
	resolved := os.real_path(path)
	mut out := map[string]json2.Any{}
	if os.is_dir(resolved) {
		mut total := i64(0)
		mut file_count := 0
		os.walk(resolved, fn [mut total, mut file_count] (p string) {
			if os.is_file(p) && !os.is_link(p) {
				total += i64(os.file_size(p))
				file_count++
			}
		})
		out['path'] = json2.Any(resolved)
		out['name'] = json2.Any(os.file_name(resolved))
		out['kind'] = json2.Any('directory')
		out['size_bytes'] = json2.Any(total)
		out['size_mib'] = json2.Any(round3(f64(total) / f64(1024 * 1024)))
		out['file_count'] = json2.Any(file_count)
		out['sha256'] = json2.Any(json2.Null{})
		return out
	}
	data := os.read_bytes(resolved)!
	out['path'] = json2.Any(resolved)
	out['name'] = json2.Any(os.file_name(resolved))
	out['kind'] = json2.Any('file')
	out['size_bytes'] = json2.Any(i64(data.len))
	out['size_mib'] = json2.Any(round3(f64(data.len) / f64(1024 * 1024)))
	out['sha256'] = json2.Any(sha256.hexhash(data.bytestr()))
	return out
}

pub fn measure_package_files(paths []string) map[string]json2.Any {
	mut seen := map[string]bool{}
	mut total := i64(0)
	mut file_count := 0
	for raw in paths {
		p := os.real_path(raw)
		if !os.exists(p) {
			continue
		}
		if os.is_file(p) && !os.is_link(p) {
			if !seen[p] {
				seen[p] = true
				total += i64(os.file_size(p))
				file_count++
			}
		} else if os.is_dir(p) {
			os.walk(p, fn [mut seen, mut total, mut file_count] (item string) {
				if os.is_file(item) && !os.is_link(item) {
					ri := os.real_path(item)
					if !seen[ri] {
						seen[ri] = true
						total += i64(os.file_size(ri))
						file_count++
					}
				}
			})
		}
	}
	mut out := map[string]json2.Any{}
	out['kind'] = json2.Any('package_files')
	out['size_bytes'] = json2.Any(total)
	out['size_mib'] = json2.Any(round3(f64(total) / f64(1024 * 1024)))
	out['file_count'] = json2.Any(file_count)
	return out
}

pub fn probe_cmd_first_line(argv []string) ?string {
	_, output := run_cmd_capture(argv)
	text := output.trim_space()
	if text == '' {
		return none
	}
	lines := text.split_into_lines()
	if lines.len == 0 {
		return none
	}
	return lines[0].trim_space()
}

fn probe_gl_renderer(env map[string]string) ?string {
	$if !linux {
		return none
	}
	if (env['DISPLAY'] or { '' }) == '' {
		return none
	}
	rc, output := run_cmd_capture(['glxinfo', '-B'])
	if rc != 0 {
		return none
	}
	for line in output.split_into_lines() {
		if line.contains('OpenGL renderer string:') {
			return line.all_after(':').trim_space()
		}
	}
	return none
}

fn detect_darwin_window_manager() ?string {
	rc, output := run_cmd_capture(['launchctl', 'managername'])
	if rc != 0 {
		return none
	}
	out := output.trim_space()
	return if out == '' { none } else { out }
}

fn detect_darwin_display_count() ?int {
	$if macos {
		mut count := u32(0)
		rc := C.CGGetActiveDisplayList(0, unsafe { nil }, &count)
		if rc == 0 {
			return int(count)
		}
	}
	return none
}

fn detect_darwin_metal_device() ?string {
	$if macos {
		rc, output := run_cmd_capture(['system_profiler', 'SPDisplaysDataType', '-json'])
		if rc != 0 {
			return none
		}
		raw := json2.decode[json2.Any](output) or { return none }
		items := raw.as_map()['SPDisplaysDataType'] or { return none }.as_array()
		for item in items {
			mp := item.as_map()
			if m := mp['sppci_model'] {
				return m.str()
			}
			if n := mp['_name'] {
				return n.str()
			}
		}
	}
	return none
}

@[params]
pub struct DetectDisplayParams {
pub:
	env                 ?map[string]string
	platform_name       string
	extra_bin_dirs      []string
	darwin_manager_fn   ?fn () ?string
	darwin_displays_fn  ?fn () ?int
	darwin_metal_fn     ?fn () ?string
}

pub fn find_executable_with_fallback(name string, extra_dirs []string) ?string {
	if p := os.find_abs_path_of_executable(name) {
		return p
	}
	for dir in extra_dirs {
		d := dir.trim_space()
		if d == '' || !os.is_dir(d) {
			continue
		}
		cand := os.join_path(d, name)
		if os.is_file(cand) && os.is_executable(cand) {
			return os.real_path(cand)
		}
	}
	return none
}

pub fn probe_headless_wayland_compositors_in(extra_dirs []string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	for name in ['weston', 'cage', 'sway', 'labwc'] {
		if p := find_executable_with_fallback(name, extra_dirs) {
			out[name] = json2.Any(p)
		} else {
			out[name] = json2.Any(json2.Null{})
		}
	}
	return out
}

pub fn probe_headless_wayland_compositors() map[string]json2.Any {
	return probe_headless_wayland_compositors_in([])
}

pub fn probe_x11_servers_in(which_fn ?fn (string) ?string, extra_dirs []string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	for name in ['xvfb-run', 'Xvfb', 'Xvnc'] {
		found := if wf := which_fn {
			wf(name)
		} else {
			find_executable_with_fallback(name, extra_dirs)
		}
		if p := found {
			out[name] = json2.Any(p)
		} else {
			out[name] = json2.Any(json2.Null{})
		}
	}
	return out
}

pub fn probe_x11_servers(which_fn ?fn (string) ?string) map[string]json2.Any {
	return probe_x11_servers_in(which_fn, [])
}

pub fn select_headless_wayland_compositor(requested string, available map[string]string) !(string, string) {
	req := requested.trim_space().to_lower()
	match req {
		'weston-headless', 'weston' {
			if p := available['weston'] {
				if p != '' {
					return 'weston', p
				}
			}
			return error('weston binary not installed for headless Wayland')
		}
		'cage-headless', 'cage' {
			if p := available['cage'] {
				if p != '' {
					return 'cage', p
				}
			}
			return error('cage binary not installed for headless Wayland')
		}
		'auto' {
			if p := available['weston'] {
				if p != '' {
					return 'weston', p
				}
			}
			if p := available['cage'] {
				if p != '' {
					return 'cage', p
				}
			}
			return error('no supported headless Wayland compositor installed (tried weston, cage)')
		}
		else {
			return error('unsupported --wayland-backend=${requested} (expected none|auto|weston-headless|cage-headless)')
		}
	}
}

pub fn classify_linux_display_backend(environ map[string]string, software_gl bool) string {
	wayland := (environ['WAYLAND_DISPLAY'] or { '' }).trim_space()
	x11 := (environ['DISPLAY'] or { '' }).trim_space()
	session := (environ['XDG_SESSION_TYPE'] or { '' }).trim_space().to_lower()
	wlr_backends := (environ['WLR_BACKENDS'] or { '' }).trim_space().to_lower()
	weston_be := (environ['WESTON_BACKEND'] or { '' }).trim_space().to_lower()
	nested_marker := (environ['WITTY_BENCH_NESTED_WAYLAND'] or { '' }).trim_space().to_lower()

	if wayland != '' {
		if wlr_backends.contains('headless') || weston_be.contains('headless') ||
			wayland.contains('headless') {
			return 'headless_wayland'
		}
		if nested_marker in ['1', 'true', 'yes'] || (x11 != '' && session == 'x11') {
			return 'nested_wayland'
		}
		return 'native_wayland'
	}
	if x11 != '' {
		if (environ['XVNC_SERVER'] or { '' }) != '' || session == 'xvnc' {
			return 'xvnc'
		}
		if session == 'wayland' || (environ['XWAYLAND'] or { '' }) != '' {
			return 'xwayland'
		}
		if software_gl || (environ['XVFB_SERVER'] or { '' }) != '' || session == 'xvfb' {
			return 'xvfb'
		}
		return 'native_x11'
	}
	return 'none'
}

pub struct HeadlessWaylandSession {
pub:
	status          string
	classification  string
	backend         string
	compositor      string
	compositor_name string
	socket_name     string
	xdg_runtime     string
	env_overrides   map[string]string
	root_pid        int
	reason          string
mut:
	proc            &os.Process = unsafe { nil }
}

pub fn mark_extra_fds_cloexec() {
	$if linux {
		if entries := os.ls('/proc/self/fd') {
			for name in entries {
				if !is_all_digits(name) {
					continue
				}
				fd := name.int()
				if fd >= 3 {
					flags := C.fcntl(fd, C.F_GETFD, unsafe { nil })
					if flags >= 0 {
						_ = C.fcntl(fd, C.F_SETFD, voidptr(uint(flags | C.FD_CLOEXEC)))
					}
				}
			}
			return
		}
	}
	$if !windows {
		for fd := 3; fd < 256; fd++ {
			flags := C.fcntl(fd, C.F_GETFD, unsafe { nil })
			if flags >= 0 {
				_ = C.fcntl(fd, C.F_SETFD, voidptr(uint(flags | C.FD_CLOEXEC)))
			}
		}
	}
}

pub fn collect_linux_descendants(root_pid int, proc_root string) []int {
	mut out := []int{}
	if root_pid <= 0 {
		return out
	}
	pr := if proc_root == '' { '/proc' } else { proc_root }
	entries := os.ls(pr) or { return out }
	mut children := map[int][]int{}
	for name in entries {
		if !is_all_digits(name) {
			continue
		}
		stat_text := os.read_file(os.join_path(pr, name, 'stat')) or { continue }
		lparen := stat_text.index('(') or { continue }
		rparen := stat_text.last_index(')') or { continue }
		if rparen <= lparen {
			continue
		}
		pid := stat_text[..lparen].trim_space().int()
		rest := stat_text[rparen + 1..].trim_space().fields()
		if rest.len < 2 || !is_all_digits(rest[1]) {
			continue
		}
		ppid := rest[1].int()
		mut kids := children[ppid] or { []int{} }
		kids << pid
		children[ppid] = kids
	}
	mut queue := [root_pid]
	mut seen := map[int]bool{}
	seen[root_pid] = true
	for queue.len > 0 {
		cur := queue[0]
		queue.delete(0)
		for k in (children[cur] or { []int{} }) {
			if !seen[k] {
				seen[k] = true
				out << k
				queue << k
			}
		}
	}
	return out
}

pub fn terminate_process_group(mut p os.Process) {
	pid := p.pid
	descendants := collect_linux_descendants(pid, '/proc')
	$if !windows {
		if pid > 0 {
			_ = C.kill(-pid, C.SIGTERM)
		}
	}
	if p.is_alive() {
		p.signal_term()
		sw := time.new_stopwatch()
		for p.is_alive() && sw.elapsed().seconds() < 2.0 {
			time.sleep(20 * time.millisecond)
		}
	}
	if p.is_alive() {
		p.signal_pgkill()
		if p.is_alive() {
			p.signal_kill()
		}
	} else {
		p.signal_pgkill()
	}
	p.wait()
	p.close()
	$if !windows {
		for dpid in descendants {
			if os.exists('/proc/${dpid}') {
				_ = C.kill(dpid, C.SIGKILL)
			}
		}
	}
}

pub fn build_display_isolation_env(wl_active bool, wl_overrides map[string]string, xvnc_active bool, xvnc_display string) ([]string, map[string]string) {
	return build_x11_wayland_isolation_env(wl_active, wl_overrides, xvnc_active, xvnc_display,
		'xvnc')
}

pub fn build_x11_wayland_isolation_env(wl_active bool, wl_overrides map[string]string, x11_active bool, x11_display string, x11_backend string) ([]string, map[string]string) {
	mut unset_keys := []string{}
	mut set_kv := map[string]string{}
	x11_kind := if x11_backend.trim_space().to_lower() == 'xvfb' { 'xvfb' } else { 'xvnc' }
	x11_marker_key := if x11_kind == 'xvfb' { 'XVFB_SERVER' } else { 'XVNC_SERVER' }
	if wl_active && !x11_active {
		for k, v in wl_overrides {
			set_kv[k] = v
		}
		unset_keys = ['DISPLAY', 'XAUTHORITY', 'XVNC_SERVER', 'XVFB_SERVER']
	} else if x11_active && !wl_active {
		set_kv['DISPLAY'] = x11_display
		set_kv[x11_marker_key] = '1'
		set_kv['XDG_SESSION_TYPE'] = x11_kind
		unset_keys = ['WAYLAND_DISPLAY', 'WAYLAND_SOCKET', 'WESTON_BACKEND', 'WLR_BACKENDS']
	} else if wl_active && x11_active {
		for k, v in wl_overrides {
			set_kv[k] = v
		}
		set_kv['DISPLAY'] = x11_display
		set_kv[x11_marker_key] = '1'
		unset_keys = ['WAYLAND_SOCKET']
	}
	return unset_keys, set_kv
}

fn find_wayland_socket(runtime_dir string) ?string {
	entries := os.ls(runtime_dir) or { return none }
	for name in entries {
		if name.starts_with('wayland-') && !name.ends_with('.lock') {
			return name
		}
	}
	return none
}

// start_headless_wayland_session launches an isolated headless Wayland compositor
// (weston --backend=headless or cage with WLR_BACKENDS=headless) without touching user configs
// or leaking into the active desktop session.
pub fn start_headless_wayland_session(work_dir string, requested string) HeadlessWaylandSession {
	return start_headless_wayland_session_with_dirs(work_dir, requested, [])
}

pub fn start_headless_wayland_session_with_dirs(work_dir string, requested string, extra_dirs []string) HeadlessWaylandSession {
	req := requested.trim_space().to_lower()
	if req == '' || req == 'none' {
		return HeadlessWaylandSession{
			status:         'not_run'
			classification: Classification.not_run.code()
			reason:         'headless wayland session not requested'
		}
	}
	if host_platform_key() != 'linux' {
		return HeadlessWaylandSession{
			status:         'unsupported'
			classification: Classification.unsupported.code()
			reason:         'headless Wayland compositors require Linux'
		}
	}
	mut available := map[string]string{}
	for name in ['weston', 'cage'] {
		if p := find_executable_with_fallback(name, extra_dirs) {
			available[name] = p
		}
	}
	comp_name, comp_bin := select_headless_wayland_compositor(req, available) or {
		return HeadlessWaylandSession{
			status:         'unsupported'
			classification: Classification.unsupported.code()
			reason:         err.msg()
		}
	}

	runtime_dir := os.join_path(work_dir, 'wayland_runtime')
	os.mkdir_all(runtime_dir) or {
		return HeadlessWaylandSession{
			status:         'blocked'
			classification: Classification.blocked.code()
			reason:         'failed to create isolated XDG_RUNTIME_DIR: ${err.msg()}'
		}
	}
	os.chmod(runtime_dir, 0o700) or {}

	mut env := os.environ()
	env.delete('WAYLAND_DISPLAY')
	env.delete('WAYLAND_SOCKET')
	env.delete('DISPLAY')
	env['XDG_RUNTIME_DIR'] = runtime_dir

	mut p := os.new_process(comp_bin)
	p.use_pgroup = true
	mut env_overrides := map[string]string{}
	env_overrides['XDG_RUNTIME_DIR'] = runtime_dir
	expected_sock := 'witty-bench-wayland-0'
	if comp_name == 'weston' {
		p.set_args(['--backend=headless', '--no-config', '--socket=${expected_sock}'])
		env['WESTON_BACKEND'] = 'headless'
		env_overrides['WESTON_BACKEND'] = 'headless'
	} else {
		sleep_bin := os.find_abs_path_of_executable('sleep') or { 'sleep' }
		p.set_args(['--', sleep_bin, '7200'])
		env['WLR_BACKENDS'] = 'headless'
		env['WLR_LIBINPUT_NO_DEVICES'] = '1'
		env['LIBSEAT_BACKEND'] = 'noop'
		if (env['WLR_RENDERER'] or { '' }) == ''
			&& (!os.exists('/dev/dri/renderD128') || env['LIBGL_ALWAYS_SOFTWARE'] or { '' } in ['1', 'true', 'yes']) {
			env['WLR_RENDERER'] = 'pixman'
		}
		env_overrides['WLR_BACKENDS'] = 'headless'
		env_overrides['WLR_LIBINPUT_NO_DEVICES'] = '1'
	}
	p.set_environment(env)
	p.set_redirect_stdio()
	mark_extra_fds_cloexec()
	p.run()

	mut sock_name := ''
	sw := time.new_stopwatch()
	for p.is_alive() && sw.elapsed().seconds() < 5.0 {
		if comp_name == 'weston' {
			if os.exists(os.join_path(runtime_dir, expected_sock)) {
				sock_name = expected_sock
				break
			}
		} else if found := find_wayland_socket(runtime_dir) {
			sock_name = found
			break
		}
		time.sleep(25 * time.millisecond)
	}
	if sock_name == '' || !p.is_alive() {
		err_out := p.stderr_slurp()
		terminate_process_group(mut p)
		return HeadlessWaylandSession{
			status:          'unsupported'
			classification:  Classification.unsupported.code()
			compositor:      comp_bin
			compositor_name: comp_name
			reason:          '${comp_name} headless compositor failed to bind socket in ${runtime_dir}: ${err_out.trim_space()}'
		}
	}
	env_overrides['WAYLAND_DISPLAY'] = sock_name
	return HeadlessWaylandSession{
		status:          'ok'
		classification:  Classification.pass.code()
		backend:         'headless_wayland'
		compositor:      comp_bin
		compositor_name: comp_name
		socket_name:     sock_name
		xdg_runtime:     runtime_dir
		env_overrides:   env_overrides
		root_pid:        p.pid
		proc:            p
	}
}

pub fn (mut s HeadlessWaylandSession) stop() {
	if s.proc != unsafe { nil } {
		terminate_process_group(mut s.proc)
		s.proc = unsafe { nil }
	}
}

pub struct XvncSession {
pub:
	status         string
	classification string
	backend        string
	server_bin     string
	display_name   string
	root_pid       int
	reason         string
mut:
	proc           &os.Process = unsafe { nil }
}

pub fn find_free_x_display(start_num int, max_num int, sock_dir string, lock_dir string) ?int {
	sdir := if sock_dir == '' { '/tmp/.X11-unix' } else { sock_dir }
	ldir := if lock_dir == '' { '/tmp' } else { lock_dir }
	for d := start_num; d <= max_num; d++ {
		if !os.exists(os.join_path(sdir, 'X${d}')) && !os.exists(os.join_path(ldir, '.X${d}-lock')) {
			return d
		}
	}
	return none
}

// start_xvnc_session launches an isolated TigerVNC Xvnc or Xvfb server on an unused display
// without listening TCP sockets and tears it down cleanly on stop().
pub fn start_xvnc_session(requested string) XvncSession {
	return start_xvnc_session_with_dirs(requested, [])
}

pub fn start_xvnc_session_with_dirs(requested string, extra_dirs []string) XvncSession {
	req := requested.trim_space().to_lower()
	if req == '' || req == 'none' {
		return XvncSession{
			status:         'not_run'
			classification: Classification.not_run.code()
			reason:         'Xvnc/Xvfb session not requested'
		}
	}
	if req !in ['xvnc', 'xvfb', 'auto'] {
		return XvncSession{
			status:         'unsupported'
			classification: Classification.unsupported.code()
			reason:         'unsupported --x11-backend=${requested} (expected none|auto|xvnc|xvfb)'
		}
	}
	if host_platform_key() != 'linux' {
		return XvncSession{
			status:         'unsupported'
			classification: Classification.unsupported.code()
			reason:         'Xvnc/Xvfb headless sessions require Linux'
		}
	}
	mut selected_kind := ''
	mut srv_bin := ''
	if req == 'xvfb' {
		srv_bin = find_executable_with_fallback('Xvfb', extra_dirs) or {
			return XvncSession{
				status:         'unsupported'
				classification: Classification.unsupported.code()
				reason:         'Xvfb binary not installed on PATH or extra dirs'
			}
		}
		selected_kind = 'xvfb'
	} else if req == 'xvnc' {
		srv_bin = find_executable_with_fallback('Xvnc', extra_dirs) or {
			return XvncSession{
				status:         'unsupported'
				classification: Classification.unsupported.code()
				reason:         'Xvnc binary not installed on PATH or extra dirs'
			}
		}
		selected_kind = 'xvnc'
	} else {
		if vb := find_executable_with_fallback('Xvnc', extra_dirs) {
			srv_bin = vb
			selected_kind = 'xvnc'
		} else if fb := find_executable_with_fallback('Xvfb', extra_dirs) {
			srv_bin = fb
			selected_kind = 'xvfb'
		} else {
			return XvncSession{
				status:         'unsupported'
				classification: Classification.unsupported.code()
				reason:         'neither Xvnc nor Xvfb installed on PATH or extra dirs'
			}
		}
	}
	disp_num := find_free_x_display(95, 199, '', '') or {
		return XvncSession{
			status:         'blocked'
			classification: Classification.blocked.code()
			server_bin:     srv_bin
			reason:         'no free X11 display numbers available in range :95..:199'
		}
	}
	disp_name := ':${disp_num}'
	sock_path := '/tmp/.X11-unix/X${disp_num}'

	mut p := os.new_process(srv_bin)
	p.use_pgroup = true
	if selected_kind == 'xvfb' {
		p.set_args([disp_name, '-screen', '0', '1920x1080x24', '-nolisten', 'tcp'])
	} else {
		p.set_args([disp_name, '-geometry', '1920x1080', '-depth', '24', '-SecurityTypes', 'None',
			'-nolisten', 'tcp'])
	}
	p.set_redirect_stdio()
	mark_extra_fds_cloexec()
	p.run()

	sw := time.new_stopwatch()
	for p.is_alive() && !os.exists(sock_path) && sw.elapsed().seconds() < 5.0 {
		time.sleep(25 * time.millisecond)
	}
	if !os.exists(sock_path) || !p.is_alive() {
		err_out := p.stderr_slurp()
		terminate_process_group(mut p)
		return XvncSession{
			status:         'unsupported'
			classification: Classification.unsupported.code()
			backend:        selected_kind
			server_bin:     srv_bin
			display_name:   disp_name
			reason:         '${selected_kind} failed to bind ${disp_path(sock_path)}: ${err_out.trim_space()}'
		}
	}
	return XvncSession{
		status:         'ok'
		classification: Classification.pass.code()
		backend:        selected_kind
		server_bin:     srv_bin
		display_name:   disp_name
		root_pid:       p.pid
		proc:           p
	}
}

fn disp_path(p string) string {
	return p
}

pub fn (mut s XvncSession) stop() {
	if s.proc != unsafe { nil } {
		terminate_process_group(mut s.proc)
		s.proc = unsafe { nil }
	}
}

pub fn detect_display(p DetectDisplayParams) map[string]json2.Any {
	environ := if pe := p.env { pe.clone() } else { os.environ() }
	sysname := if p.platform_name != '' {
		p.platform_name.to_lower()
	} else {
		host_platform_key()
	}
	mut out := map[string]json2.Any{}
	if sysname == 'linux' {
		wayland := (environ['WAYLAND_DISPLAY'] or { '' }).trim_space()
		x11 := (environ['DISPLAY'] or { '' }).trim_space()
		session := (environ['XDG_SESSION_TYPE'] or { '' }).trim_space()
		x11_srv := probe_x11_servers_in(none, p.extra_bin_dirs)
		xvfb := !((x11_srv['xvfb-run'] or { json2.Any(json2.Null{}) }) is json2.Null) ||
			!((x11_srv['Xvfb'] or { json2.Any(json2.Null{}) }) is json2.Null)
		xvnc_path := x11_srv['Xvnc'] or { json2.Any(json2.Null{}) }
		xvnc := !(xvnc_path is json2.Null)
		libgl_sw := (environ['LIBGL_ALWAYS_SOFTWARE'] or { '' }).trim_space().to_lower()
		gl_renderer := if x11 != '' { probe_gl_renderer(environ) } else { none }
		gl_str := gl_renderer or { '' }
		llvmpipe := gl_str.to_lower().contains('llvmpipe') || libgl_sw in ['1', 'true', 'yes']
		backend := classify_linux_display_backend(environ, llvmpipe)
		out['wayland_compositors'] = json2.Any(probe_headless_wayland_compositors_in(p.extra_bin_dirs))
		out['x11_servers'] = json2.Any(x11_srv)
		if wayland != '' {
			out['available'] = json2.Any(true)
			out['gui_window_available'] = json2.Any(true)
			out['kind'] = json2.Any('wayland')
			out['display_backend'] = json2.Any(backend)
			out['display'] = if x11 != '' { json2.Any(x11) } else { json2.Any(json2.Null{}) }
			out['wayland_display'] = json2.Any(wayland)
			out['xdg_session_type'] = if session != '' { json2.Any(session) } else { json2.Any(json2.Null{}) }
			out['xvfb_run_available'] = json2.Any(xvfb)
			out['xvnc_available'] = json2.Any(xvnc)
			out['xvnc_path'] = xvnc_path
			out['gl_renderer'] = opt_str_any(gl_renderer)
			out['software_gl'] = json2.Any(llvmpipe)
			return out
		}
		if x11 != '' {
			out['available'] = json2.Any(true)
			out['gui_window_available'] = json2.Any(true)
			out['kind'] = json2.Any('x11')
			out['display_backend'] = json2.Any(backend)
			out['display'] = json2.Any(x11)
			out['wayland_display'] = json2.Any(json2.Null{})
			out['xdg_session_type'] = if session != '' { json2.Any(session) } else { json2.Any(json2.Null{}) }
			out['xvfb_run_available'] = json2.Any(xvfb)
			out['xvnc_available'] = json2.Any(xvnc)
			out['xvnc_path'] = xvnc_path
			out['gl_renderer'] = opt_str_any(gl_renderer)
			out['software_gl'] = json2.Any(llvmpipe)
			return out
		}
		out['available'] = json2.Any(false)
		out['gui_window_available'] = json2.Any(false)
		out['kind'] = json2.Any(json2.Null{})
		out['display_backend'] = json2.Any('none')
		out['display'] = json2.Any(json2.Null{})
		out['wayland_display'] = json2.Any(json2.Null{})
		out['xdg_session_type'] = if session != '' { json2.Any(session) } else { json2.Any(json2.Null{}) }
		out['xvfb_run_available'] = json2.Any(xvfb)
		out['xvnc_available'] = json2.Any(xvnc)
		out['xvnc_path'] = xvnc_path
		out['gl_renderer'] = json2.Any(json2.Null{})
		out['software_gl'] = json2.Any(llvmpipe)
		out['reason'] = json2.Any('neither DISPLAY nor WAYLAND_DISPLAY is set')
		return out
	}

	if sysname == 'darwin' || sysname == 'macos' {
		mgr := if f := p.darwin_manager_fn { f() } else { detect_darwin_window_manager() }
		active_displays := if f := p.darwin_displays_fn { f() } else { detect_darwin_display_count() }
		metal_dev := if f := p.darwin_metal_fn { f() } else { detect_darwin_metal_device() }
		if (mgr or { '' }) != 'Aqua' {
			mgr_lbl := mgr or { 'unknown' }
			out['available'] = json2.Any(false)
			out['gui_window_available'] = json2.Any(false)
			out['offscreen_metal_supported'] = json2.Any(metal_dev != none)
			out['kind'] = json2.Any('headless_background')
			out['display_backend'] = json2.Any('headless_background')
			out['manager'] = opt_str_any(mgr)
			out['active_displays'] = opt_int_any(active_displays)
			out['gl_renderer'] = opt_str_any(metal_dev)
			out['software_gl'] = json2.Any(false)
			out['reason'] = json2.Any('headless macOS CI runner lacks Aqua WindowServer/NSGL display session (launchctl managername=${mgr_lbl})')
			return out
		}
		if disp_cnt := active_displays {
			if disp_cnt == 0 {
				out['available'] = json2.Any(false)
				out['gui_window_available'] = json2.Any(false)
				out['offscreen_metal_supported'] = json2.Any(true)
				out['kind'] = json2.Any('aqua_no_display')
				out['display_backend'] = json2.Any('aqua_no_display')
				out['manager'] = opt_str_any(mgr)
				out['active_displays'] = json2.Any(0)
				out['gl_renderer'] = json2.Any(metal_dev or { 'Apple Metal (offscreen)' })
				out['software_gl'] = json2.Any(false)
				out['reason'] = json2.Any('macOS Aqua session has 0 active CoreGraphics displays (WindowServer/NSGL window presentation unavailable; offscreen Metal supported)')
				return out
			}
		}
		out['available'] = json2.Any(true)
		out['gui_window_available'] = json2.Any(true)
		out['offscreen_metal_supported'] = json2.Any(true)
		out['kind'] = json2.Any('cocoa_metal')
		out['display_backend'] = json2.Any('native_macos')
		out['manager'] = opt_str_any(mgr)
		out['active_displays'] = opt_int_any(active_displays)
		out['gl_renderer'] = json2.Any(metal_dev or { 'Apple Metal' })
		out['software_gl'] = json2.Any(false)
		return out
	}

	if sysname == 'windows' {
		gallium := (environ['GALLIUM_DRIVER'] or { '' }).trim_space().to_lower()
		sw_gl := gallium in ['llvmpipe', 'softpipe', 'swr']
		gl_renderer := if sw_gl { 'Mesa ${gallium} (WGL)' } else { 'Windows WGL' }
		mut monitors := ?int(none)
		$if windows {
			monitors = C.GetSystemMetrics(80)
		}
		out['available'] = json2.Any(true)
		out['gui_window_available'] = json2.Any(true)
		out['kind'] = json2.Any('win32_wgl')
		out['display_backend'] = json2.Any('native_windows')
		out['active_displays'] = opt_int_any(monitors)
		out['gl_renderer'] = json2.Any(gl_renderer)
		out['software_gl'] = json2.Any(sw_gl)
		return out
	}

	out['available'] = json2.Any(false)
	out['gui_window_available'] = json2.Any(false)
	out['kind'] = json2.Any(json2.Null{})
	out['display_backend'] = json2.Any('none')
	out['gl_renderer'] = json2.Any(json2.Null{})
	out['software_gl'] = json2.Any(false)
	out['reason'] = json2.Any('unknown OS ${sysname}')
	return out
}

pub fn read_cpu_model() ?string {
	$if linux {
		txt := os.read_file('/proc/cpuinfo') or { return none }
		for line in txt.split_into_lines() {
			if line.to_lower().starts_with('model name') {
				return line.all_after(':').trim_space()
			}
		}
	} $else $if macos {
		if out := probe_cmd_first_line(['sysctl', '-n', 'machdep.cpu.brand_string']) {
			return out
		}
	} $else $if windows {
		rc, output := run_cmd_capture(['reg', 'query', r'HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0', '/v', 'ProcessorNameString'])
		if rc == 0 {
			for line in output.split_into_lines() {
				if line.contains('ProcessorNameString') {
					return line.all_after('REG_SZ').trim_space()
				}
			}
		}
	}
	return os.uname().machine
}

pub fn read_total_ram_bytes() ?i64 {
	$if linux {
		txt := os.read_file('/proc/meminfo') or { return none }
		for line in txt.split_into_lines() {
			if line.starts_with('MemTotal:') {
				parts := line.all_after(':').trim_space().fields()
				if parts.len > 0 && is_all_digits(parts[0]) {
					return parts[0].i64() * 1024
				}
			}
		}
	} $else $if macos {
		if out := probe_cmd_first_line(['sysctl', '-n', 'hw.memsize']) {
			if is_all_digits(out) {
				return out.i64()
			}
		}
	} $else $if windows {
		mut st := C.MEMORYSTATUSEX{}
		st.dwLength = u32(sizeof(C.MEMORYSTATUSEX))
		if C.GlobalMemoryStatusEx(&st) {
			return i64(st.ullTotalPhys)
		}
	}
	return none
}

pub fn read_available_ram_bytes() ?i64 {
	$if linux {
		txt := os.read_file('/proc/meminfo') or { return none }
		for line in txt.split_into_lines() {
			if line.starts_with('MemAvailable:') {
				parts := line.all_after(':').trim_space().fields()
				if parts.len > 0 && is_all_digits(parts[0]) {
					return parts[0].i64() * 1024
				}
			}
		}
	} $else $if macos {
		if total := read_total_ram_bytes() {
			return total / 2
		}
	} $else $if windows {
		mut st := C.MEMORYSTATUSEX{}
		st.dwLength = u32(sizeof(C.MEMORYSTATUSEX))
		if C.GlobalMemoryStatusEx(&st) {
			return i64(st.ullAvailPhys)
		}
	}
	return read_total_ram_bytes()
}

@[params]
pub struct EnvParams {
pub:
	build_flags     []string
	sample_sizes    map[string]json2.Any
	env             ?map[string]string
	extra_bin_dirs  []string
	witty_repo_dir  string
	witty_commit    string
	witty_git_dirty ?bool
}

pub fn collect_build_and_vcs_metadata(p EnvParams) map[string]json2.Any {
	mut commit := if p.witty_commit != '' { ?string(p.witty_commit) } else { none }
	mut dirty := p.witty_git_dirty
	if p.witty_repo_dir != '' && os.exists(os.join_path(p.witty_repo_dir, '.git')) {
		if commit == none {
			rc, output := run_cmd_capture(['git', '-C', p.witty_repo_dir, 'rev-parse', '--short', 'HEAD'])
			if rc == 0 && output.trim_space() != '' {
				commit = output.trim_space()
			}
		}
		if dirty == none {
			rc, output := run_cmd_capture(['git', '-C', p.witty_repo_dir, 'status', '--porcelain'])
			if rc == 0 {
				dirty = output.trim_space() != ''
			}
		}
	}
	mut compiler := probe_cmd_first_line(['clang', '--version'])
	if compiler == none {
		compiler = probe_cmd_first_line(['gcc', '--version'])
	}
	if compiler == none {
		compiler = probe_cmd_first_line(['cc', '--version'])
	}
	v_ver := probe_cmd_first_line(['v', '--version'])
	mut flags_arr := []json2.Any{cap: p.build_flags.len}
	for fl in p.build_flags {
		flags_arr << json2.Any(fl)
	}
	mut out := map[string]json2.Any{}
	out['witty_commit'] = opt_str_any(commit)
	out['witty_git_dirty'] = opt_bool_any(dirty)
	out['compiler'] = opt_str_any(compiler)
	out['v_version'] = opt_str_any(v_ver)
	out['build_flags'] = json2.Any(flags_arr)
	return out
}

pub fn utc_iso_now() string {
	t := time.utc()
	return '${t.year:04d}-${t.month:02d}-${t.day:02d}T${t.hour:02d}:${t.minute:02d}:${t.second:02d}+00:00'
}

pub fn collect_environment(p EnvParams) map[string]json2.Any {
	ram_bytes := read_total_ram_bytes()
	avail_bytes := read_available_ram_bytes()
	display := detect_display(env: p.env, extra_bin_dirs: p.extra_bin_dirs)
	cgroup := collect_cgroup_info(ram_total_bytes: ram_bytes)
	vcs := collect_build_and_vcs_metadata(p)
	u := os.uname()
	cpu_model := read_cpu_model()
	cores := runtime.nr_cpus()

	mut out := map[string]json2.Any{}
	out['timestamp_utc'] = json2.Any(utc_iso_now())
	out['hostname'] = json2.Any(os.hostname() or { 'unknown' })
	out['os'] = json2.Any(host_os_name())
	out['os_release'] = json2.Any(u.release)
	out['kernel'] = json2.Any('${u.sysname} ${u.release} (${u.version})')
	out['platform'] = json2.Any('${u.sysname}-${u.release}-${u.machine}')
	out['arch'] = json2.Any(u.machine)
	out['cpu_model'] = opt_str_any(cpu_model)
	out['cpu_count'] = json2.Any(cores)
	out['ram_total_bytes'] = opt_i64_any(ram_bytes)
	out['ram_total_mib'] = if rb := ram_bytes {
		json2.Any(round_places(f64(rb) / f64(1024 * 1024), 1))
	} else {
		json2.Any(json2.Null{})
	}
	out['ram_available_bytes'] = opt_i64_any(avail_bytes)
	out['ram_available_mib'] = if ab := avail_bytes {
		json2.Any(round_places(f64(ab) / f64(1024 * 1024), 1))
	} else {
		json2.Any(json2.Null{})
	}
	out['gnu_time_present'] = json2.Any(os.exists('/usr/bin/time'))
	out['display'] = json2.Any(display)
	out['cgroup'] = json2.Any(cgroup)
	out['cgroup_throttled'] = cgroup['cgroup_throttled'] or { json2.Any(false) }
	out['cache_semantics'] = json2.Any(cache_eviction_semantics(''))
	out['compiler'] = vcs['compiler'] or { json2.Any(json2.Null{}) }
	out['v_version'] = vcs['v_version'] or { json2.Any(json2.Null{}) }
	out['witty_commit'] = vcs['witty_commit'] or { json2.Any(json2.Null{}) }
	out['witty_git_dirty'] = vcs['witty_git_dirty'] or { json2.Any(json2.Null{}) }
	out['build_flags'] = vcs['build_flags'] or { json2.Any([]json2.Any{}) }
	out['sample_sizes'] = json2.Any(p.sample_sizes)
	return out
}
