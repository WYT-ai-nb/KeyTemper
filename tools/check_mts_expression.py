"""Check that an exported MTS table changes a soft synth without flattening the player's pitch wheel."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import struct
import subprocess
import tempfile

from check_bend_host import audio, detect, path_to_jjs

ROOT = Path(__file__).resolve().parents[1]
SAMPLE_RATE = 44100
WINDOWS = (0.22, 0.46, 0.70)
PHASES = ("initial", "raised", "returned", "other_channel")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def expression_phrase():
    # 48 ticks per quarter, 120 bpm. A 96-tick interval lasts one second.
    track = bytes.fromhex(
        "00 ff 51 03 07 a1 20 "  # tempo
        "00 c0 4f 00 c1 4f "     # same GM patch on two channels
        "00 90 46 60 "           # hold MIDI 70
        "60 e0 00 50 "           # wheel 10240, +50 cents at the default two-semitone range
        "60 e0 00 40 "           # return to 8192
        "60 80 46 00 "
        "30 91 46 60 "           # control, second channel starts at 3.5 seconds
        "60 81 46 00 00 ff 2f 00"
    )
    return b"MThd" + struct.pack(">IHHH", 6, 0, 1, 48) + b"MTrk" + struct.pack(">I", len(track)) + track


def measure(path):
    samples = audio(path)
    readings = {}
    for phase, start in zip(PHASES, (0.0, 1.0, 2.0, 3.5)):
        values = []
        for offset in WINDOWS:
            first = round((start + offset) * SAMPLE_RATE)
            hz, _ = detect(samples[first:first + round(SAMPLE_RATE * 0.20)], SAMPLE_RATE)
            values.append(hz)
        require(cents(max(values), min(values)) < 3.0, f"Unstable pitch during {phase}: {values}")
        readings[phase] = statistics.median(values)
    return readings


def cents(a, b):
    return 1200.0 * math.log2(a / b)


def prepare(cli, tmp):
    midi = tmp / "original.mid"
    example = ROOT / "examples/wheel.mid"
    require(example.read_bytes() == expression_phrase(), "Unexpected wheel example")
    midi.write_bytes(example.read_bytes())
    original = digest(midi)
    tuning = ["--scl", ROOT / "examples/studio31.scl", "--kbm", ROOT / "examples/studio31.kbm"]
    command = ["node", cli.resolve()]
    source = json.loads(subprocess.check_output([*command, "pitch-track", midi], timeout=30))
    observed = [(s["channel"], s["startTick"], s["stopTick"], s["offsetSemitones"])
                for s in source["segments"]]
    expected = [(0, 0, 96, 0), (0, 96, 192, 0.5), (0, 192, 288, 0), (1, 336, 432, 0)]
    require(observed == expected, f"Unexpected pitch segments: {observed}")
    rejected = tmp / "strict.mid"
    strict = subprocess.run(
        [*command, "bend", midi, *tuning, "--out", rejected],
        capture_output=True, text=True, timeout=30,
    )
    require(strict.returncode == 2 and "noncenter pitch bend" in strict.stderr and not rejected.exists(),
            "A noncentral pitch wheel must stop a strict rewrite before output")
    table = tmp / "program3.syx"
    exported = subprocess.check_output(
        [*command, "syx-export", *tuning, "--program", "3", "--out", table], timeout=30,
    )
    summary = json.loads(exported)
    require(not summary["skippedKeys"] and summary["unchanged"] == 0 and summary["sourceHoles"] == 0,
            "All 128 keys must have explicit, representable tuning")
    readback = json.loads(subprocess.check_output(
        [*command, "syx-read", table, "--program", "3"], timeout=30,
    ))
    target = 440 * 2 ** (3 / 31)
    require(abs(cents(readback["hz"][70], target)) <= 0.003052, "MTS pitch outside half a quantization step")
    require(digest(midi) == original, "The source sequence was modified")
    return midi, table, {
        "fixture": "A held MIDI 70 with an upward bend and return, then MIDI 70 on channel 2",
        "input_sha256": original, "cli_sha256": digest(cli),
        "strict_rewrite": strict.stderr.strip(), "program3_sha256": digest(table),
        "program3_key70_hz": readback["hz"][70], "segments": observed,
    }


def verify_receiver(midi, table, jjs, bank, tmp):
    home = tmp / "java-home"
    home.mkdir()
    runs = {}
    for label, extra in (("source", []), ("mts", [table])):
        wav = tmp / (label + ".wav")
        invocation = [
            jjs, "-J-Djava.awt.headless=true", "-J-Duser.home=" + str(home), "-J-Djava.io.tmpdir=" + str(tmp),
            ROOT / "tools/check_bend_host.js", "--", midi, bank, wav, *extra,
        ]
        playback = subprocess.run(invocation, capture_output=True, timeout=60)
        if playback.returncode:
            raise RuntimeError(playback.stderr.decode(errors="replace"))
        host = json.loads(playback.stdout)
        require(host["engine"] == "Gervill" and host["events"]["wheelValues"] == [10240, 8192]
                and host["events"]["noteOn"] == 2, "Unexpected SMF playback")
        runs[label] = {"host": host, "median_hz": measure(wav)}
    before, after = [runs[label]["median_hz"] for label in ("source", "mts")]
    expected = 1200 * (3 / 31 - 1 / 12)
    shifts = {key: cents(after[key], before[key]) for key in PHASES}
    for key, delta in shifts.items():
        target = 0 if key == "other_channel" else expected
        require(abs(delta - target) <= 1.25, f"Unexpected MTS shift for {key}: {shifts}")
    for label, run in runs.items():
        hz = run["median_hz"]
        require(abs(cents(hz["initial"], 440 * 2 ** (1/12)) -
                    (expected if label == "mts" else 0)) < 8, "Patch pitch outside tolerance")
        run["wheel_cents"] = cents(hz["raised"], hz["initial"])
        run["return_cents"] = cents(hz["returned"], hz["initial"])
        require(abs(run["wheel_cents"] - 50) <= 1.25 and abs(run["return_cents"]) <= 1.25,
                "The original wheel interval did not survive playback")
    return {
        "soundbank_sha256": digest(bank),
        "expected_retune_cents": expected, "tolerance_cents": 1.25,
        "observed_shift_cents": shifts, "runs": runs,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jjs", type=Path)
    parser.add_argument("--soundbank", type=Path,
                        default=Path(os.environ.get("WINDIR", "C:/Windows")) / "System32/drivers/gm.dls")
    parser.add_argument("--cli", type=Path, default=ROOT / "artifacts/KeyTemper-Studio.mjs")
    parser.add_argument("--report", type=Path)
    parser.add_argument("--cli-only", action="store_true", help="check score and MTS data without an audio host")
    args = parser.parse_args()
    work = ROOT / ".work"
    work.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as directory:
        tmp = Path(directory)
        midi, table, result = prepare(args.cli, tmp)
        result["audio_verified"] = False
        if not args.cli_only:
            bank = args.soundbank.resolve(strict=True)
            result.update(verify_receiver(midi, table, path_to_jjs(args.jjs), bank, tmp))
            require(digest(midi) == result["input_sha256"], "Playback changed the original score")
            result["audio_verified"] = True
        result["result"] = "pass"
    if args.report:
        args.report.write_bytes((json.dumps(result, indent=2) + "\n").encode())
    print(json.dumps(result.get("observed_shift_cents", result)))


if __name__ == "__main__":
    main()
