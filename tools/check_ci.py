"""Run the offline build, application and exact-package checks used by GitHub CI."""
import hashlib
import re
import subprocess
import sys
import tempfile
import tomllib
import zipfile
from pathlib import Path

from studio_release import CONSUMER, PURE, members

ROOT = Path(__file__).resolve().parents[1]
TARGETS = ("js", "wasm-gc")
COMPILER = "1.0.0-rc3+59b6157b9"


def run(*command, cwd=ROOT):
    print(f"[{cwd.name}] {' '.join(map(str, command))}", flush=True)
    subprocess.run(command, cwd=cwd, check=True)


def interfaces():
    packages = [ROOT / name for name in PURE]
    packages += [path.parent for path in ROOT.glob("bridge*/moon.pkg")]
    return {folder: (folder / "pkg.generated.mbti").read_text(encoding="utf8") for folder in packages}


def verify_package(tmp):
    # This snapshot has a simple key/value moon.mod; read the current module ID.
    # MoonBit permits a braced import section, so read just the two identity fields.
    manifest = (ROOT / "moon.mod").read_text(encoding="utf8")
    fields = re.findall(r'(?m)^(?:name|version)\s*=\s*"[^"\n]+"\s*$', manifest)
    meta = tomllib.loads("\n".join(fields))
    name, version = meta["name"], meta["version"]
    run("moon", "package", "--target-dir", tmp / "build")
    packages = list((tmp / "build/publish").glob("*.zip"))
    if len(packages) != 1:
        raise ValueError(f"expected one package in fresh output directory, found {packages}")
    expected = {"moon.mod", "LICENSE", "PACKAGE.md"}
    for directory in PURE:
        folder = ROOT / directory
        for source in [folder / "moon.pkg", folder / "pkg.generated.mbti", *folder.glob("*.mbt")]:
            expected.add(source.relative_to(ROOT).as_posix())
    external = tmp / "downstream"
    with zipfile.ZipFile(packages[0]) as archive:
        inventory = members(archive)
        if inventory != expected:
            raise ValueError(f"distribution differs from the six package sources: {sorted(inventory ^ expected)}")
        for path in sorted(expected):
            if archive.read(path) != (ROOT / path).read_bytes():
                raise ValueError(f"packaged bytes differ from checkout for {path}")
        archive.extractall(external / "library")
    print(f"{name}@{version} contains {len(expected)} checked files. "
          f"ZIP SHA-256 {hashlib.sha256(packages[0].read_bytes()).hexdigest()}", flush=True)
    consumer = external / "consumer"
    consumer.mkdir()
    (external / "moon.work").write_text('members = ["library", "consumer"]\n', encoding="utf8")
    (consumer / "moon.mod").write_text(
        f'name = "ci/downstream"\nimport {{ "{name}@{version}" }}\n', encoding="utf8"
    )
    imports = [f'"{name}" @kt', *(f'"{name}/{p}" @{p}' for p in PURE if p)]
    (consumer / "moon.pkg").write_text(
        'import {\n' + ',\n'.join(imports) + '\n} for "test"\n', encoding="utf8"
    )
    (consumer / "use_test.mbt").write_text(CONSUMER, encoding="utf8")
    for target in TARGETS:
        run("moon", "test", "--target", target, "--deny-warn", cwd=consumer)
    return expected


def main():
    if not __debug__:
        raise SystemExit("enable Python assertions when running CI")
    versions = subprocess.check_output(["moon", "version", "--all"], text=True)
    print(versions, flush=True)
    if not re.search(r"(?m)^moonc v" + re.escape(COMPILER) + r"\s", versions):
        raise SystemExit(f"expected MoonBit compiler {COMPILER}")
    run("node", "--version")
    print(f"Python {sys.version.split()[0]}", flush=True)
    run("moon", "fmt", "--check")
    for target in TARGETS:
        for mode in ((), ("--release",)):
            for command in ("check", "test"):
                run("moon", command, "--target", target, "--deny-warn", *mode)
    before = interfaces()
    run("moon", "info", "--target", "js")
    if before != interfaces():
        raise ValueError("public interface snapshots changed after moon info")
    for script in ("build", "build_studio", "check_cli", "check_decimal", "check_studio", "check_midi_boundary"):
        run(sys.executable, "-B", f"tools/{script}.py")
    run(sys.executable, "-B", "tools/check_render.py", "--report", ROOT / ".work/render-ci.json")
    run(sys.executable, "-B", "tools/check_mts_expression.py", "--cli-only")
    work = ROOT / ".work" / "mooncakes"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work, prefix="ci-") as directory:
        tmp = Path(directory)
        expected = verify_package(tmp)
        candidate = tmp / "configured-candidate"
        run(sys.executable, "-B", "tools/prepare_mooncakes.py", "--configured", "--output", candidate)
        archives = list(candidate.glob("*.zip"))
        if len(archives) != 1:
            raise ValueError(f"expected one configured release archive, found {archives}")
        with zipfile.ZipFile(archives[0]) as archive:
            if expected != members(archive):
                raise ValueError("configured candidate inventory differs from the tested checkout")
    print("PASS both targets, standalone applications and both packaged libraries", flush=True)


if __name__ == "__main__":
    main()
