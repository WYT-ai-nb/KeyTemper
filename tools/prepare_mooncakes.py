"""Generate and test an offline Mooncakes release directory. Python 3.11+."""
import argparse
from hashlib import sha256
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tempfile
import tomllib
import uuid
import zipfile

from studio_release import CONSUMER, PURE, ROOT, members

BASE_NAME = "local/keytemper"
WORK = ROOT / ".work" / "mooncakes"
SOURCE_REPORT = ROOT / "evidence" / "studio-release.json"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def hash_file(path):
    return sha256(path.read_bytes()).hexdigest()


def write_text(path, contents):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(contents.encode("utf-8"))


def check_files(directory, expected):
    found = {p.relative_to(directory).as_posix() for p in directory.rglob("*") if p.is_file()}
    require(found == expected, f"Source inventory difference: {sorted(expected ^ found)}")


def identities(args, version):
    if args.configured:
        require(not args.rehearse and args.namespace is None and args.repository is None,
                "Use --configured alone, or enter coordinates explicitly.")
        config = tomllib.loads((ROOT / "tools/mooncakes-target.toml").read_text(encoding="utf-8"))
        require(config["module"] == "keytemper" and config["version"] == version,
                "Configured package coordinates and verified release version differ.")
        args.namespace = config["namespace"]
        args.repository = config["repository"]
    if args.rehearse:
        require(args.namespace is None and args.repository is None, "Choose rehearsal or explicit coordinates.")
        return "keytemper-rehearsal", "https://example.invalid/KeyTemper", "synthetic-rehearsal"
    require(args.namespace and args.repository, "Supply --namespace and --repository, or choose --rehearse.")
    require(re.fullmatch(r"[A-Za-z0-9_-]+", args.namespace), "Use one Mooncakes namespace segment.")
    require(args.namespace != "local", "Choose the publisher's Mooncakes namespace.")
    repo = args.repository.removesuffix("/").removesuffix(".git")
    require(re.fullmatch(r"https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", repo)
            and repo.rsplit("/", 1)[-1] not in {".", ".."},
            "Use the HTTPS GitHub repository URL without credentials or parameters.")
    return args.namespace, repo, "configured-local-candidate" if args.configured else "explicit-coordinates-local-candidate"


def stage_library(source, release, module, repository):
    expected = set(release["package_files"])
    special = {"LICENSE", "PACKAGE.md", "moon.mod"}
    expected_manifests = {(PurePosixPath(p) / "moon.pkg").as_posix() for p in PURE}
    expected_interfaces = {(PurePosixPath(p) / "pkg.generated.mbti").as_posix() for p in PURE}
    require(special | expected_manifests | expected_interfaces <= expected, "Missing module files.")
    for name in sorted(expected):
        relative = PurePosixPath(name)
        pure = relative.parent.as_posix() in {"." if not p else p for p in PURE}
        require(pure and (name in special or name in expected_interfaces or name in expected_manifests
                          or re.fullmatch(r"[A-Za-z0-9_]+\.mbt", relative.name)),
                "Unexpected input in the verified library inventory: " + name)
        path = ROOT / name
        require(path.resolve() == path and path.is_file(), "Unexpected source path: " + name)
        raw = path.read_text(encoding="utf-8")
        if name == "moon.mod":
            require(f'name = "{BASE_NAME}"' in raw and f'version = "{release["version"]}"' in raw,
                    "The tested release and module coordinates differ.")
            require('readme = "PACKAGE.md"' in raw and 'license = "MIT"' in raw,
                    "Review changes to the module README or license.")
            raw, count = re.subn(r'(?m)^repository = "[^"\n]*"$', f'repository = "{repository}"', raw)
            require(count == 1, "Expected one repository in moon.mod.")
            raw += '\nkeywords = ["midi", "microtonal", "tuning", "audio", "scala"]\n'
        if name == "PACKAGE.md":
            raw += f"\nSource repository: {repository}\n"
        write_text(source / name, raw.replace(BASE_NAME, module))
    require("MIT License" in (source / "LICENSE").read_text(encoding="utf-8"), "MIT license missing.")
    check_files(source, expected)
    return expected


