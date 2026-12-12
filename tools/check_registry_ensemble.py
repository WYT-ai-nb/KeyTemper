"""Verify the published MoonBit MIDI -> tuning -> PCM path in a fresh consumer."""

import argparse
import json
import shutil
import subprocess
import tempfile
from hashlib import sha256
from pathlib import Path
from urllib.request import Request, urlopen

from check_registry_install import file_digests
from check_render_host import SCALES
from studio_release import ROOT, check

MODULES = {
    "WYT-ai-nb/keytemper": ("0.2.1", "6c53d2a548110a21a59c53c0bef6dcea8f877ca6373a61dbe85ea46c0cee0304"),
    "maya0513/music": ("0.2.0", "4ed9b90a3bb256c406468a30f57ef97a92b252054dc03e6f0b1d71eee189cf2e"),
    "maya0513/audio": ("0.2.0", "84f6ff64b13bda62f1411dc86bb04426dacf0c438d28dd51afaf14a4421b3af4"),
}
SURGE = {
    "31edo.scl": "70fbcf5ea1cb73ff3b76bbbc1164c51048159ac77d5c7f62f2769aae65164855",
    "31edo_meantone.kbm": "a0042084e47b5b7c988e481bcee9966297e61080659f94ba1d56e9e44c350475",
}
IMPORTS = """import {
  "WYT-ai-nb/keytemper" @kt,
  "WYT-ai-nb/keytemper/smf",
  "WYT-ai-nb/keytemper/render",
  "WYT-ai-nb/keytemper/score",
  "maya0513/music/midi",
  "maya0513/music/pitch",
  "maya0513/audio/wav",
  "maya0513/audio/buffer" @pcm,
  "maya0513/audio/analysis",
} for "test"
"""


def moon(folder, *args):
    result = subprocess.run(
        ["moon", *args], cwd=folder, capture_output=True, encoding="utf-8", errors="replace",
    )
    if result.returncode:
        raise RuntimeError(f"moon {' '.join(args)} failed\n{result.stdout}\n{result.stderr}")
    return result.stdout


def surge_file(name):
    path = ROOT / ".work" / f"tuning-library-{SCALES}" / "tests/data" / name
    if path.is_file():
        data = path.read_bytes()
    else:
        url = ("https://api.github.com/repos/surge-synthesizer/tuning-library/"
               f"contents/tests/data/{name}?ref={SCALES}")
        request = Request(url, headers={"Accept": "application/vnd.github.raw+json"})
        with urlopen(request, timeout=45) as response:
            data = response.read()
    check(sha256(data).hexdigest() == SURGE[name], f"changed Surge fixture {name}")
    return data.decode("utf-8")


def prepare(folder):
    for parent in folder.parents:
        for filename in ("moon.work", "moon.work.json"):
            check(not (parent / filename).exists(), f"unexpected parent workspace {parent}")
    packages = ",\n".join(f'  "{name}@{version}"' for name, (version, _) in MODULES.items())
    manifest = 'name = "consumer/ensemble"\nimport {\n' + packages + "\n}\n"
    (folder / "moon.mod").write_text(manifest, encoding="utf-8")
    (folder / "moon.pkg").write_text(IMPORTS, encoding="utf-8")
    inputs = {
        "surge_scale": surge_file("31edo.scl"),
        "surge_map": surge_file("31edo_meantone.kbm"),
        "studio_map": (ROOT / "examples/studio31.kbm").read_text(encoding="utf-8"),
    }
    source = "".join(f"let {key} : String = {json.dumps(data)}\n" for key, data in inputs.items())
    (folder / "samples_test.mbt").write_text(source, encoding="utf-8")
    shutil.copyfile(ROOT / "tools/registry_ensemble.mbt", folder / "ensemble_test.mbt")
    return sha256(inputs["studio_map"].encode()).hexdigest()


def verify_dependencies(folder):
    moon(folder, "check", "--target", "js", "--deny-warn")
    tree = json.loads(moon(folder, "tree", "--json"))
    result = {}
    for name, (version, digest) in MODULES.items():
        entry, = [item for item in tree["modules"] if item["name"] == name]
        check(entry["source"]["kind"] == "registry" and entry["version"] == version,
              f"unexpected resolution for {name}")
        with urlopen(f"https://download.mooncakes.io/user/{name}/{version}.zip", timeout=60) as response:
            raw = response.read()
        check(sha256(raw).hexdigest() == digest, f"changed public ZIP for {name}")
        installed = folder / ".mooncakes" / name
        files = {path.relative_to(installed).as_posix(): sha256(path.read_bytes()).hexdigest()
                 for path in installed.rglob("*") if path.is_file()}
        check(files == file_digests(raw), f"installed files differ from ZIP for {name}")
        result[name] = {"version": version, "source": "registry", "files": len(files), "sha256": digest}
    return result


def measure(folder, backend):
    log = moon(folder, "test", "--target", backend, "--deny-warn")
    check("Total tests: 1, passed: 1, failed: 0" in log, f"missing test on {backend}")
    result = {"surge": [], "studio": []}
    fields = ("direct_31edo_hz", "mapped_hz", "midi_readback_hz", "measured_pcm_hz")
    for line in log.splitlines():
        if line.startswith("NOTE "):
            _, label, key, step, *values = line.split()
            pitches = {k: round(float(v), 6) for k, v in zip(fields, values, strict=True)}
            result[label].append({"key": int(key), "degree": int(step), **pitches})
    for rows in result.values():
        check([r["key"] for r in rows] == [69, 70, 80, 81], "unexpected MIDI keys or missing output")
    return result


def verify():
    work = ROOT / ".work"
    work.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work, prefix="registry-ensemble-") as tmp:
        folder = Path(tmp)
        kb_hash = prepare(folder)
        modules = verify_dependencies(folder)
        runs = {backend: measure(folder, backend) for backend in ("js", "wasm-gc")}
        check(runs["js"] == runs["wasm-gc"], "backend measurements differ at six decimal places")
    return {
        "result": "pass",
        "registry_modules": modules,
        "surge_commit": SCALES,
        "surge_sha256": SURGE,
        "studio_kbm_sha256": kb_hash,
        "input": {"format": 0, "ppq": 96, "ticks_per_note": 96, "velocity": 90},
        "pcm": {"rate": 24000, "channels": 1, "window_start_frame": 3000, "window_frames": 7200},
        "strict_noncenter_bend": "rejected",
        "simplified": {"removed_messages": 1, "sent_notes": 4},
        "measurements": runs,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, help="save results after every comparison passes")
    args = parser.parse_args()
    report = json.dumps(verify(), indent=2) + "\n"
    if args.report:
        args.report.write_bytes(report.encode())
    print(report, end="")
