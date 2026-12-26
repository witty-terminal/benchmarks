#!/usr/bin/env python3
"""Core terminal benchmark measurement primitives (Schema 4.0.0, stdlib only).

Provides:
  - Cold vs warm startup latency distributions (min, p50, p95, p99, max, mean, stdev,
    95% Student-t CI, samples_ms)
  - 10-value explicit classification enum (PASS, FAIL, REGRESSION, IMPROVEMENT,
    STATISTICALLY_EQUIVALENT, BLOCKED, SKIPPED, UNSUPPORTED, NOT_RUN, INVALID_MEASUREMENT)
  - Statistical baseline comparison (Mann-Whitney U, Welch's t-test, deterministic
    bootstrap CI, effect size, cgroup throttling & OS separation guards)
  - Linux posix_fadvise(POSIX_FADV_DONTNEED) page-cache eviction & documented per-OS semantics
  - Cgroup v1/v2 throttling & memory/CPU quota inspection
  - Process-tree memory & idle CPU / context-switch collectors (Linux, macOS, Windows)
  - Artifact sizes (binary, app bundle/prefix, archive) and SHA-256 digests
  - Display/GPU detection (X11/Wayland/llvmpipe, macOS Aqua/WindowServer/Metal, Windows WGL/Mesa)
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.util
import hashlib
import json
import math
import os
import platform
import random
import shutil
import statistics
import subprocess
import sys
from collections import deque
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Any

SCHEMA_VERSION = "4.0.0"
POSIX_FADV_DONTNEED = 4


class Classification(str, Enum):
    """Explicit 10-value classification enum for benchmark gates and comparisons."""

    PASS = "PASS"
    FAIL = "FAIL"
    REGRESSION = "REGRESSION"
    IMPROVEMENT = "IMPROVEMENT"
    STATISTICALLY_EQUIVALENT = "STATISTICALLY_EQUIVALENT"
    BLOCKED = "BLOCKED"
    SKIPPED = "SKIPPED"
    UNSUPPORTED = "UNSUPPORTED"
    NOT_RUN = "NOT_RUN"
    INVALID_MEASUREMENT = "INVALID_MEASUREMENT"


VALID_CLASSIFICATIONS: frozenset[str] = frozenset(c.value for c in Classification)


# Exact two-sided 95% Student's t critical values (97.5th percentile) for df = 1..30
_T_CRIT_975_TABLE: dict[int, float] = {
    1: 12.7062047364,
    2: 4.3026527299,
    3: 3.1824463053,
    4: 2.7764451052,
    5: 2.5705818366,
    6: 2.4469118488,
    7: 2.3646242510,
    8: 2.3060041350,
    9: 2.2621571627,
    10: 2.2281388520,
    11: 2.2009851601,
    12: 2.1788128297,
    13: 2.1603686565,
    14: 2.1447866879,
    15: 2.1314495456,
    16: 2.1199052992,
    17: 2.1098155778,
    18: 2.1009220402,
    19: 2.0930240544,
    20: 2.0859634473,
    21: 2.0796138447,
    22: 2.0738730679,
    23: 2.0686576104,
    24: 2.0638985616,
    25: 2.0595385528,
    26: 2.0555294386,
    27: 2.0518305165,
    28: 2.0484071418,
    29: 2.0452296421,
    30: 2.0422724563,
}


# ---------------------------------------------------------------------------
# Statistics helpers & hypothesis testing
# ---------------------------------------------------------------------------


def _t_critical_975(df: int) -> float:
    """Two-sided 95% Student's t critical value for degrees of freedom df >= 1."""
    if df < 1:
        raise ValueError("df must be >= 1")
    if df in _T_CRIT_975_TABLE:
        return _T_CRIT_975_TABLE[df]
    z = 1.959963984540054
    z3 = z * z * z
    z5 = z3 * z * z
    z7 = z5 * z * z
    return (
        z
        + (z3 + z) / (4.0 * df)
        + (5.0 * z5 + 16.0 * z3 + 3.0 * z) / (96.0 * df * df)
        + (3.0 * z7 + 19.0 * z5 + 17.0 * z3 - 15.0 * z) / (384.0 * df * df * df)
    )


