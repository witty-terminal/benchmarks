module benchlib

import json2
import os
import term.termios
import time

$if !windows {
	#include <fcntl.h>
	#include <poll.h>
	#include <termios.h>
	#include <unistd.h>
	struct C.pollfd {
	mut:
		fd      int
		events  i16
		revents i16
	}
	fn C.poll(fds &C.pollfd, nfds u64, timeout int) int
	fn C.cfmakeraw(termios_p &C.termios)
	fn C.isatty(fd int) int
	fn C.open(pathname &char, flags int) int
	fn C.close(fd int) int
	fn C.read(fd int, buf voidptr, count uint) int
	fn C.write(fd int, buf voidptr, count uint) int
}

$if windows {
	#include <windows.h>
	#include <conio.h>
	#include <io.h>
	fn C.GetStdHandle(nStdHandle u32) voidptr
	fn C.GetConsoleMode(hConsoleHandle voidptr, lpMode &u32) bool
	fn C.SetConsoleMode(hConsoleHandle voidptr, dwMode u32) bool
	fn C._kbhit() int
	fn C._getch() int
	fn C._write(fd int, buf voidptr, count u32) int
}

struct RawTty {
mut:
	fd           int = -1
	close_fd     bool
	has_termios  bool
	old_termios  termios.Termios
	win_in       voidptr
	win_out      voidptr
	has_win_in   bool
	has_win_out  bool
	old_in_mode  u32
	old_out_mode u32
}

fn open_raw_tty() !RawTty {
	mut rt := RawTty{}
	$if windows {
		rt.win_in = C.GetStdHandle(u32(-10))
		rt.win_out = C.GetStdHandle(u32(-11))
		mut in_m := u32(0)
		mut out_m := u32(0)
		if C.GetConsoleMode(rt.win_in, &in_m) {
			rt.old_in_mode = in_m
			rt.has_win_in = true
			C.SetConsoleMode(rt.win_in, (in_m & ~u32(0x0007)) | u32(0x0200))
		}
		if C.GetConsoleMode(rt.win_out, &out_m) {
			rt.old_out_mode = out_m
			rt.has_win_out = true
			C.SetConsoleMode(rt.win_out, out_m | u32(0x0004))
		}
		rt.fd = 1
		return rt
	} $else {
		if C.isatty(0) != 0 {
			rt.fd = 0
		} else {
			rt.fd = C.open(c'/dev/tty', C.O_RDWR)
			if rt.fd < 0 {
				return error('unable to open /dev/tty')
			}
			rt.close_fd = true
		}
		if termios.tcgetattr(rt.fd, mut rt.old_termios) == 0 {
			rt.has_termios = true
			mut raw := rt.old_termios
			unsafe {
				C.cfmakeraw(&C.termios(&raw))
			}
			termios.tcsetattr(rt.fd, C.TCSANOW, mut raw)
		}
		return rt
	}
}

fn (mut rt RawTty) close() {
	$if windows {
		if rt.has_win_in {
			C.SetConsoleMode(rt.win_in, rt.old_in_mode)
		}
		if rt.has_win_out {
			C.SetConsoleMode(rt.win_out, rt.old_out_mode)
		}
	} $else {
		if rt.has_termios {
			termios.tcsetattr(rt.fd, C.TCSADRAIN, mut rt.old_termios)
		}
		if rt.close_fd && rt.fd >= 0 {
			C.close(rt.fd)
		}
	}
}

fn (rt &RawTty) drain() {
	$if windows {
		for C._kbhit() != 0 {
			_ = C._getch()
		}
	} $else {
		mut pfd := C.pollfd{
			fd:     rt.fd
			events: i16(C.POLLIN)
		}
		mut buf := [4096]u8{}
		for {
			if C.poll(&pfd, 1, 0) <= 0 {
				break
			}
			n := C.read(rt.fd, &buf[0], 4096)
			if n <= 0 {
				break
			}
		}
	}
}

fn (rt &RawTty) write_all(data []u8) ! {
	$if windows {
		mut offset := 0
		for offset < data.len {
			end := if offset + 65536 < data.len { offset + 65536 } else { data.len }
			n := C._write(1, unsafe { &data[offset] }, u32(end - offset))
			if n <= 0 {
				return error('short write 0 to stdout')
			}
			offset += int(n)
		}
		return
	} $else {
		mut offset := 0
		for offset < data.len {
			end := if offset + 65536 < data.len { offset + 65536 } else { data.len }
			n := C.write(rt.fd, unsafe { &data[offset] }, uint(end - offset))
			if n < 0 {
				mut pfd := C.pollfd{
					fd:     rt.fd
					events: i16(C.POLLOUT)
				}
				C.poll(&pfd, 1, 500)
				continue
			}
			if n == 0 {
				return error('short write 0 to PTY')
			}
			offset += int(n)
		}
	}
}