def prepare(args):
    release = json.loads(SOURCE_REPORT.read_bytes())
    require(release["result"] == "pass", "An accepted library inventory is required.")
    version = release["version"]
    namespace, repository, mode = identities(args, version)
    module = f"{namespace}/keytemper"
    output = (args.output or WORK / f"{namespace}-{version}-{uuid.uuid4().hex[:8]}").resolve()
    require(not output.exists(), f"Choose a new output directory: {output}")
    WORK.mkdir(parents=True, exist_ok=True)
    # Moon package follows the nearest Git ignore rules. The parent project
    # ignores .work; establish an empty cache-level boundary outside outputs.
    if not (WORK / ".git").exists():
        subprocess.run(["git", "init", "-q", str(WORK)], check=True)
    checks = []

    def moon(cwd, *argv):
        run = subprocess.run(["moon", *argv], cwd=cwd, text=True, encoding="utf-8",
                             errors="replace", stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240)
        if run.returncode:
            raise RuntimeError(f"moon {' '.join(argv)} failed\n{run.stdout[-5000:]}")
        record = {"scope": cwd.name, "command": "moon " + " ".join(argv), "exit": 0}
        if argv[0] == "test":
            totals = re.search(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", run.stdout)
            require(totals and int(totals[1]) > 0 and totals[1] == totals[2] and int(totals[3]) == 0,
                    "Could not verify successful test totals.\n" + run.stdout)
            record.update(tests=int(totals[1]), passed=int(totals[2]))
        checks.append(record)
        return run.stdout

    with tempfile.TemporaryDirectory(prefix="work-", dir=WORK) as tmp:
        temp = Path(tmp)
        source = temp / "release-source"
        source.mkdir()
        expected = stage_library(source, release, module, repository)
        # The formatter puts new metadata fields into the toolchain's preferred order.
        moon(source, "fmt")
        moon(source, "fmt", "--check")
        before = {name: (source / name).read_bytes() for name in expected if name.endswith(".mbti")}
        moon(source, "info", "--target", "js")
        for name, data in before.items():
            require((source / name).read_bytes() == data, f"Interface regeneration differs: {name}")
        for target in ("js", "wasm-gc"):
            moon(source, "check", "--target", target, "--deny-warn")
            moon(source, "test", "--target", target, "--deny-warn")
        moon(source, "package")
        archives = list((source / "_build" / "publish").glob("*.zip"))
        require(len(archives) == 1, "Expected a single package created by moon.")
        archive = archives[0]
        downstream = temp / "downstream"
        lib = downstream / "library"
        with zipfile.ZipFile(archive) as z:
            require(members(z) == expected, "Archive inventory difference: " + str(sorted(members(z) ^ expected)))
            for name in sorted(expected):
                data = z.read(name)
                require((source / name).read_bytes() == data, "Changed file in archive: " + name)
                require(BASE_NAME.encode() not in data, "Original namespace still present: " + name)
            z.extractall(lib)
        check_files(lib, expected)
        app = downstream / "consumer"
        write_text(downstream / "moon.work", 'members = ["library", "consumer"]\n')
        write_text(app / "moon.mod", f'name = "keytemper-verification/consumer"\nimport {{ "{module}@{version}" }}\n')
        imports = [f'"{module}" @kt'] + [f'"{module}/{p}" @{p}' for p in PURE if p]
        write_text(app / "moon.pkg", 'import {\n' + ",\n".join(imports) + '\n} for "test"\n')
        readme = (lib / "PACKAGE.md").read_text(encoding="utf-8")
        snippet = re.search(r'```moonbit\n(test .*?)\n```', readme, re.S)
        require(snippet, "Runnable package README example missing.")
        write_text(app / "consumption_test.mbt", CONSUMER + "\n" + snippet[1] + "\n")
        for target in ("js", "wasm-gc"):
            moon(app, "test", "--target", target, "--deny-warn")
        report = {
            "result": "pass", "mode": mode, "module": module, "version": version, "repository": repository,
            "identity_check": "external owner access and registry availability require confirmation",
            "library_inventory_reference": release["tested_commit"], "moon_version": subprocess.check_output(
                ["moon", "version"], text=True, encoding="utf-8").splitlines()[0],
            "package_zip": archive.name, "package_sha256": hash_file(archive),
            "consumer_source": "local workspace resolving only the extracted, byte-checked ZIP",
            "archive_entries": sorted(expected), "checks": checks,
        }
        portable = temp / "deliver"
        portable.mkdir()
        with zipfile.ZipFile(archive) as z:
            z.extractall(portable / "source")
        check_files(portable / "source", expected)
        # Check the directory handed to the operator contains the exact ZIP contents.
        require(all((portable / "source" / n).read_bytes() == (source / n).read_bytes() for n in expected),
                "Final source inventory mismatch.")
        shutil.copyfile(archive, portable / archive.name)
        write_text(portable / "checksums.txt", f"{report['package_sha256']}  {archive.name}\n")
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(portable, output)
        check_files(output / "source", expected)
        # Repeat packaging in the final directory. A caller may choose an
        # unrelated ignored checkout, where moon package can otherwise emit
        # an empty ZIP. The external build directory keeps source/ pristine.
        moon(output / "source", "package", "--target-dir", str(temp / "repack"))
        check_archive = next((temp / "repack" / "publish").glob("*.zip"))
        with zipfile.ZipFile(check_archive) as z:
            require(members(z) == expected,
                    "Moon package omitted files at this location. Choose .work/mooncakes/ or a standalone folder.")
            require(all(z.read(n) == (source / n).read_bytes() for n in expected),
                    "Repeat package byte mismatch.")
        check_files(output / "source", expected)
        checks[-1]["command"] = "moon package --target-dir <temporary-build-directory>"
        report["final_location_repack"] = "all archive members and contents match"
        write_text(output / "report.json", json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(f"PASS {module}@{version} ({len(expected)} files): {output}")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--configured", action="store_true", help="use tools/mooncakes-target.toml")
    p.add_argument("--rehearse", action="store_true")
    p.add_argument("--namespace", help="Mooncakes publisher name")
    p.add_argument("--repository", help="public GitHub HTTPS repository URL")
    p.add_argument("--output", type=Path, help="new directory for the tested source, ZIP and report")
    args = p.parse_args()
    try:
        prepare(args)
    except (ValueError, FileExistsError) as exc:
        p.exit(2, f"{exc}\n")


if __name__ == "__main__":
    main()
