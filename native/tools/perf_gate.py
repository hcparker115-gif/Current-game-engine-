#!/usr/bin/env python3
"""Compares a benchmark at this commit with the same benchmark at another commit,
on the same machine, and fails if it got slower.

  perf_gate.py --bin build/bench_crowd
      run the benchmark and print a table
  perf_gate.py --bin build/bench_crowd --ref HEAD~1 --build "g++ -O2 ... -o {out}"
      also build REF in a temporary git worktree with BUILD ({out} is the binary
      to write; it runs in the same folder of the worktree as this one), run
      both, and exit 1 if the geometric mean of the per-case ratios is more
      than --limit percent slower
  perf_gate.py --bin A --base-bin B
      compare two binaries you built yourself

The benchmark is any program that prints one JSON object per line with at
least "case" and the metric (default p50_ms) when given --json; programs built
on src/core/perf.h do. Runs alternate between the two binaries so drift in
machine speed hits both alike, and each case keeps its fastest run, so noise
only ever makes a number worse. Use --out to write the table as Markdown (CI
appends it to the job summary). Arguments after -- are passed to both binaries.
"""
import argparse, json, math, os, subprocess, sys, tempfile


def run_bench(binary, extra):
    p = subprocess.run([binary, "--json", *extra], capture_output=True, text=True)
    out = {}
    for line in p.stdout.splitlines():
        line = line.strip()
        if line.startswith("{"):
            try:
                r = json.loads(line)
            except json.JSONDecodeError:
                continue
            if "case" in r:
                out[r["case"]] = r
    if p.returncode != 0 or not out:
        return None, (p.stderr or p.stdout).strip()[-400:]
    return out, ""


def build_ref(ref, cmd, out):
    top = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True).stdout.strip()
    sub = os.path.relpath(os.getcwd(), top)
    wt = tempfile.mkdtemp(prefix="perf-base-")
    subprocess.run(["git", "worktree", "add", "-q", "--detach", wt, ref], cwd=top, check=True)
    try:
        r = subprocess.run(cmd.replace("{out}", out), shell=True, cwd=os.path.join(wt, sub), capture_output=True, text=True)
        return r.returncode == 0, (r.stderr or r.stdout)[-800:]
    finally:
        subprocess.run(["git", "worktree", "remove", "--force", wt], cwd=top)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bin", required=True, help="benchmark binary at this commit")
    ap.add_argument("--base-bin", help="baseline binary (instead of --ref/--build)")
    ap.add_argument("--ref", help="git ref to build the baseline from")
    ap.add_argument("--build", help="command that builds the benchmark to {out}")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--metric", default="p50_ms")
    ap.add_argument("--limit", type=float, default=10.0, help="allowed slowdown in percent (default 10)")
    ap.add_argument("--out")
    ap.add_argument("extra", nargs="*", help="arguments for the benchmark (after --)")
    a = ap.parse_args()
    if a.ref and not a.build:
        ap.error("--ref needs --build")

    base = a.base_bin
    note = ""
    if a.ref:
        base = os.path.abspath(os.path.join(os.path.dirname(a.bin) or ".", "perf_gate_base"))
        ok, log = build_ref(a.ref, a.build, base)
        if not ok:
            note = f"Could not build {a.ref}, so there is no comparison:\n\n```\n{log}\n```\n"
            base = None

    head_runs, base_runs = [], []
    for i in range(a.runs):
        r, err = run_bench(a.bin, a.extra)
        if r is None:
            sys.exit(f"{a.bin} failed or printed no JSON results:\n{err}")
        head_runs.append(r)
        if base:
            b, err = run_bench(base, a.extra)
            if b is None:
                note = f"The baseline ({a.ref or base}) printed no JSON results, so there is no comparison. That is expected when it predates the perf harness.\n"
                base = None
            else:
                base_runs.append(b)
        print(f"run {i + 1}/{a.runs} done", file=sys.stderr)

    def best(runs, case):
        vals = [r[case][a.metric] for r in runs if case in r and a.metric in r[case]]
        return min(vals) if vals else None

    cases = list(head_runs[0].keys())
    label = a.ref or "base"
    head = ["Case", a.metric]
    if base:
        head += [f"{label} {a.metric}", "change"]
    rows, ratios = [], []
    for c in cases:
        h = best(head_runs, c)
        row = [c, f"{h:.3f}"]
        if base:
            b = best(base_runs, c)
            if b and h:
                ratios.append(h / b)
                row += [f"{b:.3f}", f"{(h / b - 1) * 100:+.1f}%"]
            else:
                row += ["", "new"]
        rows.append(row)

    rc = 0
    verdict = ""
    if ratios:
        geo = math.exp(sum(math.log(r) for r in ratios) / len(ratios))
        change = (geo - 1) * 100
        rows.append(["**Geometric mean**", "", "", f"**{change:+.1f}%**"])
        if change > a.limit:
            verdict = f"FAIL: {change:.1f}% slower than {label} (limit {a.limit:.0f}%)."
            rc = 1
        else:
            verdict = f"OK: {change:+.1f}% against {label} (limit +{a.limit:.0f}%)."
    table = "| " + " | ".join(head) + " |\n|" + "---|" * len(head) + "\n" + "".join("| " + " | ".join(r) + " |\n" for r in rows)
    text = table + f"\nFastest of {a.runs} runs per case, in milliseconds.\n" + ("\n" + note if note else "") + ("\n" + verdict + "\n" if verdict else "")
    print(text)
    if a.out:
        with open(a.out, "w") as f:
            f.write(text)
    sys.exit(rc)


if __name__ == "__main__":
    main()
