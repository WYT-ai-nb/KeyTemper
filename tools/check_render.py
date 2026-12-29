"""Independent PCM and RIFF checks for the production MoonBit bridges.

Run after moon build bridge_render --target js --release. Python stdlib+Node;
no Web Audio, microphone, SciPy or external decoder required.
"""
from pathlib import Path
import argparse, hashlib, json, math, random, shutil, struct, subprocess, tempfile, wave
R=Path(__file__).resolve().parents[1]
def make_riff(rate,channels,values,extra=False):
    data=struct.pack('<'+'h'*len(values),*values)
    fmt=struct.pack('<HHIIHH',65534 if extra else 1,channels,rate,2*rate*channels,2*channels,16)
    if extra:
        fmt+=struct.pack('<HHI',22,16,3 if channels==2 else 4)+bytes.fromhex('0100000000001000800000aa00389b71')
    def chunk(kind,content):
        return kind+struct.pack('<I',len(content))+content+b'\0'*(len(content)%2)
    b=b'WAVE'+(chunk(b'JUNK',b'foo') if extra else b'')+chunk(b'fmt ',fmt)+chunk(b'data',data)
    return b'RIFF'+struct.pack('<I',len(b))+b
def normalize(path):
    with wave.open(str(path),'rb') as w:
        assert (w.getframerate(),w.getnchannels(),w.getsampwidth())==(24000,2,2)
        return list(struct.iter_unpack('<hh',w.readframes(w.getnframes())))
def cycles(x,rate):
    points=[i-x[i]/(x[i+1]-x[i]) for i in range(len(x)-1) if x[i]<=0<x[i+1]]
    return (len(points)-1)*rate/(points[-1]-points[0])
def run(args):
    work=R/'.work';work.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as td:
        d=Path(td)
        shutil.copyfile(args.bridge,d/'engine.mjs')
        vals=[round(3000+13000*math.sin(2*math.pi*i*337.5/16000)) for i in range(96000)]
        secondary=[v//2-500 for v in vals]
        (d/'ref.wav').write_bytes(make_riff(16000,2,[v for ab in zip(vals,secondary) for v in ab],True))
        (d/'invalid.wav').write_bytes(b'RIFF'+b'\xff'*4+b'WAVE')
        (d/'s.scl').write_bytes((R/'examples/equal.scl').read_bytes())
        js="""import fs from 'node:fs';import assert from 'node:assert/strict';import {render_wav,wav_info,wav_tone} from './engine.mjs';
const s=fs.readFileSync('s.scl','utf8'),sample_rate=24000;
const notes=[{key:69,start_seconds:.05,end_seconds:.5,velocity:105,pan:-1},{key:71,start_seconds:.55,end_seconds:1,velocity:95,pan:1}];
const config={sample_rate,release:.0625,notes};
for(const shape of ['sine','triangle','saw','square']) fs.writeFileSync(shape+'.wav',render_wav(s,'',false,JSON.stringify({...config,wave:shape})));
const r=fs.readFileSync('ref.wav');
const level=JSON.parse(wav_info(r,1234,7530));const tone=JSON.parse(wav_tone(r,0,-1,1,90,1200));
for(const args of [[r,-1,0],[r,1,1000000],[fs.readFileSync('invalid.wav'),0,-1]]) assert.throws(()=>wav_info(...args));
for(const a of [[r,0,-1,2,80,200],[r,0,-1,1,1200,30],[r,0,-1,1,10,6000]]) assert.throws(()=>wav_tone(...a));
for(const delta of [{notes:[{...notes[0],start_seconds:-1}]},{sample_rate:1},{wave:'noise'},{attack:15},{notes:[{...notes[0],key:128}]},{duration_seconds:1799}])assert.throws(()=>render_wav(s,'',false,JSON.stringify({...config,...delta})));
assert.throws(()=>render_wav(s,'',false,'{"notes":[],"notes":[]}'));
// Count the root object as level one, including any unknown metadata.
// Quotes, backslashes and delimiters in a string must not affect depth.
const metadata=String.fromCharCode(34,92)+'[{'.repeat(20);
const nested=n=>JSON.stringify({...config,metadata,extra:Array.from({length:n}).reduce(v=>[v],{})});
assert.doesNotThrow(()=>render_wav(s,'',false,nested(10)));
assert.throws(()=>render_wav(s,'',false,nested(11)),/malformed or duplicate-key score JSON/);
fs.writeFileSync('result.json',JSON.stringify({level,tone}));
"""
        (d/'test.mjs').write_text(js,encoding='utf8')
        subprocess.run(['node','test.mjs'],cwd=d,check=True)
        measures=json.loads((d/'result.json').read_bytes());levels=measures['level'];tone=measures['tone']
        assert levels['extensible'] and levels['ancillary_chunks']==1 and levels['sample_rate']==16000
        assert tone['status']=='pitched' and abs(tone['hz']-337.5)<.2 and tone['frames_used']==65536 and tone['first_used']==(len(vals)-65536)//2
        for channel,v in enumerate([vals,secondary]):
            window=v[1234:1234+7530];l=levels['levels'][channel]
            assert l['minimum']==min(window) and l['maximum']==max(window)
            assert abs(l['mean']-sum(window)/len(window)/32768)<1e-14
            assert abs(l['rms']-math.sqrt(sum(x*x for x in window)/len(window))/32768)<1e-14
            assert l['peak_frame']==1234+max(range(len(window)),key=lambda i:abs(window[i]))
        exports={}
        for shape in ['sine','triangle','saw','square']:
            x=normalize(d/(shape+'.wav'))
            assert len(x)==25500
            assert not any(a or b for a,b in x[:1200])
            assert not any(b for a,b in x[3000:10000])
            assert not any(a for a,b in x[15500:21500])
            found=[cycles([s[c] for s in x[start:end]],24000) for c,start,end in [(0,3000,10000),(1,15500,21500)]]
            # Discontinuous waveforms produce small deterministic crossing jitter.
            assert abs(found[0]-440)<.25 and abs(found[1]-493.883301)<.25,(shape,found)
            exports[shape]=found
        result={'result':'pass','bridge_sha256':hashlib.sha256(args.bridge.read_bytes()).hexdigest(),'independent_tools':['Python wave/struct and crossing interpolation','algorithmic extensible stereo WAVE with odd padded JUNK','arithmetic integer PCM statistics'],'absolute_peak_and_rms_tolerance':1e-14,'tone_input_hz':337.5,'tone_measured_hz':tone['hz'],'tone_frames_used':tone['frames_used'],'waveform_pitches_hz':exports,'malformed_cases':14}
        args.report.parent.mkdir(parents=True,exist_ok=True);args.report.write_bytes((json.dumps(result,indent=2)+'\n').encode());print(json.dumps(result))
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--bridge',type=Path,default=R/'_build/js/release/build/bridge_render/bridge_render.js');a.add_argument('--report',type=Path,default=R/'evidence/render.json');run(a.parse_args())
