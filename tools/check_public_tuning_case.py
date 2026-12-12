"""Check KeyTemper against the SCL, KBM and Scala table in Surge issue #7822."""
import argparse
import csv
from hashlib import sha256
import io
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".work" / "surge-7822"
FILES = {
    "31edo2.scl.txt": ("17271948", "cd90ccbaefd8fcc9336790d10cf490f0d7444c944c185e15727120603a43814f"),
    "31edo2-subset.kbm.txt": ("17271950", "52d0c97a1fa466e026022aaa40cb9b7f6a1671e549707d24b669ca23c2f7db18"),
    "scala-frequencies.txt": ("17272523", "df9c5066a2e9fe5748ee93b245081529399e027508cd332bc074a8e799e92784"),
}
LIMIT_CENTS = 0.0001


def inputs(fetch):
    CACHE.mkdir(parents=True, exist_ok=True)
    sources = {}
    for name, (attachment, digest) in FILES.items():
        path = CACHE / name
        url = f"https://github.com/user-attachments/files/{attachment}/{name}"
        if fetch:
            with urlopen(url, timeout=30) as response:
                raw = response.read(65536)
        else:
            raw = path.read_bytes()
        if sha256(raw).hexdigest() != digest:
            raise ValueError(f"Unexpected attachment content for {name}")
        if fetch:
            path.write_bytes(raw)
        sources[name] = {"url": url, "sha256": digest}
    return sources


def table(cli, mapping):
    result = subprocess.run(
        ["node", cli, "table", "--scl", CACHE / "31edo2.scl.txt", "--kbm", mapping, "--csv"],
        check=True, capture_output=True, text=True, encoding="utf-8", timeout=30,
    )
    rows = list(csv.DictReader(io.StringIO(result.stdout)))
    if [int(r["midi"]) for r in rows] != list(range(128)) or any(r["mapped"] != "true" for r in rows):
        raise ValueError("Expected all 128 MIDI keys, in order, with a frequency for each")
    values = [float(r["hz"]) for r in rows]
    if any(not math.isfinite(v) or v <= 0 for v in values):
        raise ValueError("Invalid frequency in KeyTemper output")
    return values


def compare(cli):
    text = (CACHE / "scala-frequencies.txt").read_text(encoding="ascii")
    rows = re.findall(r"(?m)^\s*(\d+):\s+(\d+\.\d+)", text)
    if [int(key) for key, _ in rows] != list(range(128)):
        raise ValueError("Incomplete Scala reference")
    expected = [float(hz) for _, hz in rows]
    mapping = CACHE / "31edo2-subset.kbm.txt"
    actual = table(cli, mapping)
    errors = [abs(1200 * math.log2(hz / ref)) for hz, ref in zip(actual, expected)]
    worst = errors.index(max(errors))
    if actual[60] != 400 or max(errors) > LIMIT_CENTS:
        raise ValueError(f"Check the anchor and key {worst}, maximum deviation {max(errors)} cents")

    # Moving the pattern back one full 12-key period preserves the 400 Hz anchor.
    with tempfile.TemporaryDirectory(dir=CACHE) as temp:
        shifted = Path(temp) / "shifted.kbm"
        original = mapping.read_text(encoding="ascii")
        if original.count("\n69\n") != 1:
            raise ValueError("Expected one middle-key field")
        shifted.write_text(original.replace("\n69\n", "\n57\n"), encoding="ascii")
        moved = table(cli, shifted)
    if actual != moved:
        raise ValueError("Moving the keyboard origin by one whole mapping period changed a key")

    # Negative control: same anchor, but assign one 31-EDO step per MIDI key.
    linear = [400 * 2 ** ((key - 60) / 31) for key in range(128)]
    different = sum(abs(1200 * math.log2(hz / ref)) > LIMIT_CENTS for hz, ref in zip(linear, expected))
    if different != 127:
        raise ValueError("Negative control must match only at the anchor")
    return {
        "keys_checked": len(actual), "limit_cents": LIMIT_CENTS, "max_error_cents": max(errors),
        "max_error_key": worst, "anchor_60_hz": actual[60], "key_61_hz": actual[61],
        "scala_61_hz": expected[61], "identical_after_middle_key_69_to_57": len(moved),
        "one_step_per_key_control": {"key_61_hz": linear[61], "outside_tolerance": different},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fetch", action="store_true", help="Download the three pinned public text files")
    parser.add_argument("--cli", type=Path, default=ROOT / "artifacts" / "KeyTemper-Studio.mjs")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    cli = args.cli.resolve()
    if not cli.is_file():
        parser.error("Supply --cli with the extracted path to KeyTemper-Studio.mjs")
    report = {
        "issue": "https://github.com/surge-synthesizer/surge/issues/7822",
        "cli_sha256": sha256(cli.read_bytes()).hexdigest(),
        "sources": inputs(args.fetch),
        "results": compare(cli),
        "result": "pass",
    }
    output = json.dumps(report, indent=2) + "\n"
    if args.report:
        args.report.write_bytes(output.encode("utf-8"))
    print(output, end="")


if __name__ == "__main__":
    main()
