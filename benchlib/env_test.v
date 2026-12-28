module benchlib

import json2
import os

fn make_temp_dir(prefix string) string {
	d := os.join_path(os.temp_dir(), '${prefix}_${os.getpid()}')
	os.mkdir_all(d) or { panic(err) }
	return d
}

fn test_collect_cgroup_v2_throttled_and_unlimited() {
	root := make_temp_dir('bench_cg_v2')
	defer {
		os.rmdir_all(root) or {}
	}
	sys_cg := os.join_path(root, 'sys_fs_cgroup')
	leaf := os.join_path(sys_cg, 'user.slice', 'scope.bench')
	os.mkdir_all(leaf) or { assert false }
	proc_cg := os.join_path(root, 'self_cgroup')
	os.write_file(proc_cg, '0::/user.slice/scope.bench\n') or { assert false }
	os.write_file(os.join_path(leaf, 'cpu.max'), '400000 100000\n') or { assert false }
	os.write_file(os.join_path(leaf, 'memory.max'), '${i64(4) * 1024 * 1024 * 1024}\n') or {
		assert false
	}
	os.write_file(os.join_path(leaf, 'memory.high'), '${i64(3) * 1024 * 1024 * 1024}\n') or {
		assert false
	}
	os.write_file(os.join_path(leaf, 'pids.max'), '512\n') or { assert false }

	info := collect_cgroup_info(
		proc_self_cgroup: proc_cg
		sys_fs_cgroup:    sys_cg
		ram_total_bytes:  i64(16) * 1024 * 1024 * 1024
		platform_name:    'linux'
	)
	assert (info['cgroup_version'] or { json2.Any(0) }).int() == 2
	assert (info['cgroup_throttled'] or { json2.Any(false) }).bool() == true
	assert (info['cpu_quota'] or { json2.Any(0.0) }).f64() == 400.0
	assert (info['pids_max'] or { json2.Any('') }).str() == '512'

	// Unlimited case
	os.write_file(os.join_path(leaf, 'cpu.max'), 'max 100000\n') or { assert false }
	os.write_file(os.join_path(leaf, 'memory.max'), 'max\n') or { assert false }
	os.write_file(os.join_path(leaf, 'memory.high'), 'max\n') or { assert false }
	os.write_file(os.join_path(leaf, 'pids.max'), 'max\n') or { assert false }
	unlim := collect_cgroup_info(
		proc_self_cgroup: proc_cg
		sys_fs_cgroup:    sys_cg
		ram_total_bytes:  i64(16) * 1024 * 1024 * 1024
		platform_name:    'linux'
	)
	assert (unlim['cgroup_throttled'] or { json2.Any(true) }).bool() == false
}

fn test_collect_cgroup_v1_throttled() {
	root := make_temp_dir('bench_cg_v1')
	defer {
		os.rmdir_all(root) or {}
	}
	sys_cg := os.join_path(root, 'sys_fs_cgroup')
	cpu_dir := os.join_path(sys_cg, 'cpu', 'bench')
	mem_dir := os.join_path(sys_cg, 'memory', 'bench')
	os.mkdir_all(cpu_dir) or { assert false }
	os.mkdir_all(mem_dir) or { assert false }
	proc_cg := os.join_path(root, 'self_cgroup')
	os.write_file(proc_cg, '5:cpu:/bench\n4:memory:/bench\n') or { assert false }
	os.write_file(os.join_path(cpu_dir, 'cpu.cfs_quota_us'), '200000\n') or { assert false }
	os.write_file(os.join_path(cpu_dir, 'cpu.cfs_period_us'), '100000\n') or { assert false }
	os.write_file(os.join_path(mem_dir, 'memory.limit_in_bytes'), '${i64(2) * 1024 * 1024 * 1024}\n') or {
		assert false
	}

	info := collect_cgroup_info(
		proc_self_cgroup: proc_cg
		sys_fs_cgroup:    sys_cg
		ram_total_bytes:  i64(16) * 1024 * 1024 * 1024
		platform_name:    'linux'
	)
	assert (info['cgroup_version'] or { json2.Any(0) }).int() == 1
	assert (info['cgroup_throttled'] or { json2.Any(false) }).bool() == true
	assert (info['cpu_quota'] or { json2.Any(0.0) }).f64() == 200.0
}

