"""Install the public Mooncakes release in a clean consumer and exercise all six packages."""
import argparse
from datetime import datetime, timezone
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
import subprocess
import tempfile
import tomllib
from urllib.request import urlopen
from zipfile import ZipFile

from studio_release import CONSUMER, PURE, ROOT, members


def moon(cwd, *command):
    result = subprocess.run(
        ["moon", *command], cwd=cwd, check=True, text=True, encoding="utf-8",
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    return result.stdout.strip()


def file_digests(raw):
    with ZipFile(BytesIO(raw)) as archive:
        return {name: sha256(archive.read(name)).hexdigest() for name in sorted(members(archive))}


def verify(candidate=None):
    config = tomllib.loads((ROOT / "tools/mooncakes-target.toml").read_text(encoding="utf-8"))
    name = f"{config['namespace']}/{config['module']}"
    version = config["version"]
    url = f"https://download.mooncakes.io/user/{name}/{version}.zip"
    with urlopen(url, timeout=90) as response:
        registry_zip = response.read()
    published = json.loads((ROOT / f"evidence/registry-install-{version}.json").read_bytes())
    if sha256(registry_zip).hexdigest() != published["registry_zip_sha256"]:
        raise ValueError("registry archive differs from the recorded release")
    expected = file_digests(registry_zip)
    if candidate and file_digests(candidate.read_bytes()) != expected:
        raise ValueError("published package contents differ from the release candidate")

    with tempfile.TemporaryDirectory(prefix="keytemper-public-install-") as directory:
        consumer = Path(directory)
        if any((folder / filename).exists() for folder in (consumer, *consumer.parents)
               for filename in ("moon.work", "moon.work.json")):
            raise ValueError("temporary location is part of an existing MoonBit workspace")
        (consumer / "moon.mod").write_text('name = "downstream/keytemper-review"\n', encoding="utf-8")
        imports = [f'"{name}" @kt', *(f'"{name}/{p}" @{p}' for p in PURE if p)]
        pkg = 'import {\n' + ',\n'.join(imports) + '\n} for "test"\n'
        (consumer / "moon.pkg").write_text(pkg, encoding="utf-8")
        moon(consumer, "add", f"{name}@{version}")
        tree = json.loads(moon(consumer, "tree", "--json"))
        matches = [item for item in tree["modules"] if item["name"] == name]
        if len(matches) != 1 or matches[0]["version"] != version or matches[0]["source"]["kind"] != "registry":
            raise ValueError("consumer did not resolve the exact version from the registry")
        installed = consumer / ".mooncakes" / name
        for path, digest in expected.items():
            if sha256((installed / path).read_bytes()).hexdigest() != digest:
                raise ValueError(f"installed file differs from registry archive: {path}")
        manifest = tomllib.loads((installed / "moon.mod").read_text(encoding="utf-8"))
        identity = {"name": name, "version": version, "repository": config["repository"], "readme": "PACKAGE.md"}
        if any(manifest.get(k) != v for k, v in identity.items()):
            raise ValueError("installed module identity or README path mismatch")
        readme = (installed / "PACKAGE.md").read_text(encoding="utf-8")
        if (f'"{name}@{version}"' not in readme or f'"{name}" @kt' not in readme
                or any(b"local/keytemper" in (installed / path).read_bytes() for path in expected)):
            raise ValueError("incorrect registry imports or leaked development module name")
        snippet = re.search(r'(?ms)^```moonbit\n(test .*?)\n```$', readme)
        if not snippet:
            raise ValueError("installed README lacks its advertised runnable test")
        (consumer / "use_test.mbt").write_text(CONSUMER + "\n" + snippet[1] + "\n", encoding="utf-8")
        results = {}
        for backend in ("js", "wasm-gc"):
            moon(consumer, "check", "--target", backend, "--deny-warn")
            output = moon(consumer, "test", "--target", backend, "--deny-warn")
            summary = re.search(r'Total tests: (\d+), passed: (\d+), failed: (\d+)', output)
            if not summary or tuple(map(int, summary.groups())) != (2, 2, 0):
                raise ValueError(f"unexpected consumer test results on {backend}: {output}")
            results[backend] = {"tests": 2, "passed": 2, "failed": 0}
        return {
            "result": "pass", "utc": datetime.now(timezone.utc).isoformat(),
            "module": name, "version": version, "resolved_source": matches[0]["source"]["kind"],
            "download_url": url, "registry_zip_sha256": sha256(registry_zip).hexdigest(),
            "verified_installed_files": len(expected), "candidate_compared": bool(candidate),
            "tests": results, "moon": moon(consumer, "version").splitlines()[0],
        }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", type=Path, help="compare all public ZIP members to this release candidate")
    parser.add_argument("--report", type=Path, help="save a passing report to this file")
    args = parser.parse_args()
    result = json.dumps(verify(args.candidate), ensure_ascii=False, indent=2) + "\n"
    if args.report:
        args.report.write_text(result, encoding="utf-8")
    print(result, end="")


if __name__ == "__main__":
    main()
