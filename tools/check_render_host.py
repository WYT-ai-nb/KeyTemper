"""Build an unpatched upstream MoonSynth and drive it using KeyTemper frequency tables.

Python/Node/MoonBit required. Fetch is opt-in; reference sources stay in .work.
The WAVs are generated from a short original note sequence (69,70,71,69 + chord).
"""
from pathlib import Path
from hashlib import sha256
import argparse, json, math, os, shutil, struct, subprocess, tempfile, urllib.request, wave, zipfile
ROOT=Path(__file__).resolve().parents[1]
REF='2f28c50de6bc288d8ce5f8979335c78ebd8aba32'
ZIPSHA='01995793123b313488a0616ec7e87c7f8382f5553ef345dbc6c2234c87696bff'
SCALES='d6fcc08f938cc2ad812b82f83e59e2b4070afdb7'
def copy_root(tmp):
    src=tmp/'keytemper';src.mkdir()
    # Exact local release core under its original module name, isolated from
    # any host-specific build flags and JavaScript bridges in the full repo.
    for f in ['moon.mod','moon.pkg','parser.mbt','tuning.mbt','LICENSE']:
        shutil.copy2(ROOT/f,src/f)
    shutil.copytree(ROOT/'render',src/'render')
    shutil.copytree(ROOT/'integrations/moonsynth',tmp/'adapter')
    return src
def checked(cmd,cwd):
    r=subprocess.run(cmd,cwd=cwd,text=True,encoding='utf8',errors='replace',capture_output=True)
    if r.returncode:raise RuntimeError(' '.join(map(str,cmd))+'\n'+r.stdout+r.stderr)
    return r.stdout.strip()
def samples(path):
    with wave.open(str(path),'rb') as w:
        assert (w.getnchannels(),w.getsampwidth(),w.getframerate(),w.getnframes())==(2,2,24000,5*18000)
        return [v[0]/32768 for v in struct.iter_unpack('<hh',w.readframes(w.getnframes()))]
def pitch(buf,sr):
    # Interpolated zero crossings across a steady region, no score information used.
    where=[k-buf[k]/(buf[k+1]-buf[k]) for k in range(len(buf)-1) if buf[k]<=0<buf[k+1]]
    assert len(where)>6
    return (len(where)-1)*sr/(where[-1]-where[0])
def projection(x,sr,hz):
    # Hann-window projection for checking distinct pitches during the final chord.
    n=len(x);c=0.;s=0.;total=0.
    for i,v in enumerate(x):
        w=0.5-0.5*math.cos(2*math.pi*i/(n-1));a=2*math.pi*hz*i/sr
        c+=v*w*math.cos(a);s+=v*w*math.sin(a);total+=w
    return 2*math.hypot(c,s)/total
def run(args):
    cache=ROOT/'.work/render-ref';cache.mkdir(parents=True,exist_ok=True)
    z=cache/'moonsynth.zip'
    if args.fetch and not z.exists():
        link='https://codeload.github.com/sdjm5/moonsynth/zip/'+REF
        req=urllib.request.Request(link,headers={'User-Agent':'KeyTemper-reference-check'})
        z.write_bytes(urllib.request.urlopen(req,timeout=60).read())
    if not z.exists() or sha256(z.read_bytes()).hexdigest()!=ZIPSHA:raise SystemExit('Missing or changed pinned archive; use --fetch')
    sample=ROOT/'.work'/('tuning-library-'+SCALES)/'tests/data'
    source=sample/'31edo.scl'; mapping=sample/'31edo_meantone.kbm'
    expected=['70fbcf5ea1cb73ff3b76bbbc1164c51048159ac77d5c7f62f2769aae65164855','a0042084e47b5b7c988e481bcee9966297e61080659f94ba1d56e9e44c350475']
    assert [sha256(p.read_bytes()).hexdigest() for p in [source,mapping]]==expected,'run tools/public_samples.py first'
    outputs=args.audio_dir.resolve();outputs.mkdir(parents=True,exist_ok=True)
    result={'upstream':'https://github.com/SDJM5/moonsynth','commit':REF,'archive_sha256':ZIPSHA,'source_unchanged':True,'sample_rate':24000,'stereo_frames_per_file':90000,'upstream_meantone_files_sha256':expected,
            'input_notes':[69,70,71,69],'last_chord':[69,70,71],'measurement':'interpolated rising zero crossings on 0.13–0.55 s of each isolated note; finite Hann projections on simultaneous chord','exports':{}}
    with tempfile.TemporaryDirectory(dir=cache) as d:
        tmp=Path(d);copy_root(tmp)
        with zipfile.ZipFile(z) as a:
            assert all(not n.startswith(('/','\\')) and '..' not in Path(n).parts for n in a.namelist())
            a.extractall(tmp)
        up=tmp/('moonsynth-'+REF)
        (tmp/'moon.work').write_text('members = ["keytemper","adapter","'+up.name+'"]\n',encoding='utf8')
        # Build only the optional adapter against the unmodified upstream src/lib package.
        # kernel is a device-specific Wasm exposure and is not required by this test.
        for target in ['js','wasm-gc']:
            checked(['moon','test','.','--target',target],tmp/'adapter')
        result['adapter_test_backends']=['js','wasm-gc']
        checked(['moon','build','probe','--target','js','--release'],tmp/'adapter')
        files=list(tmp.rglob('probe.js'))
        if len(files)!=1:raise RuntimeError(str(files))
        app=tmp/'probe.mjs';shutil.copyfile(files[0],app)
        driver=tmp/'run.mjs';driver.write_text("""import {render_moonsynth} from './probe.mjs';
import {readFileSync,writeFileSync} from 'node:fs';
const [s,k,out]=process.argv.slice(2);const b=render_moonsynth(readFileSync(s,'utf8'),k==='-'?'':readFileSync(k,'utf8'),k!=='-');
if(b.length!==360044)throw Error('adapter did not render the complete score');writeFileSync(out,b);
""",encoding='utf8')
        for name,s,k,hz in [('equal',ROOT/'examples/equal.scl','-',[440*2**(d/12) for d in [0,1,2,0]]),
                ('meantone31',source,mapping,[440*2**(d/31) for d in [0,3,5,0]])]:
            file=outputs/('MoonSynth-'+name+'.wav')
            checked(['node',str(driver),str(s),str(k),str(file)],tmp)
            x=samples(file); measured=[]
            for i,want in enumerate(hz):
                f=pitch(x[i*18000+3200:i*18000+13200],24000);assert abs(f-want)<.12,(name,i,f,want)
                measured.append(f)
            chord=x[4*18000+3200:4*18000+13200]
            levels=[projection(chord,24000,w) for w in hz[:3]]
            assert min(levels)>.035,(name,levels)
            result['exports'][name]=dict(expected_hz=hz,measured_hz=measured,chord_magnitudes=levels,wav_sha256=sha256(file.read_bytes()).hexdigest())
    result['result']='pass'
    args.report.parent.mkdir(parents=True,exist_ok=True);args.report.write_bytes((json.dumps(result,indent=2)+'\n').encode());print(json.dumps(result['exports']))
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--fetch',action='store_true');p.add_argument('--audio-dir',type=Path,default=ROOT/'.work/render-audio');p.add_argument('--report',type=Path,default=ROOT/'evidence/render-host.json');run(p.parse_args())
