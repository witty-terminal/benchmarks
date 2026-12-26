module benchlib

import arrays
import json2
import math
import math.stats
import rand.pcg32

const t_crit_975_table = [
	0.0,
	12.7062047364,
	4.3026527299,
	3.1824463053,
	2.7764451052,
	2.5705818366,
	2.4469118488,
	2.3646242510,
	2.3060041350,
	2.2621571627,
	2.2281388520,
	2.2009851601,
	2.1788128297,
	2.1603686565,
	2.1447866879,
	2.1314495456,
	2.1199052992,
	2.1098155778,
	2.1009220402,
	2.0930240544,
	2.0859634473,
	2.0796138447,
	2.0738730679,
	2.0686576104,
	2.0638985616,
	2.0595385528,
	2.0555294386,
	2.0518305165,
	2.0484071418,
	2.0452296421,
	2.0422724563,
]

pub fn round_places(val f64, places int) f64 {
	factor := math.pow10(places)
	return math.round(val * factor) / factor
}

pub fn round3(val f64) f64 {
	return round_places(val, 3)
}

pub fn t_critical_975(df int) !f64 {
	if df < 1 {
		return error('df must be >= 1')
	}
	if df < t_crit_975_table.len {
		return t_crit_975_table[df]
	}
	z := 1.959963984540054
	z3 := z * z * z
	z5 := z3 * z * z
	z7 := z5 * z * z
	df_f := f64(df)
	return z + (z3 + z) / (4.0 * df_f) +
		(5.0 * z5 + 16.0 * z3 + 3.0 * z) / (96.0 * df_f * df_f) +
		(3.0 * z7 + 19.0 * z5 + 17.0 * z3 - 15.0 * z) / (384.0 * df_f * df_f * df_f)
}

// percentile computes nearest-rank percentile for a non-empty sequence.
pub fn percentile(values []f64, pct int) !f64 {
	if values.len == 0 {
		return error('percentile requires at least one value')
	}
	mut s := values.clone()
	s.sort()
	k := math.max(1, (s.len * pct + 99) / 100)
	idx := math.min(k, s.len) - 1
	return s[idx]
}

// summarize_ms computes full Schema 4.0.0 distribution summary from millisecond samples.
pub fn summarize_ms(values_ms []f64) Distribution {
	if values_ms.len == 0 {
		return Distribution{
			n:          0
			samples_ms: []
		}
	}
	mut sorted := values_ms.clone()
	sorted.sort()
	n := values_ms.len
	med := stats.median[f64](sorted)
	mean_val := stats.mean[f64](values_ms)
	stdev_val := if n > 1 { stats.sample_stddev[f64](values_ms) } else { 0.0 }
	p95_val := percentile(sorted, 95) or { sorted[sorted.len - 1] }
	p99_val := percentile(sorted, 99) or { sorted[sorted.len - 1] }

	mut ci_low := round3(mean_val)
	mut ci_high := round3(mean_val)
	if n >= 2 {
		t_crit := t_critical_975(n - 1) or { 1.96 }
		margin := t_crit * (stdev_val / math.sqrt(f64(n)))
		ci_low = round3(mean_val - margin)
		ci_high = round3(mean_val + margin)
	}

	mut rounded_samples := []f64{cap: n}
	for v in values_ms {
		rounded_samples << round3(v)
	}

	min_val := stats.min[f64](sorted)
	max_val := stats.max[f64](sorted)

	return Distribution{
		n:            n
		min_ms:       round3(min_val)
		median_ms:    round3(med)
		p50_ms:       round3(med)
		p95_ms:       round3(p95_val)
		p99_ms:       round3(p99_val)
		max_ms:       round3(max_val)
		mean_ms:      round3(mean_val)
		stdev_ms:     round3(stdev_val)
		ci95_low_ms:  ci_low
		ci95_high_ms: ci_high
		samples_ms:   rounded_samples
	}
}

pub fn summarize_latencies(values_sec []f64) Distribution {
	mut ms := []f64{cap: values_sec.len}
	for v in values_sec {
		ms << v * 1000.0
	}
	return summarize_ms(ms)
}

