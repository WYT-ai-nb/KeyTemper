"""Measure *audio* emitted by installed Java 8 Gervill from ordinary retuned SMFs.
No MIDI port or network. Requires a preinstalled GM bank and JRE with Nashorn.
Raw DLS/SF2, upstream programs and their audio remain outside distributable files.
"""
from pathlib import Path
from hashlib import sha256
import argparse, json, math, os, shutil, struct, subprocess, tempfile, wave
R=Path(__file__).resolve().parents[1]
def fixture(dest,keys):
    def vlq(n):
        out=[n&127];n>>=7
        while n:out.append((n&127)|128);n>>=7
        return bytes(reversed(out))
    # GM ocarina, no modulation, no drums; two seconds per held note
    # then 500 ms between attacks. No pitch wheels in original MIDI.
    track=bytearray.fromhex('00 ff 51 03 07 a1 20 00 c0 4f')
    for i,key in enumerate(keys):
        track+=vlq(96 if i else 0)+bytes([0x90,key,96])+vlq(384)+bytes([0x80,key,0])
    track+=bytes.fromhex('00 ff 2f 00')
    dest.write_bytes(b'MThd'+struct.pack('>IHHH',6,0,1,96)+b'MTrk'+struct.pack('>I',len(track))+track)
def audio(path):
    with wave.open(str(path),'rb') as w:
        assert (w.getsampwidth(),w.getframerate(),w.getnchannels())==(2,44100,1)
        return [x[0]/32768 for x in struct.iter_unpack('<h',w.readframes(w.getnframes()))]
def detect(x,sr):
    # Independent delay estimator with bounded first strong autocorrelation peak.
    # No use of MIDI bytes or expected pitch. Candidate band is shared by all notes.
    avg=sum(x)/len(x);v=[a-avg for a in x];rms=math.sqrt(sum(a*a for a in v)/len(v))
    if rms<0.003:raise ValueError('steady section too quiet: '+str(rms))
    # Use every other sample pair for scoring, preserving the original delay grid.
    lo=int(sr/700);hi=int(sr/300)+1;rs=[]
    for lag in range(lo-1,hi+2):
        a=v[0:len(v)-lag:2];b=v[lag::2]
        den=math.sqrt(sum(w*w for w in a)*sum(w*w for w in b))
        rs.append(sum(m*n for m,n in zip(a,b))/den)
    best=max(range(1,len(rs)-1),key=lambda k:rs[k]);q=rs[best]
    # Choose earliest near-best local maximum, avoiding a doubled period.
    for k in range(1,len(rs)-1):
        if rs[k]>=q-0.006 and rs[k]>=rs[k-1] and rs[k]>rs[k+1]:
            best=k;break
    a,b,c=rs[best-1:best+2];den=a+c-2*b
    if b<.90 or den>=0:raise ValueError('no stable autocorrelation peak '+str(b))
    d=(a-c)/(2*den)
    if abs(d)>.55:raise ValueError('nonlocal autocorrelation peak')
    return sr/(lo-1+best+d),b
def path_to_jjs(user):
    if user:return user.resolve(strict=True)
    cand=shutil.which('jjs') or os.environ.get('JJS')
    for p in ([cand] if cand else [])+[r'D:\RT-ThreadStudio\jre\bin\jjs.exe',r'D:\MATLAB\sys\java\jre\win64\jre\bin\jjs.exe']:
        if Path(p).is_file():return Path(p)
    raise SystemExit('Specify --jjs for a local Java 8 runtime; none found')
