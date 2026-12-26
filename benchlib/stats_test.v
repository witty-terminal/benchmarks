module benchlib

import json2
import os

fn test_all_ten_classifications_exist() {
	expected := [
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
	assert valid_classifications.len == 10
	for code in expected {
		assert is_valid_classification(code)
	}
	assert !is_valid_classification('BOGUS')
}

fn test_summarize_ms_distribution_v4() {
	samples := [10.0, 12.0, 14.0, 16.0, 18.0, 20.0]
	d := summarize_ms(samples)
	assert d.n == 6
	assert (d.min_ms or { 0.0 }) == 10.0
	assert (d.max_ms or { 0.0 }) == 20.0
	assert (d.p50_ms or { 0.0 }) == (d.median_ms or { -1.0 })
	assert (d.p50_ms or { 0.0 }) == 15.0
	assert (d.p95_ms or { 0.0 }) >= 18.0
	assert (d.p99_ms or { 0.0 }) >= (d.p95_ms or { 0.0 })
	assert (d.ci95_low_ms or { 999.0 }) < (d.mean_ms or { 0.0 })
	assert (d.ci95_high_ms or { 0.0 }) > (d.mean_ms or { 999.0 })
	assert d.samples_ms.len == 6

	empty := summarize_ms([]f64{})
	assert empty.n == 0
	assert empty.min_ms == none
	assert empty.ci95_low_ms == none
	assert empty.samples_ms.len == 0
}

fn test_mann_whitney_welch_and_bootstrap() {
	base := [100.0, 102.0, 101.0, 99.0, 103.0, 100.5]
	faster := [70.0, 72.0, 71.0, 69.0, 73.0, 70.5]
	mwu := mann_whitney_u(base, faster) or {
		assert false, err.msg()
		return
	}
	assert mwu.p_value < 0.01
	assert mwu.u_stat == 0.0

	wt := welch_t_test(base, faster) or {
		assert false, err.msg()
		return
	}
	assert wt.p_value < 0.01
	assert wt.hedges_g < -1.0

	lo, hi := bootstrap_ci_diff(base, faster, 1000, default_seed, false) or {
		assert false, err.msg()
		return
	}
	assert lo < 0.0 && hi < 0.0
}

fn test_compare_distributions_and_guards() {
	base := [100.0, 101.0, 99.0, 102.0, 100.5, 99.5]
	imp_latency := [75.0, 76.0, 74.0, 75.5, 74.5, 76.5]
	reg_latency := [140.0, 141.0, 139.0, 142.0, 140.5, 139.5]
	equiv := [100.2, 101.1, 99.3, 101.8, 100.4, 99.7]

	imp := compare_distributions(base, imp_latency, CompareParams{
		higher_is_better: false
		baseline_os:      'linux'
		candidate_os:     'linux'
	})
	assert (imp['classification'] or { json2.Any('') }).str() == 'IMPROVEMENT'

	reg := compare_distributions(base, reg_latency, CompareParams{
		higher_is_better: false
		baseline_os:      'linux'
		candidate_os:     'linux'
	})
	assert (reg['classification'] or { json2.Any('') }).str() == 'REGRESSION'

	eq := compare_distributions(base, equiv, CompareParams{
		higher_is_better: false
		baseline_os:      'linux'
		candidate_os:     'linux'
	})
	assert (eq['classification'] or { json2.Any('') }).str() == 'STATISTICALLY_EQUIVALENT'

	// Cross-OS comparison must be rejected cleanly
	cross := compare_distributions(base, imp_latency, CompareParams{
		baseline_os:  'linux'
		candidate_os: 'macos'
	})
	assert (cross['classification'] or { json2.Any('') }).str() == 'INVALID_MEASUREMENT'

	// Cgroup throttled candidate vs unthrottled baseline must be flagged
	throt := compare_distributions(base, imp_latency, CompareParams{
		baseline_os:     'linux'
		candidate_os:    'linux'
		baseline_throt:  false
		candidate_throt: true
		allow_throttled: false
	})
	assert (throt['classification'] or { json2.Any('') }).str() == 'INVALID_MEASUREMENT'

	// Status pass-through values
	assert (compare_distributions(base, []f64{}, CompareParams{
		candidate_status: 'blocked'
	})['classification'] or { json2.Any('') }).str() == 'BLOCKED'
	assert (compare_distributions(base, []f64{}, CompareParams{
		candidate_status: 'skipped'
	})['classification'] or { json2.Any('') }).str() == 'SKIPPED'
	assert (compare_distributions(base, []f64{}, CompareParams{
		candidate_status: 'unsupported'
	})['classification'] or { json2.Any('') }).str() == 'UNSUPPORTED'
	assert (compare_distributions(base, []f64{}, CompareParams{
		candidate_status: 'not_run'
	})['classification'] or { json2.Any('') }).str() == 'NOT_RUN'
}

fn test_classify_threshold_pass_and_fail() {
	pass_res := classify_threshold(12.5, ThresholdParams{
		max_val: 20.0
	})
	assert (pass_res['classification'] or { json2.Any('') }).str() == 'PASS'

	fail_res := classify_threshold(25.0, ThresholdParams{
		max_val: 20.0
	})
	assert (fail_res['classification'] or { json2.Any('') }).str() == 'FAIL'

	miss_res := classify_threshold(none, ThresholdParams{
		max_val: 20.0
	})
	assert (miss_res['classification'] or { json2.Any('') }).str() == 'INVALID_MEASUREMENT'
	assert os.is_dir(os.dir(os.join_path(@FILE)))
}
