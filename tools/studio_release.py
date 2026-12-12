"""Check a committed KeyTemper Studio source tree, then seal its local release. No upload."""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tempfile
import wave
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'artifacts'
WORK = ROOT / '.work'
REPORT = 'evidence/studio-release.json'
VERSION = '0.2.1'
PREFIX = 'KeyTemper-' + VERSION
LIB = PREFIX + '-moonbit.zip'
SOURCE = PREFIX + '-source.zip'
KIT = PREFIX + '-offline.zip'
PRODUCTS = ('KeyTemper.html', 'KeyTemper.mjs', 'KeyTemper-Studio.html', 'KeyTemper-Studio.mjs')
PURE = ('', 'bend', 'mts', 'render', 'score', 'smf')
AUDIO = ('equal', 'meantone31')
EXAMPLES = {'phrase.mid', 'wheel.mid', 'equal.scl', 'just-five.scl', 'white-keys.kbm', 'studio31.scl', 'studio31.kbm'}
CONSUMER = r'''test "use every package from the distribution" {
  let scale = @kt.parse_scl("two steps\n2\n600.0\n2/1")
  let hz = @kt.tuning_table(scale, @kt.default_mapping())
  assert_eq(hz[69], Some(440.0))
  assert_eq(@smf.equal_tempered_hz().length(), 128)
  assert_eq(@mts.pitch_from_hz(440.0).hz(), 440.0)
  assert_eq(@bend.quantize(440.0, 2).base, 69)
  let song : @smf.Song = {
    format: 0,
    ppqn: 96,
    tracks: [[
      { tick: 0, message: Channel(0x90, 69, 90), },
      { tick: 96, message: Channel(0x80, 69, 0), },
      { tick: 96, message: Meta(0x2f, b""), },
    ]],
  }
  let stems = @score.retune_stems(song, hz)
  assert_eq(stems.length(), 1)
  let converted = @smf.parse(@smf.encode(stems[0].arrangement.song))
  assert_eq(@smf.performance(converted).notes[0].end_tick, 96)
  let notes : Array[@render.Note] = [
    { key: 69, velocity: 90, start_seconds: 0.0, end_seconds: 0.5, pan: 0.0, }
  ]
  let (wav, stats) = @render.wav_with_stats(hz, notes, @render.defaults())
  assert_true(stats.nonzero_samples > 0)
  assert_eq(@render.open_pcm(wav).frames, stats.frames)
}
'''

def check(condition, message):
    if not condition:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def json_file(path):
    return json.loads(path.read_bytes())


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)


def archive(rev):
    return git('archive', '--format=zip', rev)


def members(z):
    items = [n for n in z.namelist() if not n.endswith('/')]
    for n in items:
        path = PurePosixPath(n)
        check(not path.is_absolute() and '..' not in path.parts and ':' not in n
              and '\\' not in n and str(path) == n, 'unsafe ZIP path ' + n)
    check(len(items) == len(set(items)), 'duplicate ZIP entries')
    check(z.testzip() is None, 'invalid ZIP CRC')
    return set(items)


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_bytes() == data:
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
        tmp = Path(f.name)
    try:
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def zip_bytes(entries):
    # Stored entries with fixed metadata are repeatable even across zlib versions.
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w') as z:
        for name, data in sorted(entries.items()):
            item = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            item.create_system = 3
            item.external_attr = 0o100644 << 16
            z.writestr(item, data)
    with zipfile.ZipFile(buf) as z:
        check(members(z) == set(entries), 'ZIP inventory changed')
        for name, data in entries.items():
            check(z.read(name) == data, 'ZIP entry changed ' + name)
    return buf.getvalue()


def checksums(entries):
    return ''.join(sha(data) + '  ' + n + '\n' for n, data in sorted(entries.items())).encode()


def audio_files(host_report, folder):
    check(host_report['result'] == 'pass' and host_report['source_unchanged'], 'host evidence incomplete')
    check(set(host_report['exports']) == set(AUDIO), 'unexpected list of MoonSynth recordings')
    result = {}
    for key in AUDIO:
        name = 'MoonSynth-' + key + '.wav'
        data = (folder / name).read_bytes()
        check(sha(data) == host_report['exports'][key]['wav_sha256'], 'audio evidence mismatch ' + name)
        with wave.open(io.BytesIO(data)) as f:
            check(f.getcomptype() == 'NONE' and f.getnchannels() == 2 and f.getsampwidth() == 2
                  and f.getframerate() == host_report['sample_rate']
                  and f.getnframes() == host_report['stereo_frames_per_file'], 'WAV format mismatch ' + name)
        result['audio/' + name] = data
    return result


