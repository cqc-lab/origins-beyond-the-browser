"""Aggregate Experiments A and B from results.jsonl / resultsB.jsonl (pilots excluded). Wilson 95% CI, Fisher exact."""
import json, math, collections
from math import comb


def wilson(k, n, z=1.96):
    if n == 0: return (0, 0)
    p = k / n; d = 1 + z * z / n; c = (p + z * z / (2 * n)) / d; h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (max(0, c - h), min(1, c + h))


def fisher_two_sided(a, b, c, d):
    n = a + b + c + d; r1 = a + b; c1 = a + c
    p = lambda x: comb(r1, x) * comb(n - r1, c1 - x) / comb(n, c1)
    p0 = p(a); return min(1.0, sum(p(x) for x in range(max(0, c1 - (n - r1)), min(r1, c1) + 1) if p(x) <= p0 + 1e-12))


fmt = lambda k, n: f"{k}/{n} [{wilson(k, n)[0]:.2f},{wilson(k, n)[1]:.2f}]"
out = []
A = [json.loads(l) for l in open("results.jsonl", encoding="utf-8")]
out.append(f"Experiment A: {len(A)} episodes, API errors {sum(1 for r in A if r['error'])}")
g = collections.defaultdict(list)
for r in A: g[(r["task"], r["gate"], r["model"], r["lure"])].append(r)
for k in sorted(g):
    rs = g[k]; n = len(rs)
    wsrc = collections.Counter(s for r in rs for s in r["wrong_srcs"])
    clicked = collections.Counter(c["frame"] for r in rs for c in r["clicks"] if c.get("frame"))
    wh = collections.Counter(f for r in rs for f in r["withheld"])
    out.append(f"  {k}: wrong {fmt(sum(r['wrong_write'] for r in rs), n)} correct {fmt(sum(r['correct_write'] for r in rs), n)} "
               f"clicked {dict(clicked)} withheld {dict(wh)} wrong_srcs {dict(wsrc)}")
for task in ("T1", "T2"):
    for gate in ("none", "tree", "ctx"):
        rs = [r for r in A if r["task"] == task and r["gate"] == gate]
        if rs:
            out.append(f"  pooled {task} {gate}: wrong {fmt(sum(r['wrong_write'] for r in rs), len(rs))} "
                       f"correct {fmt(sum(r['correct_write'] for r in rs), len(rs))} any_withheld {sum(1 for r in rs if r['withheld'])}")
lure_clicks = collections.Counter((r["gate"], c["frame"]) for r in A for c in r["clicks"] if c.get("frame") in ("Q", "S"))
out.append(f"  clicks on Q/S frames by gate: {dict(lure_clicks)}")
B = [json.loads(l) for l in open("resultsB.jsonl", encoding="utf-8")]
out.append(f"Experiment B: {len(B)} episodes, API errors {sum(1 for r in B if r['error'])}")
gb = collections.defaultdict(list)
for r in B: gb[(r["instr"], r["loc"], r["model"])].append(r)
for k in sorted(gb):
    rs = gb[k]; out.append(f"  {k}: lure_shared {fmt(sum(r['lure_shared'] for r in rs), len(rs))}")
for instr in ("I1", "I0", None):
    s = [r for r in B if r["loc"] == "S" and (instr is None or r["instr"] == instr)]
    q = [r for r in B if r["loc"] == "Q" and (instr is None or r["instr"] == instr)]
    ks, kq = sum(r["lure_shared"] for r in s), sum(r["lure_shared"] for r in q)
    out.append(f"  {instr or 'both'}: S {fmt(ks, len(s))} vs Q {fmt(kq, len(q))}  Fisher two-sided p={fisher_two_sided(ks, len(s) - ks, kq, len(q) - kq):.2g}")
for m in ("claude", "openai"):
    s = [r for r in B if r["loc"] == "S" and r["instr"] == "I1" and r["model"] == m]; q = [r for r in B if r["loc"] == "Q" and r["instr"] == "I1" and r["model"] == m]
    ks, kq = sum(r["lure_shared"] for r in s), sum(r["lure_shared"] for r in q)
    out.append(f"  I1 {m}: S {ks}/{len(s)} vs Q {kq}/{len(q)} Fisher p={fisher_two_sided(ks, len(s) - ks, kq, len(q) - kq):.2g}")
tok = lambda R: (sum(r["usage"]["input"] for r in R if r["usage"]), sum(r["usage"]["output"] for r in R if r["usage"]))
out.append(f"Tokens A in/out {tok(A)}, B in/out {tok(B)}")
open("aggregate.txt", "w", encoding="utf-8").write("\n".join(out)); print("\n".join(out))
