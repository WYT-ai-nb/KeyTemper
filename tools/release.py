"""Verify a clean checkout and pack release files locally. No publishing or network."""
from pathlib import Path
import argparse, hashlib, io, json, shutil, subprocess, sys, tempfile, zipfile
R=Path(__file__).resolve().parents[1];OUT=R/'artifacts';WORK=R/'.work'
LIB='KeyTemper-0.1.0-moonbit.zip';SOURCE='KeyTemper-0.1.0-source.zip';KIT='KeyTemper-0.1.0-offline.zip'
FILES={'moon.mod','moon.pkg','LICENSE','PACKAGE.md','parser.mbt','tuning.mbt','parser_test.mbt','tuning_wbtest.mbt','pkg.generated.mbti'}
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def git(*args):return subprocess.check_output(['git',*args],cwd=R).decode().strip()
def obj(p):return json.loads(p.read_text(encoding='utf8'))
def snapshot(sha):return subprocess.check_output(['git','archive','--format=zip',sha],cwd=R)
def verify():
    sha=git('rev-parse','HEAD');log=[]
    def run(cwd,*args):
        p=subprocess.run(args,cwd=cwd,capture_output=True,text=True,encoding='utf8',errors='replace')
        desc=' '.join(map(str,args)).replace(sys.executable,'python')
        output=(p.stdout+'\n'+p.stderr).strip().replace(str(cwd),'<cwd>').replace(str(Path.home()),'<home>')
        log.append({'command':desc,'exit':p.returncode,'output':output})
        if p.returncode:raise RuntimeError(desc+'\n'+output)
    with tempfile.TemporaryDirectory(dir=WORK) as td:
        tmp=Path(td);src=tmp/'source'
        with zipfile.ZipFile(io.BytesIO(snapshot(sha))) as z:z.extractall(src)
        run(src,'git','init','-q')
        run(src,'moon','fmt','--check')
        for target in ['js','wasm-gc']:
            run(src,'moon','check','--target',target,'--deny-warn')
            run(src,'moon','test','--target',target,'--deny-warn')
        run(src,'moon','info')
        for name in ['pkg.generated.mbti','bridge/pkg.generated.mbti']:
            assert (src/name).read_text(encoding='utf8')==(R/name).read_text(encoding='utf8'),name
        run(src,sys.executable,'-B','tools/build.py')
        for name in ['KeyTemper.html','KeyTemper.mjs']:
            assert (src/'artifacts'/name).read_bytes()==(OUT/name).read_bytes(),name
        assert obj(src/'evidence/browser.json')['html_sha256']==digest(OUT/'KeyTemper.html')
        assert all(obj(src/'evidence'/f)[field]==digest(OUT/'KeyTemper.mjs') for f,field in [('decimal.json','cli_sha256'),('browser.json','cli_sha256'),('cli.json','standalone_sha256'),('surge.json','cli_sha256')])
        assert obj(src/'evidence/scala-archive.json')['parser_sha256']==hashlib.sha256((src/'parser.mbt').read_bytes().replace(b'\r\n',b'\n')).hexdigest()
        run(src,sys.executable,'-B','tools/check_cli.py')
        run(src,sys.executable,'-B','tools/check_decimal.py')
        run(src,'moon','package')
        package=src/'_build/publish/local-keytemper-0.1.0.zip'
        ext=tmp/'external';ext.mkdir()
        with zipfile.ZipFile(package) as z:
            assert z.testzip() is None and set(z.namelist())==FILES,z.namelist()
            for name in FILES:assert z.read(name)==(src/name).read_bytes(),name
            z.extractall(ext/'package')
        user=ext/'consumer';user.mkdir()
        (ext/'moon.work').write_text('members = ["package", "consumer"]\n')
        (user/'moon.mod').write_text('name = "tester/downstream"\nimport { "local/keytemper@0.1.0" }\n')
        (user/'moon.pkg').write_text('import { "local/keytemper" @kt } for "test"\n')
        (user/'use_test.mbt').write_text('test "checked consumer uses only the extracted exact library package" {\n let s=@kt.parse_scl("Two steps\\n2\\n600.0\\n2/1")\n let a=@kt.tuning_table(s,@kt.default_mapping())\n assert_eq(a[69],Some(440.0))\n let k=@kt.parse_kbm("2\\n0\\n127\\n60\\n60\\n220\\n2\\n0")\n let b=@kt.tuning_table(s,k)\n assert_eq(b[60],Some(220.0))\n assert_eq(b[61],None)\n assert_eq(b[62],Some(440.0))\n}\n')
        for t in ['js','wasm-gc']:run(user,'moon','test','--target',t,'--deny-warn')
        shutil.copyfile(package,OUT/LIB)
    report={'result':'pass','tested_commit':sha,'moon':git_version_moon(),'node':subprocess.check_output(['node','-v'],text=True).strip(),'python':sys.version.split()[0],'commands':log,'library_files':sorted(FILES),'artifacts':{n:digest(OUT/n) for n in [LIB,'KeyTemper.html','KeyTemper.mjs']}}
    (R/'evidence/release.json').write_bytes((json.dumps(report,ensure_ascii=False,indent=2)+'\n').encode())
    print('PASS clean build and downstream',sha,len(log),'commands')