def main(args):
    jjs=path_to_jjs(args.jjs);bank=args.soundbank.resolve(strict=True);keys=[69,70,71]
    work=R/'.work';work.mkdir(exist_ok=True);result={'engine_test':'Original Studio bend output read by Java MidiSystem.getSequence and sent to an offline Gervill Receiver; no hardware devices.','command':'bend','cli_sha256':sha256(args.cli.read_bytes()).hexdigest(),'bank_sha256':sha256(bank.read_bytes()).hexdigest(),'bank_filename':bank.name,'program_zero_based':79,'patch_choice':'The stock GM lead 1 (square) patch gave about +8.02 cents at the equal-tempered A4 in a preliminary run and failed the 8-cent absolute gate. Ocarina met the same gate. Different GM samples can have pitch offsets; the primary test compares within-key retuning deltas, not the universal accuracy of this SoundBank.','keys':keys,'capture':'Waveforms generated for this check, not redistributed. Three disjoint steady sections per key, normalized autocorrelation on PCM.','runs':{}}
    with tempfile.TemporaryDirectory(dir=work) as d:
        tmp=Path(d);src=tmp/'score.mid';fixture(src,keys);result['input_smf_sha256']=sha256(src.read_bytes()).hexdigest()
        for name,scl,kbm in [('equal','equal.scl',None),('meantone31','studio31.scl','studio31.kbm')]:
            mid=tmp/(name+'.mid');wav=tmp/(name+'.wav')
            cmd=['node',str(args.cli.resolve()),'bend',str(src),'--scl',str(R/'examples'/scl),'--out',str(mid)]
            if kbm:cmd.extend(['--kbm',str(R/'examples'/kbm)])
            subprocess.run(cmd,check=True,stdout=subprocess.DEVNULL)
            home=tmp/'jre-user';home.mkdir(exist_ok=True)
            proc=subprocess.run([str(jjs),'-J-Djava.awt.headless=true','-J-Duser.home='+str(home),'-J-Djava.io.tmpdir='+str(tmp),str(R/'tools/check_bend_host.js'),'--',str(mid),str(bank),str(wav)],check=True,text=True,capture_output=True,timeout=45)
            report=json.loads(proc.stdout);assert report['engine']=='Gervill' and report['events']['noteOn']==3 and 79 in report['events']['programs'],report
            expected=[440*2**(d/12) for d in [0,1,2]] if name=='equal' else [440*2**(d/31) for d in [0,3,5]]
            x=audio(wav);notes=[]
            for i,want in enumerate(expected):
                # Accommodate receiver latency and patch attack; all windows are inside a 2s gate.
                found=[detect(x[round(44100*(2.5*i+t)):round(44100*(2.5*i+t+.25))],44100) for t in [.45,.95,1.45]]
                f=sorted(a for a,_ in found)[1];errors=[1200*math.log2(a/want) for a,_ in found]
                if max(errors)-min(errors)>3.0:raise AssertionError(('unstable patch',name,i,found))
                if max(abs(c) for c in errors)>8.0:raise AssertionError(('bank pitch error exceeds 8 cents',name,i,want,found,errors))
                notes.append(dict(key=keys[i],expected_hz=want,median_pcm_hz=f,steady_windows_hz=[a for a,_ in found],lowest_correlation=min(b for _,b in found),error_cents=errors))
            result['runs'][name]={'receiver':report,'smf_sha256':sha256(mid.read_bytes()).hexdigest(),'notes':notes}
        shifts=[]
        for i,key in enumerate(keys):
            a=result['runs']['equal']['notes'][i];b=result['runs']['meantone31']['notes'][i]
            exp=1200*math.log2(b['expected_hz']/a['expected_hz']);actual=1200*math.log2(b['median_pcm_hz']/a['median_pcm_hz'])
            assert abs(exp-actual)<1.25,(key,actual,exp)
            shifts.append({'key':key,'predicted_cents':exp,'measured_cents':actual})
        result['measured_retune_deltas']=shifts;result['result']='pass'
    args.report.parent.mkdir(parents=True,exist_ok=True);args.report.write_bytes((json.dumps(result,indent=2)+'\n').encode());print(json.dumps(shifts))
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--jjs',type=Path);p.add_argument('--soundbank',type=Path,default=Path(os.environ.get('WINDIR',r'C:\Windows'))/'System32/drivers/gm.dls');p.add_argument('--cli',type=Path,default=R/'artifacts/KeyTemper-Studio.mjs');p.add_argument('--report',type=Path,default=R/'evidence/bend-host.json');main(p.parse_args())