def verify(audio_dir):
    rev = git('rev-parse', 'HEAD').decode().strip()
    records = []
    python = sys.executable
    with tempfile.TemporaryDirectory(dir=WORK) as temporary:
        tmp = Path(temporary)
        src = tmp / 'source'
        with zipfile.ZipFile(io.BytesIO(archive(rev))) as z:
            inventory = members(z)
            z.extractall(src)
        check((src / 'tools/studio_release.py').read_bytes().replace(b'\r\n', b'\n') ==
              Path(__file__).read_bytes().replace(b'\r\n', b'\n'), 'commit the verifier before verify')
        check(re.search(r'(?m)^version\s*=\s*"' + re.escape(VERSION) + r'"', (src / 'moon.mod').read_text()),
              'source version mismatch')

        def run(cwd, *args):
            def clean(text):
                return text.replace(str(python), 'python').replace(str(tmp), '<temporary>').replace(
                    str(ROOT), '<project>').replace(str(Path.home()), '<home>')
            cmd = list(map(str, args))
            desc = clean(' '.join(cmd))
            print(desc, flush=True)
            p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, encoding='utf8', errors='replace')
            output = clean((p.stdout + '\n' + p.stderr).strip())
            if p.returncode:
                raise RuntimeError(desc + '\n' + output)
            records.append(dict(command=desc, cwd=cwd.relative_to(tmp).as_posix(),
                                status=p.returncode, output=output[-1800:]))
            return output

        run(src, 'git', 'init', '-q')
        versions = {'moon': run(src, 'moon', 'version', '--all'), 'node': run(src, 'node', '--version'),
                    'python': sys.version.split()[0]}
        run(src, 'moon', 'fmt', '--check')
        for target in ('js', 'wasm-gc'):
            run(src, 'moon', 'check', '--target', target, '--deny-warn')
            run(src, 'moon', 'test', '--target', target, '--deny-warn')
        interfaces = {n: (src / n).read_text(encoding='utf8') for n in inventory
                      if n.endswith('pkg.generated.mbti') and not n.startswith('integrations/')}
        expected_interfaces = {(PurePosixPath(p) / 'pkg.generated.mbti').as_posix() for p in PURE}
        expected_interfaces |= {n.replace('moon.pkg', 'pkg.generated.mbti') for n in inventory
                                if n.startswith('bridge') and n.endswith('/moon.pkg')}
        check(set(interfaces) == expected_interfaces, 'missing or extra public interface snapshot')
        run(src, 'moon', 'info', '--target', 'js')
        for name, contents in interfaces.items():
            check((src / name).read_text(encoding='utf8') == contents, 'stale interface ' + name)

        for build in ('tools/build.py', 'tools/build_studio.py'):
            run(src, python, '-B', build)
        product_bytes = {name: (src / 'artifacts' / name).read_bytes() for name in PRODUCTS}
        for name, data in product_bytes.items():
            check((OUT / name).read_bytes() == data, 'standalone differs from clean build ' + name)
        bindings = {
            'compat-0.2-browser.json': {'html_sha256': PRODUCTS[0], 'cli_sha256': PRODUCTS[1]},
            'compat-0.2-cli.json': {'standalone_sha256': PRODUCTS[1]},
            'compat-0.2-decimal.json': {'cli_sha256': PRODUCTS[1]},
            'compat-0.2-surge.json': {'cli_sha256': PRODUCTS[1]},
            'studio-browser.json': {'html_sha256': PRODUCTS[2], 'cli_sha256': PRODUCTS[3]},
            'studio-cli.json': {'studio_cli_sha256': PRODUCTS[3]},
            'bend-host.json': {'cli_sha256': PRODUCTS[3]},
            'song-stems.json': {'cli_sha256': PRODUCTS[3]},
            'midi-boundary.json': {'cli_sha256': PRODUCTS[3]},
        }
        for file, fields in bindings.items():
            evidence = json_file(src / 'evidence' / file)
            for field, name in fields.items():
                check(evidence[field] == sha(product_bytes[name]), file + ' stale for ' + name)
        for name in ('check_cli.py', 'check_decimal.py', 'check_studio.py', 'check_midi_boundary.py'):
            run(src, python, '-B', 'tools/' + name)

        run(src, 'moon', 'package')
        package = src / '_build/publish' / ('local-keytemper-' + VERSION + '.zip')
        pure_parents = {PurePosixPath(p) for p in PURE}
        expected = {'LICENSE', 'PACKAGE.md', 'moon.mod'}
        expected |= {n for n in inventory if PurePosixPath(n).parent in pure_parents and
                     (n.endswith('.mbt') or PurePosixPath(n).name in {'moon.pkg', 'pkg.generated.mbti'})}
        external = tmp / 'external'
        downstream = external / 'consumer'
        with zipfile.ZipFile(package) as z:
            actual = members(z)
            check(actual == expected, 'moon package inventory mismatch: ' + str(sorted(actual ^ expected)))
            for name in sorted(expected):
                check(z.read(name) == (src / name).read_bytes(), 'library content differs ' + name)
            z.extractall(external / 'package')
        downstream.mkdir()
        (external / 'moon.work').write_text('members = ["package", "consumer"]\n', encoding='utf8')
        (downstream / 'moon.mod').write_text(
            'name = "release/consumer"\nimport { "local/keytemper@' + VERSION + '" }\n', encoding='utf8')
        imports = ['"local/keytemper" @kt'] + ['"local/keytemper/' + p + '" @' + p for p in PURE if p]
        (downstream / 'moon.pkg').write_text('import {\n' + ',\n'.join(imports) + '\n} for "test"\n',
                                             encoding='utf8')
        (downstream / 'consumption_test.mbt').write_text(CONSUMER, encoding='utf8')
        for target in ('js', 'wasm-gc'):
            run(downstream, 'moon', 'test', '--target', target, '--deny-warn')

        # Count the tracked snapshot, without build outputs inserted by the verification.
        sizefile = tmp / 'size.json'
        run(src, python, '-B', 'tools/source_size.py', '--repo', ROOT, '--revision', rev, '--json', sizefile)
        size = json_file(sizefile)
        check(size['production_sloc'] >= 6000, 'production SLOC below the stated target')
        if 'evidence/size-current.json' in inventory:
            prior = json_file(src / 'evidence/size-current.json')
            for key in ('production_sloc', 'files', 'per_language', 'also_excluding_punctuation_only'):
                check(size[key] == prior[key], 'size-current.json disagrees on ' + key)
        audio = audio_files(json_file(src / 'evidence/render-host.json'), audio_dir)
        product_bytes[LIB] = package.read_bytes()
        artifact_hashes = {name: sha(data) for name, data in sorted(product_bytes.items())}
        report = dict(result='pass', version=VERSION, tested_commit=rev, toolchains=versions,
                      artifacts=artifact_hashes, audio={n: sha(b) for n, b in sorted(audio.items())},
                      evidence_bindings=bindings, package_files=sorted(expected), interfaces=sorted(interfaces),
                      production_size={k: size[k] for k in ('production_sloc', 'per_language',
                      'also_excluding_punctuation_only','per_component')}, downstream_targets=['js', 'wasm-gc'], commands=records)
        write(OUT / LIB, product_bytes[LIB])
        for name, data in audio.items():
            write(OUT / name, data)
        write(ROOT / REPORT, (json.dumps(report, indent=2, ensure_ascii=False) + '\n').encode())
    print('Verified', rev, LIB)


