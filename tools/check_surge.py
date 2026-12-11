"""Compare every key with the unmodified header-only Surge reference. No network."""
from pathlib import Path
from hashlib import sha256
import argparse, json, math, subprocess
from public_samples import SHA,SURGE,FOLDER
R=Path(__file__).resolve().parents[1]
def digest(p):return sha256(p.read_bytes()).hexdigest()
def test(oracle,cli):
    cache=R/'.work'; upstream=cache/('tuning-library-'+SHA); ex=upstream/'tests/data'
    cases=[('surge-factory',cache/'factory.scl',cache/'factory.kbm'),
           ('31edo-meantone',ex/'31edo.scl',ex/'31edo_meantone.kbm'),
           ('17edt-3to1',ex/'ED3-17.scl',ex/'empty-note69.kbm'),
           ('17ed4-4to1',ex/'ED4-17.scl',ex/'empty-note69.kbm'),
           ('12-whitekeys',ex/'12-intune.scl',ex/'mapping-whitekeys-c261.kbm'),
           ('12-shuffle',ex/'12-shuffled.scl',None),
           ('five-step-holes',R/'examples/just-five.scl',R/'examples/white-keys.kbm'),
           ('default-12',R/'examples/equal.scl',None)]
    out=[]
    for label,s,k in cases:
        args=[str(s)]+([str(k)] if k else [])
        native=subprocess.check_output([str(oracle.resolve()),*args],text=True).splitlines()
        kt=json.loads(subprocess.check_output(['node',str(cli),'--json',*args],encoding='utf8'))
        assert len(native)==len(kt['hz'])==128
        diffs=[]
        for i,(want,got) in enumerate(zip(native,kt['hz'])):
            if want=='x':assert got is None,(label,i,want,got)
            else:
                ref=float(want)
                assert got is not None and math.isclose(got,ref,rel_tol=2e-11,abs_tol=0),(label,i,want,got)
                diffs.append(abs(got-ref)/ref)
        out.append(dict(case=label,scl=s.name,scl_sha256=digest(s),kbm=k.name if k else None,kbm_sha256=digest(k) if k else None,
                        mapped=len(diffs),silent=128-len(diffs),max_relative_error=max(diffs),reference_midi=kt['referenceMidi'],anchor_hz=kt['referenceHz']))
    # In this published counterexample, the formal repeat advances seven degrees of a
    # 12-step scale. Compare both executables independently to the format-based formula.
    scale=ex/'12-intune.scl';mapping=ex/'mapping-whitekeys-a440.kbm'
    x=json.loads(subprocess.check_output(['node',str(cli),str(scale),str(mapping)]))['hz']
    y=subprocess.check_output([str(oracle.resolve()),str(scale),str(mapping)],text=True).splitlines()
    slots=[0,None,1,None,2,3,None,4,None,5,None,6];different=[];silent=0
    for n,(v,w) in enumerate(zip(x,y)):
        cycle,slot=divmod(n-60,12);d=slots[slot]
        if d is None:assert v is None and w=='x';silent+=1;continue
        expected=440*2**((7*cycle+d-5)/12)
        assert math.isclose(v,expected,rel_tol=2e-14) and w!='x',(n,v,w,expected)
        if not math.isclose(v,float(w),rel_tol=2e-11):different.append(n)
    assert len(x)==len(y)==128 and len(different)==68 and silent==53
    contrary={'mapping':mapping.name,'mapping_sha256':digest(mapping),'scl_sha256':digest(scale),'different_keys':different,'matching_silent_keys':silent,'key0_project':x[0],'key0_cpp':float(y[0]),'criterion':'one 12-key repeat advances 7 scale degrees per Scala format; direct 12-ET analytic model agrees on all 128 slots. Scala executable not used.'}
    return dict(known_reference_divergence=contrary,status='pass',surge_tuning_library=SHA,reference_headers={p.name:digest(p) for p in sorted((upstream/'include').glob('*.h'))},
                factory_content_revision=SURGE,factory_dir=FOLDER,reference='Original Surge C++ headers; original thin test driver outputs frequencyForMidiNote iff isMidiNoteMapped.',cli_sha256=digest(cli),
                comparison='128 keys per case, identical mapped status, max relative error <= 2e-11, zero absolute tolerance; these full-range inputs are within shared semantics.',
                total_keys=len(out)*128,cases=out)
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--oracle',type=Path,required=True);a.add_argument('--cli',type=Path,default=R/'artifacts/KeyTemper.mjs');a.add_argument('--report',type=Path);v=a.parse_args()
    ans=test(v.oracle,v.cli);print('PASS',ans['total_keys'],'Surge comparisons');s=json.dumps(ans,ensure_ascii=False,indent=2)+'\n'
    if v.report:v.report.write_bytes(s.encode())
