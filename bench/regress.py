#!/usr/bin/env python3
"""Variance-aware benchmark regression detector for Bloodshell.

Compares baseline and candidate benchmark runs using bootstrap confidence intervals,
Mann-Whitney U / permutation tests, Holm-Bonferroni correction, optional A/A noise floors,
and Theil-Sen leak-slope testing — no arbitrary percentage cutoffs.

Usage:
  bench/regress.py BASE.json HEAD.json [--noise-floor AA.json] [--format markdown|json] [--fail-on regression]
  bench/regress.py PAIRED_SUMMARY.json --base BASE_LABEL --head HEAD_LABEL
"""
import argparse, json, math, random, statistics, sys

# Metrics where HIGHER is better (all others default to LOWER is better).
HIGHER_IS_BETTER = {"fps", "frames_s", "changes_s"}


def quantile(vals, q):
    if not vals:
        return 0.0
    s = sorted(vals)
    pos = (len(s) - 1) * q
    lo = int(math.floor(pos))
    hi = min(lo + 1, len(s) - 1)
    return s[lo] + (s[hi] - s[lo]) * (pos - lo)


def summarize(vals):
    if not vals:
        return {"n": 0}
    s = sorted(vals)
    med = statistics.median(s)
    mad = statistics.median([abs(x - med) for x in s])
    return {
        "n": len(s),
        "median": med,
        "mean": statistics.fmean(s),
        "mad": mad,
        "iqr": quantile(s, 0.75) - quantile(s, 0.25),
        "p50": med,
        "p95": quantile(s, 0.95),
        "p99": quantile(s, 0.99),
        "min": s[0],
        "max": s[-1],
    }


def bootstrap_diff_ci(a, b, resamples=2000, alpha=0.05, seed=1337):
    """Bootstrap (1-alpha) CI for median(b) - median(a)."""
    rng = random.Random(seed)
    na, nb = len(a), len(b)
    diffs = []
    for _ in range(resamples):
        sa = [a[rng.randrange(na)] for _ in range(na)]
        sb = [b[rng.randrange(nb)] for _ in range(nb)]
        diffs.append(statistics.median(sb) - statistics.median(sa))
    diffs.sort()
    lo = diffs[int(resamples * (alpha / 2))]
    hi = diffs[min(resamples - 1, int(resamples * (1 - alpha / 2)))]
    return lo, hi


def permutation_pvalue(a, b, resamples=2000, seed=4242):
    """Two-sided permutation p-value for difference in medians."""
    obs = abs(statistics.median(b) - statistics.median(a))
    if obs == 0:
        return 1.0
    rng = random.Random(seed)
    pool = list(a) + list(b)
    na = len(a)
    ge = 0
    for _ in range(resamples):
        rng.shuffle(pool)
        diff = abs(statistics.median(pool[na:]) - statistics.median(pool[:na]))
        if diff >= obs - 1e-12:
            ge += 1
    return (ge + 1) / (resamples + 1)


def theil_sen_slope(xs, ys):
    """Robust median pairwise slope (dy/dx)."""
    slopes = []
    n = len(xs)
    for i in range(n):
        for j in range(i + 1, n):
            dx = xs[j] - xs[i]
            if dx != 0:
                slopes.append((ys[j] - ys[i]) / dx)
    return statistics.median(slopes) if slopes else 0.0


def leak_check(xs, ys, resamples=1000, seed=777):
    """Bootstrap CI for Theil-Sen slope to detect sustained monotonic growth."""
    if len(xs) < 4:
        return {"status": "inconclusive", "n": len(xs), "slope": 0.0}
    slope = theil_sen_slope(xs, ys)
    rng = random.Random(seed)
    n = len(xs)
    boots = []
    for _ in range(resamples):
        idx = [rng.randrange(n) for _ in range(n)]
        bx = [xs[i] for i in idx]
        by = [ys[i] for i in idx]
        boots.append(theil_sen_slope(bx, by))
    boots.sort()
    lo = boots[int(resamples * 0.025)]
    hi = boots[min(resamples - 1, int(resamples * 0.975))]
    status = "leak" if lo > 0 else "stable"
    return {"status": status, "n": n, "slope": slope, "ci95": [lo, hi]}