fn (rt &RawTty) wait_dsr(timeout_sec f64) ! {
	sw := time.new_stopwatch()
	timeout_ms := timeout_sec * 1000.0
	mut buf := []u8{}
	$if windows {
		for sw.elapsed().milliseconds() < i64(timeout_ms) {
			if C._kbhit() != 0 {
				buf << u8(C._getch())
				if buf.bytestr().contains('\x1b[0n') {
					return
				}
			} else {
				time.sleep(2 * time.millisecond)
			}
		}
		return error('timed out waiting for DSR \\x1b[0n')
	} $else {
		mut chunk := [4096]u8{}
		for f64(sw.elapsed().milliseconds()) < timeout_ms {
			mut pfd := C.pollfd{
				fd:     rt.fd
				events: i16(C.POLLIN)
			}
			rc := C.poll(&pfd, 1, 250)
			if rc <= 0 {
				continue
			}
			n := C.read(rt.fd, &chunk[0], 4096)
			if n <= 0 {
				break
			}
			for i in 0 .. int(n) {
				buf << chunk[i]
			}
			if buf.bytestr().contains('\x1b[0n') {
				return
			}
		}
		return error('timed out waiting for DSR \\x1b[0n')
	}
}

pub fn run_pty_vt_driver(manifest_path string, out_path string, runs int, warmup int) ! {
	manifest_txt := os.read_file(manifest_path)!
	payloads_raw := json2.decode[json2.Any](manifest_txt)!
	payloads := payloads_raw.as_map()

	mut tty := open_raw_tty()!
	defer {
		tty.close()
	}
	tty.drain()
	tty.write_all('\x1b[5n'.bytes())!
	tty.wait_dsr(30.0)!

	mut results := map[string]json2.Any{}
	for name, meta_any in payloads {
		meta := meta_any.as_map()
		fpath := (meta['path'] or { json2.Any('') }).str()
		payload := os.read_bytes(fpath)!
		mut samples := []json2.Any{}
		for idx in 0 .. (warmup + runs) {
			tty.drain()
			tty.write_all('\x1b[?1049l\x1b[0m\x1b[2J\x1b[3J\x1b[H\x1b[5n'.bytes())!
			tty.wait_dsr(30.0)!

			sw := time.new_stopwatch()
			tty.write_all(payload)!
			tty.write_all('\x1b[5n'.bytes())!
			tty.wait_dsr(120.0)!
			elapsed_ms := f64(sw.elapsed().microseconds()) / 1000.0
			if idx >= warmup {
				samples << json2.Any(elapsed_ms)
			}
		}
		results[name] = json2.Any(samples)
	}
	mut doc := map[string]json2.Any{}
	doc['samples_ms'] = json2.Any(results)
	os.write_file(out_path, json2.encode(doc))!
}

pub fn run_pty_memory_driver(work_dir string, scrollback_path string, idle_settle_ms int) ! {
	idle_ready := os.join_path(work_dir, 'idle.ready')
	go_scroll := os.join_path(work_dir, 'go.scroll')
	scroll_ready := os.join_path(work_dir, 'scroll.ready')
	done_flag := os.join_path(work_dir, 'done.flag')

	mut tty := open_raw_tty()!
	defer {
		tty.close()
	}
	tty.write_all('\x1b[5n'.bytes())!
	tty.wait_dsr(30.0)!
	sleep_ms := if idle_settle_ms > 100 { idle_settle_ms } else { 100 }
	time.sleep(sleep_ms * time.millisecond)
	os.write_file(idle_ready, 'ready\n')!

	mut sw_wait := time.new_stopwatch()
	for !os.exists(go_scroll) && sw_wait.elapsed().seconds() < 30.0 {
		time.sleep(50 * time.millisecond)
	}

	sw_drain := time.new_stopwatch()
	mut fh := os.open_file(scrollback_path, 'rb')!
	mut chunk := []u8{len: 1024 * 1024}
	for {
		n := fh.read(mut chunk) or { 0 }
		if n <= 0 {
			break
		}
		tty.write_all(chunk[..n])!
	}
	fh.close()
	tty.write_all('\x1b[5n'.bytes())!
	tty.wait_dsr(300.0)!
	drain_ms := f64(sw_drain.elapsed().microseconds()) / 1000.0
	time.sleep(300 * time.millisecond)
	os.write_file(scroll_ready, '${drain_ms:.3f}\n')!

	sw_done := time.new_stopwatch()
	for !os.exists(done_flag) && sw_done.elapsed().seconds() < 30.0 {
		time.sleep(50 * time.millisecond)
	}
}

pub fn run_pty_idle_driver(work_dir string, settle_ms int) ! {
	ready_flag := os.join_path(work_dir, 'idle_power.ready')
	done_flag := os.join_path(work_dir, 'idle_power.done')
	sleep_ms := if settle_ms > 100 { settle_ms } else { 100 }
	time.sleep(sleep_ms * time.millisecond)
	os.write_file(ready_flag, 'ready\n')!
	sw := time.new_stopwatch()
	for !os.exists(done_flag) && sw.elapsed().seconds() < 60.0 {
		time.sleep(100 * time.millisecond)
	}
}