def percentile(values: list[float], pct: int) -> float:
    """Nearest-rank percentile for a non-empty sequence."""
    if not values:
        raise ValueError("percentile requires at least one value")
    s = sorted(values)
    k = max(1, -(-len(s) * pct // 100))
    return s[min(k, len(s)) - 1]


def summarize_ms(values_ms: list[float]) -> dict[str, Any]:
    """Compute full distribution summary from millisecond samples, keeping raw samples."""
    if not values_ms:
        return {
            "n": 0,
            "min_ms": None,
            "median_ms": None,
            "p50_ms": None,
            "p95_ms": None,
            "p99_ms": None,
            "max_ms": None,
            "mean_ms": None,
            "stdev_ms": None,
            "ci95_low_ms": None,
            "ci95_high_ms": None,
            "samples_ms": [],
        }
    clean = [float(v) for v in values_ms]
    n = len(clean)
    med = statistics.median(clean)
    mean = statistics.fmean(clean)
    stdev = statistics.stdev(clean) if n > 1 else 0.0
    if n >= 2:
        margin = _t_critical_975(n - 1) * (stdev / math.sqrt(n))
        ci_low = round(mean - margin, 3)
        ci_high = round(mean + margin, 3)
    else:
        ci_low = round(mean, 3)
        ci_high = round(mean, 3)
    return {
        "n": n,
        "min_ms": round(min(clean), 3),
        "median_ms": round(med, 3),
        "p50_ms": round(med, 3),
        "p95_ms": round(percentile(clean, 95), 3),
        "p99_ms": round(percentile(clean, 99), 3),
        "max_ms": round(max(clean), 3),
        "mean_ms": round(mean, 3),
        "stdev_ms": round(stdev, 3),
        "ci95_low_ms": ci_low,
        "ci95_high_ms": ci_high,
        "samples_ms": [round(v, 3) for v in clean],
    }


def summarize_latencies(values_sec: list[float]) -> dict[str, Any]:
    """Compute latency distribution summary in milliseconds from seconds."""
    return summarize_ms([v * 1000.0 for v in values_sec])


summarize = summarize_latencies


def _betacf(a: float, b: float, x: float) -> float:
    """Continued fraction for regularized incomplete beta function (Numerical Recipes)."""
    max_iter = 200
    eps = 3.0e-12
    fpmin = 1.0e-300
    qab = a + b
    qap = a + 1.0
    qam = a - 1.0
    c = 1.0
    d = 1.0 - qab * x / qap
    if abs(d) < fpmin:
        d = fpmin
    d = 1.0 / d
    h = d
    for m in range(1, max_iter + 1):
        m2 = 2 * m
        aa = m * (b - m) * x / ((qam + m2) * (a + m2))
        d = 1.0 + aa * d
        if abs(d) < fpmin:
            d = fpmin
        c = 1.0 + aa / c
        if abs(c) < fpmin:
            c = fpmin
        d = 1.0 / d
        h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
        d = 1.0 + aa * d
        if abs(d) < fpmin:
            d = fpmin
        c = 1.0 + aa / c
        if abs(c) < fpmin:
            c = fpmin
        d = 1.0 / d
        delta = d * c
        h *= delta
        if abs(delta - 1.0) < eps:
            break
    return h


def _regularized_incomplete_beta(a: float, b: float, x: float) -> float:
    if x <= 0.0:
        return 0.0
    if x >= 1.0:
        return 1.0
    bt = math.exp(
        math.lgamma(a + b)
        - math.lgamma(a)
        - math.lgamma(b)
        + a * math.log(x)
        + b * math.log(1.0 - x)
    )
    if x < (a + 1.0) / (a + b + 2.0):
        return bt * _betacf(a, b, x) / a
    return 1.0 - bt * _betacf(b, a, 1.0 - x) / b


def mann_whitney_u(baseline: list[float], candidate: list[float]) -> dict[str, Any]:
    """Two-sided Mann-Whitney U test with tie correction and rank-biserial effect size."""
    n1 = len(baseline)
    n2 = len(candidate)
    if n1 == 0 or n2 == 0:
        raise ValueError("mann_whitney_u requires non-empty samples")
    combined: list[tuple[float, int]] = [(float(x), 0) for x in baseline] + [
        (float(x), 1) for x in candidate
    ]
    combined.sort(key=lambda item: item[0])

    n_total = n1 + n2
    ranks_sum_0 = 0.0
    tie_correction = 0.0
    idx = 0
    while idx < n_total:
        end = idx + 1
        val = combined[idx][0]
        while end < n_total and combined[end][0] == val:
            end += 1
        count = end - idx
        avg_rank = 0.5 * ((idx + 1) + end)
        for j in range(idx, end):
            if combined[j][1] == 0:
                ranks_sum_0 += avg_rank
        if count > 1:
            tie_correction += count**3 - count
        idx = end

    u1 = ranks_sum_0 - (n1 * (n1 + 1)) / 2.0
    u2 = (n1 * n2) - u1
    u_stat = min(u1, u2)
    mean_u = (n1 * n2) / 2.0
    denom = float(n_total * (n_total - 1)) if n_total > 1 else 1.0
    var_u = ((n1 * n2) / 12.0) * ((n_total + 1.0) - tie_correction / denom)
    if var_u <= 0.0:
        z_stat = 0.0
        p_val = 1.0
    else:
        diff = abs(u_stat - mean_u)
        z_stat = max(0.0, diff - 0.5) / math.sqrt(var_u)
        p_val = min(1.0, max(0.0, math.erfc(z_stat / math.sqrt(2.0))))
    # Positive effect size means candidate tends to have larger values than baseline.
    rank_biserial = (2.0 * u2) / (n1 * n2) - 1.0
    return {
        "u_stat": round(u_stat, 4),
        "z_stat": round(z_stat, 4),
        "p_value": round(p_val, 6),
        "effect_size_r": round(rank_biserial, 4),
    }


def welch_t_test(baseline: list[float], candidate: list[float]) -> dict[str, Any]:
    """Two-sided Welch's t-test for unequal variances + Hedges' g effect size."""
    n1 = len(baseline)
    n2 = len(candidate)
    if n1 < 2 or n2 < 2:
        raise ValueError("welch_t_test requires at least 2 samples per group")
    m1 = statistics.fmean(baseline)
    m2 = statistics.fmean(candidate)
    v1 = statistics.variance(baseline)
    v2 = statistics.variance(candidate)
    se2 = (v1 / n1) + (v2 / n2)

    pooled_sd = math.sqrt((((n1 - 1) * v1) + ((n2 - 1) * v2)) / (n1 + n2 - 2))
    correction = 1.0 - (3.0 / (4.0 * (n1 + n2) - 9.0)) if (n1 + n2) > 2 else 1.0
    if pooled_sd > 0:
        hedges_g = ((m2 - m1) / pooled_sd) * correction
    else:
        hedges_g = 0.0

    if se2 <= 0.0:
        if m1 == m2:
            return {"t_stat": 0.0, "df": float(n1 + n2 - 2), "p_value": 1.0, "hedges_g": 0.0}
        return {
            "t_stat": 1e9 if m2 > m1 else -1e9,
            "df": float(n1 + n2 - 2),
            "p_value": 0.0,
            "hedges_g": round(hedges_g, 4),
        }

    t_stat = (m2 - m1) / math.sqrt(se2)
    df_num = se2 * se2
    df_den = ((v1 / n1) ** 2) / (n1 - 1) + ((v2 / n2) ** 2) / (n2 - 1)
    df = df_num / df_den if df_den > 0.0 else float(n1 + n2 - 2)
    x = df / (df + t_stat * t_stat)
    p_val = min(1.0, max(0.0, _regularized_incomplete_beta(0.5 * df, 0.5, x)))
    return {
        "t_stat": round(t_stat, 4),
        "df": round(df, 3),
        "p_value": round(p_val, 6),
        "hedges_g": round(hedges_g, 4),
    }


def bootstrap_ci_diff(
    baseline: list[float],
    candidate: list[float],
    *,
    n_resamples: int = 2000,
    seed: int = 20260401,
    statistic: str = "median",
) -> tuple[float, float]:
    """Deterministic percentile bootstrap 95% CI for (candidate - baseline)."""
    if not baseline or not candidate:
        raise ValueError("bootstrap_ci_diff requires non-empty samples")
    stat_fn = statistics.median if statistic == "median" else statistics.fmean
    rng = random.Random(seed)
    n1 = len(baseline)
    n2 = len(candidate)
    diffs: list[float] = []
    for _ in range(max(100, n_resamples)):
        s1 = rng.choices(baseline, k=n1)
        s2 = rng.choices(candidate, k=n2)
        diffs.append(stat_fn(s2) - stat_fn(s1))
    diffs.sort()
    low_idx = max(0, int(0.025 * len(diffs)))
    high_idx = min(len(diffs) - 1, int(0.975 * len(diffs)))
    return round(diffs[low_idx], 3), round(diffs[high_idx], 3)


def classify_threshold(
    value: float | None,
    *,
    max_val: float | None = None,
    min_val: float | None = None,
    status: str = "ok",
    samples: list[float] | None = None,
    reason: str | None = None,
) -> dict[str, Any]:
    """Classify a single metric against a threshold using the 10-value enum."""
    status_norm = status.lower()
    if status_norm == "not_run":
        return {"classification": Classification.NOT_RUN.value, "reason": reason or "not run"}
    if status_norm == "skipped":
        return {"classification": Classification.SKIPPED.value, "reason": reason or "skipped"}
    if status_norm == "unsupported":
        return {"classification": Classification.UNSUPPORTED.value, "reason": reason or "unsupported"}
    if status_norm == "blocked":
        return {"classification": Classification.BLOCKED.value, "reason": reason or "blocked"}
    if status_norm in ("invalid", "invalid_measurement"):
        return {
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": reason or "invalid measurement",
        }
    if status_norm in ("failed", "fail"):
        return {"classification": Classification.FAIL.value, "reason": reason or "execution failed"}

    if value is None or not math.isfinite(value):
        return {
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": reason or "missing or non-finite metric value",
        }
    if samples is not None:
        if len(samples) == 0 or any((not math.isfinite(x)) or x < 0.0 for x in samples):
            return {
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": reason or "empty, non-finite, or negative sample values",
            }
    if max_val is not None and value > max_val:
        return {
            "classification": Classification.FAIL.value,
            "reason": f"value {value} exceeds max threshold {max_val}",
        }
    if min_val is not None and value < min_val:
        return {
            "classification": Classification.FAIL.value,
            "reason": f"value {value} below min threshold {min_val}",
        }
    return {"classification": Classification.PASS.value, "reason": reason or "within thresholds"}


def _status_to_classification(status: str) -> Classification | None:
    s = status.strip().lower()
    mapping = {
        "not_run": Classification.NOT_RUN,
        "skipped": Classification.SKIPPED,
        "unsupported": Classification.UNSUPPORTED,
        "blocked": Classification.BLOCKED,
        "invalid": Classification.INVALID_MEASUREMENT,
        "invalid_measurement": Classification.INVALID_MEASUREMENT,
        "failed": Classification.FAIL,
        "fail": Classification.FAIL,
    }
    return mapping.get(s)


def compare_distributions(
    baseline_samples: list[float],
    candidate_samples: list[float],
    *,
    higher_is_better: bool = False,
    alpha: float = 0.05,
    min_effect_pct: float = 5.0,
    baseline_env: dict[str, Any] | None = None,
    candidate_env: dict[str, Any] | None = None,
    allow_throttled: bool = False,
    baseline_status: str = "ok",
    candidate_status: str = "ok",
    bootstrap_seed: int = 20260401,
) -> dict[str, Any]:
    """Compare candidate vs baseline samples using Mann-Whitney U, Welch t, and bootstrap CI."""
    cand_non_ok = _status_to_classification(candidate_status)
    base_non_ok = _status_to_classification(baseline_status)
    if cand_non_ok is not None:
        return {
            "classification": cand_non_ok.value,
            "reason": f"candidate status is {candidate_status}",
        }
    if base_non_ok is not None:
        return {
            "classification": Classification.BLOCKED.value
            if base_non_ok == Classification.BLOCKED
            else Classification.INVALID_MEASUREMENT.value,
            "reason": f"baseline status is {baseline_status}",
        }

    # Strict OS separation guard
    if baseline_env and candidate_env:
        b_os = (baseline_env.get("os") or "").lower()
        c_os = (candidate_env.get("os") or "").lower()
        if b_os and c_os and b_os != c_os:
            return {
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": f"cross-OS comparison forbidden ({b_os} vs {c_os})",
            }
        b_throt = bool((baseline_env.get("cgroup") or {}).get("cgroup_throttled", False))
        c_throt = bool((candidate_env.get("cgroup") or {}).get("cgroup_throttled", False))
        if (b_throt != c_throt or c_throt) and not allow_throttled:
            return {
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": (
                    f"cgroup throttling guard triggered (baseline_throttled={b_throt}, "
                    f"candidate_throttled={c_throt})"
                ),
            }

    if not baseline_samples or not candidate_samples:
        return {
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": "empty sample distribution",
        }
    if any((not math.isfinite(x)) or x < 0.0 for x in baseline_samples) or any(
        (not math.isfinite(x)) or x < 0.0 for x in candidate_samples
    ):
        return {
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": "non-finite or negative measurement sample",
        }
    if len(baseline_samples) < 2 or len(candidate_samples) < 2:
        return {
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": "insufficient sample count (n < 2) for statistical comparison",
        }

    base_med = statistics.median(baseline_samples)
    cand_med = statistics.median(candidate_samples)
    pct_change = (
        ((cand_med - base_med) / base_med) * 100.0 if base_med > 0.0 else 0.0
    )

    mwu = mann_whitney_u(baseline_samples, candidate_samples)
    welch = welch_t_test(baseline_samples, candidate_samples)
    ci_low, ci_high = bootstrap_ci_diff(
        baseline_samples,
        candidate_samples,
        seed=bootstrap_seed,
        statistic="median",
    )
    ci_excludes_zero = (ci_low > 0.0 and ci_high > 0.0) or (ci_low < 0.0 and ci_high < 0.0)
    stat_sig = (mwu["p_value"] < alpha) and ci_excludes_zero
    practical_sig = abs(pct_change) >= min_effect_pct

    if stat_sig and practical_sig:
        improved = (cand_med > base_med) if higher_is_better else (cand_med < base_med)
        cls = Classification.IMPROVEMENT if improved else Classification.REGRESSION
        reason = (
            f"{'improvement' if improved else 'regression'} of {pct_change:+.2f}% "
            f"(p={mwu['p_value']:.4f}, 95% CI [{ci_low}, {ci_high}])"
        )
    else:
        cls = Classification.STATISTICALLY_EQUIVALENT
        reason = (
            f"equivalent ({pct_change:+.2f}%, p={mwu['p_value']:.4f}, "
            f"95% CI [{ci_low}, {ci_high}])"
        )

    return {
        "classification": cls.value,
        "reason": reason,
        "baseline_median": round(base_med, 3),
        "candidate_median": round(cand_med, 3),
        "pct_change": round(pct_change, 3),
        "ci95_diff_low": ci_low,
        "ci95_diff_high": ci_high,
        "mann_whitney_u": mwu,
        "welch_t": welch,
        "alpha": alpha,
        "min_effect_pct": min_effect_pct,
    }


# ---------------------------------------------------------------------------
# Linux posix_fadvise(POSIX_FADV_DONTNEED) cache eviction
# ---------------------------------------------------------------------------


def cache_eviction_semantics(platform_name: str | None = None) -> dict[str, str]:
    """Document cache eviction semantics cleanly per operating system."""
    plat = (platform_name or sys.platform).lower()
    if plat.startswith("linux"):
        return {
            "os": "linux",
            "method": "posix_fadvise(POSIX_FADV_DONTNEED)",
            "notes": (
                "Evicts clean page-cache pages for executable and ldd-resolved shared libraries "
                "before cold runs; shared pages actively mapped by other processes may remain resident."
            ),
        }
    if plat == "darwin":
        return {
            "os": "macos",
            "method": "unprivileged_first_run_no_purge",
            "notes": (
                "Unprivileged macOS cannot invoke purge(8); cold run reflects first launch "
                "without root VM cache flush."
            ),
        }
    if plat.startswith("win"):
        return {
            "os": "windows",
            "method": "unprivileged_first_run_no_standby_purge",
            "notes": (
                "Unprivileged Windows cannot flush the OS standby list; cold run reflects "
                "first launch without elevated cache purge."
            ),
        }
    return {"os": plat, "method": "none", "notes": f"no cache eviction defined for {plat}"}


def _load_libc() -> Any | None:
    if not sys.platform.startswith("linux"):
        return None
    name = ctypes.util.find_library("c") or "libc.so.6"
    try:
        libc = ctypes.CDLL(name, use_errno=True)
        if hasattr(libc, "posix_fadvise"):
            libc.posix_fadvise.argtypes = [
                ctypes.c_int,
                ctypes.c_int64,
                ctypes.c_int64,
                ctypes.c_int,
            ]
            libc.posix_fadvise.restype = ctypes.c_int
            return libc
    except OSError:
        return None
    return None


def resolve_binary_and_libs(binary: Path) -> list[Path]:
    """Return resolved executable plus dynamically linked shared library paths (Linux)."""
    paths: list[Path] = []
    seen: set[Path] = set()
    resolved_bin = binary.resolve()
    if resolved_bin.is_file():
        paths.append(resolved_bin)
        seen.add(resolved_bin)
    if sys.platform.startswith("linux") and shutil.which("ldd"):
        try:
            res = subprocess.run(
                ["ldd", str(resolved_bin)],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            for line in res.stdout.splitlines():
                if "=>" in line:
                    rhs = line.split("=>", 1)[1].strip()
                    candidate = rhs.split("(", 1)[0].strip()
                else:
                    candidate = line.strip().split("(", 1)[0].strip()
                if candidate.startswith("/"):
                    lib_path = Path(candidate).resolve()
                    if lib_path.is_file() and lib_path not in seen:
                        seen.add(lib_path)
                        paths.append(lib_path)
        except (OSError, subprocess.TimeoutExpired):
            pass
    return paths


def drop_file_page_cache(paths: list[Path]) -> dict[str, Any]:
    """Call posix_fadvise(..., POSIX_FADV_DONTNEED) on files (Linux only)."""
    if not sys.platform.startswith("linux"):
        return {
            "supported": False,
            "method": "none",
            "files_evicted": 0,
            "reason": f"posix_fadvise not applicable on {sys.platform}",
        }
    libc = _load_libc()
    if libc is None:
        return {
            "supported": False,
            "method": "posix_fadvise",
            "files_evicted": 0,
            "reason": "libc posix_fadvise symbol unavailable",
        }
    evicted = 0
    errors: list[str] = []
    for path in paths:
        try:
            fd = os.open(str(path), os.O_RDONLY)
        except OSError as exc:
            errors.append(f"{path}: {exc}")
            continue
        try:
            rc = libc.posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED)
            if rc == 0:
                evicted += 1
            else:
                errors.append(f"{path}: errno={rc}")
        finally:
            os.close(fd)
    return {
        "supported": True,
        "method": "posix_fadvise(POSIX_FADV_DONTNEED)",
        "files_targeted": len(paths),
        "files_evicted": evicted,
        "errors": errors[:5],
    }


# ---------------------------------------------------------------------------
# Cgroup / Throttling Metadata Collector
# ---------------------------------------------------------------------------


def _read_text_if_exists(path: Path) -> str | None:
    try:
        if path.is_file():
            return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return None
    return None


def _ancestor_dirs(leaf: Path, root: Path) -> list[Path]:
    """Return directories from leaf up to root (inclusive)."""
    dirs: list[Path] = []
    cur = leaf
    root_res = root.resolve()
    while True:
        dirs.append(cur)
        if cur.resolve() == root_res:
            break
        parent = cur.parent
        if parent == cur:
            break
        cur = parent
    return dirs


def collect_cgroup_info(
    *,
    proc_self_cgroup: Path = Path("/proc/self/cgroup"),
    sys_fs_cgroup: Path = Path("/sys/fs/cgroup"),
    ram_total_bytes: int | None = None,
    platform_name: str | None = None,
) -> dict[str, Any]:
    """Inspect Linux cgroup v2/v1 CPU and memory limits to flag throttled runs."""
    plat = (platform_name or sys.platform).lower()
    if not plat.startswith("linux"):
        return {
            "cgroup_version": None,
            "cgroup_path": None,
            "cgroup_throttled": False,
            "cpu_max": None,
            "cpu_quota": None,
            "cpu_quota_us": None,
            "cpu_period_us": None,
            "memory_max": None,
            "memory_max_bytes": None,
            "memory_high": None,
            "memory_high_bytes": None,
            "pids_max": None,
            "throttle_reasons": [],
        }

    cgroup_text = _read_text_if_exists(proc_self_cgroup)
    if not cgroup_text:
        return {
            "cgroup_version": None,
            "cgroup_path": None,
            "cgroup_throttled": False,
            "cpu_max": None,
            "cpu_quota": None,
            "cpu_quota_us": None,
            "cpu_period_us": None,
            "memory_max": None,
            "memory_max_bytes": None,
            "memory_high": None,
            "memory_high_bytes": None,
            "pids_max": None,
            "throttle_reasons": [],
        }

    v2_rel: str | None = None
    v1_controllers: dict[str, str] = {}
    for line in cgroup_text.splitlines():
        parts = line.split(":", 2)
        if len(parts) != 3:
            continue
        hid, ctrls, rel = parts
        if hid == "0" and ctrls == "":
            v2_rel = rel
        else:
            for ctrl in ctrls.split(","):
                if ctrl:
                    v1_controllers[ctrl] = rel

    cpu_max_raw: str | None = None
    cpu_quota_us: int | None = None
    cpu_period_us: int | None = None
    cpu_quota_pct: float | None = None
    mem_max_raw: str | None = None
    mem_max_bytes: int | None = None
    mem_high_raw: str | None = None
    mem_high_bytes: int | None = None
    pids_max_raw: str | None = None
    throttle_reasons: list[str] = []
    cg_version: int | None = None
    cg_path: str | None = None

    if v2_rel is not None and sys_fs_cgroup.exists():
        cg_version = 2
        cg_path = v2_rel
        leaf = sys_fs_cgroup / v2_rel.lstrip("/")
        if not leaf.exists():
            leaf = sys_fs_cgroup
        search_dirs = _ancestor_dirs(leaf, sys_fs_cgroup)

        # Find tightest active cpu.max across cgroup hierarchy
        best_ratio: float | None = None
        for d in search_dirs:
            txt = _read_text_if_exists(d / "cpu.max")
            if not txt:
                continue
            if cpu_max_raw is None:
                cpu_max_raw = txt
            tokens = txt.split()
            if len(tokens) >= 2 and tokens[0] != "max":
                try:
                    q_us = int(tokens[0])
                    p_us = int(tokens[1])
                    if p_us > 0:
                        ratio = q_us / p_us
                        if best_ratio is None or ratio < best_ratio:
                            best_ratio = ratio
                            cpu_quota_us = q_us
                            cpu_period_us = p_us
                            cpu_max_raw = txt
                except ValueError:
                    pass
        if best_ratio is not None:
            cpu_quota_pct = round(best_ratio * 100.0, 2)
            throttle_reasons.append(f"cgroup v2 cpu.max={cpu_max_raw} ({cpu_quota_pct}%)")

        # Find tightest active memory.max and memory.high
        for d in search_dirs:
            mmax = _read_text_if_exists(d / "memory.max")
            if mmax is not None and mem_max_raw is None:
                mem_max_raw = mmax
            if mmax and mmax != "max" and mmax.isdigit():
                val = int(mmax)
                if mem_max_bytes is None or val < mem_max_bytes:
                    mem_max_bytes = val
                    mem_max_raw = mmax
            mhigh = _read_text_if_exists(d / "memory.high")
            if mhigh is not None and mem_high_raw is None:
                mem_high_raw = mhigh
            if mhigh and mhigh != "max" and mhigh.isdigit():
                val = int(mhigh)
                if mem_high_bytes is None or val < mem_high_bytes:
                    mem_high_bytes = val
                    mem_high_raw = mhigh
            pmax = _read_text_if_exists(d / "pids.max")
            if pmax is not None and pids_max_raw is None:
                pids_max_raw = pmax

    elif v1_controllers and sys_fs_cgroup.exists():
        cg_version = 1
        cpu_rel = v1_controllers.get("cpu") or v1_controllers.get("cpu,cpuacct")
        mem_rel = v1_controllers.get("memory")
        cg_path = cpu_rel or mem_rel
        if cpu_rel is not None:
            cpu_dir = sys_fs_cgroup / "cpu" / cpu_rel.lstrip("/")
            if not cpu_dir.exists():
                cpu_dir = sys_fs_cgroup / "cpu,cpuacct" / cpu_rel.lstrip("/")
            q_txt = _read_text_if_exists(cpu_dir / "cpu.cfs_quota_us")
            p_txt = _read_text_if_exists(cpu_dir / "cpu.cfs_period_us")
            if q_txt is not None and p_txt is not None:
                cpu_max_raw = f"{q_txt} {p_txt}"
                try:
                    q_us = int(q_txt)
                    p_us = int(p_txt)
                    if q_us > 0 and p_us > 0:
                        cpu_quota_us = q_us
                        cpu_period_us = p_us
                        cpu_quota_pct = round((q_us / p_us) * 100.0, 2)
                        throttle_reasons.append(f"cgroup v1 cpu quota={cpu_quota_pct}%")
                except ValueError:
                    pass
        if mem_rel is not None:
            mem_dir = sys_fs_cgroup / "memory" / mem_rel.lstrip("/")
            lim_txt = _read_text_if_exists(mem_dir / "memory.limit_in_bytes")
            if lim_txt and lim_txt.isdigit():
                mem_max_raw = lim_txt
                val = int(lim_txt)
                if val < (1 << 60):
                    mem_max_bytes = val

    mem_cap_threshold = ram_total_bytes if ram_total_bytes is not None else (1 << 60)
    if mem_max_bytes is not None and mem_max_bytes < mem_cap_threshold:
        throttle_reasons.append(
            f"memory.max={mem_max_bytes} bytes ({round(mem_max_bytes / (1024**3), 2)} GiB)"
        )
    if mem_high_bytes is not None and mem_high_bytes < mem_cap_threshold:
        throttle_reasons.append(
            f"memory.high={mem_high_bytes} bytes ({round(mem_high_bytes / (1024**3), 2)} GiB)"
        )

    throttled = len(throttle_reasons) > 0
    return {
        "cgroup_version": cg_version,
        "cgroup_path": cg_path,
        "cgroup_throttled": throttled,
        "cpu_max": cpu_max_raw,
        "cpu_quota": f"{cpu_quota_pct}%" if cpu_quota_pct is not None else None,
        "cpu_quota_us": cpu_quota_us,
        "cpu_period_us": cpu_period_us,
        "memory_max": mem_max_raw,
        "memory_max_bytes": mem_max_bytes,
        "memory_high": mem_high_raw,
        "memory_high_bytes": mem_high_bytes,
        "pids_max": pids_max_raw,
        "throttle_reasons": throttle_reasons,
    }


# ---------------------------------------------------------------------------
# Process-tree, memory, and CPU/wakeup parsers
# ---------------------------------------------------------------------------


def parse_proc_stat(stat_text: str) -> tuple[int, int, str] | None:
    """Parse /proc/<pid>/stat into (pid, ppid, comm), handling spaces/parens in comm."""
    parsed = parse_proc_stat_full(stat_text)
    if parsed is None:
        return None
    return parsed["pid"], parsed["ppid"], parsed["comm"]


def parse_proc_stat_full(stat_text: str) -> dict[str, Any] | None:
    """Parse /proc/<pid>/stat including utime and stime clock ticks."""
    text = stat_text.strip()
    if not text:
        return None
    lparen = text.find("(")
    rparen = text.rfind(")")
    if lparen == -1 or rparen == -1 or rparen <= lparen:
        return None
    try:
        pid = int(text[:lparen].strip())
    except ValueError:
        return None
    comm = text[lparen + 1 : rparen]
    rest = text[rparen + 1 :].strip().split()
    if len(rest) < 2:
        return None
    try:
        ppid = int(rest[1])
    except ValueError:
        return None
    utime = 0
    stime = 0
    if len(rest) >= 13:
        try:
            utime = int(rest[11])
            stime = int(rest[12])
        except ValueError:
            utime = 0
            stime = 0
    return {"pid": pid, "ppid": ppid, "comm": comm, "utime": utime, "stime": stime}


def parse_smaps_rollup(text: str) -> dict[str, int]:
    """Parse /proc/<pid>/smaps_rollup KiB fields."""
    metrics: dict[str, int] = {}
    key_map = {
        "Rss": "rss_kb",
        "Pss": "pss_kb",
        "Pss_Anon": "pss_anon_kb",
        "Pss_File": "pss_file_kb",
        "Pss_Shmem": "pss_shmem_kb",
        "Private_Clean": "private_clean_kb",
        "Private_Dirty": "private_dirty_kb",
        "Shared_Clean": "shared_clean_kb",
        "Shared_Dirty": "shared_dirty_kb",
    }
    for line in text.splitlines():
        if ":" not in line:
            continue
        raw_key, raw_val = line.split(":", 1)
        mapped = key_map.get(raw_key.strip())
        if not mapped:
            continue
        parts = raw_val.strip().split()
        if not parts:
            continue
        try:
            val = int(parts[0])
        except ValueError:
            continue
        metrics[mapped] = val
    return metrics


def parse_proc_status_rss(text: str) -> int | None:
    """Parse VmRSS (KiB) from /proc/<pid>/status."""
    for line in text.splitlines():
        if line.startswith("VmRSS:"):
            parts = line.split(":", 1)[1].strip().split()
            if parts:
                try:
                    return int(parts[0])
                except ValueError:
                    return None
    return None


def parse_proc_status_ctxt_switches(text: str) -> tuple[int, int]:
    """Parse voluntary_ctxt_switches and nonvoluntary_ctxt_switches from status."""
    vol = 0
    nonvol = 0
    for line in text.splitlines():
        if line.startswith("voluntary_ctxt_switches:"):
            val = line.split(":", 1)[1].strip()
            if val.isdigit():
                vol = int(val)
        elif line.startswith("nonvoluntary_ctxt_switches:"):
            val = line.split(":", 1)[1].strip()
            if val.isdigit():
                nonvol = int(val)
    return vol, nonvol


def _descendant_pids(root_pid: int, edges: dict[int, list[int]]) -> list[int]:
    """BFS traversal returning root_pid and all descendants in stable order."""
    seen: set[int] = set()
    order: list[int] = []
    queue: deque[int] = deque([root_pid])
    while queue:
        pid = queue.popleft()
        if pid in seen:
            continue
        seen.add(pid)
        order.append(pid)
        for child in sorted(edges.get(pid, [])):
            if child not in seen:
                queue.append(child)
    return order


def collect_linux_process_tree(
    root_pid: int, proc_root: Path = Path("/proc")
) -> dict[str, Any]:
    """Walk /proc/<pid> descendants and sum PSS/RSS via smaps_rollup (VmRSS fallback)."""
    proc_info: dict[int, tuple[int, str]] = {}
    children: dict[int, list[int]] = {}

    if not proc_root.exists():
        return {
            "status": "unavailable",
            "method": "linux_proc",
            "reason": f"{proc_root} does not exist",
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    try:
        entries = list(proc_root.iterdir())
    except OSError as exc:
        return {
            "status": "unavailable",
            "method": "linux_proc",
            "reason": str(exc),
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            stat_text = (entry / "stat").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        parsed = parse_proc_stat(stat_text)
        if parsed is None:
            continue
        pid, ppid, comm = parsed
        proc_info[pid] = (ppid, comm)
        children.setdefault(ppid, []).append(pid)

    if root_pid not in proc_info:
        return {
            "status": "exited",
            "method": "linux_proc_smaps_rollup",
            "reason": f"root pid {root_pid} not present in {proc_root}",
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    tree_pids = _descendant_pids(root_pid, children)
    processes: list[dict[str, Any]] = []
    pss_values: list[int] = []
    rss_values: list[int] = []
    fallback_count = 0

    for pid in tree_pids:
        ppid, comm = proc_info[pid]
        pdir = proc_root / str(pid)
        pss_kb: int | None = None
        rss_kb: int | None = None
        source = "unavailable"
        extra: dict[str, int] = {}

        try:
            rollup_text = (pdir / "smaps_rollup").read_text(
                encoding="utf-8", errors="replace"
            )
            rollup = parse_smaps_rollup(rollup_text)
            if "pss_kb" in rollup:
                pss_kb = rollup["pss_kb"]
                rss_kb = rollup.get("rss_kb")
                source = "smaps_rollup"
                for k in ("pss_anon_kb", "pss_file_kb", "pss_shmem_kb"):
                    if k in rollup:
                        extra[k] = rollup[k]
        except OSError:
            pass

        if source != "smaps_rollup":
            try:
                status_text = (pdir / "status").read_text(
                    encoding="utf-8", errors="replace"
                )
                vmrss = parse_proc_status_rss(status_text)
                if vmrss is not None:
                    rss_kb = vmrss
                    source = "status_vmrss"
                    fallback_count += 1
            except OSError:
                pass

        if source == "unavailable":
            continue

        if pss_kb is not None:
            pss_values.append(pss_kb)
        if rss_kb is not None:
            rss_values.append(rss_kb)

        proc_entry: dict[str, Any] = {
            "pid": pid,
            "ppid": ppid,
            "comm": comm,
            "pss_kb": pss_kb,
            "rss_kb": rss_kb,
            "source": source,
        }
        proc_entry.update(extra)
        processes.append(proc_entry)

    if not processes:
        return {
            "status": "restricted",
            "method": "linux_proc_smaps_rollup",
            "reason": "no readable smaps_rollup or status files in process tree",
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    total_pss_kb = sum(pss_values) if pss_values else None
    total_rss_kb = sum(rss_values) if rss_values else None
    pss_complete = len(pss_values) == len(processes) and fallback_count == 0
    if pss_complete:
        method = "linux_proc_smaps_rollup"
    elif pss_values:
        method = "linux_proc_smaps_rollup_with_status_fallback"
    else:
        method = "linux_proc_status_vmrss"

    return {
        "status": "ok",
        "method": method,
        "process_count": len(processes),
        "processes": processes,
        "total_pss_kb": total_pss_kb,
        "total_pss_mib": round(total_pss_kb / 1024.0, 3) if total_pss_kb is not None else None,
        "total_rss_kb": total_rss_kb,
        "total_rss_mib": round(total_rss_kb / 1024.0, 3) if total_rss_kb is not None else None,
        "pss_complete": pss_complete,
        "fallback_processes": fallback_count,
    }


def parse_macos_ps(text: str) -> list[dict[str, Any]]:
    """Parse `ps -axo pid=,ppid=,rss=,comm=` output (rss is KiB on macOS)."""
    rows: list[dict[str, Any]] = []
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        parts = stripped.split(None, 3)
        if len(parts) < 4:
            continue
        try:
            pid = int(parts[0])
            ppid = int(parts[1])
            rss_kb = int(parts[2])
        except ValueError:
            continue
        rows.append({"pid": pid, "ppid": ppid, "rss_kb": rss_kb, "comm": parts[3]})
    return rows


def collect_macos_process_tree(
    root_pid: int,
    *,
    ps_output: str | None = None,
) -> dict[str, Any]:
    """Walk macOS process tree using unprivileged `ps -axo pid=,ppid=,rss=,comm=`."""
    if ps_output is None:
        try:
            ps_res = subprocess.run(
                ["ps", "-axo", "pid=,ppid=,rss=,comm="],
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            ps_output = ps_res.stdout
        except (OSError, subprocess.TimeoutExpired) as exc:
            return {
                "status": "unavailable",
                "method": "macos_ps_rss",
                "reason": str(exc),
                "process_count": 0,
                "processes": [],
                "total_pss_kb": None,
                "total_pss_mib": None,
                "total_rss_kb": None,
                "total_rss_mib": None,
                "pss_complete": False,
                "fallback_processes": 0,
            }

    rows = parse_macos_ps(ps_output)
    by_pid = {r["pid"]: r for r in rows}
    if root_pid not in by_pid:
        return {
            "status": "exited",
            "method": "macos_ps_rss",
            "reason": f"root pid {root_pid} exited",
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    children: dict[int, list[int]] = {}
    for r in rows:
        children.setdefault(r["ppid"], []).append(r["pid"])
    tree_pids = _descendant_pids(root_pid, children)

    processes: list[dict[str, Any]] = []
    rss_values: list[int] = []
    for pid in tree_pids:
        row = by_pid[pid]
        rss_values.append(row["rss_kb"])
        processes.append(
            {
                "pid": pid,
                "ppid": row["ppid"],
                "comm": Path(row["comm"]).name,
                "pss_kb": None,
                "rss_kb": row["rss_kb"],
                "source": "ps_rss",
            }
        )

    total_rss = sum(rss_values) if rss_values else None
    return {
        "status": "ok",
        "method": "macos_ps_rss",
        "process_count": len(processes),
        "processes": processes,
        "total_pss_kb": None,
        "total_pss_mib": None,
        "total_rss_kb": total_rss,
        "total_rss_mib": round(total_rss / 1024.0, 3) if total_rss is not None else None,
        "pss_complete": False,
        "fallback_processes": len(processes),
    }


def _win32_snapshot_and_memory() -> list[dict[str, Any]]:
    """Collect Windows processes + WorkingSet/PrivateUsage via stdlib ctypes (no psutil)."""
    kernel32 = ctypes.windll.kernel32  # type: ignore[attr-defined]
    psapi = ctypes.windll.psapi  # type: ignore[attr-defined]

    TH32CS_SNAPPROCESS = 0x00000002
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
    PROCESS_VM_READ = 0x0010
    INVALID_HANDLE_VALUE = ctypes.c_void_p(-1).value

    class PROCESSENTRY32W(ctypes.Structure):
        _fields_ = [
            ("dwSize", ctypes.c_uint32),
            ("cntUsage", ctypes.c_uint32),
            ("th32ProcessID", ctypes.c_uint32),
            ("th32DefaultHeapID", ctypes.c_size_t),
            ("th32ModuleID", ctypes.c_uint32),
            ("cntThreads", ctypes.c_uint32),
            ("th32ParentProcessID", ctypes.c_uint32),
            ("pcPriClassBase", ctypes.c_int32),
            ("dwFlags", ctypes.c_uint32),
            ("szExeFile", ctypes.c_wchar * 260),
        ]

    class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_uint32),
            ("PageFaultCount", ctypes.c_uint32),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
            ("PrivateUsage", ctypes.c_size_t),
        ]

    snap = kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if snap == INVALID_HANDLE_VALUE:
        return []
    rows: list[dict[str, Any]] = []
    try:
        pe = PROCESSENTRY32W()
        pe.dwSize = ctypes.sizeof(PROCESSENTRY32W)
        ok = kernel32.Process32FirstW(snap, ctypes.byref(pe))
        while ok:
            pid = int(pe.th32ProcessID)
            ppid = int(pe.th32ParentProcessID)
            comm = str(pe.szExeFile)
            rss_kb: int | None = None
            private_kb: int | None = None
            handle = kernel32.OpenProcess(
                PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ, False, pid
            )
            if not handle:
                handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
            if handle:
                try:
                    pmc = PROCESS_MEMORY_COUNTERS_EX()
                    pmc.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS_EX)
                    if psapi.GetProcessMemoryInfo(handle, ctypes.byref(pmc), pmc.cb):
                        rss_kb = int(pmc.WorkingSetSize) // 1024
                        private_kb = int(pmc.PrivateUsage) // 1024
                finally:
                    kernel32.CloseHandle(handle)
            rows.append(
                {
                    "pid": pid,
                    "ppid": ppid,
                    "comm": comm,
                    "rss_kb": rss_kb,
                    "private_kb": private_kb,
                }
            )
            ok = kernel32.Process32NextW(snap, ctypes.byref(pe))
    finally:
        kernel32.CloseHandle(snap)
    return rows


def collect_windows_process_tree(
    root_pid: int,
    *,
    snapshot_rows: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """Walk Windows process tree via Toolhelp32 + GetProcessMemoryInfo (WorkingSetSize)."""
    if snapshot_rows is None:
        if not sys.platform.startswith("win"):
            return {
                "status": "unsupported",
                "method": "win32_get_process_memory_info",
                "reason": f"win32 collector called on {sys.platform}",
                "process_count": 0,
                "processes": [],
                "total_pss_kb": None,
                "total_pss_mib": None,
                "total_rss_kb": None,
                "total_rss_mib": None,
                "pss_complete": False,
                "fallback_processes": 0,
            }
        try:
            snapshot_rows = _win32_snapshot_and_memory()
        except OSError as exc:
            return {
                "status": "unavailable",
                "method": "win32_get_process_memory_info",
                "reason": str(exc),
                "process_count": 0,
                "processes": [],
                "total_pss_kb": None,
                "total_pss_mib": None,
                "total_rss_kb": None,
                "total_rss_mib": None,
                "pss_complete": False,
                "fallback_processes": 0,
            }

    by_pid = {int(r["pid"]): r for r in snapshot_rows}
    if root_pid not in by_pid:
        return {
            "status": "exited",
            "method": "win32_get_process_memory_info",
            "reason": f"root pid {root_pid} exited",
            "process_count": 0,
            "processes": [],
            "total_pss_kb": None,
            "total_pss_mib": None,
            "total_rss_kb": None,
            "total_rss_mib": None,
            "pss_complete": False,
            "fallback_processes": 0,
        }

    children: dict[int, list[int]] = {}
    for r in snapshot_rows:
        children.setdefault(int(r["ppid"]), []).append(int(r["pid"]))
    tree_pids = _descendant_pids(root_pid, children)

    processes: list[dict[str, Any]] = []
    rss_values: list[int] = []
    private_values: list[int] = []
    for pid in tree_pids:
        row = by_pid[pid]
        rss_kb = row.get("rss_kb")
        priv_kb = row.get("private_kb")
        if rss_kb is not None:
            rss_values.append(int(rss_kb))
        if priv_kb is not None:
            private_values.append(int(priv_kb))
        processes.append(
            {
                "pid": pid,
                "ppid": int(row["ppid"]),
                "comm": str(row.get("comm") or ""),
                "pss_kb": None,
                "rss_kb": int(rss_kb) if rss_kb is not None else None,
                "private_kb": int(priv_kb) if priv_kb is not None else None,
                "source": "win32_working_set",
            }
        )

    total_rss = sum(rss_values) if rss_values else None
    total_priv = sum(private_values) if private_values else None
    return {
        "status": "ok" if rss_values else "restricted",
        "method": "win32_get_process_memory_info",
        "process_count": len(processes),
        "processes": processes,
        "total_pss_kb": None,
        "total_pss_mib": None,
        "total_rss_kb": total_rss,
        "total_rss_mib": round(total_rss / 1024.0, 3) if total_rss is not None else None,
        "total_private_kb": total_priv,
        "total_private_mib": round(total_priv / 1024.0, 3) if total_priv is not None else None,
        "pss_complete": False,
        "fallback_processes": len(processes),
    }


def sample_process_tree(
    root_pid: int,
    platform_name: str | None = None,
    proc_root: Path = Path("/proc"),
) -> dict[str, Any]:
    """Dispatch process-tree memory measurement for the current or specified OS."""
    plat = (platform_name or sys.platform).lower()
    if plat.startswith("linux"):
        return collect_linux_process_tree(root_pid, proc_root=proc_root)
    if plat == "darwin":
        return collect_macos_process_tree(root_pid)
    if plat.startswith("win"):
        return collect_windows_process_tree(root_pid)
    return {
        "status": "unsupported",
        "method": f"unsupported:{plat}",
        "process_count": 0,
        "processes": [],
        "total_pss_kb": None,
        "total_pss_mib": None,
        "total_rss_kb": None,
        "total_rss_mib": None,
        "pss_complete": False,
        "fallback_processes": 0,
    }


# ---------------------------------------------------------------------------
# Idle CPU & Context-Switch / Wakeup Measurement
# ---------------------------------------------------------------------------


def collect_linux_proc_activity(
    root_pid: int, proc_root: Path = Path("/proc")
) -> dict[str, Any]:
    """Snapshot cumulative CPU ticks and context switches across Linux descendant tree."""
    if not proc_root.exists():
        return {"status": "unavailable", "reason": f"{proc_root} missing"}

    stats: dict[int, dict[str, Any]] = {}
    children: dict[int, list[int]] = {}
    try:
        entries = list(proc_root.iterdir())
    except OSError as exc:
        return {"status": "unavailable", "reason": str(exc)}

    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            stat_text = (entry / "stat").read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        parsed = parse_proc_stat_full(stat_text)
        if parsed is None:
            continue
        pid = parsed["pid"]
        stats[pid] = parsed
        children.setdefault(parsed["ppid"], []).append(pid)

    if root_pid not in stats:
        return {"status": "exited", "reason": f"root pid {root_pid} exited"}

    tree_pids = _descendant_pids(root_pid, children)
    total_utime = 0
    total_stime = 0
    total_vol = 0
    total_nonvol = 0

    for pid in tree_pids:
        total_utime += stats[pid]["utime"]
        total_stime += stats[pid]["stime"]
        pdir = proc_root / str(pid)
        task_dir = pdir / "task"
        summed_tasks = False
        if task_dir.is_dir():
            try:
                for tid_dir in task_dir.iterdir():
                    status_file = tid_dir / "status"
                    if status_file.is_file():
                        v, nv = parse_proc_status_ctxt_switches(
                            status_file.read_text(encoding="utf-8", errors="replace")
                        )
                        total_vol += v
                        total_nonvol += nv
                        summed_tasks = True
            except OSError:
                pass
        if not summed_tasks:
            try:
                v, nv = parse_proc_status_ctxt_switches(
                    (pdir / "status").read_text(encoding="utf-8", errors="replace")
                )
                total_vol += v
                total_nonvol += nv
            except OSError:
                pass

    return {
        "status": "ok",
        "method": "linux_proc_stat_and_task_ctxt_switches",
        "process_count": len(tree_pids),
        "utime_ticks": total_utime,
        "stime_ticks": total_stime,
        "voluntary_ctxt_switches": total_vol,
        "nonvoluntary_ctxt_switches": total_nonvol,
    }


def compute_idle_activity_delta(
    snap0: dict[str, Any],
    snap1: dict[str, Any],
    elapsed_sec: float,
    clk_tck: int = 100,
) -> dict[str, Any]:
    """Compute idle CPU % and wakeups/sec from two Linux proc activity snapshots."""
    if snap0.get("status") != "ok" or snap1.get("status") != "ok":
        return {
            "status": "failed",
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": snap1.get("reason") or snap0.get("reason") or "snapshot unavailable",
        }
    if elapsed_sec <= 0.0 or clk_tck <= 0:
        return {
            "status": "failed",
            "classification": Classification.INVALID_MEASUREMENT.value,
            "reason": "elapsed_sec and clk_tck must be positive",
        }

    du = max(0, int(snap1["utime_ticks"]) - int(snap0["utime_ticks"]))
    ds = max(0, int(snap1["stime_ticks"]) - int(snap0["stime_ticks"]))
    d_vol = max(0, int(snap1["voluntary_ctxt_switches"]) - int(snap0["voluntary_ctxt_switches"]))
    d_nonvol = max(
        0, int(snap1["nonvoluntary_ctxt_switches"]) - int(snap0["nonvoluntary_ctxt_switches"])
    )
    user_ms = (du / clk_tck) * 1000.0
    sys_ms = (ds / clk_tck) * 1000.0
    cpu_sec = (du + ds) / float(clk_tck)
    cpu_pct = (cpu_sec / elapsed_sec) * 100.0
    total_ctxt = d_vol + d_nonvol
    wakeups_per_sec = d_vol / elapsed_sec

    return {
        "status": "ok",
        "method": snap1.get("method", "linux_proc_stat_and_task_ctxt_switches"),
        "window_sec": round(elapsed_sec, 3),
        "process_count": snap1.get("process_count", 1),
        "cpu_pct": round(cpu_pct, 3),
        "user_ms": round(user_ms, 3),
        "system_ms": round(sys_ms, 3),
        "voluntary_ctxt_switches": d_vol,
        "nonvoluntary_ctxt_switches": d_nonvol,
        "total_ctxt_switches": total_ctxt,
        "wakeups_per_sec": round(wakeups_per_sec, 3),
        "classification": Classification.PASS.value,
    }


def _collect_macos_proc_activity(root_pid: int) -> dict[str, Any]:
    """Snapshot CPU time (ns) and context switches via macOS libproc proc_pidinfo."""
    libproc_path = ctypes.util.find_library("proc") or "/usr/lib/libSystem.B.dylib"
    try:
        libproc = ctypes.CDLL(libproc_path)
    except OSError:
        libproc = None

    PROC_PIDTASKINFO = 4

    class ProcTaskInfo(ctypes.Structure):
        _fields_ = [
            ("pti_virtual_size", ctypes.c_uint64),
            ("pti_resident_size", ctypes.c_uint64),
            ("pti_total_user", ctypes.c_uint64),
            ("pti_total_system", ctypes.c_uint64),
            ("pti_threads_user", ctypes.c_uint64),
            ("pti_threads_system", ctypes.c_uint64),
            ("pti_policy", ctypes.c_int32),
            ("pti_faults", ctypes.c_int32),
            ("pti_pageins", ctypes.c_int32),
            ("pti_cow_faults", ctypes.c_int32),
            ("pti_messages_sent", ctypes.c_int32),
            ("pti_messages_received", ctypes.c_int32),
            ("pti_syscalls_mach", ctypes.c_int32),
            ("pti_syscalls_unix", ctypes.c_int32),
            ("pti_csw", ctypes.c_int32),
            ("pti_threadnum", ctypes.c_int32),
            ("pti_numrunning", ctypes.c_int32),
            ("pti_priority", ctypes.c_int32),
        ]

    tree = collect_macos_process_tree(root_pid)
    if tree.get("status") != "ok":
        return {"status": tree.get("status", "unavailable"), "reason": tree.get("reason")}

    if libproc is None or not hasattr(libproc, "proc_pidinfo"):
        return {"status": "unsupported", "reason": "libproc proc_pidinfo unavailable"}

    user_ns = 0
    sys_ns = 0
    csw = 0
    for proc_item in tree["processes"]:
        info = ProcTaskInfo()
        ret = libproc.proc_pidinfo(
            int(proc_item["pid"]),
            PROC_PIDTASKINFO,
            0,
            ctypes.byref(info),
            ctypes.sizeof(info),
        )
        if ret == ctypes.sizeof(info):
            user_ns += int(info.pti_total_user)
            sys_ns += int(info.pti_total_system)
            csw += int(info.pti_csw)

    return {
        "status": "ok",
        "method": "macos_libproc_pidtaskinfo",
        "process_count": tree["process_count"],
        "user_ns": user_ns,
        "system_ns": sys_ns,
        "csw": csw,
    }


def _collect_windows_proc_activity(root_pid: int) -> dict[str, Any]:
    """Snapshot cumulative user/kernel CPU time across Windows descendant tree."""
    if not sys.platform.startswith("win"):
        return {"status": "unsupported", "reason": "windows only"}
    tree = collect_windows_process_tree(root_pid)
    if tree.get("status") != "ok":
        return {"status": tree.get("status", "unavailable"), "reason": tree.get("reason")}

    kernel32 = ctypes.windll.kernel32  # type: ignore[attr-defined]
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000

    class FILETIME(ctypes.Structure):
        _fields_ = [("dwLowDateTime", ctypes.c_uint32), ("dwHighDateTime", ctypes.c_uint32)]

    def _ft_to_ns(ft: FILETIME) -> int:
        ticks_100ns = (int(ft.dwHighDateTime) << 32) | int(ft.dwLowDateTime)
        return ticks_100ns * 100

    user_ns = 0
    sys_ns = 0
    for proc_item in tree["processes"]:
        handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(proc_item["pid"]))
        if not handle:
            continue
        try:
            c_ft, e_ft, k_ft, u_ft = FILETIME(), FILETIME(), FILETIME(), FILETIME()
            if kernel32.GetProcessTimes(
                handle, ctypes.byref(c_ft), ctypes.byref(e_ft), ctypes.byref(k_ft), ctypes.byref(u_ft)
            ):
                user_ns += _ft_to_ns(u_ft)
                sys_ns += _ft_to_ns(k_ft)
        finally:
            kernel32.CloseHandle(handle)

    return {
        "status": "ok",
        "method": "win32_get_process_times",
        "process_count": tree["process_count"],
        "user_ns": user_ns,
        "system_ns": sys_ns,
    }


def measure_idle_activity(
    root_pid: int,
    *,
    window_sec: float = 3.0,
    platform_name: str | None = None,
    proc_root: Path = Path("/proc"),
) -> dict[str, Any]:
    """Measure steady-state idle CPU % and context-switch wakeups/sec over window_sec."""
    import time

    plat = (platform_name or sys.platform).lower()
    if plat.startswith("linux"):
        clk_tck = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
        s0 = collect_linux_proc_activity(root_pid, proc_root=proc_root)
        if s0.get("status") != "ok":
            return {
                "status": "failed",
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": s0.get("reason", "initial proc snapshot failed"),
            }
        t0 = time.monotonic()
        time.sleep(max(0.05, window_sec))
        t1 = time.monotonic()
        s1 = collect_linux_proc_activity(root_pid, proc_root=proc_root)
        return compute_idle_activity_delta(s0, s1, t1 - t0, clk_tck=clk_tck)

    if plat == "darwin":
        s0 = _collect_macos_proc_activity(root_pid)
        if s0.get("status") != "ok":
            return {
                "status": "unsupported" if s0.get("status") == "unsupported" else "failed",
                "classification": (
                    Classification.UNSUPPORTED.value
                    if s0.get("status") == "unsupported"
                    else Classification.INVALID_MEASUREMENT.value
                ),
                "reason": s0.get("reason", "macOS proc activity unavailable"),
            }
        t0 = time.monotonic()
        time.sleep(max(0.05, window_sec))
        t1 = time.monotonic()
        s1 = _collect_macos_proc_activity(root_pid)
        if s1.get("status") != "ok":
            return {
                "status": "failed",
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": s1.get("reason", "macOS second snapshot failed"),
            }
        elapsed = t1 - t0
        du_ns = max(0, int(s1["user_ns"]) - int(s0["user_ns"]))
        ds_ns = max(0, int(s1["system_ns"]) - int(s0["system_ns"]))
        dcsw = max(0, int(s1["csw"]) - int(s0["csw"]))
        cpu_pct = (((du_ns + ds_ns) / 1e9) / elapsed) * 100.0
        return {
            "status": "ok",
            "method": s1["method"],
            "window_sec": round(elapsed, 3),
            "process_count": s1["process_count"],
            "cpu_pct": round(cpu_pct, 3),
            "user_ms": round(du_ns / 1e6, 3),
            "system_ms": round(ds_ns / 1e6, 3),
            "voluntary_ctxt_switches": dcsw,
            "nonvoluntary_ctxt_switches": None,
            "total_ctxt_switches": dcsw,
            "wakeups_per_sec": round(dcsw / elapsed, 3),
            "classification": Classification.PASS.value,
        }

    if plat.startswith("win"):
        s0 = _collect_windows_proc_activity(root_pid)
        if s0.get("status") != "ok":
            return {
                "status": "failed",
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": s0.get("reason", "windows proc activity unavailable"),
            }
        t0 = time.monotonic()
        time.sleep(max(0.05, window_sec))
        t1 = time.monotonic()
        s1 = _collect_windows_proc_activity(root_pid)
        if s1.get("status") != "ok":
            return {
                "status": "failed",
                "classification": Classification.INVALID_MEASUREMENT.value,
                "reason": s1.get("reason", "windows second snapshot failed"),
            }
        elapsed = t1 - t0
        du_ns = max(0, int(s1["user_ns"]) - int(s0["user_ns"]))
        ds_ns = max(0, int(s1["system_ns"]) - int(s0["system_ns"]))
        cpu_pct = (((du_ns + ds_ns) / 1e9) / elapsed) * 100.0
        return {
            "status": "ok",
            "method": s1["method"],
            "window_sec": round(elapsed, 3),
            "process_count": s1["process_count"],
            "cpu_pct": round(cpu_pct, 3),
            "user_ms": round(du_ns / 1e6, 3),
            "system_ms": round(ds_ns / 1e6, 3),
            "voluntary_ctxt_switches": None,
            "nonvoluntary_ctxt_switches": None,
            "total_ctxt_switches": None,
            "wakeups_per_sec": None,
            "classification": Classification.PASS.value,
        }

    return {
        "status": "unsupported",
        "classification": Classification.UNSUPPORTED.value,
        "reason": f"idle activity unsupported on {plat}",
    }


# ---------------------------------------------------------------------------
# Startup & process-tree execution runners
# ---------------------------------------------------------------------------


def measure_startup(
    binary: str,
    args: list[str],
    runs: int = 10,
    cold_runs: int = 1,
    warmup: int = 1,
    env: dict[str, str] | None = None,
    drop_cold_cache: bool = True,
) -> dict[str, Any]:
    """Measure cold and warm spawn-to-exit wall-clock latency distributions."""
    import time

    target_paths = resolve_binary_and_libs(Path(binary)) if drop_cold_cache else []
    cache_eviction: dict[str, Any] | None = None

    cold_samples: list[float] = []
    cold_codes: list[int] = []
    for _ in range(max(0, cold_runs)):
        if drop_cold_cache and target_paths:
            cache_eviction = drop_file_page_cache(target_paths)
        start = time.perf_counter()
        proc = subprocess.Popen(
            [binary, *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=env,
        )
        code = proc.wait()
        cold_samples.append(time.perf_counter() - start)
        cold_codes.append(code)

    for _ in range(max(0, warmup)):
        subprocess.run(
            [binary, *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=env,
            check=False,
        )

    warm_samples: list[float] = []
    warm_codes: list[int] = []
    for _ in range(max(0, runs)):
        start = time.perf_counter()
        proc = subprocess.Popen(
            [binary, *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=env,
        )
        code = proc.wait()
        warm_samples.append(time.perf_counter() - start)
        warm_codes.append(code)

    return {
        "cold": summarize_latencies(cold_samples),
        "warm": summarize_latencies(warm_samples),
        "cold_exit_codes": cold_codes,
        "warm_exit_codes": warm_codes,
        "cache_eviction": cache_eviction,
    }


def _pick_larger_snapshot(
    current: dict[str, Any] | None, candidate: dict[str, Any]
) -> dict[str, Any]:
    if current is None:
        return candidate
    cur_key = (current.get("total_pss_kb") or -1, current.get("total_rss_kb") or -1)
    cand_key = (candidate.get("total_pss_kb") or -1, candidate.get("total_rss_kb") or -1)
    return candidate if cand_key >= cur_key else current


def measure_process_tree(
    binary: str,
    args: list[str],
    runs: int = 3,
    settle_ms: int = 150,
    sample_interval_ms: int = 25,
    terminate_after_ms: int = 0,
    env: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Run binary and sample the full OS process tree."""
    import time

    run_snapshots: list[dict[str, Any]] = []
    pss_samples_kb: list[int] = []
    rss_samples_kb: list[int] = []

    for _ in range(max(1, runs)):
        proc = subprocess.Popen(
            [binary, *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=env,
        )
        best: dict[str, Any] | None = None
        start = time.monotonic()
        settled = False
        try:
            while proc.poll() is None:
                elapsed_ms = (time.monotonic() - start) * 1000.0
                if terminate_after_ms > 0 and elapsed_ms >= terminate_after_ms:
                    if not settled:
                        snap = sample_process_tree(proc.pid)
                        if snap.get("status") == "ok":
                            best = snap
                    break
                if elapsed_ms >= settle_ms or not settled:
                    snap = sample_process_tree(proc.pid)
                    if snap.get("status") == "ok":
                        best = _pick_larger_snapshot(best, snap)
                        if elapsed_ms >= settle_ms:
                            settled = True
                time.sleep(sample_interval_ms / 1000.0)
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=3)

        if best is not None and best.get("status") == "ok":
            run_snapshots.append(best)
            if best.get("total_pss_kb") is not None:
                pss_samples_kb.append(int(best["total_pss_kb"]))
            if best.get("total_rss_kb") is not None:
                rss_samples_kb.append(int(best["total_rss_kb"]))

    if not run_snapshots:
        return {
            "status": "fast_exit_unobserved",
            "method": f"{sys.platform}_process_tree_poll",
            "runs_observed": 0,
            "peak_pss_kb": None,
            "peak_pss_mib": None,
            "median_pss_kb": None,
            "median_pss_mib": None,
            "pss_samples_kb": [],
            "peak_rss_kb": None,
            "peak_rss_mib": None,
            "median_rss_kb": None,
            "median_rss_mib": None,
            "rss_samples_kb": [],
            "processes": [],
        }

    representative = max(
        run_snapshots,
        key=lambda s: (
            s.get("total_pss_kb") or -1,
            s.get("total_rss_kb") or -1,
        ),
    )
    peak_pss = max(pss_samples_kb) if pss_samples_kb else None
    med_pss = int(statistics.median(pss_samples_kb)) if pss_samples_kb else None
    peak_rss = max(rss_samples_kb) if rss_samples_kb else None
    med_rss = int(statistics.median(rss_samples_kb)) if rss_samples_kb else None

    return {
        "status": "ok",
        "method": representative["method"],
        "runs_observed": len(run_snapshots),
        "process_count": representative["process_count"],
        "pss_complete": representative["pss_complete"],
        "fallback_processes": representative["fallback_processes"],
        "peak_pss_kb": peak_pss,
        "peak_pss_mib": round(peak_pss / 1024.0, 3) if peak_pss is not None else None,
        "median_pss_kb": med_pss,
        "median_pss_mib": round(med_pss / 1024.0, 3) if med_pss is not None else None,
        "pss_samples_kb": pss_samples_kb,
        "peak_rss_kb": peak_rss,
        "peak_rss_mib": round(peak_rss / 1024.0, 3) if peak_rss is not None else None,
        "median_rss_kb": med_rss,
        "median_rss_mib": round(med_rss / 1024.0, 3) if med_rss is not None else None,
        "rss_samples_kb": rss_samples_kb,
        "processes": representative["processes"],
    }


def rss_via_gnu_time(
    binary: str, args: list[str], runs: int, env: dict[str, str] | None = None
) -> list[int]:
    """Measure direct-child max RSS via `/usr/bin/time -v`."""
    samples_kb: list[int] = []
    for _ in range(runs):
        p = subprocess.run(
            ["/usr/bin/time", "-v", binary, *args],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
            check=False,
        )
        for line in p.stderr.splitlines():
            if "Maximum resident set size" in line:
                samples_kb.append(int(line.rsplit(":", 1)[1].strip()))
    return samples_kb


def rss_via_wait4(
    binary: str, args: list[str], runs: int, env: dict[str, str] | None = None
) -> list[int]:
    """Measure direct-child max RSS via POSIX os.wait4 ru_maxrss."""
    if not hasattr(os, "wait4") or not hasattr(os, "fork"):
        return []
    samples_kb: list[int] = []
    for _ in range(runs):
        pid = os.fork()
        if pid == 0:
            devnull = os.open(os.devnull, os.O_WRONLY)
            os.dup2(devnull, 1)
            os.dup2(devnull, 2)
            try:
                if env is not None:
                    os.execve(binary, [binary, *args], env)
                else:
                    os.execv(binary, [binary, *args])
            except OSError:
                os._exit(127)
        _, status, ru = os.wait4(pid, 0)
        if not os.WIFEXITED(status) or os.WEXITSTATUS(status) != 0:
            raise RuntimeError(f"binary exited abnormally during RSS run: status={status}")
        samples_kb.append(ru.ru_maxrss // 1024 if sys.platform == "darwin" else ru.ru_maxrss)
    return samples_kb


def measure_rss_direct(
    binary: str, args: list[str], runs: int = 3, env: dict[str, str] | None = None
) -> dict[str, Any]:
    """Fallback direct/main-process peak RSS measurement."""
    if os.path.exists("/usr/bin/time"):
        kb = rss_via_gnu_time(binary, args, runs, env=env)
        method = "/usr/bin/time -v (Maximum resident set size, direct child)"
    elif hasattr(os, "wait4"):
        kb = rss_via_wait4(binary, args, runs, env=env)
        method = "resource/os.wait4 ru_maxrss (direct child; /usr/bin/time absent)"
    else:
        kb = []
        method = "unavailable (no /usr/bin/time or os.wait4)"
    if not kb:
        return {
            "method": method,
            "peak_rss_kb": None,
            "peak_rss_mib": None,
            "median_rss_kb": None,
            "samples_kb": [],
            "scope": "direct/main process only",
        }
    return {
        "method": method,
        "peak_rss_kb": max(kb),
        "peak_rss_mib": round(max(kb) / 1024.0, 3),
        "median_rss_kb": int(statistics.median(kb)),
        "samples_kb": kb,
        "scope": "direct/main process only",
    }


# ---------------------------------------------------------------------------
# Artifact & environment inspection
# ---------------------------------------------------------------------------


def measure_artifact(path: Path) -> dict[str, Any]:
    """Measure a file or directory/bundle size (bytes/MiB) and SHA-256 (for files)."""
    resolved = path.resolve()
    if resolved.is_dir():
        total = 0
        file_count = 0
        for item in resolved.rglob("*"):
            if item.is_file() and not item.is_symlink():
                total += item.stat().st_size
                file_count += 1
        return {
            "path": str(resolved),
            "name": resolved.name,
            "kind": "directory",
            "size_bytes": total,
            "size_mib": round(total / (1024 * 1024), 3),
            "file_count": file_count,
            "sha256": None,
        }
    data = resolved.read_bytes()
    return {
        "path": str(resolved),
        "name": resolved.name,
        "kind": "file",
        "size_bytes": len(data),
        "size_mib": round(len(data) / (1024 * 1024), 3),
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def measure_package_files(paths: list[Path]) -> dict[str, Any]:
    """Measure deduplicated total bytes across a list of files and package directories."""
    seen: set[Path] = set()
    total = 0
    file_count = 0
    for raw in paths:
        p = raw.resolve()
        if not p.exists():
            continue
        if p.is_file() and not p.is_symlink():
            if p not in seen:
                seen.add(p)
                total += p.stat().st_size
                file_count += 1
        elif p.is_dir():
            for item in p.rglob("*"):
                if item.is_file() and not item.is_symlink():
                    ri = item.resolve()
                    if ri not in seen:
                        seen.add(ri)
                        total += item.stat().st_size
                        file_count += 1
    return {
        "kind": "package_files",
        "size_bytes": total,
        "size_mib": round(total / (1024 * 1024), 3),
        "file_count": file_count,
    }


def _probe_cmd_version(cmd: list[str], timeout: float = 5.0) -> str | None:
    if shutil.which(cmd[0]) is None:
        return None
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        text = (out.stdout or out.stderr or "").strip()
        return text.splitlines()[0].strip() if text else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def _probe_gl_renderer(env: dict[str, str]) -> str | None:
    if not sys.platform.startswith("linux") or shutil.which("glxinfo") is None:
        return None
    if not env.get("DISPLAY"):
        return None
    try:
        out = subprocess.run(
            ["glxinfo", "-B"],
            capture_output=True,
            text=True,
            timeout=5,
            env=env,
            check=False,
        )
        for line in out.stdout.splitlines():
            if "OpenGL renderer string:" in line:
                return line.split(":", 1)[1].strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return None


def _detect_darwin_window_manager() -> str | None:
    if not shutil.which("launchctl"):
        return None
    try:
        res = subprocess.run(
            ["launchctl", "managername"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        out = (res.stdout or "").strip()
        return out or None
    except (OSError, subprocess.TimeoutExpired):
        return None


def _detect_darwin_display_count() -> int | None:
    """Query active CoreGraphics display count on macOS via ctypes."""
    if sys.platform != "darwin":
        return None
    cg_path = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    try:
        cg = ctypes.CDLL(cg_path)
        count = ctypes.c_uint32(0)
        rc = cg.CGGetActiveDisplayList(0, None, ctypes.byref(count))
        if rc == 0:
            return int(count.value)
    except OSError:
        return None
    return None


def _detect_darwin_metal_device() -> str | None:
    if sys.platform != "darwin" or shutil.which("system_profiler") is None:
        return None
    try:
        res = subprocess.run(
            ["system_profiler", "SPDisplaysDataType", "-json"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return None
        data = json.loads(res.stdout)
        items = data.get("SPDisplaysDataType") or []
        for item in items:
            if isinstance(item, dict):
                name = item.get("sppci_model") or item.get("_name")
                if name:
                    return str(name)
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        pass
    return None


def detect_display(
    env: dict[str, str] | None = None,
    *,
    platform_name: str | None = None,
    darwin_manager_fn: Any = None,
    darwin_display_count_fn: Any = None,
    darwin_metal_fn: Any = None,
) -> dict[str, Any]:
    """Detect GUI display server, software GL, and macOS WindowServer/Metal capabilities."""
    environ = env if env is not None else dict(os.environ)
    sysname = (platform_name or platform.system()).lower()
    if sysname == "linux":
        wayland = environ.get("WAYLAND_DISPLAY", "").strip()
        x11 = environ.get("DISPLAY", "").strip()
        session = environ.get("XDG_SESSION_TYPE", "").strip()
        xvfb = shutil.which("xvfb-run") is not None
        libgl_sw = environ.get("LIBGL_ALWAYS_SOFTWARE", "").strip()
        gl_renderer = _probe_gl_renderer(environ) if x11 else None
        llvmpipe = bool(
            (gl_renderer and "llvmpipe" in gl_renderer.lower())
            or libgl_sw in ("1", "true", "yes")
        )
        if wayland:
            return {
                "available": True,
                "gui_window_available": True,
                "kind": "wayland",
                "display": x11 or None,
                "wayland_display": wayland,
                "xdg_session_type": session or None,
                "xvfb_run_available": xvfb,
                "gl_renderer": gl_renderer,
                "software_gl": llvmpipe,
            }
        if x11:
            return {
                "available": True,
                "gui_window_available": True,
                "kind": "x11",
                "display": x11,
                "wayland_display": None,
                "xdg_session_type": session or None,
                "xvfb_run_available": xvfb,
                "gl_renderer": gl_renderer,
                "software_gl": llvmpipe,
            }
        return {
            "available": False,
            "gui_window_available": False,
            "kind": None,
            "display": None,
            "wayland_display": None,
            "xdg_session_type": session or None,
            "xvfb_run_available": xvfb,
            "gl_renderer": None,
            "software_gl": llvmpipe,
            "reason": "neither DISPLAY nor WAYLAND_DISPLAY is set",
        }
    if sysname == "darwin":
        mgr_fn = darwin_manager_fn or _detect_darwin_window_manager
        cnt_fn = darwin_display_count_fn or _detect_darwin_display_count
        metal_fn = darwin_metal_fn or _detect_darwin_metal_device
        manager = mgr_fn()
        active_displays = cnt_fn()
        metal_dev = metal_fn()
        if manager != "Aqua":
            mgr_label = manager or "unknown"
            return {
                "available": False,
                "gui_window_available": False,
                "offscreen_metal_supported": bool(metal_dev),
                "kind": "headless_background",
                "manager": manager,
                "active_displays": active_displays,
                "gl_renderer": metal_dev or None,
                "software_gl": False,
                "reason": (
                    "headless macOS CI runner lacks Aqua WindowServer/NSGL display session "
                    f"(launchctl managername={mgr_label})"
                ),
            }
        if active_displays == 0:
            return {
                "available": False,
                "gui_window_available": False,
                "offscreen_metal_supported": True,
                "kind": "aqua_no_display",
                "manager": manager,
                "active_displays": 0,
                "gl_renderer": metal_dev or "Apple Metal (offscreen)",
                "software_gl": False,
                "reason": (
                    "macOS Aqua session has 0 active CoreGraphics displays "
                    "(WindowServer/NSGL window presentation unavailable; offscreen Metal supported)"
                ),
            }
        return {
            "available": True,
            "gui_window_available": True,
            "offscreen_metal_supported": True,
            "kind": "cocoa_metal",
            "manager": manager,
            "active_displays": active_displays,
            "gl_renderer": metal_dev or "Apple Metal",
            "software_gl": False,
        }
    if sysname == "windows":
        gallium = environ.get("GALLIUM_DRIVER", "").strip().lower()
        sw_gl = gallium in ("llvmpipe", "softpipe", "swr")
        gl_renderer = f"Mesa {gallium} (WGL)" if sw_gl else "Windows WGL"
        monitors = None
        if sys.platform.startswith("win"):
            try:
                monitors = int(ctypes.windll.user32.GetSystemMetrics(80))  # type: ignore[attr-defined]
            except OSError:
                monitors = None
        return {
            "available": True,
            "gui_window_available": True,
            "kind": "win32_wgl",
            "active_displays": monitors,
            "gl_renderer": gl_renderer,
            "software_gl": sw_gl,
        }
    return {
        "available": False,
        "gui_window_available": False,
        "kind": None,
        "gl_renderer": None,
        "software_gl": False,
        "reason": f"unknown OS {sysname}",
    }


def _read_cpu_model() -> str | None:
    if sys.platform.startswith("linux"):
        cpuinfo = Path("/proc/cpuinfo")
        if cpuinfo.exists():
            for line in cpuinfo.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.lower().startswith("model name"):
                    return line.split(":", 1)[1].strip()
    elif sys.platform == "darwin":
        out = _probe_cmd_version(["sysctl", "-n", "machdep.cpu.brand_string"])
        if out:
            return out
    elif sys.platform.startswith("win"):
        try:
            import winreg  # type: ignore[import-not-found]

            key = winreg.OpenKey(
                winreg.HKEY_LOCAL_MACHINE,
                r"HARDWARE\DESCRIPTION\System\CentralProcessor\0",
            )
            val, _ = winreg.QueryValueEx(key, "ProcessorNameString")
            if val:
                return str(val).strip()
        except OSError:
            pass
    return platform.processor() or None


def _read_total_ram_bytes() -> int | None:
    if sys.platform.startswith("linux"):
        meminfo = Path("/proc/meminfo")
        if meminfo.exists():
            for line in meminfo.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("MemTotal:"):
                    parts = line.split(":", 1)[1].strip().split()
                    if parts and parts[0].isdigit():
                        return int(parts[0]) * 1024
    elif sys.platform == "darwin":
        out = _probe_cmd_version(["sysctl", "-n", "hw.memsize"])
        if out and out.isdigit():
            return int(out)
    elif sys.platform.startswith("win"):
        try:
            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ("dwLength", ctypes.c_uint32),
                    ("dwMemoryLoad", ctypes.c_uint32),
                    ("ullTotalPhys", ctypes.c_uint64),
                    ("ullAvailPhys", ctypes.c_uint64),
                    ("ullTotalPageFile", ctypes.c_uint64),
                    ("ullAvailPageFile", ctypes.c_uint64),
                    ("ullTotalVirtual", ctypes.c_uint64),
                    ("ullAvailVirtual", ctypes.c_uint64),
                    ("ullAvailExtendedVirtual", ctypes.c_uint64),
                ]

            stat_ex = MEMORYSTATUSEX()
            stat_ex.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat_ex)):  # type: ignore[attr-defined]
                return int(stat_ex.ullTotalPhys)
        except OSError:
            pass
    return None


def read_available_ram_bytes() -> int | None:
    """Best-effort available physical memory in bytes across Linux, macOS, Windows."""
    if sys.platform.startswith("linux"):
        meminfo = Path("/proc/meminfo")
        if meminfo.exists():
            for line in meminfo.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith("MemAvailable:"):
                    parts = line.split(":", 1)[1].strip().split()
                    if parts and parts[0].isdigit():
                        return int(parts[0]) * 1024
    elif sys.platform == "darwin":
        total = _read_total_ram_bytes()
        vm = _probe_cmd_version(["vm_stat"])
        if total and vm:
            return total // 2
        return total
    elif sys.platform.startswith("win"):
        try:
            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ("dwLength", ctypes.c_uint32),
                    ("dwMemoryLoad", ctypes.c_uint32),
                    ("ullTotalPhys", ctypes.c_uint64),
                    ("ullAvailPhys", ctypes.c_uint64),
                    ("ullTotalPageFile", ctypes.c_uint64),
                    ("ullAvailPageFile", ctypes.c_uint64),
                    ("ullTotalVirtual", ctypes.c_uint64),
                    ("ullAvailVirtual", ctypes.c_uint64),
                    ("ullAvailExtendedVirtual", ctypes.c_uint64),
                ]

            stat_ex = MEMORYSTATUSEX()
            stat_ex.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat_ex)):  # type: ignore[attr-defined]
                return int(stat_ex.ullAvailPhys)
        except OSError:
            pass
    return _read_total_ram_bytes()


def collect_build_and_vcs_metadata(
    *,
    witty_repo_dir: Path | None = None,
    witty_commit: str | None = None,
    witty_git_dirty: bool | None = None,
    build_flags: list[str] | None = None,
) -> dict[str, Any]:
    """Collect compiler, V version, build flags, and Witty git commit/dirty metadata."""
    commit = witty_commit
    dirty = witty_git_dirty
    if witty_repo_dir is not None and (witty_repo_dir / ".git").exists():
        if not commit:
            try:
                res = subprocess.run(
                    ["git", "-C", str(witty_repo_dir), "rev-parse", "--short", "HEAD"],
                    capture_output=True,
                    text=True,
                    timeout=5,
                    check=False,
                )
                if res.returncode == 0 and res.stdout.strip():
                    commit = res.stdout.strip()
            except (OSError, subprocess.TimeoutExpired):
                pass
        if dirty is None:
            try:
                res = subprocess.run(
                    ["git", "-C", str(witty_repo_dir), "status", "--porcelain"],
                    capture_output=True,
                    text=True,
                    timeout=5,
                    check=False,
                )
                if res.returncode == 0:
                    dirty = bool(res.stdout.strip())
            except (OSError, subprocess.TimeoutExpired):
                pass

    compiler_ver = (
        _probe_cmd_version(["clang", "--version"])
        or _probe_cmd_version(["gcc", "--version"])
        or _probe_cmd_version(["cc", "--version"])
    )
    v_ver = _probe_cmd_version(["v", "--version"])
    return {
        "witty_commit": commit,
        "witty_git_dirty": dirty,
        "compiler": compiler_ver,
        "v_version": v_ver,
        "build_flags": list(build_flags or []),
    }


def collect_environment(
    build_flags: list[str] | None = None,
    sample_sizes: dict[str, Any] | None = None,
    env: dict[str, str] | None = None,
    *,
    witty_repo_dir: Path | None = None,
    witty_commit: str | None = None,
    witty_git_dirty: bool | None = None,
) -> dict[str, Any]:
    """Collect host hardware, OS/kernel, RAM, display, cgroup, and toolchain metadata."""
    ram_bytes = _read_total_ram_bytes()
    avail_bytes = read_available_ram_bytes()
    display = detect_display(env)
    cgroup = collect_cgroup_info(ram_total_bytes=ram_bytes)
    vcs_build = collect_build_and_vcs_metadata(
        witty_repo_dir=witty_repo_dir,
        witty_commit=witty_commit,
        witty_git_dirty=witty_git_dirty,
        build_flags=build_flags,
    )
    return {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "hostname": platform.node(),
        "os": platform.system(),
        "os_release": platform.release(),
        "kernel": f"{platform.system()} {platform.release()} ({platform.version()})",
        "platform": platform.platform(),
        "arch": platform.machine(),
        "cpu_model": _read_cpu_model(),
        "cpu_count": os.cpu_count(),
        "ram_total_bytes": ram_bytes,
        "ram_total_mib": round(ram_bytes / (1024 * 1024), 1) if ram_bytes else None,
        "ram_available_bytes": avail_bytes,
        "ram_available_mib": round(avail_bytes / (1024 * 1024), 1) if avail_bytes else None,
        "python": platform.python_version(),
        "gnu_time_present": os.path.exists("/usr/bin/time"),
        "display": display,
        "cgroup": cgroup,
        "cgroup_throttled": cgroup["cgroup_throttled"],
        "cache_semantics": cache_eviction_semantics(),
        "compiler": vcs_build["compiler"],
        "v_version": vcs_build["v_version"],
        "witty_commit": vcs_build["witty_commit"],
        "witty_git_dirty": vcs_build["witty_git_dirty"],
        "build_flags": vcs_build["build_flags"],
        "sample_sizes": sample_sizes or {},
    }


def _fmt_num(val: float | int | None, suffix: str = "") -> str:
    if val is None:
        return "n/a"
    return f"{val}{suffix}"


def render_markdown(report: dict[str, Any]) -> str:
    """Render a single-binary Schema 4.0.0 report to Markdown."""
    env = report.get("environment", {})
    cg = env.get("cgroup") or {}
    cold = report.get("startup_cold", {})
    warm = report.get("startup_warm") or report.get("startup", {})
    pt = report.get("process_tree", {})
    rss = report.get("rss", {})

    lines = [
        f"# Benchmark Report: `{report.get('label', 'unknown')}`",
        "",
        f"- **Schema version:** `{report.get('schema_version', SCHEMA_VERSION)}`",
        f"- **Classification:** `{report.get('classification', Classification.PASS.value)}`",
        f"- **Generated (UTC):** `{report.get('generated_at', env.get('timestamp_utc', 'unknown'))}`",
        f"- **Host / OS:** `{env.get('hostname', 'unknown')}` | `{env.get('os', '')} {env.get('os_release', '')}` (`{env.get('arch', '')}`)",
        f"- **CPU / RAM:** `{env.get('cpu_model') or 'unknown'}` ({env.get('cpu_count')} cores) | `{_fmt_num(env.get('ram_total_mib'), ' MiB')}`",
        f"- **Cgroup throttled:** `{cg.get('cgroup_throttled', False)}` (cpu={cg.get('cpu_max')}, mem={cg.get('memory_max')})",
        f"- **Binary:** `{report.get('binary', '')}` (`{report.get('binary_size_bytes', 0):,}` bytes / `{report.get('binary_size_mib', 0)} MiB`)",
        f"- **SHA-256:** `{report.get('binary_sha256', '')}`",
        "",
        "## Startup Latency (ms)",
        "",
        "| Phase | n | min | p50 | p95 | p99 | max | mean | stdev | 95% CI |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---|",
        (
            f"| Cold | {cold.get('n', 0)} | {_fmt_num(cold.get('min_ms'))} | "
            f"{_fmt_num(cold.get('p50_ms'))} | {_fmt_num(cold.get('p95_ms'))} | "
            f"{_fmt_num(cold.get('p99_ms'))} | {_fmt_num(cold.get('max_ms'))} | "
            f"{_fmt_num(cold.get('mean_ms'))} | {_fmt_num(cold.get('stdev_ms'))} | "
            f"[{_fmt_num(cold.get('ci95_low_ms'))}, {_fmt_num(cold.get('ci95_high_ms'))}] |"
        ),
        (
            f"| Warm | {warm.get('n', 0)} | {_fmt_num(warm.get('min_ms'))} | "
            f"{_fmt_num(warm.get('p50_ms'))} | {_fmt_num(warm.get('p95_ms'))} | "
            f"{_fmt_num(warm.get('p99_ms'))} | {_fmt_num(warm.get('max_ms'))} | "
            f"{_fmt_num(warm.get('mean_ms'))} | {_fmt_num(warm.get('stdev_ms'))} | "
            f"[{_fmt_num(warm.get('ci95_low_ms'))}, {_fmt_num(warm.get('ci95_high_ms'))}] |"
        ),
        "",
        "## Memory Footprint",
        "",
        f"- **Process-tree status:** `{pt.get('status', 'n/a')}` (`{pt.get('method', 'n/a')}`)",
        f"- **Process-tree peak PSS:** `{_fmt_num(pt.get('peak_pss_kb'), ' KiB')}` (`{_fmt_num(pt.get('peak_pss_mib'), ' MiB')}`)",
        f"- **Process-tree peak RSS:** `{_fmt_num(pt.get('peak_rss_kb'), ' KiB')}` (`{_fmt_num(pt.get('peak_rss_mib'), ' MiB')}`)",
        f"- **Direct-child peak RSS:** `{_fmt_num(rss.get('peak_rss_kb'), ' KiB')}` (`{_fmt_num(rss.get('peak_rss_mib'), ' MiB')}`)",
    ]
    return "\n".join(lines) + "\n"


def run_benchmark(
    binary: str,
    *,
    extra_args: list[str] | None = None,
    runs: int = 10,
    cold_runs: int = 1,
    warmup: int = 1,
    rss_runs: int = 3,
    settle_ms: int = 150,
    terminate_after_ms: int = 0,
    skip_startup: bool = False,
    skip_direct_rss: bool = False,
    label: str | None = None,
    installers: list[Path] | None = None,
    build_flags: list[str] | None = None,
    env: dict[str, str] | None = None,
) -> dict[str, Any]:
    """Execute startup, artifact size, and process-tree memory measurement for a binary."""
    bin_path = Path(binary).resolve()
    args = extra_args or []
    artifact = measure_artifact(bin_path)
    installer_records = [measure_artifact(p) for p in (installers or [])]

    if skip_startup:
        startup_res = {
            "cold": summarize_latencies([]),
            "warm": summarize_latencies([]),
            "cold_exit_codes": [],
            "warm_exit_codes": [],
            "cache_eviction": None,
        }
    else:
        startup_res = measure_startup(
            str(bin_path),
            args,
            runs=runs,
            cold_runs=cold_runs,
            warmup=warmup,
            env=env,
        )

    proc_tree = measure_process_tree(
        str(bin_path),
        args,
        runs=rss_runs,
        settle_ms=settle_ms,
        terminate_after_ms=terminate_after_ms,
        env=env,
    )
    if skip_direct_rss or terminate_after_ms > 0:
        direct_rss = {
            "method": "skipped",
            "peak_rss_kb": None,
            "peak_rss_mib": None,
            "median_rss_kb": None,
            "samples_kb": [],
            "scope": "direct/main process only",
        }
    else:
        direct_rss = measure_rss_direct(str(bin_path), args, runs=rss_runs, env=env)

    environment = collect_environment(
        build_flags=build_flags,
        sample_sizes={
            "cold_runs": cold_runs,
            "warmup_runs": warmup,
            "warm_runs": runs,
            "rss_runs": rss_runs,
        },
        env=env,
    )
    plat_key = (
        "macos"
        if sys.platform == "darwin"
        else "windows"
        if sys.platform.startswith("win")
        else "linux"
        if sys.platform.startswith("linux")
        else sys.platform
    )
    caveats: list[str] = []
    if plat_key == "linux" and environment["display"].get("software_gl"):
        caveats.append(
            "Linux display uses software OpenGL rendering (Xvfb + Mesa llvmpipe); "
            "GPU rasterization metrics are software-emulated."
        )
    if environment.get("cgroup_throttled"):
        caveats.append(
            "Execution occurred inside a resource-throttled cgroup "
            f"({'; '.join(environment['cgroup']['throttle_reasons'])}); "
            "must NOT be compared directly against unrestricted native runs."
        )

    if skip_startup:
        classification = Classification.NOT_RUN.value
    elif any(c != 0 for c in startup_res["warm_exit_codes"] + startup_res["cold_exit_codes"]):
        classification = Classification.FAIL.value
    elif environment.get("cgroup_throttled"):
        classification = Classification.PASS.value
    else:
        classification = Classification.PASS.value

    return {
        "schema_version": SCHEMA_VERSION,
        "generated_at": environment["timestamp_utc"],
        "classification": classification,
        "metadata": {
            "generator": "witty-terminal/benchmarks",
            "label": label or bin_path.name,
            "build_flags": build_flags or [],
            "compiler": environment.get("compiler"),
            "v_version": environment.get("v_version"),
            "witty_commit": environment.get("witty_commit"),
            "witty_git_dirty": environment.get("witty_git_dirty"),
            "sample_sizes": environment["sample_sizes"],
        },
        "label": label or bin_path.name,
        "binary": str(bin_path),
        "binary_size_bytes": artifact["size_bytes"],
        "binary_size_mib": artifact["size_mib"],
        "binary_sha256": artifact["sha256"],
        "installers": installer_records,
        "exit_codes": startup_res["warm_exit_codes"],
        "cold_exit_codes": startup_res["cold_exit_codes"],
        "cache_eviction": startup_res["cache_eviction"],
        "startup": startup_res["warm"],
        "startup_warm": startup_res["warm"],
        "startup_cold": startup_res["cold"],
        "process_tree": proc_tree,
        "rss": direct_rss,
        "environment": environment,
        "platforms": {
            plat_key: {
                "status": "ok",
                "classification": classification,
                "environment": environment,
            }
        },
        "caveats": caveats,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("binary", help="Executable binary to measure")
    ap.add_argument("--runs", type=int, default=10, help="Warm measured startup runs")
    ap.add_argument("--cold-runs", type=int, default=1, help="Cold startup runs before warmup")
    ap.add_argument("--warmup", type=int, default=1, help="Unmeasured warmup runs after cold runs")
    ap.add_argument("--rss-runs", type=int, default=3, help="Memory/process-tree measurement runs")
    ap.add_argument("--settle-ms", type=int, default=150, help="Settle window before sampling")
    ap.add_argument("--terminate-after-ms", type=int, default=0, help="Terminate process after N ms")
    ap.add_argument("--skip-startup", action="store_true", help="Skip startup timing")
    ap.add_argument("--label", default=None, help="Target label in JSON/Markdown")
    ap.add_argument("--installer", action="append", default=[], help="Optional bundle/tarball path")
    ap.add_argument("--build-flag", action="append", default=[], help="Build flag metadata")
    ap.add_argument("--output", default=None, help="Write JSON report to path")
    ap.add_argument("--md-out", default=None, help="Write Markdown summary to path")

    raw_argv = list(sys.argv[1:] if argv is None else argv)
    extra = raw_argv[raw_argv.index("--") + 1 :] if "--" in raw_argv else []
    if "--" in raw_argv:
        raw_argv = raw_argv[: raw_argv.index("--")]
    a = ap.parse_args(raw_argv)

    binary = str(Path(a.binary).resolve())
    if not os.path.isfile(binary) or not os.access(binary, os.X_OK):
        ap.error(f"binary not executable: {binary}")

    installers: list[Path] = []
    for inst in a.installer:
        p = Path(inst)
        if not p.exists():
            ap.error(f"installer/bundle path not found: {inst}")
        installers.append(p)

    result = run_benchmark(
        binary,
        extra_args=extra,
        runs=a.runs,
        cold_runs=a.cold_runs,
        warmup=a.warmup,
        rss_runs=a.rss_runs,
        settle_ms=a.settle_ms,
        terminate_after_ms=a.terminate_after_ms,
        skip_startup=a.skip_startup,
        label=a.label,
        installers=installers,
        build_flags=a.build_flag,
    )

    text = json.dumps(result, indent=2, allow_nan=False)
    print(text)
    if a.output:
        out_path = Path(a.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(text + "\n", encoding="utf-8")
    if a.md_out:
        md_path = Path(a.md_out)
        md_path.parent.mkdir(parents=True, exist_ok=True)
        md_path.write_text(render_markdown(result), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
