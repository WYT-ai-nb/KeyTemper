"""Check the retuned outputs of a full public score against independent Mido."""
import argparse
from collections import defaultdict, deque
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tempfile
import check_smf

ROOT = Path(__file__).resolve().parents[1]
SPLIT = [0, 3, 5, 8, 10, 13, 16, 18, 21, 23, 26, 28]


def freq(key):
    octave, degree = divmod(key - 69, 12)
    return 440 * 2 ** (octave + SPLIT[degree] / 31)


def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def events(mido, mid):
    clock = 0
    for event in mido.merge_tracks(mid.tracks):
        clock += event.time
        yield clock, event


def clock_map(mido, mid):
    return [(tick, e.type, e.copy(time=0).dict()) for tick, e in events(mido, mid)
            if e.type in ("set_tempo", "time_signature")]


def channel_events(mido, mid, channel):
    return [(tick, e.copy(time=0).dict()) for tick, e in events(mido, mid)
            if getattr(e, "channel", -1) == channel]


def notes(mido, mid, output=False):
    active = defaultdict(deque)
    held = defaultdict(list)
    pedal = [False] * 16
    wheel = [0] * 16
    range_msb = [None] * 16
    range_lsb = [None] * 16
    rpn = [[127, 127] for _ in range(16)]
    found = []
    for tick, e in events(mido, mid):
        c = getattr(e, "channel", -1)
        if c < 0 or c == 9:
            continue
        if e.type == "pitchwheel":
            wheel[c] = e.pitch
        elif e.type == "control_change":
            if e.control == 64:
                pedal[c] = e.value >= 64
                if not pedal[c]:
                    for n in held.pop(c, []):
                        n[3] = tick
            if e.control == 121:
                pedal[c] = False
                for n in held.pop(c, []):
                    n[3] = tick
            if e.control == 101:
                rpn[c][0] = e.value
            if e.control == 100:
                rpn[c][1] = e.value
            if e.control == 6 and rpn[c] == [0, 0]:
                range_msb[c] = e.value
            if e.control == 38 and rpn[c] == [0, 0]:
                range_lsb[c] = e.value
        elif e.type == "note_on" and e.velocity > 0:
            hz = freq(e.note)
            if output:
                assert range_msb[c] == 2 and range_lsb[c] == 0
                hz = 440 * 2 ** ((e.note - 69 + 2 * wheel[c] / 8192) / 12)
            row = [c, tick, e.velocity, None, hz]
            found.append(row)
            active[c, e.note].append(row)
        elif e.type in ("note_on", "note_off"):
            queue = active[c, e.note]
            assert queue, (tick, c, e.note)
            row = queue.popleft()
            if pedal[c]:
                held[c].append(row)
            else:
                row[3] = tick
    assert all(n[3] is not None for n in found)
    if output:
        assert all(n[3] > n[1] for n in found)
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, default=ROOT / "artifacts/KeyTemper-Studio.mjs")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    check_smf.stage(False)
    import mido
    source = check_smf.CACHE / "upstream.mid"
    mid = mido.MidiFile(source)
    expected = defaultdict(list)
    zero = 0
    for c, start, velocity, end, hz in notes(mido, mid):
        if start == end:
            zero += 1
        else:
            expected[c + 1, start, end, velocity].append(hz)
    actual = defaultdict(list)
    with tempfile.TemporaryDirectory(dir=ROOT / ".work") as temp:
        directory = Path(temp)
        cli = args.cli.resolve()
        tuning = ["--scl", str(ROOT / "examples/studio31.scl"), "--kbm", str(ROOT / "examples/studio31.kbm")]
        def run(verb, dest, *options):
            return subprocess.run(
                ["node", str(cli), verb, str(source), *tuning, *options, "--out", str(dest)],
                cwd=directory, capture_output=True, encoding="utf8", timeout=60,
            )
        failed = run("bend", directory / "attempt.mid", "--simplify")
        assert failed.returncode == 2 and "exhaust 15 channels" in failed.stderr
        assert not (directory / "attempt.mid").exists()
        strict = run("stems", directory / "strict")
        assert strict.returncode == 2 and "embedded SysEx" in strict.stderr
        assert not (directory / "strict").exists()
        out = directory / "separate"
        projected = run("stems", out, "--simplify")
        assert projected.returncode == 0, projected.stderr
        manifest = json.loads(projected.stdout)
        assert manifest == json.loads((out / "manifest.json").read_bytes())
        assert manifest["requires_independent_receivers"] is True
        assert manifest["ppqn"] == mid.ticks_per_beat
        conductor = clock_map(mido, mid)
        exports = []
        drums = 0
        for part in manifest["stems"]:
            path = out / part["file"]
            target = mido.MidiFile(path)
            assert target.ticks_per_beat == mid.ticks_per_beat
            assert math.isclose(target.length, mid.length, rel_tol=0, abs_tol=1e-9)
            assert clock_map(mido, target) == conductor
            n = 0
            if part["source_channel"] == 10:
                source_drums = channel_events(mido, mid, 9)
                assert channel_events(mido, target, 9) == source_drums
                assert not notes(mido, target, output=True)
                drums = sum(e["type"] == "note_on" and e["velocity"] > 0 for _, e in source_drums)
                n = drums
            else:
                assert not channel_events(mido, target, 9)
                for _, start, velocity, end, hz in notes(mido, target, output=True):
                    actual[part["source_channel"], start, end, velocity].append(hz)
                    n += 1
                assert n == part["summary"]["sent_notes"]
            exports.append({"file": part["file"], "notes": n, "sha256": digest(path)})
        assert set(expected) == set(actual), (len(expected.keys()-actual.keys()), len(actual.keys()-expected.keys()))
        errors = []
        for k, group in expected.items():
            assert len(group) == len(actual[k]), k
            errors.extend(abs(1200 * math.log2(b/a)) for a, b in zip(sorted(group), sorted(actual[k])))
        assert len(errors) + drums + zero == 4956, (len(errors), drums, zero)
        assert max(errors) <= 200 / 8192 / 2 + 1e-9
        assert any(row["part"] > 1 for row in manifest["stems"])
        report = {
            "result": "pass", "cli_sha256": digest(cli), "source_sha256": digest(source),
            "decoder": "Mido 1.3.3", "source_duration_seconds": mid.length, "ppqn": mid.ticks_per_beat,
            "tempo_and_meter_events": len(conductor), "midi_files": len(exports),
            "tuned_notes": len(errors), "unchanged_drum_notes": drums,
            "excluded_zero_duration_notes": zero, "max_quantization_error_cents": max(errors),
            "without_simplify": strict.stderr.strip(), "single_receiver": failed.stderr.strip(),
            "scope": "Matches effective note times, velocities and target pitch with original unsupported expression explicitly simplified. Drum channel events compared exactly.",
            "exports": exports,
        }
    if args.report:
        args.report.write_bytes((json.dumps(report, indent=2) + "\n").encode())
    print(json.dumps({k:v for k,v in report.items() if k != "exports"}))


if __name__ == "__main__":
    main()