fn test_cache_eviction_and_display_backend_detection() {
	lin_cache := cache_eviction_semantics('linux')
	assert (lin_cache['method'] or { json2.Any('') }).str() == 'posix_fadvise(POSIX_FADV_DONTNEED)'
	mac_cache := cache_eviction_semantics('macos')
	assert (mac_cache['method'] or { json2.Any('') }).str() == 'unprivileged_first_run_no_purge'
	win_cache := cache_eviction_semantics('windows')
	assert (win_cache['method'] or { json2.Any('') }).str() == 'unprivileged_first_run_no_standby_purge'

	wl := detect_display(
		platform_name: 'linux'
		env:           {
			'WAYLAND_DISPLAY': 'wayland-0'
		}
	)
	assert (wl['display_backend'] or { json2.Any('') }).str() == 'native_wayland'

	hwl := detect_display(
		platform_name: 'linux'
		env:           {
			'WAYLAND_DISPLAY': 'witty-bench-wayland-0'
			'WESTON_BACKEND':  'headless'
		}
	)
	assert (hwl['display_backend'] or { json2.Any('') }).str() == 'headless_wayland'

	xvfb := detect_display(
		platform_name: 'linux'
		env:           {
			'DISPLAY':     ':99'
			'LIBGL_ALWAYS_SOFTWARE': '1'
		}
	)
	assert (xvfb['display_backend'] or { json2.Any('') }).str() == 'xvfb'

	mac_blocked := detect_display(
		platform_name:      'macos'
		env:                map[string]string{}
		darwin_manager_fn:  fn () ?string {
			return 'Background'
		}
		darwin_displays_fn: fn () ?int {
			return 0
		}
		darwin_metal_fn:    fn () ?string {
			return 'Paravirtual Display'
		}
	)
	assert (mac_blocked['gui_window_available'] or { json2.Any(true) }).bool() == false
	assert (mac_blocked['offscreen_metal_supported'] or { json2.Any(false) }).bool() == true
	assert (mac_blocked['display_backend'] or { json2.Any('') }).str() == 'headless_background'
}

fn test_proc_collectors_across_platforms() {
	// Mock Linux /proc tree
	root := make_temp_dir('bench_proc_lin')
	defer {
		os.rmdir_all(root) or {}
	}
	p100 := os.join_path(root, '100')
	p101 := os.join_path(root, '101')
	os.mkdir_all(p100) or { assert false }
	os.mkdir_all(p101) or { assert false }
	os.write_file(os.join_path(p100, 'stat'), '100 (witty) S 1 100 100 0 -1 0 0 0 0 0 50 10 0 0 20 0 1 0 0 0 0\n') or {
		assert false
	}
	os.write_file(os.join_path(p100, 'smaps_rollup'), 'Rss: 30720 kB\nPss: 24576 kB\n') or {
		assert false
	}
	os.write_file(os.join_path(p100, 'status'), 'VmRSS: 30720 kB\nvoluntary_ctxt_switches: 40\nnonvoluntary_ctxt_switches: 5\n') or {
		assert false
	}
	os.write_file(os.join_path(p101, 'stat'), '101 (zsh) S 100 101 101 0 -1 0 0 0 0 0 10 5 0 0 20 0 1 0 0 0 0\n') or {
		assert false
	}
	os.write_file(os.join_path(p101, 'status'), 'VmRSS: 4096 kB\nvoluntary_ctxt_switches: 12\nnonvoluntary_ctxt_switches: 1\n') or {
		assert false
	}

	lin := collect_linux_process_tree(100, root)
	assert (lin['status'] or { json2.Any('') }).str() == 'ok'
	assert (lin['process_count'] or { json2.Any(0) }).int() == 2
	assert (lin['total_rss_kb'] or { json2.Any(0) }).int() == 34816
	assert (lin['total_pss_kb'] or { json2.Any(0) }).int() == 24576

	// Mock macOS ps output
	mac_ps := '  200     1 40960 /Applications/Witty.app/Contents/MacOS/witty\n  201   200  4096 /bin/zsh\n'
	mac := collect_macos_process_tree(200, mac_ps)
	assert (mac['status'] or { json2.Any('') }).str() == 'ok'
	assert (mac['total_rss_kb'] or { json2.Any(0) }).int() == 45056

	// Mock Windows toolhelp snapshot
	win := collect_windows_process_tree(300, [
		WinProcRow{ pid: 300, ppid: 1, comm: 'witty.exe', rss_kb: 51200, private_kb: 40960 },
		WinProcRow{ pid: 301, ppid: 300, comm: 'conhost.exe', rss_kb: 8192, private_kb: 6144 },
	])
	assert (win['status'] or { json2.Any('') }).str() == 'ok'
	assert (win['process_count'] or { json2.Any(0) }).int() == 2
	assert (win['total_rss_kb'] or { json2.Any(0) }).int() == 59392
}