fn betacf(a f64, b f64, x f64) f64 {
	max_iter := 200
	eps := 3.0e-12
	fpmin := 1.0e-300
	qab := a + b
	qap := a + 1.0
	qam := a - 1.0
	mut c := 1.0
	mut d := 1.0 - qab * x / qap
	if math.abs(d) < fpmin {
		d = fpmin
	}
	d = 1.0 / d
	mut h := d
	for m in 1 .. max_iter + 1 {
		m2 := f64(2 * m)
		mut aa := f64(m) * (b - f64(m)) * x / ((qam + m2) * (a + m2))
		d = 1.0 + aa * d
		if math.abs(d) < fpmin {
			d = fpmin
		}
		c = 1.0 + aa / c
		if math.abs(c) < fpmin {
			c = fpmin
		}
		d = 1.0 / d
		h *= d * c
		aa = -(a + f64(m)) * (qab + f64(m)) * x / ((a + m2) * (qap + m2))
		d = 1.0 + aa * d
		if math.abs(d) < fpmin {
			d = fpmin
		}
		c = 1.0 + aa / c
		if math.abs(c) < fpmin {
			c = fpmin
		}
		d = 1.0 / d
		delta := d * c
		h *= delta
		if math.abs(delta - 1.0) < eps {
			break
		}
	}
	return h
}

fn regularized_incomplete_beta(a f64, b f64, x f64) f64 {
	if x <= 0.0 {
		return 0.0
	}
	if x >= 1.0 {
		return 1.0
	}
	bt := math.exp(math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) +
		b * math.log(1.0 - x))
	if x < (a + 1.0) / (a + b + 2.0) {
		return bt * betacf(a, b, x) / a
	}
	return 1.0 - bt * betacf(b, a, 1.0 - x) / b
}

struct RankedSample {
	val   f64
	group int
}

pub struct MannWhitneyResult {
pub:
	u_stat        f64
	z_stat        f64
	p_value       f64
	effect_size_r f64
}

pub fn (m MannWhitneyResult) to_any() json2.Any {
	mut out := map[string]json2.Any{}
	out['u_stat'] = json2.Any(m.u_stat)
	out['z_stat'] = json2.Any(m.z_stat)
	out['p_value'] = json2.Any(m.p_value)
	out['effect_size_r'] = json2.Any(m.effect_size_r)
	return json2.Any(out)
}

// mann_whitney_u runs a two-sided Mann-Whitney U test with tie correction.
pub fn mann_whitney_u(baseline []f64, candidate []f64) !MannWhitneyResult {
	if baseline.len == 0 || candidate.len == 0 {
		return error('mann_whitney_u requires non-empty samples')
	}
	n1 := f64(baseline.len)
	n2 := f64(candidate.len)
	mut combined := []RankedSample{cap: baseline.len + candidate.len}
	for x in baseline {
		combined << RankedSample{
			val:   x
			group: 0
		}
	}
	for x in candidate {
		combined << RankedSample{
			val:   x
			group: 1
		}
	}
	combined.sort(a.val < b.val)

	n_total := combined.len
	mut ranks_sum_0 := 0.0
	mut tie_correction := 0.0
	mut idx := 0
	for idx < n_total {
		mut end := idx + 1
		val := combined[idx].val
		for end < n_total && combined[end].val == val {
			end++
		}
		count := f64(end - idx)
		avg_rank := 0.5 * (f64(idx + 1) + f64(end))
		for j in idx .. end {
			if combined[j].group == 0 {
				ranks_sum_0 += avg_rank
			}
		}
		if end - idx > 1 {
			tie_correction += count * count * count - count
		}
		idx = end
	}

	u1 := ranks_sum_0 - (n1 * (n1 + 1.0)) / 2.0
	u2 := (n1 * n2) - u1
	u_stat := math.min(u1, u2)
	mean_u := (n1 * n2) / 2.0
	denom := if n_total > 1 { f64(n_total) * f64(n_total - 1) } else { 1.0 }
	var_u := ((n1 * n2) / 12.0) * ((f64(n_total) + 1.0) - tie_correction / denom)
	mut z_stat := 0.0
	mut p_val := 1.0
	if var_u > 0.0 {
		diff := math.abs(u_stat - mean_u)
		z_stat = math.max(0.0, diff - 0.5) / math.sqrt(var_u)
		p_val = math.min(1.0, math.max(0.0, math.erfc(z_stat / math.sqrt(2.0))))
	}
	rank_biserial := (2.0 * u2) / (n1 * n2) - 1.0
	return MannWhitneyResult{
		u_stat:        round_places(u_stat, 4)
		z_stat:        round_places(z_stat, 4)
		p_value:       round_places(p_val, 6)
		effect_size_r: round_places(rank_biserial, 4)
	}
}