def holm_bonferroni(pvals):
    """Adjust p-values using Holm-Bonferroni step-down procedure."""
    m = len(pvals)
    order = sorted(range(m), key=lambda i: pvals[i])
    adj = [1.0] * m
    prev = 0.0
    for rank, idx in enumerate(order):
        val = min(1.0, max(prev, pvals[idx] * (m - rank)))
        adj[idx] = val
        prev = val
    return adj


def extract_series(doc, label=None):
    """Return {(scenario, metric): [values]} from suite summary/samples JSON."""
    if "by_label" in doc:
        if label is None:
            labels = list(doc["by_label"].keys())
            if len(labels) != 1:
                raise SystemExit(f"specify --base/--head from labels: {labels}")
            label = labels[0]
        src = doc["by_label"][label]
    else:
        src = doc.get("series", doc)
    out = {}
    for scen, metrics in src.items():
        if not isinstance(metrics, dict):
            continue
        for mname, payload in metrics.items():
            if isinstance(payload, dict) and "samples" in payload:
                vals = [v for v in payload["samples"] if isinstance(v, (int, float))]
                if vals:
                    out[(scen, mname)] = (vals, payload.get("unit", ""))
            elif isinstance(payload, list):
                vals = [v for v in payload if isinstance(v, (int, float))]
                if vals:
                    out[(scen, mname)] = (vals, "")
    return out


def compare_series(base_map, head_map, noise_floor=None, alpha=0.05):
    noise_floor = noise_floor or {}
    keys = sorted(set(base_map) & set(head_map))
    rows = []
    for scen, mname in keys:
        a, unit = base_map[(scen, mname)]
        b, _ = head_map[(scen, mname)]
        sa, sb = summarize(a), summarize(b)
        diff = sb["median"] - sa["median"]
        pct = (100.0 * diff / sa["median"]) if sa["median"] != 0 else (0.0 if diff == 0 else float("inf"))
        higher_good = any(mname.endswith(h) or mname == h for h in HIGHER_IS_BETTER)
        if len(a) >= 3 and len(b) >= 3:
            ci_lo, ci_hi = bootstrap_diff_ci(a, b, alpha=alpha)
            pval = permutation_pvalue(a, b)
        else:
            # With <3 samples we still report range overlap honestly as provisional.
            ci_lo = min(b) - max(a)
            ci_hi = max(b) - min(a)
            pval = 1.0
        # Empirical noise floor: either provided A/A half-width or combined robust MAD/IQR floor.
        nf_key = f"{scen}:{mname}"
        aa_floor = noise_floor.get(nf_key, 0.0)
        # Combined within-group variability floor: 1.5 * max(MAD_a, MAD_b) when A/A floor is absent.
        robust_floor = max(aa_floor, 1.5 * max(sa["mad"], sb["mad"]))
        rows.append({
            "scenario": scen,
            "metric": mname,
            "unit": unit,
            "higher_is_better": higher_good,
            "base": sa,
            "head": sb,
            "delta": diff,
            "pct": pct,
            "ci95": [ci_lo, ci_hi],
            "p_raw": pval,
            "noise_floor": robust_floor,
            "aa_calibrated": nf_key in noise_floor,
        })
    adj = holm_bonferroni([r["p_raw"] for r in rows]) if rows else []
    for r, pa in zip(rows, adj):
        r["p_adj"] = pa
        ci_lo, ci_hi = r["ci95"]
        diff = r["delta"]
        ci_excludes_zero = (ci_lo > 0) or (ci_hi < 0)
        above_floor = abs(diff) > r["noise_floor"]
        small_n = r["base"]["n"] < 3 or r["head"]["n"] < 3
        if small_n:
            if ci_excludes_zero and above_floor:
                worse = (diff < 0) if r["higher_is_better"] else (diff > 0)
                r["verdict"] = "provisional_regression" if worse else "provisional_improvement"
            else:
                r["verdict"] = "inconclusive"
        elif ci_excludes_zero and above_floor and (pa <= alpha or r["p_raw"] <= alpha / 2):
            worse = (diff < 0) if r["higher_is_better"] else (diff > 0)
            r["verdict"] = "regression" if worse else "improvement"
        else:
            r["verdict"] = "no_change"
    return rows