fn test_idle_activity_delta_computation() {
	snap0 := {
		'status':                     json2.Any('ok')
		'utime_ticks':                json2.Any(i64(80))
		'stime_ticks':                json2.Any(i64(20))
		'voluntary_ctxt_switches':    json2.Any(50)
		'nonvoluntary_ctxt_switches': json2.Any(5)
	}
	snap1 := {
		'status':                     json2.Any('ok')
		'utime_ticks':                json2.Any(i64(88))
		'stime_ticks':                json2.Any(i64(22))
		'voluntary_ctxt_switches':    json2.Any(75)
		'nonvoluntary_ctxt_switches': json2.Any(7)
	}
	delta := compute_idle_activity_delta(snap0, snap1, 5.0, 100)
	assert (delta['status'] or { json2.Any('') }).str() == 'ok'
	assert (delta['classification'] or { json2.Any('') }).str() == 'PASS'
	assert (delta['cpu_pct'] or { json2.Any(0.0) }).f64() == 2.0
	assert (delta['wakeups_per_sec'] or { json2.Any(0.0) }).f64() == 5.0
	assert (delta['total_ctxt_switches'] or { json2.Any(0) }).int() == 27
}

fn test_headless_wayland_cage_selection_and_xvnc_detection() {
	// Auto prefers weston, falls back cleanly to cage when weston is missing
	comp1, bin1 := select_headless_wayland_compositor('auto', {
		'cage': '/usr/bin/cage'
	}) or {
		assert false, err.msg()
		return
	}
	assert comp1 == 'cage'
	assert bin1 == '/usr/bin/cage'

	comp2, _ := select_headless_wayland_compositor('auto', {
		'weston': '/usr/bin/weston'
		'cage':   '/usr/bin/cage'
	}) or {
		assert false, err.msg()
		return
	}
	assert comp2 == 'weston'

	mut missing_err := false
	_ = select_headless_wayland_compositor('cage-headless', map[string]string{}) or {
		missing_err = true
		'', ''
	}
	assert missing_err

	// Xvnc probe + display classification + free display allocator
	srv := probe_x11_servers(fn (name string) ?string {
		return match name {
			'Xvnc' { '/usr/bin/Xvnc' }
			'Xvfb' { '/usr/bin/Xvfb' }
			else { none }
		}
	})
	assert (srv['Xvnc'] or { json2.Any('') }).str() == '/usr/bin/Xvnc'
	assert (srv['Xvfb'] or { json2.Any('') }).str() == '/usr/bin/Xvfb'

	xvnc_disp := detect_display(
		platform_name: 'linux'
		env:           {
			'DISPLAY':     ':95'
			'XVNC_SERVER': '1'
		}
	)
	assert (xvnc_disp['display_backend'] or { json2.Any('') }).str() == 'xvnc'

	tmp := make_temp_dir('bench_xvnc_free')
	defer {
		os.rmdir_all(tmp) or {}
	}
	sock_dir := os.join_path(tmp, 'x11')
	lock_dir := os.join_path(tmp, 'locks')
	os.mkdir_all(sock_dir) or { assert false }
	os.mkdir_all(lock_dir) or { assert false }
	os.write_file(os.join_path(sock_dir, 'X95'), '') or { assert false }
	os.write_file(os.join_path(lock_dir, '.X96-lock'), '123\n') or { assert false }
	free_d := find_free_x_display(95, 99, sock_dir, lock_dir) or {
		assert false
		return
	}
	assert free_d == 97

	assert start_xvnc_session('none').classification == 'NOT_RUN'
	assert start_xvnc_session('bogus').classification == 'UNSUPPORTED'

	// Live isolated cage headless session test when cage is installed on Linux (must not touch live session env)
	if host_platform_key() == 'linux' {
		if _ := os.find_abs_path_of_executable('cage') {
			orig_wl := os.getenv_opt('WAYLAND_DISPLAY')
			cage_dir := make_temp_dir('bench_cage_live')
			defer {
				os.rmdir_all(cage_dir) or {}
			}
			mut sess := start_headless_wayland_session(cage_dir, 'cage-headless')
			if sess.status == 'ok' {
				defer {
					sess.stop()
				}
				assert sess.backend == 'headless_wayland'
				assert sess.compositor_name == 'cage'
				assert sess.xdg_runtime.starts_with(cage_dir)
				assert os.exists(os.join_path(sess.xdg_runtime, sess.socket_name))
				assert os.getenv_opt('WAYLAND_DISPLAY') == orig_wl
				cage_pid := sess.root_pid
				assert cage_pid > 0
				desc := collect_linux_descendants(cage_pid, '/proc')
				sess.stop()
				// Process group + child sleep process must be completely gone (zero orphan leaks)
				assert !os.exists('/proc/${cage_pid}')
				for dpid in desc {
					assert !os.exists('/proc/${dpid}')
				}
			}
		}
	}
}