pub struct WelchResult {
pub:
	t_stat   f64
	df       f64
	p_value  f64
	hedges_g f64
}

pub fn (w WelchResult) to_any() json2.Any {
	mut out := map[string]json2.Any{}
	out['t_stat'] = json2.Any(w.t_stat)
	out['df'] = json2.Any(w.df)
	out['p_value'] = json2.Any(w.p_value)
	out['hedges_g'] = json2.Any(w.hedges_g)
	return json2.Any(out)
}

// welch_t_test runs a two-sided Welch's t-test with Hedges' g effect size.
pub fn welch_t_test(baseline []f64, candidate []f64) !WelchResult {
	if baseline.len < 2 || candidate.len < 2 {
		return error('welch_t_test requires at least 2 samples per group')
	}
	n1 := f64(baseline.len)
	n2 := f64(candidate.len)
	m1 := stats.mean[f64](baseline)
	m2 := stats.mean[f64](candidate)
	v1 := stats.sample_variance[f64](baseline)
	v2 := stats.sample_variance[f64](candidate)
	se2 := (v1 / n1) + (v2 / n2)

	pooled_sd := math.sqrt((((n1 - 1.0) * v1) + ((n2 - 1.0) * v2)) / (n1 + n2 - 2.0))
	correction := if baseline.len + candidate.len > 2 {
		1.0 - (3.0 / (4.0 * (n1 + n2) - 9.0))
	} else {
		1.0
	}
	hedges_g := if pooled_sd > 0.0 { ((m2 - m1) / pooled_sd) * correction } else { 0.0 }

	if se2 <= 0.0 {
		if m1 == m2 {
			return WelchResult{
				t_stat:   0.0
				df:       n1 + n2 - 2.0
				p_value:  1.0
				hedges_g: 0.0
			}
		}
		return WelchResult{
			t_stat:   if m2 > m1 { 1e9 } else { -1e9 }
			df:       n1 + n2 - 2.0
			p_value:  0.0
			hedges_g: round_places(hedges_g, 4)
		}
	}

	t_stat := (m2 - m1) / math.sqrt(se2)
	df_num := se2 * se2
	df_den := ((v1 / n1) * (v1 / n1)) / (n1 - 1.0) + ((v2 / n2) * (v2 / n2)) / (n2 - 1.0)
	df := if df_den > 0.0 { df_num / df_den } else { n1 + n2 - 2.0 }
	x := df / (df + t_stat * t_stat)
	p_val := math.min(1.0, math.max(0.0, regularized_incomplete_beta(0.5 * df, 0.5, x)))
	return WelchResult{
		t_stat:   round_places(t_stat, 4)
		df:       round3(df)
		p_value:  round_places(p_val, 6)
		hedges_g: round_places(hedges_g, 4)
	}
}

pub fn make_pcg32(seed u32) pcg32.PCG32RNG {
	mut rng := pcg32.PCG32RNG{}
	rng.seed([seed, seed ^ u32(0x9e3779b9), seed ^ u32(0x85ebca6b), u32(1)])
	return rng
}

pub fn rng_bounded(mut rng pcg32.PCG32RNG, bound u32) int {
	if bound <= 1 {
		return 0
	}
	return int(rng.u32() % bound)
}

