module benchlib

import json2

pub const schema_version = '4.0.0'
pub const posix_fadv_dontneed = 4
pub const default_seed = u32(20260401)
pub const default_order_seed = u32(20260401)
pub const terminal_order = ['witty', 'ghostty', 'kitty', 'alacritty', 'wezterm', 'foot', 'footclient', 'xterm', 'st', 'rio', 'tmux']
pub const default_scrollback_tiers = [1_000, 100_000, 1_000_000, 10_000_000]
pub const default_window_sweep_counts = [1, 5, 10, 25]
pub const architecture_categories = [
	'native_desktop',
	'native_wayland',
	'headless_wayland',
	'nested_wayland',
	'x11',
	'xwayland',
	'xvfb',
	'xvnc',
	'software_rendered',
	'headless_engine',
	'embeddable_engine',
	'server_client',
	'ai_agent_workload',
	'remote_dev',
]
pub const display_backend_categories = [
	'native_wayland',
	'headless_wayland',
	'nested_wayland',
	'xwayland',
	'xvfb',
	'xvnc',
	'native_x11',
	'native_macos',
	'native_windows',
]
pub const valid_classifications = [
	'PASS',
	'FAIL',
	'REGRESSION',
	'IMPROVEMENT',
	'STATISTICALLY_EQUIVALENT',
	'BLOCKED',
	'SKIPPED',
	'UNSUPPORTED',
	'NOT_RUN',
	'INVALID_MEASUREMENT',
]

// Classification is the explicit 10-value enum for benchmark gates and comparisons.
pub enum Classification {
	pass
	fail
	regression
	improvement
	statistically_equivalent
	blocked
	skipped
	unsupported
	not_run
	invalid_measurement
}

pub fn (c Classification) code() string {
	return match c {
		.pass { 'PASS' }
		.fail { 'FAIL' }
		.regression { 'REGRESSION' }
		.improvement { 'IMPROVEMENT' }
		.statistically_equivalent { 'STATISTICALLY_EQUIVALENT' }
		.blocked { 'BLOCKED' }
		.skipped { 'SKIPPED' }
		.unsupported { 'UNSUPPORTED' }
		.not_run { 'NOT_RUN' }
		.invalid_measurement { 'INVALID_MEASUREMENT' }
	}
}

pub fn is_valid_classification(s string) bool {
	return s in valid_classifications
}

pub fn classification_from_status(status string) ?Classification {
	return match status.trim_space().to_lower() {
		'not_run' { Classification.not_run }
		'skipped' { Classification.skipped }
		'unsupported' { Classification.unsupported }
		'blocked' { Classification.blocked }
		'invalid', 'invalid_measurement' { Classification.invalid_measurement }
		'failed', 'fail' { Classification.fail }
		else { none }
	}
}

pub struct Distribution {
pub:
	n            int
	min_ms       ?f64
	median_ms    ?f64
	p50_ms       ?f64
	p95_ms       ?f64
	p99_ms       ?f64
	max_ms       ?f64
	mean_ms      ?f64
	stdev_ms     ?f64
	ci95_low_ms  ?f64
	ci95_high_ms ?f64
	samples_ms   []f64
}

pub fn opt_f64_any(v ?f64) json2.Any {
	if val := v {
		return json2.Any(val)
	}
	return json2.Any(json2.Null{})
}

pub fn opt_int_any(v ?int) json2.Any {
	if val := v {
		return json2.Any(val)
	}
	return json2.Any(json2.Null{})
}

pub fn opt_i64_any(v ?i64) json2.Any {
	if val := v {
		return json2.Any(val)
	}
	return json2.Any(json2.Null{})
}

pub fn opt_str_any(v ?string) json2.Any {
	if val := v {
		return json2.Any(val)
	}
	return json2.Any(json2.Null{})
}

pub fn opt_bool_any(v ?bool) json2.Any {
	if val := v {
		return json2.Any(val)
	}
	return json2.Any(json2.Null{})
}

pub fn (d Distribution) to_any() json2.Any {
	mut m := map[string]json2.Any{}
	m['n'] = json2.Any(d.n)
	m['min_ms'] = opt_f64_any(d.min_ms)
	m['median_ms'] = opt_f64_any(d.median_ms)
	m['p50_ms'] = opt_f64_any(d.p50_ms)
	m['p95_ms'] = opt_f64_any(d.p95_ms)
	m['p99_ms'] = opt_f64_any(d.p99_ms)
	m['max_ms'] = opt_f64_any(d.max_ms)
	m['mean_ms'] = opt_f64_any(d.mean_ms)
	m['stdev_ms'] = opt_f64_any(d.stdev_ms)
	m['ci95_low_ms'] = opt_f64_any(d.ci95_low_ms)
	m['ci95_high_ms'] = opt_f64_any(d.ci95_high_ms)
	mut arr := []json2.Any{cap: d.samples_ms.len}
	for s in d.samples_ms {
		arr << json2.Any(s)
	}
	m['samples_ms'] = json2.Any(arr)
	return json2.Any(m)
}

pub fn (d Distribution) to_map() map[string]json2.Any {
	return d.to_any().as_map()
}