fn test_display_isolation_env_helpers() {
	// Case 1: --x11-backend=xvnc without Wayland must unset WAYLAND_DISPLAY/WLR_BACKENDS so detect_display picks xvnc
	u_xvnc, s_xvnc := build_display_isolation_env(false, map[string]string{}, true, ':95')
	assert 'WAYLAND_DISPLAY' in u_xvnc
	assert 'WAYLAND_SOCKET' in u_xvnc
	assert 'WESTON_BACKEND' in u_xvnc
	assert 'WLR_BACKENDS' in u_xvnc
	assert (s_xvnc['DISPLAY'] or { '' }) == ':95'
	assert (s_xvnc['XVNC_SERVER'] or { '' }) == '1'

	mut sim_xvnc := {
		'WAYLAND_DISPLAY': 'wayland-1'
		'DISPLAY':         ':1'
	}
	for k in u_xvnc {
		sim_xvnc.delete(k)
	}
	for k, v in s_xvnc {
		sim_xvnc[k] = v
	}
	disp_xvnc := detect_display(platform_name: 'linux', env: sim_xvnc)
	assert (disp_xvnc['display_backend'] or { json2.Any('') }).str() == 'xvnc'

	// Case 2: --wayland-backend without X11 must unset DISPLAY/XAUTHORITY so X11 doesn't leak onto live desktop
	u_wl, s_wl := build_display_isolation_env(true, {
		'WAYLAND_DISPLAY': 'wayland-0'
		'WLR_BACKENDS':    'headless'
	}, false, '')
	assert 'DISPLAY' in u_wl
	assert 'XAUTHORITY' in u_wl
	assert 'XVNC_SERVER' in u_wl
	assert (s_wl['WAYLAND_DISPLAY'] or { '' }) == 'wayland-0'

	mut sim_wl := {
		'WAYLAND_DISPLAY': 'wayland-1'
		'DISPLAY':         ':1'
		'XAUTHORITY':      '/home/user/.Xauthority'
	}
	for k in u_wl {
		sim_wl.delete(k)
	}
	for k, v in s_wl {
		sim_wl[k] = v
	}
	disp_wl := detect_display(platform_name: 'linux', env: sim_wl)
	assert (disp_wl['display_backend'] or { json2.Any('') }).str() == 'headless_wayland'
	assert disp_wl['display'] or { json2.Any('x') } is json2.Null

	// Case 3: extra_bin_dirs fallback & xvfb isolation
	extra_dir := make_temp_dir('bench_extra_bins')
	defer {
		os.rmdir_all(extra_dir) or {}
	}
	fake_xvnc := os.join_path(extra_dir, 'Xvnc')
	os.write_file(fake_xvnc, '#!/bin/sh\nexit 0\n') or { assert false }
	os.chmod(fake_xvnc, 0o755) or { assert false }
	found_xvnc := find_executable_with_fallback('Xvnc', [extra_dir]) or {
		assert false
		return
	}
	assert found_xvnc == os.real_path(fake_xvnc) || found_xvnc.ends_with('/Xvnc')

	x_srv_extra := probe_x11_servers_in(none, [extra_dir])
	assert !((x_srv_extra['Xvnc'] or { json2.Any(json2.Null{}) }) is json2.Null)

	u_xvfb, s_xvfb := build_x11_wayland_isolation_env(false, map[string]string{}, true, ':96', 'xvfb')
	assert 'WAYLAND_DISPLAY' in u_xvfb
	assert (s_xvfb['DISPLAY'] or { '' }) == ':96'
	assert (s_xvfb['XVFB_SERVER'] or { '' }) == '1'
	assert (s_xvfb['XDG_SESSION_TYPE'] or { '' }) == 'xvfb'
}
