module benchlib

import json2
import math
import math.stats
import os
import time

$if !windows {
	#include <unistd.h>
	fn C.sysconf(name int) i64
}

$if macos {
	#include <libproc.h>
	struct C.proc_taskinfo {
		pti_virtual_size      u64
		pti_resident_size     u64
		pti_total_user        u64
		pti_total_system      u64
		pti_threads_user      u64
		pti_threads_system    u64
		pti_policy            i32
		pti_faults            i32
		pti_pageins           i32
		pti_cow_faults        i32
		pti_messages_sent     i32
		pti_messages_received i32
		pti_syscalls_mach     i32
		pti_syscalls_unix     i32
		pti_csw               i32
		pti_threadnum         i32
		pti_numrunning        i32
		pti_priority          i32
	}
	fn C.proc_pidinfo(pid int, flavor int, arg u64, buffer voidptr, buffersize int) int
}

$if windows {
	#flag windows -lpsapi
	#include <windows.h>
	#include <tlhelp32.h>
	#include <psapi.h>
	@[typedef]
	struct C.PROCESSENTRY32W {
	mut:
		dwSize              u32
		cntUsage            u32
		th32ProcessID       u32
		th32DefaultHeapID   uint
		th32ModuleID        u32
		cntThreads          u32
		th32ParentProcessID u32
		pcPriClassBase      i32
		dwFlags             u32
		szExeFile           [260]u16
	}
	@[typedef]
	struct C.PROCESS_MEMORY_COUNTERS_EX {
	mut:
		cb                         u32
		PageFaultCount             u32
		PeakWorkingSetSize         uint
		WorkingSetSize             uint
		QuotaPeakPagedPoolUsage    uint
		QuotaPagedPoolUsage        uint
		QuotaPeakNonPagedPoolUsage uint
		QuotaNonPagedPoolUsage     uint
		PagefileUsage              uint
		PeakPagefileUsage          uint
		PrivateUsage               uint
	}
	@[typedef]
	struct C.FILETIME {
	mut:
		dwLowDateTime  u32
		dwHighDateTime u32
	}
	fn C.CreateToolhelp32Snapshot(dwFlags u32, th32ProcessID u32) voidptr
	fn C.Process32FirstW(hSnapshot voidptr, lppe &C.PROCESSENTRY32W) bool
	fn C.Process32NextW(hSnapshot voidptr, lppe &C.PROCESSENTRY32W) bool
	fn C.OpenProcess(dwDesiredAccess u32, bInheritHandle bool, dwProcessId u32) voidptr
	fn C.CloseHandle(hObject voidptr) bool
	fn C.GetProcessMemoryInfo(Process voidptr, ppsmemCounters voidptr, cb u32) bool
	fn C.GetProcessTimes(hProcess voidptr, lpCreationTime &C.FILETIME, lpExitTime &C.FILETIME, lpKernelTime &C.FILETIME, lpUserTime &C.FILETIME) bool
}

pub struct ProcStatFull {
pub:
	pid   int
	ppid  int
	comm  string
	utime i64
	stime i64
}

pub fn parse_proc_stat_full(stat_text string) ?ProcStatFull {
	text := stat_text.trim_space()
	if text == '' {
		return none
	}
	lparen := text.index('(') or { return none }
	rparen := text.last_index(')') or { return none }
	if rparen <= lparen {
		return none
	}
	pid_str := text[..lparen].trim_space()
	if !is_all_digits(pid_str) {
		return none
	}
	pid := pid_str.int()
	comm := text[lparen + 1..rparen]
	rest := text[rparen + 1..].trim_space().fields()
	if rest.len < 2 || !is_all_digits(rest[1]) {
		return none
	}
	ppid := rest[1].int()
	mut utime := i64(0)
	mut stime := i64(0)
	if rest.len >= 13 {
		if is_all_digits(rest[11]) {
			utime = rest[11].i64()
		}
		if is_all_digits(rest[12]) {
			stime = rest[12].i64()
		}
	}
	return ProcStatFull{
		pid:   pid
		ppid:  ppid
		comm:  comm
		utime: utime
		stime: stime
	}
}

pub fn parse_proc_stat(stat_text string) ?(int, int, string) {
	p := parse_proc_stat_full(stat_text)?
	return p.pid, p.ppid, p.comm
}

pub fn parse_smaps_rollup(text string) map[string]int {
	mut metrics := map[string]int{}
	key_map := {
		'Rss':           'rss_kb'
		'Pss':           'pss_kb'
		'Pss_Anon':      'pss_anon_kb'
		'Pss_File':      'pss_file_kb'
		'Pss_Shmem':     'pss_shmem_kb'
		'Private_Clean': 'private_clean_kb'
		'Private_Dirty': 'private_dirty_kb'
		'Shared_Clean':  'shared_clean_kb'
		'Shared_Dirty':  'shared_dirty_kb'
	}
	for line in text.split_into_lines() {
		if !line.contains(':') {
			continue
		}
		raw_key := line.all_before(':').trim_space()
		mapped := key_map[raw_key] or { continue }
		parts := line.all_after(':').trim_space().fields()
		if parts.len > 0 && is_all_digits(parts[0]) {
			metrics[mapped] = parts[0].int()
		}
	}
	return metrics
}

pub fn parse_proc_status_rss(text string) ?int {
	for line in text.split_into_lines() {
		if line.starts_with('VmRSS:') {
			parts := line.all_after(':').trim_space().fields()
			if parts.len > 0 && is_all_digits(parts[0]) {
				return parts[0].int()
			}
			return none
		}
	}
	return none
}

pub fn parse_proc_status_ctxt_switches(text string) (int, int) {
	mut vol := 0
	mut nonvol := 0
	for line in text.split_into_lines() {
		if line.starts_with('voluntary_ctxt_switches:') {
			val := line.all_after(':').trim_space()
			if is_all_digits(val) {
				vol = val.int()
			}
		} else if line.starts_with('nonvoluntary_ctxt_switches:') {
			val := line.all_after(':').trim_space()
			if is_all_digits(val) {
				nonvol = val.int()
			}
		}
	}
	return vol, nonvol
}

fn descendant_pids(root_pid int, edges map[int][]int) []int {
	mut seen := map[int]bool{}
	mut order := []int{}
	mut queue := [root_pid]
	mut head := 0
	for head < queue.len {
		pid := queue[head]
		head++
		if seen[pid] {
			continue
		}
		seen[pid] = true
		order << pid
		mut kids := (edges[pid] or { []int{} }).clone()
		kids.sort()
		for ch in kids {
			if !seen[ch] {
				queue << ch
			}
		}
	}
	return order
}

fn empty_proc_tree(status string, method string, reason string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	out['status'] = json2.Any(status)
	out['method'] = json2.Any(method)
	out['reason'] = json2.Any(reason)
	out['process_count'] = json2.Any(0)
	out['processes'] = json2.Any([]json2.Any{})
	out['total_pss_kb'] = json2.Any(json2.Null{})
	out['total_pss_mib'] = json2.Any(json2.Null{})
	out['total_uss_kb'] = json2.Any(json2.Null{})
	out['total_uss_mib'] = json2.Any(json2.Null{})
	out['total_rss_kb'] = json2.Any(json2.Null{})
	out['total_rss_mib'] = json2.Any(json2.Null{})
	out['pss_complete'] = json2.Any(false)
	out['fallback_processes'] = json2.Any(0)
	return out
}