// bootstrap_ci_diff computes deterministic percentile bootstrap 95% CI for (candidate - baseline).
pub fn bootstrap_ci_diff(baseline []f64, candidate []f64, n_resamples int, seed u32, use_mean bool) !(f64, f64) {
	if baseline.len == 0 || candidate.len == 0 {
		return error('bootstrap_ci_diff requires non-empty samples')
	}
	mut rng := make_pcg32(seed)
	iters := math.max(100, n_resamples)
	mut diffs := []f64{cap: iters}
	mut s1 := []f64{len: baseline.len}
	mut s2 := []f64{len: candidate.len}
	b_len := u32(baseline.len)
	c_len := u32(candidate.len)

	for _ in 0 .. iters {
		for i in 0 .. baseline.len {
			s1[i] = baseline[rng_bounded(mut rng, b_len)]
		}
		for i in 0 .. candidate.len {
			s2[i] = candidate[rng_bounded(mut rng, c_len)]
		}
		if use_mean {
			diffs << stats.mean[f64](s2) - stats.mean[f64](s1)
		} else {
			mut s1_sorted := s1.clone()
			mut s2_sorted := s2.clone()
			s1_sorted.sort()
			s2_sorted.sort()
			diffs << stats.median[f64](s2_sorted) - stats.median[f64](s1_sorted)
		}
	}
	diffs.sort()
	low_idx := math.max(0, int(0.025 * f64(diffs.len)))
	high_idx := math.min(diffs.len - 1, int(0.975 * f64(diffs.len)))
	return round3(diffs[low_idx]), round3(diffs[high_idx])
}

@[params]
pub struct ThresholdParams {
pub:
	max_val ?f64
	min_val ?f64
	status  string = 'ok'
	samples ?[]f64
	reason  ?string
}

pub fn classify_threshold(val ?f64, params ThresholdParams) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if cls := classification_from_status(params.status) {
		out['classification'] = json2.Any(cls.code())
		out['reason'] = json2.Any(params.reason or { params.status })
		return out
	}
	v := val or {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any(params.reason or { 'missing metric value' })
		return out
	}
	if !math.is_finite(v) {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any(params.reason or { 'non-finite metric value' })
		return out
	}
	if samps := params.samples {
		if samps.len == 0 {
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = json2.Any(params.reason or { 'empty sample values' })
			return out
		}
		for x in samps {
			if !math.is_finite(x) || x < 0.0 {
				out['classification'] = json2.Any(Classification.invalid_measurement.code())
				out['reason'] = json2.Any(params.reason or { 'non-finite or negative sample values' })
				return out
			}
		}
	}
	if mx := params.max_val {
		if v > mx {
			out['classification'] = json2.Any(Classification.fail.code())
			out['reason'] = json2.Any('value ${v} exceeds max threshold ${mx}')
			return out
		}
	}
	if mn := params.min_val {
		if v < mn {
			out['classification'] = json2.Any(Classification.fail.code())
			out['reason'] = json2.Any('value ${v} below min threshold ${mn}')
			return out
		}
	}
	out['classification'] = json2.Any(Classification.pass.code())
	out['reason'] = json2.Any(params.reason or { 'within thresholds' })
	return out
}

@[params]
pub struct CompareParams {
pub:
	higher_is_better bool
	alpha            f64 = 0.05
	min_effect_pct   f64 = 5.0
	baseline_os      string
	candidate_os     string
	baseline_throt   bool
	candidate_throt  bool
	allow_throttled  bool
	baseline_status  string = 'ok'
	candidate_status string = 'ok'
	bootstrap_seed   u32    = default_seed
}