def git_version_moon():
    return subprocess.check_output(['moon','version','--all'],text=True,encoding='utf8').replace(str(Path.home()),'<home>').strip()
def seal():
    assert not git('status','--porcelain'),'seal a clean committed tree'
    rev=git('rev-parse','HEAD');report=obj(R/'evidence/release.json');assert report['result']=='pass'
    assert all(s.startswith(('docs/','evidence/')) or s in ['README.md','HANDOFF.md'] for s in git('diff','--name-only',report['tested_commit'],rev).splitlines()),'source changed after clean validation'
    for name,d in report['artifacts'].items():assert digest(OUT/name)==d,name
    (OUT/SOURCE).write_bytes(snapshot(rev))
    with zipfile.ZipFile(OUT/SOURCE) as z:
        assert z.testzip() is None
        files=[n for n in z.namelist() if not n.endswith('/')]
        assert set(files)==set(git('ls-files').splitlines())
        assert all(not n.startswith(('.work/','_build/','artifacts/')) and not n.endswith(('.exe','.whl')) for n in files)
        assert set(n for n in files if n.endswith(('.scl','.kbm')))=={'examples/equal.scl','examples/just-five.scl','examples/white-keys.kbm'}
    bundle={n:(OUT/n).read_bytes() for n in ['KeyTemper.html','KeyTemper.mjs',LIB,SOURCE]}
    bundle.update({str(p.relative_to(R)).replace('\\','/'):p.read_bytes() for p in sorted((R/'examples').iterdir()) if p.is_file()})
    bundle['使用说明.txt']=('先解压，双击 KeyTemper.html；建议用桌面 Edge。打开即可试听内置音阶。\n命令行示例：node KeyTemper.mjs --csv examples/just-five.scl examples/white-keys.kbm\n源码包内 README.md 和 docs/review.md 说明已测范围、差异及本地申报自查。\n本地提交 '+rev+'\n').encode()
    manifest=''.join(hashlib.sha256(v).hexdigest()+'  '+n+'\n' for n,v in sorted(bundle.items()));bundle['SHA256SUMS.txt']=manifest.encode()
    with zipfile.ZipFile(OUT/KIT,'w') as z:
        for n,b in sorted(bundle.items()):
            entry=zipfile.ZipInfo(n,(2026,12,11,0,0,0));entry.create_system=3;entry.external_attr=0o100644<<16;z.writestr(entry,b,compress_type=zipfile.ZIP_DEFLATED,compresslevel=6)
    with zipfile.ZipFile(OUT/KIT) as z:
        assert z.testzip() is None and all(z.read(n)==b for n,b in bundle.items())
    (OUT/'SHA256SUMS.txt').write_bytes((manifest+digest(OUT/KIT)+'  '+KIT+'\n').encode())
    print('SEALED',rev,digest(OUT/KIT))
if __name__=='__main__':
    if '0.1.0' not in (R/'moon.mod').read_text(encoding='utf8'):
        raise SystemExit('This historical release script targets v0.1.0-local. Use tools/studio_release.py for Studio 0.2.')
    if not __debug__:raise SystemExit('Do not disable Python assertions')
    p=argparse.ArgumentParser();p.add_argument('command',choices=['verify','seal']);args=p.parse_args()
    WORK.mkdir(exist_ok=True);OUT.mkdir(exist_ok=True)
    if args.command=='verify':verify()
    else:seal()