pub fn collect_linux_process_tree(root_pid int, proc_root string) map[string]json2.Any {
	pr := if proc_root == '' { '/proc' } else { proc_root }
	if !os.exists(pr) {
		return empty_proc_tree('unavailable', 'linux_proc', '${pr} does not exist')
	}
	entries := os.ls(pr) or {
		return empty_proc_tree('unavailable', 'linux_proc', err.msg())
	}

	mut proc_info := map[int]ProcStatFull{}
	mut children := map[int][]int{}
	for name in entries {
		if !is_all_digits(name) {
			continue
		}
		stat_text := os.read_file(os.join_path(pr, name, 'stat')) or { continue }
		parsed := parse_proc_stat_full(stat_text) or { continue }
		proc_info[parsed.pid] = parsed
		mut kids := children[parsed.ppid] or { []int{} }
		kids << parsed.pid
		children[parsed.ppid] = kids
	}

	if root_pid !in proc_info {
		return empty_proc_tree('exited', 'linux_proc_smaps_rollup', 'root pid ${root_pid} not present in ${pr}')
	}

	tree_pids := descendant_pids(root_pid, children)
	mut processes := []json2.Any{}
	mut pss_values := []int{}
	mut uss_values := []int{}
	mut rss_values := []int{}
	mut fallback_count := 0

	for pid in tree_pids {
		info := proc_info[pid] or { continue }
		pdir := os.join_path(pr, '${pid}')
		mut pss_kb := ?int(none)
		mut uss_kb := ?int(none)
		mut rss_kb := ?int(none)
		mut source := 'unavailable'
		mut extra := map[string]int{}

		if rollup_text := os.read_file(os.join_path(pdir, 'smaps_rollup')) {
			rollup := parse_smaps_rollup(rollup_text)
			if pval := rollup['pss_kb'] {
				pss_kb = pval
				if rval := rollup['rss_kb'] {
					rss_kb = rval
				}
				if ('private_clean_kb' in rollup) || ('private_dirty_kb' in rollup) {
					uss_kb = (rollup['private_clean_kb'] or { 0 }) + (rollup['private_dirty_kb'] or { 0 })
				}
				source = 'smaps_rollup'
				for k in ['pss_anon_kb', 'pss_file_kb', 'pss_shmem_kb', 'private_clean_kb', 'private_dirty_kb'] {
					if v := rollup[k] {
						extra[k] = v
					}
				}
			}
		}

		if source != 'smaps_rollup' {
			if status_text := os.read_file(os.join_path(pdir, 'status')) {
				if vmrss := parse_proc_status_rss(status_text) {
					rss_kb = vmrss
					source = 'status_vmrss'
					fallback_count++
				}
			}
		}

		if source == 'unavailable' {
			continue
		}
		if pval := pss_kb {
			pss_values << pval
		}
		if uval := uss_kb {
			uss_values << uval
		}
		if rval := rss_kb {
			rss_values << rval
		}
		mut pe := map[string]json2.Any{}
		pe['pid'] = json2.Any(pid)
		pe['ppid'] = json2.Any(info.ppid)
		pe['comm'] = json2.Any(info.comm)
		pe['pss_kb'] = opt_int_any(pss_kb)
		pe['uss_kb'] = opt_int_any(uss_kb)
		pe['rss_kb'] = opt_int_any(rss_kb)
		pe['source'] = json2.Any(source)
		for k, v in extra {
			pe[k] = json2.Any(v)
		}
		processes << json2.Any(pe)
	}

	if processes.len == 0 {
		return empty_proc_tree('restricted', 'linux_proc_smaps_rollup', 'no readable smaps_rollup or status files in process tree')
	}

	total_pss := if pss_values.len > 0 { ?int(sum_ints(pss_values)) } else { none }
	total_uss := if uss_values.len > 0 { ?int(sum_ints(uss_values)) } else { none }
	total_rss := if rss_values.len > 0 { ?int(sum_ints(rss_values)) } else { none }
	pss_complete := pss_values.len == processes.len && fallback_count == 0
	method := if pss_complete {
		'linux_proc_smaps_rollup'
	} else if pss_values.len > 0 {
		'linux_proc_smaps_rollup_with_status_fallback'
	} else {
		'linux_proc_status_vmrss'
	}

	mut out := map[string]json2.Any{}
	out['status'] = json2.Any('ok')
	out['method'] = json2.Any(method)
	out['process_count'] = json2.Any(processes.len)
	out['processes'] = json2.Any(processes)
	out['total_pss_kb'] = opt_int_any(total_pss)
	out['total_pss_mib'] = if tp := total_pss {
		json2.Any(round3(f64(tp) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['total_uss_kb'] = opt_int_any(total_uss)
	out['total_uss_mib'] = if tu := total_uss {
		json2.Any(round3(f64(tu) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['total_rss_kb'] = opt_int_any(total_rss)
	out['total_rss_mib'] = if tr := total_rss {
		json2.Any(round3(f64(tr) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['pss_complete'] = json2.Any(pss_complete)
	out['fallback_processes'] = json2.Any(fallback_count)
	return out
}

pub struct MacosPsRow {
pub:
	pid    int
	ppid   int
	rss_kb int
	comm   string
}

pub fn parse_macos_ps(text string) []MacosPsRow {
	mut rows := []MacosPsRow{}
	for line in text.split_into_lines() {
		stripped := line.trim_space()
		if stripped == '' {
			continue
		}
		parts := stripped.fields()
		if parts.len < 4 {
			continue
		}
		if !is_all_digits(parts[0]) || !is_all_digits(parts[1]) || !is_all_digits(parts[2]) {
			continue
		}
		comm := parts[3..].join(' ')
		rows << MacosPsRow{
			pid:    parts[0].int()
			ppid:   parts[1].int()
			rss_kb: parts[2].int()
			comm:   comm
		}
	}
	return rows
}

pub fn collect_macos_process_tree(root_pid int, ps_output ?string) map[string]json2.Any {
	ps_text := ps_output or {
		rc, output := run_cmd_capture(['ps', '-axo', 'pid=,ppid=,rss=,comm='])
		if rc != 0 {
			return empty_proc_tree('unavailable', 'macos_ps_rss', output.trim_space())
		}
		output
	}
	rows := parse_macos_ps(ps_text)
	mut by_pid := map[int]MacosPsRow{}
	mut children := map[int][]int{}
	for r in rows {
		by_pid[r.pid] = r
		mut kids := children[r.ppid] or { []int{} }
		kids << r.pid
		children[r.ppid] = kids
	}
	if root_pid !in by_pid {
		return empty_proc_tree('exited', 'macos_ps_rss', 'root pid ${root_pid} exited')
	}
	tree_pids := descendant_pids(root_pid, children)
	mut processes := []json2.Any{}
	mut rss_values := []int{}
	for pid in tree_pids {
		row := by_pid[pid] or { continue }
		rss_values << row.rss_kb
		mut pe := map[string]json2.Any{}
		pe['pid'] = json2.Any(pid)
		pe['ppid'] = json2.Any(row.ppid)
		pe['comm'] = json2.Any(os.file_name(row.comm))
		pe['pss_kb'] = json2.Any(json2.Null{})
		pe['rss_kb'] = json2.Any(row.rss_kb)
		pe['source'] = json2.Any('ps_rss')
		processes << json2.Any(pe)
	}
	total_rss := if rss_values.len > 0 { ?int(sum_ints(rss_values)) } else { none }
	mut out := map[string]json2.Any{}
	out['status'] = json2.Any('ok')
	out['method'] = json2.Any('macos_ps_rss')
	out['process_count'] = json2.Any(processes.len)
	out['processes'] = json2.Any(processes)
	out['total_pss_kb'] = json2.Any(json2.Null{})
	out['total_pss_mib'] = json2.Any(json2.Null{})
	out['total_rss_kb'] = opt_int_any(total_rss)
	out['total_rss_mib'] = if tr := total_rss {
		json2.Any(round3(f64(tr) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['pss_complete'] = json2.Any(false)
	out['fallback_processes'] = json2.Any(processes.len)
	return out
}

pub struct WinProcRow {
pub:
	pid        int
	ppid       int
	comm       string
	rss_kb     ?int
	private_kb ?int
}

fn win32_snapshot_rows() []WinProcRow {
	mut rows := []WinProcRow{}
	$if windows {
		snap := C.CreateToolhelp32Snapshot(0x00000002, 0)
		if snap == voidptr(-1) || snap == unsafe { nil } {
			return rows
		}
		defer {
			C.CloseHandle(snap)
		}
		mut pe := C.PROCESSENTRY32W{}
		pe.dwSize = u32(sizeof(C.PROCESSENTRY32W))
		mut ok := C.Process32FirstW(snap, &pe)
		for ok {
			pid := int(pe.th32ProcessID)
			ppid := int(pe.th32ParentProcessID)
			comm := unsafe { string_from_wide(&pe.szExeFile[0]) }
			mut rss_kb := ?int(none)
			mut priv_kb := ?int(none)
			mut handle := C.OpenProcess(0x1010, false, u32(pid))
			if handle == unsafe { nil } {
				handle = C.OpenProcess(0x1000, false, u32(pid))
			}
			if handle != unsafe { nil } {
				mut pmc := C.PROCESS_MEMORY_COUNTERS_EX{}
				pmc.cb = u32(sizeof(C.PROCESS_MEMORY_COUNTERS_EX))
				if C.GetProcessMemoryInfo(handle, voidptr(&pmc), pmc.cb) {
					rss_kb = int(pmc.WorkingSetSize / 1024)
					priv_kb = int(pmc.PrivateUsage / 1024)
				}
				C.CloseHandle(handle)
			}
			rows << WinProcRow{
				pid:        pid
				ppid:       ppid
				comm:       comm
				rss_kb:     rss_kb
				private_kb: priv_kb
			}
			ok = C.Process32NextW(snap, &pe)
		}
	}
	return rows
}

pub fn collect_windows_process_tree(root_pid int, snapshot_rows ?[]WinProcRow) map[string]json2.Any {
	rows := snapshot_rows or {
		$if !windows {
			return empty_proc_tree('unsupported', 'win32_get_process_memory_info', 'win32 collector called on ${host_platform_key()}')
		} $else {
			win32_snapshot_rows()
		}
	}
	mut by_pid := map[int]WinProcRow{}
	mut children := map[int][]int{}
	for r in rows {
		by_pid[r.pid] = r
		mut kids := children[r.ppid] or { []int{} }
		kids << r.pid
		children[r.ppid] = kids
	}
	if root_pid !in by_pid {
		return empty_proc_tree('exited', 'win32_get_process_memory_info', 'root pid ${root_pid} exited')
	}
	tree_pids := descendant_pids(root_pid, children)
	mut processes := []json2.Any{}
	mut rss_values := []int{}
	mut priv_values := []int{}
	for pid in tree_pids {
		row := by_pid[pid] or { continue }
		if rk := row.rss_kb {
			rss_values << rk
		}
		if pk := row.private_kb {
			priv_values << pk
		}
		mut pe := map[string]json2.Any{}
		pe['pid'] = json2.Any(pid)
		pe['ppid'] = json2.Any(row.ppid)
		pe['comm'] = json2.Any(row.comm)
		pe['pss_kb'] = json2.Any(json2.Null{})
		pe['rss_kb'] = opt_int_any(row.rss_kb)
		pe['private_kb'] = opt_int_any(row.private_kb)
		pe['source'] = json2.Any('win32_working_set')
		processes << json2.Any(pe)
	}
	total_rss := if rss_values.len > 0 { ?int(sum_ints(rss_values)) } else { none }
	total_priv := if priv_values.len > 0 { ?int(sum_ints(priv_values)) } else { none }
	mut out := map[string]json2.Any{}
	out['status'] = json2.Any(if rss_values.len > 0 { 'ok' } else { 'restricted' })
	out['method'] = json2.Any('win32_get_process_memory_info')
	out['process_count'] = json2.Any(processes.len)
	out['processes'] = json2.Any(processes)
	out['total_pss_kb'] = json2.Any(json2.Null{})
	out['total_pss_mib'] = json2.Any(json2.Null{})
	out['total_rss_kb'] = opt_int_any(total_rss)
	out['total_rss_mib'] = if tr := total_rss {
		json2.Any(round3(f64(tr) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['total_private_kb'] = opt_int_any(total_priv)
	out['total_private_mib'] = if tp := total_priv {
		json2.Any(round3(f64(tp) / 1024.0))
	} else {
		json2.Any(json2.Null{})
	}
	out['pss_complete'] = json2.Any(false)
	out['fallback_processes'] = json2.Any(processes.len)
	return out
}

pub fn sample_process_tree(root_pid int, platform_name string, proc_root string) map[string]json2.Any {
	plat := if platform_name == '' { host_platform_key() } else { platform_name.to_lower() }
	if plat.starts_with('linux') {
		return collect_linux_process_tree(root_pid, proc_root)
	}
	if plat == 'darwin' || plat == 'macos' {
		return collect_macos_process_tree(root_pid, none)
	}
	if plat.starts_with('win') {
		return collect_windows_process_tree(root_pid, none)
	}
	return empty_proc_tree('unsupported', 'unsupported:${plat}', 'unsupported OS')
}

// ---------------------------------------------------------------------------
// Idle CPU & Context-Switch / Wakeup Measurement
// ---------------------------------------------------------------------------

pub fn collect_linux_proc_activity(root_pid int, proc_root string) map[string]json2.Any {
	pr := if proc_root == '' { '/proc' } else { proc_root }
	mut out := map[string]json2.Any{}
	if !os.exists(pr) {
		out['status'] = json2.Any('unavailable')
		out['reason'] = json2.Any('${pr} missing')
		return out
	}
	entries := os.ls(pr) or {
		out['status'] = json2.Any('unavailable')
		out['reason'] = json2.Any(err.msg())
		return out
	}

	mut stats_map := map[int]ProcStatFull{}
	mut children := map[int][]int{}
	for name in entries {
		if !is_all_digits(name) {
			continue
		}
		stat_text := os.read_file(os.join_path(pr, name, 'stat')) or { continue }
		parsed := parse_proc_stat_full(stat_text) or { continue }
		stats_map[parsed.pid] = parsed
		mut kids := children[parsed.ppid] or { []int{} }
		kids << parsed.pid
		children[parsed.ppid] = kids
	}

	if root_pid !in stats_map {
		out['status'] = json2.Any('exited')
		out['reason'] = json2.Any('root pid ${root_pid} exited')
		return out
	}

	tree_pids := descendant_pids(root_pid, children)
	mut total_utime := i64(0)
	mut total_stime := i64(0)
	mut total_vol := i64(0)
	mut total_nonvol := i64(0)

	for pid in tree_pids {
		st := stats_map[pid] or { continue }
		total_utime += st.utime
		total_stime += st.stime
		pdir := os.join_path(pr, '${pid}')
		task_dir := os.join_path(pdir, 'task')
		mut summed_tasks := false
		if os.is_dir(task_dir) {
			tids := os.ls(task_dir) or { []string{} }
			for tid_name in tids {
				sf := os.join_path(task_dir, tid_name, 'status')
				if os.is_file(sf) {
					if status_txt := os.read_file(sf) {
						v, nv := parse_proc_status_ctxt_switches(status_txt)
						total_vol += v
						total_nonvol += nv
						summed_tasks = true
					}
				}
			}
		}
		if !summed_tasks {
			if status_txt := os.read_file(os.join_path(pdir, 'status')) {
				v, nv := parse_proc_status_ctxt_switches(status_txt)
				total_vol += v
				total_nonvol += nv
			}
		}
	}

	out['status'] = json2.Any('ok')
	out['method'] = json2.Any('linux_proc_stat_and_task_ctxt_switches')
	out['process_count'] = json2.Any(tree_pids.len)
	out['utime_ticks'] = json2.Any(total_utime)
	out['stime_ticks'] = json2.Any(total_stime)
	out['voluntary_ctxt_switches'] = json2.Any(total_vol)
	out['nonvoluntary_ctxt_switches'] = json2.Any(total_nonvol)
	return out
}

pub fn compute_idle_activity_delta(snap0 map[string]json2.Any, snap1 map[string]json2.Any, elapsed_sec f64, clk_tck int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	s0_st := (snap0['status'] or { json2.Any('') }).str()
	s1_st := (snap1['status'] or { json2.Any('') }).str()
	if s0_st != 'ok' || s1_st != 'ok' {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = snap1['reason'] or {
			snap0['reason'] or { json2.Any('snapshot unavailable') }
		}
		return out
	}
	if elapsed_sec <= 0.0 || clk_tck <= 0 {
		out['status'] = json2.Any('failed')
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('elapsed_sec and clk_tck must be positive')
		return out
	}
	du := math.max(i64(0), (snap1['utime_ticks'] or { json2.Any(0) }).i64() - (snap0['utime_ticks'] or { json2.Any(0) }).i64())
	ds := math.max(i64(0), (snap1['stime_ticks'] or { json2.Any(0) }).i64() - (snap0['stime_ticks'] or { json2.Any(0) }).i64())
	d_vol := math.max(i64(0), (snap1['voluntary_ctxt_switches'] or { json2.Any(0) }).i64() - (snap0['voluntary_ctxt_switches'] or { json2.Any(0) }).i64())
	d_nonvol := math.max(i64(0), (snap1['nonvoluntary_ctxt_switches'] or { json2.Any(0) }).i64() - (snap0['nonvoluntary_ctxt_switches'] or { json2.Any(0) }).i64())

	user_ms := (f64(du) / f64(clk_tck)) * 1000.0
	sys_ms := (f64(ds) / f64(clk_tck)) * 1000.0
	cpu_sec := f64(du + ds) / f64(clk_tck)
	cpu_pct := (cpu_sec / elapsed_sec) * 100.0
	total_ctxt := d_vol + d_nonvol
	wakeups_per_sec := f64(d_vol) / elapsed_sec

	out['status'] = json2.Any('ok')
	out['method'] = snap1['method'] or { json2.Any('linux_proc_stat_and_task_ctxt_switches') }
	out['window_sec'] = json2.Any(round3(elapsed_sec))
	out['process_count'] = snap1['process_count'] or { json2.Any(1) }
	out['cpu_pct'] = json2.Any(round3(cpu_pct))
	out['user_ms'] = json2.Any(round3(user_ms))
	out['system_ms'] = json2.Any(round3(sys_ms))
	out['voluntary_ctxt_switches'] = json2.Any(d_vol)
	out['nonvoluntary_ctxt_switches'] = json2.Any(d_nonvol)
	out['total_ctxt_switches'] = json2.Any(total_ctxt)
	out['wakeups_per_sec'] = json2.Any(round3(wakeups_per_sec))
	out['classification'] = json2.Any(Classification.pass.code())
	return out
}

fn collect_macos_proc_activity(root_pid int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	$if !macos {
		out['status'] = json2.Any('unsupported')
		out['reason'] = json2.Any('macos only')
		return out
	} $else {
		tree := collect_macos_process_tree(root_pid, none)
		if (tree['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = tree['status'] or { json2.Any('unavailable') }
			out['reason'] = tree['reason'] or { json2.Any('unavailable') }
			return out
		}
		mut user_ns := u64(0)
		mut sys_ns := u64(0)
		mut csw := i64(0)
		procs := (tree['processes'] or { json2.Any([]json2.Any{}) }).as_array()
		for item in procs {
			pid := (item.as_map()['pid'] or { json2.Any(0) }).int()
			mut info := C.proc_taskinfo{}
			sz := int(sizeof(C.proc_taskinfo))
			if C.proc_pidinfo(pid, 4, 0, &info, sz) == sz {
				user_ns += info.pti_total_user
				sys_ns += info.pti_total_system
				csw += i64(info.pti_csw)
			}
		}
		out['status'] = json2.Any('ok')
		out['method'] = json2.Any('macos_libproc_pidtaskinfo')
		out['process_count'] = json2.Any(procs.len)
		out['user_ns'] = json2.Any(i64(user_ns))
		out['system_ns'] = json2.Any(i64(sys_ns))
		out['csw'] = json2.Any(csw)
		return out
	}
}

fn collect_windows_proc_activity(root_pid int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	$if !windows {
		out['status'] = json2.Any('unsupported')
		out['reason'] = json2.Any('windows only')
		return out
	} $else {
		tree := collect_windows_process_tree(root_pid, none)
		if (tree['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = tree['status'] or { json2.Any('unavailable') }
			out['reason'] = tree['reason'] or { json2.Any('unavailable') }
			return out
		}
		mut user_ns := i64(0)
		mut sys_ns := i64(0)
		procs := (tree['processes'] or { json2.Any([]json2.Any{}) }).as_array()
		for item in procs {
			pid := (item.as_map()['pid'] or { json2.Any(0) }).int()
			h := C.OpenProcess(0x1000, false, u32(pid))
			if h != unsafe { nil } {
				mut ct := C.FILETIME{}
				mut et := C.FILETIME{}
				mut kt := C.FILETIME{}
				mut ut := C.FILETIME{}
				if C.GetProcessTimes(h, &ct, &et, &kt, &ut) {
					user_ns += ((i64(ut.dwHighDateTime) << 32) | i64(ut.dwLowDateTime)) * 100
					sys_ns += ((i64(kt.dwHighDateTime) << 32) | i64(kt.dwLowDateTime)) * 100
				}
				C.CloseHandle(h)
			}
		}
		out['status'] = json2.Any('ok')
		out['method'] = json2.Any('win32_get_process_times')
		out['process_count'] = json2.Any(procs.len)
		out['user_ns'] = json2.Any(user_ns)
		out['system_ns'] = json2.Any(sys_ns)
		return out
	}
}

pub fn measure_idle_activity(root_pid int, window_sec f64) map[string]json2.Any {
	plat := host_platform_key()
	mut out := map[string]json2.Any{}
	sleep_ms := math.max(50, int(window_sec * 1000.0))
	if plat == 'linux' {
		mut clk_tck := 100
		$if !windows {
			val := int(C.sysconf(2))
			if val > 0 {
				clk_tck = val
			}
		}
		s0 := collect_linux_proc_activity(root_pid, '/proc')
		if (s0['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = s0['reason'] or { json2.Any('initial proc snapshot failed') }
			return out
		}
		sw := time.new_stopwatch()
		time.sleep(sleep_ms * time.millisecond)
		elapsed := sw.elapsed().seconds()
		s1 := collect_linux_proc_activity(root_pid, '/proc')
		return compute_idle_activity_delta(s0, s1, elapsed, clk_tck)
	}
	if plat == 'macos' {
		s0 := collect_macos_proc_activity(root_pid)
		if (s0['status'] or { json2.Any('') }).str() != 'ok' {
			st := (s0['status'] or { json2.Any('') }).str()
			out['status'] = json2.Any(if st == 'unsupported' { 'unsupported' } else { 'failed' })
			out['classification'] = json2.Any(if st == 'unsupported' {
				Classification.unsupported.code()
			} else {
				Classification.invalid_measurement.code()
			})
			out['reason'] = s0['reason'] or { json2.Any('macOS proc activity unavailable') }
			return out
		}
		sw := time.new_stopwatch()
		time.sleep(sleep_ms * time.millisecond)
		elapsed := sw.elapsed().seconds()
		s1 := collect_macos_proc_activity(root_pid)
		if (s1['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = s1['reason'] or { json2.Any('macOS second snapshot failed') }
			return out
		}
		du := math.max(i64(0), (s1['user_ns'] or { json2.Any(0) }).i64() - (s0['user_ns'] or { json2.Any(0) }).i64())
		ds := math.max(i64(0), (s1['system_ns'] or { json2.Any(0) }).i64() - (s0['system_ns'] or { json2.Any(0) }).i64())
		dcsw := math.max(i64(0), (s1['csw'] or { json2.Any(0) }).i64() - (s0['csw'] or { json2.Any(0) }).i64())
		cpu_pct := ((f64(du + ds) / 1e9) / elapsed) * 100.0
		out['status'] = json2.Any('ok')
		out['method'] = s1['method'] or { json2.Any('macos_libproc_pidtaskinfo') }
		out['window_sec'] = json2.Any(round3(elapsed))
		out['process_count'] = s1['process_count'] or { json2.Any(1) }
		out['cpu_pct'] = json2.Any(round3(cpu_pct))
		out['user_ms'] = json2.Any(round3(f64(du) / 1e6))
		out['system_ms'] = json2.Any(round3(f64(ds) / 1e6))
		out['voluntary_ctxt_switches'] = json2.Any(dcsw)
		out['nonvoluntary_ctxt_switches'] = json2.Any(json2.Null{})
		out['total_ctxt_switches'] = json2.Any(dcsw)
		out['wakeups_per_sec'] = json2.Any(round3(f64(dcsw) / elapsed))
		out['classification'] = json2.Any(Classification.pass.code())
		return out
	}
	if plat == 'windows' {
		s0 := collect_windows_proc_activity(root_pid)
		if (s0['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = s0['reason'] or { json2.Any('windows proc activity unavailable') }
			return out
		}
		sw := time.new_stopwatch()
		time.sleep(sleep_ms * time.millisecond)
		elapsed := sw.elapsed().seconds()
		s1 := collect_windows_proc_activity(root_pid)
		if (s1['status'] or { json2.Any('') }).str() != 'ok' {
			out['status'] = json2.Any('failed')
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = s1['reason'] or { json2.Any('windows second snapshot failed') }
			return out
		}
		du := math.max(i64(0), (s1['user_ns'] or { json2.Any(0) }).i64() - (s0['user_ns'] or { json2.Any(0) }).i64())
		ds := math.max(i64(0), (s1['system_ns'] or { json2.Any(0) }).i64() - (s0['system_ns'] or { json2.Any(0) }).i64())
		cpu_pct := ((f64(du + ds) / 1e9) / elapsed) * 100.0
		out['status'] = json2.Any('ok')
		out['method'] = s1['method'] or { json2.Any('win32_get_process_times') }
		out['window_sec'] = json2.Any(round3(elapsed))
		out['process_count'] = s1['process_count'] or { json2.Any(1) }
		out['cpu_pct'] = json2.Any(round3(cpu_pct))
		out['user_ms'] = json2.Any(round3(f64(du) / 1e6))
		out['system_ms'] = json2.Any(round3(f64(ds) / 1e6))
		out['voluntary_ctxt_switches'] = json2.Any(json2.Null{})
		out['nonvoluntary_ctxt_switches'] = json2.Any(json2.Null{})
		out['total_ctxt_switches'] = json2.Any(json2.Null{})
		out['wakeups_per_sec'] = json2.Any(json2.Null{})
		out['classification'] = json2.Any(Classification.pass.code())
		return out
	}
	out['status'] = json2.Any('unsupported')
	out['classification'] = json2.Any(Classification.unsupported.code())
	out['reason'] = json2.Any('idle activity unsupported on ${plat}')
	return out
}

// ---------------------------------------------------------------------------
// Single-binary startup & process-tree runners (used by bench.vsh)
// ---------------------------------------------------------------------------

pub fn spawn_wait_once(binary string, args []string) (f64, int) {
	sw := time.new_stopwatch()
	mut p := os.new_process(binary)
	p.set_args(args)
	p.set_redirect_stdio()
	p.run()
	p.wait()
	elapsed := sw.elapsed().seconds()
	code := p.code
	p.close()
	return elapsed, code
}

pub fn measure_startup(binary string, args []string, runs int, cold_runs int, warmup int, drop_cold_cache bool) map[string]json2.Any {
	target_paths := if drop_cold_cache { resolve_binary_and_libs(binary) } else { []string{} }
	mut cache_eviction := json2.Any(json2.Null{})

	mut cold_samples := []f64{}
	mut cold_codes := []json2.Any{}
	for _ in 0 .. math.max(0, cold_runs) {
		if drop_cold_cache && target_paths.len > 0 {
			cache_eviction = json2.Any(drop_file_page_cache(target_paths))
		}
		dur, code := spawn_wait_once(binary, args)
		cold_samples << dur
		cold_codes << json2.Any(code)
	}
	for _ in 0 .. math.max(0, warmup) {
		_, _ = spawn_wait_once(binary, args)
	}
	mut warm_samples := []f64{}
	mut warm_codes := []json2.Any{}
	for _ in 0 .. math.max(0, runs) {
		dur, code := spawn_wait_once(binary, args)
		warm_samples << dur
		warm_codes << json2.Any(code)
	}

	mut out := map[string]json2.Any{}
	out['cold'] = summarize_latencies(cold_samples).to_any()
	out['warm'] = summarize_latencies(warm_samples).to_any()
	out['cold_exit_codes'] = json2.Any(cold_codes)
	out['warm_exit_codes'] = json2.Any(warm_codes)
	out['cache_eviction'] = cache_eviction
	return out
}

fn snap_score(s map[string]json2.Any) (i64, i64) {
	pss := if v := s['total_pss_kb'] {
		if v is json2.Null { i64(-1) } else { v.i64() }
	} else {
		i64(-1)
	}
	rss := if v := s['total_rss_kb'] {
		if v is json2.Null { i64(-1) } else { v.i64() }
	} else {
		i64(-1)
	}
	return pss, rss
}

pub fn measure_process_tree(binary string, args []string, runs int, settle_ms int, sample_interval_ms int, terminate_after_ms int) map[string]json2.Any {
	mut snapshots := []map[string]json2.Any{}
	mut pss_samples := []f64{}
	mut rss_samples := []f64{}

	for _ in 0 .. math.max(1, runs) {
		mut p := os.new_process(binary)
		p.set_args(args)
		p.set_redirect_stdio()
		p.run()
		sw := time.new_stopwatch()
		mut has_best := false
		mut best := map[string]json2.Any{}
		mut settled := false

		for p.is_alive() {
			elapsed_ms := sw.elapsed().milliseconds()
			if terminate_after_ms > 0 && elapsed_ms >= terminate_after_ms {
				if !settled {
					snap := sample_process_tree(p.pid, '', '/proc')
					if (snap['status'] or { json2.Any('') }).str() == 'ok' {
						best = snap.clone()
						has_best = true
					}
				}
				break
			}
			if elapsed_ms >= settle_ms || !settled {
				snap := sample_process_tree(p.pid, '', '/proc')
				if (snap['status'] or { json2.Any('') }).str() == 'ok' {
					if !has_best {
						best = snap.clone()
						has_best = true
					} else {
						bp, br := snap_score(best)
						cp, cr := snap_score(snap)
						if cp > bp || (cp == bp && cr >= br) {
							best = snap.clone()
						}
					}
					if elapsed_ms >= settle_ms {
						settled = true
					}
				}
			}
			time.sleep(sample_interval_ms * time.millisecond)
		}
		if p.is_alive() {
			p.signal_term()
			p.wait()
		} else {
			p.wait()
		}
		p.close()

		if has_best {
			snapshots << best
			if v := best['total_pss_kb'] {
				if !(v is json2.Null) {
					pss_samples << f64(v.i64())
				}
			}
			if v := best['total_rss_kb'] {
				if !(v is json2.Null) {
					rss_samples << f64(v.i64())
				}
			}
		}
	}

	mut out := map[string]json2.Any{}
	if snapshots.len == 0 {
		out['status'] = json2.Any('fast_exit_unobserved')
		out['method'] = json2.Any('${host_platform_key()}_process_tree_poll')
		out['runs_observed'] = json2.Any(0)
		out['peak_pss_kb'] = json2.Any(json2.Null{})
		out['peak_pss_mib'] = json2.Any(json2.Null{})
		out['median_pss_kb'] = json2.Any(json2.Null{})
		out['median_pss_mib'] = json2.Any(json2.Null{})
		out['pss_samples_kb'] = json2.Any([]json2.Any{})
		out['peak_rss_kb'] = json2.Any(json2.Null{})
		out['peak_rss_mib'] = json2.Any(json2.Null{})
		out['median_rss_kb'] = json2.Any(json2.Null{})
		out['median_rss_mib'] = json2.Any(json2.Null{})
		out['rss_samples_kb'] = json2.Any([]json2.Any{})
		out['processes'] = json2.Any([]json2.Any{})
		return out
	}

	mut rep := snapshots[0].clone()
	for s in snapshots[1..] {
		bp, br := snap_score(rep)
		cp, cr := snap_score(s)
		if cp > bp || (cp == bp && cr > br) {
			rep = s.clone()
		}
	}

	mut pss_arr := []json2.Any{cap: pss_samples.len}
	for v in pss_samples {
		pss_arr << json2.Any(i64(v))
	}
	mut rss_arr := []json2.Any{cap: rss_samples.len}
	for v in rss_samples {
		rss_arr << json2.Any(i64(v))
	}

	out['status'] = json2.Any('ok')
	out['method'] = rep['method'] or { json2.Any('unknown') }
	out['runs_observed'] = json2.Any(snapshots.len)
	out['process_count'] = rep['process_count'] or { json2.Any(0) }
	out['pss_complete'] = rep['pss_complete'] or { json2.Any(false) }
	out['fallback_processes'] = rep['fallback_processes'] or { json2.Any(0) }

	if pss_samples.len > 0 {
		mut pss_sorted := pss_samples.clone()
		pss_sorted.sort()
		peak_pss := i64(stats.max[f64](pss_sorted))
		med_pss := i64(stats.median[f64](pss_sorted))
		out['peak_pss_kb'] = json2.Any(peak_pss)
		out['peak_pss_mib'] = json2.Any(round3(f64(peak_pss) / 1024.0))
		out['median_pss_kb'] = json2.Any(med_pss)
		out['median_pss_mib'] = json2.Any(round3(f64(med_pss) / 1024.0))
	} else {
		out['peak_pss_kb'] = json2.Any(json2.Null{})
		out['peak_pss_mib'] = json2.Any(json2.Null{})
		out['median_pss_kb'] = json2.Any(json2.Null{})
		out['median_pss_mib'] = json2.Any(json2.Null{})
	}
	out['pss_samples_kb'] = json2.Any(pss_arr)

	if rss_samples.len > 0 {
		mut rss_sorted := rss_samples.clone()
		rss_sorted.sort()
		peak_rss := i64(stats.max[f64](rss_sorted))
		med_rss := i64(stats.median[f64](rss_sorted))
		out['peak_rss_kb'] = json2.Any(peak_rss)
		out['peak_rss_mib'] = json2.Any(round3(f64(peak_rss) / 1024.0))
		out['median_rss_kb'] = json2.Any(med_rss)
		out['median_rss_mib'] = json2.Any(round3(f64(med_rss) / 1024.0))
	} else {
		out['peak_rss_kb'] = json2.Any(json2.Null{})
		out['peak_rss_mib'] = json2.Any(json2.Null{})
		out['median_rss_kb'] = json2.Any(json2.Null{})
		out['median_rss_mib'] = json2.Any(json2.Null{})
	}
	out['rss_samples_kb'] = json2.Any(rss_arr)
	out['processes'] = rep['processes'] or { json2.Any([]json2.Any{}) }
	return out
}

pub fn measure_rss_direct(binary string, args []string, runs int) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	mut samples_kb := []f64{}
	mut method := 'unavailable'
	if os.exists('/usr/bin/time') {
		method = '/usr/bin/time -v (Maximum resident set size, direct child)'
		for _ in 0 .. math.max(0, runs) {
			mut p := os.new_process('/usr/bin/time')
			mut cmd_args := ['-v', binary]
			cmd_args << args
			p.set_args(cmd_args)
			p.set_redirect_stdio()
			p.run()
			err_text := p.stderr_slurp()
			p.wait()
			p.close()
			for line in err_text.split_into_lines() {
				if line.contains('Maximum resident set size') {
					val := line.all_after(':').trim_space()
					if is_all_digits(val) {
						samples_kb << f64(val.i64())
					}
				}
			}
		}
	}
	if samples_kb.len == 0 {
		out['method'] = json2.Any(method)
		out['peak_rss_kb'] = json2.Any(json2.Null{})
		out['peak_rss_mib'] = json2.Any(json2.Null{})
		out['median_rss_kb'] = json2.Any(json2.Null{})
		out['samples_kb'] = json2.Any([]json2.Any{})
		out['scope'] = json2.Any('direct/main process only')
		return out
	}
	mut sorted := samples_kb.clone()
	sorted.sort()
	peak := i64(stats.max[f64](sorted))
	med := i64(stats.median[f64](sorted))
	mut arr := []json2.Any{cap: samples_kb.len}
	for v in samples_kb {
		arr << json2.Any(i64(v))
	}
	out['method'] = json2.Any(method)
	out['peak_rss_kb'] = json2.Any(peak)
	out['peak_rss_mib'] = json2.Any(round3(f64(peak) / 1024.0))
	out['median_rss_kb'] = json2.Any(med)
	out['samples_kb'] = json2.Any(arr)
	out['scope'] = json2.Any('direct/main process only')
	return out
}

@[params]
pub struct SingleBenchConfig {
pub:
	binary             string
	extra_args         []string
	runs               int = 10
	cold_runs          int = 1
	warmup             int = 1
	rss_runs           int = 3
	settle_ms          int = 150
	terminate_after_ms int
	skip_startup       bool
	skip_direct_rss    bool
	label              string
	installers         []string
	build_flags        []string
}

pub fn run_single_benchmark(cfg SingleBenchConfig) !map[string]json2.Any {
	bin_path := os.real_path(cfg.binary)
	artifact := measure_artifact(bin_path)!
	mut inst_arr := []json2.Any{}
	for inst in cfg.installers {
		inst_arr << json2.Any(measure_artifact(inst)!)
	}

	mut startup_res := map[string]json2.Any{}
	if cfg.skip_startup {
		startup_res['cold'] = summarize_latencies([]f64{}).to_any()
		startup_res['warm'] = summarize_latencies([]f64{}).to_any()
		startup_res['cold_exit_codes'] = json2.Any([]json2.Any{})
		startup_res['warm_exit_codes'] = json2.Any([]json2.Any{})
		startup_res['cache_eviction'] = json2.Any(json2.Null{})
	} else {
		startup_res = measure_startup(bin_path, cfg.extra_args, cfg.runs, cfg.cold_runs, cfg.warmup,
			true)
	}

	proc_tree := measure_process_tree(bin_path, cfg.extra_args, cfg.rss_runs, cfg.settle_ms, 25,
		cfg.terminate_after_ms)
	mut direct_rss := map[string]json2.Any{}
	if cfg.skip_direct_rss || cfg.terminate_after_ms > 0 {
		direct_rss['method'] = json2.Any('skipped')
		direct_rss['peak_rss_kb'] = json2.Any(json2.Null{})
		direct_rss['peak_rss_mib'] = json2.Any(json2.Null{})
		direct_rss['median_rss_kb'] = json2.Any(json2.Null{})
		direct_rss['samples_kb'] = json2.Any([]json2.Any{})
		direct_rss['scope'] = json2.Any('direct/main process only')
	} else {
		direct_rss = measure_rss_direct(bin_path, cfg.extra_args, cfg.rss_runs)
	}

	mut sample_sizes := map[string]json2.Any{}
	sample_sizes['cold_runs'] = json2.Any(cfg.cold_runs)
	sample_sizes['warmup_runs'] = json2.Any(cfg.warmup)
	sample_sizes['warm_runs'] = json2.Any(cfg.runs)
	sample_sizes['rss_runs'] = json2.Any(cfg.rss_runs)

	env := collect_environment(build_flags: cfg.build_flags, sample_sizes: sample_sizes)
	plat_key := host_platform_key()

	mut caveats := []json2.Any{}
	disp := (env['display'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if plat_key == 'linux' && (disp['software_gl'] or { json2.Any(false) }).bool() {
		caveats << json2.Any('Linux display uses software OpenGL rendering (Xvfb + Mesa llvmpipe); GPU rasterization metrics are software-emulated.')
	}
	cg := (env['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if (env['cgroup_throttled'] or { json2.Any(false) }).bool() {
		reasons := (cg['throttle_reasons'] or { json2.Any([]json2.Any{}) }).as_array()
		mut rs := []string{cap: reasons.len}
		for r in reasons {
			rs << r.str()
		}
		caveats << json2.Any('Execution occurred inside a resource-throttled cgroup (${rs.join("; ")}); must NOT be compared directly against unrestricted native runs.')
	}

	mut any_fail := false
	for code in (startup_res['warm_exit_codes'] or { json2.Any([]json2.Any{}) }).as_array() {
		if code.int() != 0 {
			any_fail = true
		}
	}
	for code in (startup_res['cold_exit_codes'] or { json2.Any([]json2.Any{}) }).as_array() {
		if code.int() != 0 {
			any_fail = true
		}
	}
	cls := if cfg.skip_startup {
		Classification.not_run.code()
	} else if any_fail {
		Classification.fail.code()
	} else {
		Classification.pass.code()
	}

	lbl := if cfg.label != '' { cfg.label } else { os.file_name(bin_path) }
	mut flags_arr := []json2.Any{cap: cfg.build_flags.len}
	for fl in cfg.build_flags {
		flags_arr << json2.Any(fl)
	}
	mut meta := map[string]json2.Any{}
	meta['generator'] = json2.Any('witty-terminal/benchmarks')
	meta['label'] = json2.Any(lbl)
	meta['build_flags'] = json2.Any(flags_arr)
	meta['compiler'] = env['compiler'] or { json2.Any(json2.Null{}) }
	meta['v_version'] = env['v_version'] or { json2.Any(json2.Null{}) }
	meta['witty_commit'] = env['witty_commit'] or { json2.Any(json2.Null{}) }
	meta['witty_git_dirty'] = env['witty_git_dirty'] or { json2.Any(json2.Null{}) }
	meta['sample_sizes'] = json2.Any(sample_sizes)

	mut plat_entry := map[string]json2.Any{}
	plat_entry['status'] = json2.Any('ok')
	plat_entry['classification'] = json2.Any(cls)
	plat_entry['environment'] = json2.Any(env)

	mut plats := map[string]json2.Any{}
	plats[plat_key] = json2.Any(plat_entry)

	mut out := map[string]json2.Any{}
	out['schema_version'] = json2.Any(schema_version)
	out['generated_at'] = env['timestamp_utc'] or { json2.Any(utc_iso_now()) }
	out['classification'] = json2.Any(cls)
	out['metadata'] = json2.Any(meta)
	out['label'] = json2.Any(lbl)
	out['binary'] = json2.Any(bin_path)
	out['binary_size_bytes'] = artifact['size_bytes'] or { json2.Any(0) }
	out['binary_size_mib'] = artifact['size_mib'] or { json2.Any(0.0) }
	out['binary_sha256'] = artifact['sha256'] or { json2.Any('') }
	out['installers'] = json2.Any(inst_arr)
	out['exit_codes'] = startup_res['warm_exit_codes'] or { json2.Any([]json2.Any{}) }
	out['cold_exit_codes'] = startup_res['cold_exit_codes'] or { json2.Any([]json2.Any{}) }
	out['cache_eviction'] = startup_res['cache_eviction'] or { json2.Any(json2.Null{}) }
	out['startup'] = startup_res['warm'] or { json2.Any(map[string]json2.Any{}) }
	out['startup_warm'] = startup_res['warm'] or { json2.Any(map[string]json2.Any{}) }
	out['startup_cold'] = startup_res['cold'] or { json2.Any(map[string]json2.Any{}) }
	out['process_tree'] = json2.Any(proc_tree)
	out['rss'] = json2.Any(direct_rss)
	out['environment'] = json2.Any(env)
	out['platforms'] = json2.Any(plats)
	out['caveats'] = json2.Any(caveats)
	return out
}

fn fmt_any_num(m map[string]json2.Any, key string, suffix string) string {
	val := m[key] or { return 'n/a' }
	if val is json2.Null {
		return 'n/a'
	}
	return '${val.str()}${suffix}'
}

pub fn render_single_markdown(report map[string]json2.Any) string {
	env := (report['environment'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	cg := (env['cgroup'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	cold := (report['startup_cold'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	warm := (report['startup_warm'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	pt := (report['process_tree'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	rss := (report['rss'] or { json2.Any(map[string]json2.Any{}) }).as_map()

	lines := [
		'# Benchmark Report: `${fmt_any_num(report, "label", "")}`',
		'',
		'- **Schema version:** `${fmt_any_num(report, "schema_version", "")}`',
		'- **Classification:** `${fmt_any_num(report, "classification", "")}`',
		'- **Generated (UTC):** `${fmt_any_num(report, "generated_at", "")}`',
		'- **Host / OS:** `${fmt_any_num(env, "hostname", "")}` | `${fmt_any_num(env, "os", "")} ${fmt_any_num(env, "os_release", "")}` (`${fmt_any_num(env, "arch", "")}`)',
		'- **CPU / RAM:** `${fmt_any_num(env, "cpu_model", "")}` (${fmt_any_num(env, "cpu_count", "")} cores) | `${fmt_any_num(env, "ram_total_mib", " MiB")}`',
		'- **Cgroup throttled:** `${fmt_any_num(cg, "cgroup_throttled", "")}` (cpu=${fmt_any_num(cg, "cpu_max", "")}, mem=${fmt_any_num(cg, "memory_max", "")})',
		'- **Binary:** `${fmt_any_num(report, "binary", "")}` (`${fmt_any_num(report, "binary_size_bytes", "")}` bytes / `${fmt_any_num(report, "binary_size_mib", "")}` MiB)',
		'- **SHA-256:** `${fmt_any_num(report, "binary_sha256", "")}`',
		'',
		'## Startup Latency (ms)',
		'',
		'| Phase | n | min | p50 | p95 | p99 | max | mean | stdev | 95% CI |',
		'|---|---:|---:|---:|---:|---:|---:|---:|---:|---|',
		'| Cold | ${fmt_any_num(cold, "n", "")} | ${fmt_any_num(cold, "min_ms", "")} | ${fmt_any_num(cold, "p50_ms", "")} | ${fmt_any_num(cold, "p95_ms", "")} | ${fmt_any_num(cold, "p99_ms", "")} | ${fmt_any_num(cold, "max_ms", "")} | ${fmt_any_num(cold, "mean_ms", "")} | ${fmt_any_num(cold, "stdev_ms", "")} | [${fmt_any_num(cold, "ci95_low_ms", "")}, ${fmt_any_num(cold, "ci95_high_ms", "")}] |',
		'| Warm | ${fmt_any_num(warm, "n", "")} | ${fmt_any_num(warm, "min_ms", "")} | ${fmt_any_num(warm, "p50_ms", "")} | ${fmt_any_num(warm, "p95_ms", "")} | ${fmt_any_num(warm, "p99_ms", "")} | ${fmt_any_num(warm, "max_ms", "")} | ${fmt_any_num(warm, "mean_ms", "")} | ${fmt_any_num(warm, "stdev_ms", "")} | [${fmt_any_num(warm, "ci95_low_ms", "")}, ${fmt_any_num(warm, "ci95_high_ms", "")}] |',
		'',
		'## Memory Footprint',
		'',
		'- **Process-tree status:** `${fmt_any_num(pt, "status", "")}` (`${fmt_any_num(pt, "method", "")}`)',
		'- **Process-tree peak PSS:** `${fmt_any_num(pt, "peak_pss_kb", " KiB")}` (`${fmt_any_num(pt, "peak_pss_mib", " MiB")}`)',
		'- **Process-tree peak RSS:** `${fmt_any_num(pt, "peak_rss_kb", " KiB")}` (`${fmt_any_num(pt, "peak_rss_mib", " MiB")}`)',
		'- **Direct-child peak RSS:** `${fmt_any_num(rss, "peak_rss_kb", " KiB")}` (`${fmt_any_num(rss, "peak_rss_mib", " MiB")}`)',
	]
	return lines.join('\n') + '\n'
}
