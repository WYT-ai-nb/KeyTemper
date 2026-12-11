"""Verify the full CLI's SMF size and late-event boundary without reference downloads."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
LIMIT = 16 * 1024 * 1024


def vlq(value):
    out = [value & 127]
    while value > 127:
        value >>= 7
        out.append(128 | (value & 127))
    return bytes(reversed(out))


def text_event(size):
    return b"\x00\xff\x01" + vlq(size) + b"A" * size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "artifacts/KeyTemper-Studio.mjs")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    app = args.cli.resolve()
    work = ROOT / ".work"
    work.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as directory:
        directory = Path(directory)
        note = bytes.fromhex("00 90 45 60 60 80 45 00")
        # 15 full payloads plus one adjusted to make the total exactly 16 MiB.
        first = text_event(1024 * 1024) * 15 + note
        head = bytes.fromhex("4d546864000000060000000100604d54726b")
        eot = bytes.fromhex("60 ff 2f 00")
        events = {}
        for tempo in (625000, 750000):
            tail = b"\x00\xff\x51\x03" + tempo.to_bytes(3, "big") + eot
            filler = LIMIT - len(head) - 4 - len(first) - len(tail) - 6
            track = first + text_event(filler) + tail
            midi = head + struct.pack(">I", len(track)) + track
            assert len(midi) == LIMIT
            name = directory / f"valid-{tempo}.mid"
            name.write_bytes(midi)
            entry = subprocess.run(
                ["node", str(app), "inspect", str(name)], capture_output=True, text=True,
                encoding="utf8", check=True, timeout=45,
            )
            data = json.loads(entry.stdout)
            assert data["tempos"][-1]["tick"] == 96 and next(key for key in data["keys"] if key["midi"]==69)["attacks"] == 1, data["tempos"]
            expect = 0.5 + tempo / 1_000_000
            assert abs(data["duration_seconds"] - expect) < 1e-12
            events[str(tempo)] = {"sha256": hashlib.sha256(midi).hexdigest(), "duration_seconds": expect}
        rejected = {}
        for name, payload, marker in (
            ("truncated", midi[:-1], "chunk extends beyond input"),
            ("exceeds_limit", midi + b"\0", "regular file within"),
        ):
            path = directory / (name + ".mid")
            path.write_bytes(payload)
            out = directory / (name + ".json")
            result = subprocess.run(
                ["node", str(app), "inspect", str(path), "--out", str(out)],
                capture_output=True, text=True, encoding="utf8", timeout=45,
            )
            assert result.returncode == 2 and not out.exists() and not result.stdout
            assert marker in result.stderr, result.stderr
            rejected[name] = len(payload)
        report = {
            "result": "pass", "limit_bytes": LIMIT,
            "cli_sha256": hashlib.sha256(app.read_bytes()).hexdigest(),
            "valid_cases": events, "rejected_cases": rejected,
            "limits": "Tests full-file parsing and output failure. No memory bound or streaming is claimed for SMF.",
        }
        if args.report:
            args.report.write_bytes((json.dumps(report, indent=2) + "\n").encode())
        print("PASS two 16 MiB MIDI inputs, late tempo changes, truncated and oversized rejection")


if __name__ == "__main__":
    main()
