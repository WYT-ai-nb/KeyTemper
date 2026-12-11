"""Compare the distributed CLI to an independent decimal, multiplicative keyboard model.

Generated inputs are original test data. No network, compiler, Surge or third-party
Python packages are used. Run from any directory with Python 3.10+ and Node.
"""
import argparse
from collections import Counter
from decimal import Decimal as D, localcontext
import hashlib
import json
from pathlib import Path
import random
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SEED = 12201269
CASES = 48
TOLERANCE = D("2e-12")


def interval(token):
    if "/" in token:
        a, b = token.split("/")
        return D(a) / D(b)
    if "." in token:
        return D(2) ** (D(token) / D(1200))
    return D(token)


def key_steps(middle, slots, span):
    """Write successive whole keyboard patterns forward/backward, no division or modulo."""
    if not slots:
        return [key - middle for key in range(128)]
    keys = [None] * 128
    for sign in (1, -1):
        start = middle if sign == 1 else middle - len(slots)
        base = 0 if sign == 1 else -span
        while start <= 127 and start + len(slots) > 0:
            for j, d in enumerate(slots):
                if d is not None and 0 <= start + j < 128:
                    keys[start + j] = base + d
            start += sign * len(slots)
            base += sign * span
    return keys


def ratios_for_degrees(steps, lo, hi):
    """Build successive signed periods by multiplying/dividing their exact factors."""
    in_period = [D(1)] + [interval(t) for t in steps[:-1]]
    factor = interval(steps[-1])
    octave, multiplicand = 0, D(1)
    while octave > lo:
        octave -= len(steps)
        multiplicand /= factor
    out = {}
    while octave <= hi:
        for i, ratio in enumerate(in_period):
            out[octave + i] = multiplicand * ratio
        octave += len(steps)
        multiplicand *= factor
    return out


def make_cases():
    rng = random.Random(SEED)
    pool = ["-347.5", "9/8", "0.0", "7/5", "2", "2147483646/2147483647",
            "719.4", "0.000125", "7/8", "4/3", "527.125", "3/2"]
    endings = ["2/1", "3/1", "1/2", "1/1", "1001.5", "5/4", "-483.25"]
    for case in range(CASES):
        n = rng.randint(1, 9)
        steps = [rng.choice(pool) for _ in range(n - 1)] + [endings[case % len(endings)]]
        middle = rng.randrange(128)
        size = 0 if case % 6 == 0 else rng.randint(2, 11)
        formal = (0, -n, 2 * n + 1, 1, n, -1)[case % 6]
        slots = [rng.choice([None, -3, -2, -1, 0, 0, 1, 2, 3, n, n + 2]) for _ in range(size)]
        if size:
            slots[0] = 0
            if case % 2 == 0:
                slots[1] = None
            if case % 3 == 0 and size > 2:
                slots[1:3] = [-1, -1]
        degrees = key_steps(middle, slots, formal or n)
        anchor = rng.choice([k for k, d in enumerate(degrees) if d is not None])
        first, last = (0, 127) if case % 4 == 0 else (rng.randint(0, 50), rng.randint(51, 127))
        anchor_hz = ("440", "261.625565", "119.95", "432.123456789")[case % 4]
        scl = "\n".join(["! original generated case", "Independent decimal model", str(n), *steps, ""])
        kbm = "\n".join([str(size), str(first), str(last), str(middle), str(anchor),
                         anchor_hz, str(formal), *["x" if d is None else str(d) for d in slots], ""])
        wanted = [d for d in degrees if d is not None]
        ratios = ratios_for_degrees(steps, min(wanted + [0]), max(wanted + [0]))
        reference = ratios[degrees[anchor]]
        expected = [D(anchor_hz) * ratios[d] / reference if first <= key <= last and d is not None
                    else None for key, d in enumerate(degrees)]
        tags = []
        if size == 0: tags.append("linear")
        if size and formal < 0: tags.append("negative_formal_octave")
        if size and any(d is not None and d < 0 for d in slots): tags.append("negative_slot")
        if None in slots: tags.append("holes")
        if not first <= anchor <= last: tags.append("off_range_reference")
        if steps[-1] != "2/1": tags.append("non_octave_period")
        if size and any(slots.count(d) > 1 for d in slots if d is not None): tags.append("duplicate_slot")
        yield case, scl, kbm, expected, tags


def main(cli, report):
    if not __debug__:
        raise RuntimeError("run without -O; assertions are part of verification")
    cli = cli.resolve()
    assert cli.is_file(), cli
    node = subprocess.check_output(["node", "--version"], text=True).strip()
    stats = Counter()
    corpus = hashlib.sha256()
    worst = D(0)
    worst_at = None
    workspace = ROOT / ".work"
    workspace.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=workspace) as temp, localcontext() as ctx:
        ctx.prec = 65
        temp = Path(temp)
        s, m = temp / "sample.scl", temp / "sample.kbm"
        for case, scl, kbm, expected, tags in make_cases():
            stats.update(tags)
            for data in (scl, kbm):
                b = data.encode("ascii")
                corpus.update(len(b).to_bytes(8, "big"))
                corpus.update(b)
            s.write_bytes(scl.encode("ascii"))
            m.write_bytes(kbm.encode("ascii"))
            proc = subprocess.run(["node", str(cli), "--json", str(s), str(m)], capture_output=True,
                                  encoding="utf8", cwd=temp, timeout=30)
            assert proc.returncode == 0, (case, proc.stderr)
            hz = json.loads(proc.stdout, parse_int=D, parse_float=D)["hz"]
            assert len(hz) == 128
            for key, (want, actual) in enumerate(zip(expected, hz)):
                assert (want is None) == (actual is None), (case, key, want, actual)
                if want is None:
                    stats["unmapped_notes"] += 1
                else:
                    stats["mapped_notes"] += 1
                    assert actual.is_finite() and actual > 0
                    error = abs(actual / want - 1)
                    if error > worst:
                        worst, worst_at = error, [case, key]
                    assert error <= TOLERANCE, (case, key, actual, want, error)
    assert stats["mapped_notes"] + stats["unmapped_notes"] == CASES * 128
    assert all(stats[k] for k in ("linear", "negative_formal_octave", "negative_slot", "holes",
                                  "off_range_reference", "non_octave_period", "duplicate_slot"))
    result = {"result": "pass", "original_generated_scl_kbm_pairs": CASES, "keys_checked": CASES * 128,
              "counts": dict(stats), "seed": SEED, "corpus_sha256": corpus.hexdigest(),
              "cli_sha256": hashlib.sha256(cli.read_bytes()).hexdigest(), "node": node,
              "decimal_precision": 65, "relative_error_limit": str(TOLERANCE),
              "largest_relative_error": f"{worst:.7E}", "largest_at_case_and_key": worst_at,
              "method": "walk repeating keyboard patterns in two directions, enumerate scale periods multiplicatively in decimal, normalize each ratio by the reference ratio, compare every CLI JSON key including holes"}
    if report:
        report.parent.mkdir(parents=True, exist_ok=True)
        report.write_bytes((json.dumps(result, indent=2, sort_keys=True) + "\n").encode("utf8"))
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "artifacts/KeyTemper.mjs")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    main(args.cli, args.report)
