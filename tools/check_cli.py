"""Exercise the relocated distribution, including error exits and file decoding."""
from pathlib import Path
import argparse, csv, hashlib, io, json, math, shutil, subprocess, tempfile
R=Path(__file__).resolve().parents[1]
def test(cli):
    (R/'.work').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=R/'.work') as t:
        tmp=Path(t).resolve();app=tmp/'renamed.mjs';shutil.copy(cli,app);s=tmp/'demo.scl';k=tmp/'map.kbm'
        def run(*args,good=True):
            p=subprocess.run(['node','--permission','--allow-fs-read='+str(tmp),str(app),*map(str,args)],cwd=tmp,capture_output=True,encoding='utf8',check=False)
            if good:assert p.returncode==0 and not p.stderr,p
            else:assert p.returncode==2 and not p.stdout and 'KeyTemper' in p.stderr,p
            return p.stdout
        assert '--json' in run('--help')
        shutil.copy(R/'examples/equal.scl',s);r=json.loads(run(s));assert len(r['hz'])==128 and all(math.isclose(f,440*2**((n-69)/12),rel_tol=2e-14) for n,f in enumerate(r['hz']))
        shutil.copy(R/'examples/just-five.scl',s);shutil.copy(R/'examples/white-keys.kbm',k);rr=json.loads(run(s,k));rows=list(csv.DictReader(io.StringIO(run('--csv',s,k))))
        assert len(rows)==128 and all(int(x['midi'])==n and x['mapped']==str(f is not None).lower() and (float(x['hz'])==f if f else x['hz']=='') for n,(x,f) in enumerate(zip(rows,rr['hz'])))
        for arg in [('--bad',s),(),(tmp,),('missing.scl',),(s,k,'extra')]:run(*arg,good=False)
        for raw in [b'bad',b'bad\x00data',b'x'*(1048576+1),b'bad\n1\n1/0',b'empty\n0\n']:s.write_bytes(raw);run(s,good=False)
        s.write_bytes(b'caf\xe9\n1\n2/1\n');assert json.loads(run(s))['description']=='café'
        s.write_bytes(b'\xef\xbb\xbfspace\n1\n2/1\n');assert json.loads(run(s))['description']=='space'
        k.write_text('1\n0\n127\n60\n69\n440\n1\nx\n');run(s,k,good=False)
        script=tmp/'import.mjs';script.write_text("import {table,asCsv} from './renamed.mjs';const a=table('scale\\n1\\n2/1');if(a.hz[69]!==440||asCsv(a).split('\\n').length!==130)process.exit(3);")
        subprocess.run(['node','--permission','--allow-fs-read='+str(tmp),str(script)],cwd=tmp,check=True)
        return {'status':'pass','node':subprocess.check_output(['node','--version'],text=True).strip(),'standalone_sha256':hashlib.sha256(app.read_bytes()).hexdigest(),'error_cases':11,'keys_checked_per_format':128,'checks':['relocated CLI and ESM import','runtime can only read temporary directory','all 12-TET frequencies analytically checked','CSV vs JSON including holes','malformed inputs have exit 2 and empty stdout','UTF-8 BOM and Latin-1']}
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--cli',type=Path,default=R/'artifacts/KeyTemper.mjs');a.add_argument('--report',type=Path);v=a.parse_args()
    s=test(v.cli);print('PASS relocated CLI')
    if v.report:v.report.write_bytes((json.dumps(s,indent=2)+'\n').encode())