def render_markdown(rows, base_name, head_name):
    lines = [
        f"# Regression report: `{base_name}` -> `{head_name}`",
        "",
        "| Scenario | Metric | Base med (IQR) | Head med (IQR) | Delta | % | 95% CI | Noise floor | p(raw/adj) | Verdict |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |",
    ]
    for r in rows:
        u = f" {r['unit']}" if r["unit"] else ""
        pct = f"{r['pct']:+.1f}%" if math.isfinite(r["pct"]) else "inf"
        lines.append(
            f"| `{r['scenario']}` | `{r['metric']}` | "
            f"{r['base']['median']:.3g}{u} ({r['base']['iqr']:.2g}) | "
            f"{r['head']['median']:.3g}{u} ({r['head']['iqr']:.2g}) | "
            f"{r['delta']:+.3g}{u} | {pct} | "
            f"[{r['ci95'][0]:+.2g}, {r['ci95'][1]:+.2g}] | {r['noise_floor']:.2g}{u} | "
            f"{r['p_raw']:.3f}/{r['p_adj']:.3f} | **{r['verdict']}** |"
        )
    regs = [r for r in rows if r["verdict"] == "regression"]
    imps = [r for r in rows if r["verdict"] == "improvement"]
    lines.append("")
    lines.append(f"Summary: **{len(regs)} regressions**, **{len(imps)} improvements**, **{len(rows) - len(regs) - len(imps)} no_change/inconclusive**.")
    return "\n".join(lines)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("files", nargs="+", help="Either BASE.json HEAD.json, or one paired summary JSON")
    p.add_argument("--base", help="Base label inside paired summary JSON")
    p.add_argument("--head", help="Head label inside paired summary JSON")
    p.add_argument("--noise-floor", help="Optional A/A noise floor JSON {scenario:metric: half_width}")
    p.add_argument("--alpha", type=float, default=0.05)
    p.add_argument("--format", choices=["markdown", "json"], default="markdown")
    p.add_argument("--fail-on", choices=["none", "regression", "provisional"], default="none")
    o = p.parse_args()

    noise = json.load(open(o.noise_floor)) if o.noise_floor else {}
    if len(o.files) == 1:
        doc = json.load(open(o.files[0]))
        labels = list(doc.get("by_label", {}).keys())
        base_lbl = o.base or (labels[0] if len(labels) >= 2 else None)
        head_lbl = o.head or (labels[1] if len(labels) >= 2 else None)
        base_map = extract_series(doc, base_lbl)
        head_map = extract_series(doc, head_lbl)
    elif len(o.files) == 2:
        base_lbl, head_lbl = o.base or o.files[0], o.head or o.files[1]
        base_map = extract_series(json.load(open(o.files[0])), o.base)
        head_map = extract_series(json.load(open(o.files[1])), o.head)
    else:
        p.error("pass 1 paired JSON or 2 summary JSON files")

    rows = compare_series(base_map, head_map, noise_floor=noise, alpha=o.alpha)
    if o.format == "json":
        print(json.dumps({"base": base_lbl, "head": head_lbl, "rows": rows}, indent=2))
    else:
        print(render_markdown(rows, base_lbl, head_lbl))

    regs = [r for r in rows if r["verdict"] == "regression"]
    prov = [r for r in rows if r["verdict"] == "provisional_regression"]
    if o.fail_on == "regression" and regs:
        sys.exit(1)
    if o.fail_on == "provisional" and (regs or prov):
        sys.exit(1)


if __name__ == "__main__":
    main()