// compare_distributions compares candidate vs baseline samples with OS & cgroup guards.
pub fn compare_distributions(baseline_samples []f64, candidate_samples []f64, p CompareParams) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	if cls := classification_from_status(p.candidate_status) {
		out['classification'] = json2.Any(cls.code())
		out['reason'] = json2.Any('candidate status is ${p.candidate_status}')
		return out
	}
	if cls := classification_from_status(p.baseline_status) {
		mapped := if cls == .blocked { Classification.blocked } else { Classification.invalid_measurement }
		out['classification'] = json2.Any(mapped.code())
		out['reason'] = json2.Any('baseline status is ${p.baseline_status}')
		return out
	}
	if p.baseline_os != '' && p.candidate_os != '' &&
		p.baseline_os.to_lower() != p.candidate_os.to_lower() {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('cross-OS comparison forbidden (${p.baseline_os} vs ${p.candidate_os})')
		return out
	}
	if (p.baseline_throt != p.candidate_throt || p.candidate_throt) && !p.allow_throttled {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('cgroup throttling guard triggered (baseline_throttled=${p.baseline_throt}, candidate_throttled=${p.candidate_throt})')
		return out
	}
	if baseline_samples.len == 0 || candidate_samples.len == 0 {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('empty sample distribution')
		return out
	}
	for x in baseline_samples {
		if !math.is_finite(x) || x < 0.0 {
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = json2.Any('non-finite or negative baseline sample')
			return out
		}
	}
	for x in candidate_samples {
		if !math.is_finite(x) || x < 0.0 {
			out['classification'] = json2.Any(Classification.invalid_measurement.code())
			out['reason'] = json2.Any('non-finite or negative candidate sample')
			return out
		}
	}
	if baseline_samples.len < 2 || candidate_samples.len < 2 {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any('insufficient sample count (n < 2) for statistical comparison')
		return out
	}

	mut b_sorted := baseline_samples.clone()
	mut c_sorted := candidate_samples.clone()
	b_sorted.sort()
	c_sorted.sort()
	base_med := stats.median[f64](b_sorted)
	cand_med := stats.median[f64](c_sorted)
	pct_change := if base_med > 0.0 { ((cand_med - base_med) / base_med) * 100.0 } else { 0.0 }

	mwu := mann_whitney_u(baseline_samples, candidate_samples) or {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any(err.msg())
		return out
	}
	welch := welch_t_test(baseline_samples, candidate_samples) or {
		out['classification'] = json2.Any(Classification.invalid_measurement.code())
		out['reason'] = json2.Any(err.msg())
		return out
	}
	ci_low, ci_high := bootstrap_ci_diff(baseline_samples, candidate_samples, 2000, p.bootstrap_seed,
		false) or { 0.0, 0.0 }

	ci_excludes_zero := (ci_low > 0.0 && ci_high > 0.0) || (ci_low < 0.0 && ci_high < 0.0)
	stat_sig := mwu.p_value < p.alpha && ci_excludes_zero
	practical_sig := math.abs(pct_change) >= p.min_effect_pct

	mut cls := Classification.statistically_equivalent
	mut reason := 'equivalent (${round_places(pct_change, 2)}%, p=${mwu.p_value}, 95% CI [${ci_low}, ${ci_high}])'
	if stat_sig && practical_sig {
		improved := if p.higher_is_better { cand_med > base_med } else { cand_med < base_med }
		cls = if improved { Classification.improvement } else { Classification.regression }
		label := if improved { 'improvement' } else { 'regression' }
		reason = '${label} of ${round_places(pct_change, 2)}% (p=${mwu.p_value}, 95% CI [${ci_low}, ${ci_high}])'
	}

	out['classification'] = json2.Any(cls.code())
	out['reason'] = json2.Any(reason)
	out['baseline_median'] = json2.Any(round3(base_med))
	out['candidate_median'] = json2.Any(round3(cand_med))
	out['pct_change'] = json2.Any(round3(pct_change))
	out['ci95_diff_low'] = json2.Any(ci_low)
	out['ci95_diff_high'] = json2.Any(ci_high)
	out['mann_whitney_u'] = mwu.to_any()
	out['welch_t'] = welch.to_any()
	out['alpha'] = json2.Any(p.alpha)
	out['min_effect_pct'] = json2.Any(p.min_effect_pct)
	return out
}

pub fn sum_ints(vals []int) int {
	return arrays.sum[int](vals) or { 0 }
}