def seal():
    check(not git('status', '--porcelain').strip(), 'commit verified evidence and resolve working tree changes first')
    rev = git('rev-parse', 'HEAD').decode().strip()
    report = json_file(ROOT / REPORT)
    check(report['result'] == 'pass' and report['version'] == VERSION, 'missing matching verification')
    tested = report['tested_commit']
    subprocess.run(['git', 'merge-base', '--is-ancestor', tested, rev], cwd=ROOT, check=True)
    changed = set(git('diff', '--no-renames', '--name-only', '-z', tested, rev).decode().split('\0')) - {''}
    check(all(n.startswith(('docs/', 'evidence/')) or n == 'README.md' for n in changed),
          'implementation changed since verify: ' + str(sorted(changed)))
    # Key evidence is an input to verification; don't silently allow a later change to its claims.
    protected = {'evidence/' + n for n in report['evidence_bindings']} | {'evidence/render-host.json', 'evidence/size-current.json', 'docs/studio-licenses.txt'}
    check(not (changed & protected), 'verified evidence changed; rerun verify: ' + str(sorted(changed & protected)))
    check(set(report['artifacts']) == set(PRODUCTS) | {LIB}, 'verified artifact list incomplete')
    items = {n: (OUT / n).read_bytes() for n in report['artifacts']}
    for n, data in items.items():
        check(sha(data) == report['artifacts'][n], 'verified artifact changed ' + n)
    owned_audio = audio_files(json_file(ROOT / 'evidence/render-host.json'), OUT / 'audio')
    check(report['audio'] == {k: sha(v) for k, v in owned_audio.items()}, 'audio changed since verify')
    items.update(owned_audio)
    with zipfile.ZipFile(io.BytesIO(archive(rev))) as z:
        names = members(z)
        expected = set(git('ls-tree', '-r', '--name-only', '-z', rev).decode().split('\0')) - {''}
        check(names == expected, 'source archive and tracked tree differ')
        forbidden = {'.work', '_build', '.mooncache', '.mooncakes', 'node_modules', 'artifacts', '__pycache__', '.git'}
        check(not any(forbidden & set(PurePosixPath(n).parts) for n in names), 'build cache found in source archive')
        check(not any(n.lower().endswith(('.exe', '.dll', '.zip', '.whl', '.sf2', '.wav', '.pyc')) for n in names),
              'unexpected binary in source archive')
        music = {n for n in names if n.lower().endswith(('.mid', '.midi', '.scl', '.kbm', '.syx'))}
        check(music == {'examples/' + n for n in EXAMPLES}, 'missing original example or unexpected outside score')
        contents = {n: z.read(n) for n in sorted(names)}
    items[SOURCE] = zip_bytes(contents)
    for n, data in contents.items():
        if n in ('README.md', 'LICENSE', 'PACKAGE.md') or n.startswith(('docs/', 'evidence/', 'examples/', 'licenses/')):
            items[n] = data
    items['使用说明.txt'] = ('解压后用桌面 Edge 打开 KeyTemper-Studio.html，点击“生成试听 WAV”，再点播放。\n'
                        '在“调律”菜单切换十二平均律和 31 平均律；audio 目录有两份独立软音源的对照录音。\n'
                        'README.md 介绍命令行，docs/studio-results.txt 说明代码统计和实测范围。\n'
                        '完整源码和六个包的纯 MoonBit 库各有一个 ZIP。\n'
                        '本地 Git 提交 ' + rev + '\n').encode()
    items['SHA256SUMS.txt'] = checksums(items)
    offline = zip_bytes(items)
    write(OUT / SOURCE, items[SOURCE])
    write(OUT / KIT, offline)
    # The external manifest enumerates only the neighboring deliverables.
    outer = {n: items[n] for n in (*PRODUCTS, LIB, SOURCE, *owned_audio)}
    outer[KIT] = offline
    write(OUT / 'SHA256SUMS.txt', checksums(outer))
    print('Sealed', rev, KIT, sha(offline))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    verify_args = sub.add_parser('verify', help='build, test and verify the committed snapshot')
    verify_args.add_argument('--audio-dir', type=Path, default=WORK / 'render-audio',
                             help='folder containing both measured MoonSynth WAV files')
    sub.add_parser('seal', help='write deterministic local archives of a verified checkout')
    args = parser.parse_args()
    if not __debug__ or os.environ.get('PYTHONOPTIMIZE'):
        raise SystemExit('Enable Python assertions for verification scripts')
    WORK.mkdir(exist_ok=True)
    OUT.mkdir(exist_ok=True)
    if args.command == 'verify':
        verify(args.audio_dir)
    else:
        seal()


if __name__ == '__main__':
    main()
