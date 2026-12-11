"""Check MIDI pitch-track output against Mido event decoding plus an independent tick sweep."""
from pathlib import Path
import argparse,bisect,collections,hashlib,itertools,json,math,shutil,subprocess,tempfile
import check_smf
R=Path(__file__).resolve().parents[1]
RUNNER="""import {readFileSync,writeFileSync} from 'node:fs';import{pitch_segments}from './pitch.mjs';
const [s,out,mode]=process.argv.slice(2);const custom=mode==='custom';const data=new Uint8Array(readFileSync(s));
const scale=custom?'Ratios\\n2\\n3/2\\n2/1':'';
const map=custom?'2\\n0\\n127\\n69\\n69\\n440\\n2\\n0\\n1':'';
const r=pitch_segments(data,scale,map,custom,false);writeFileSync(out,r);"""
def harness(tmp):
 shutil.copy(R/'moon.mod',tmp/'moon.mod');shutil.copy(R/'moon.pkg',tmp/'moon.pkg')
 for name in ['parser.mbt','tuning.mbt']:shutil.copy(R/name,tmp/name)
 for sub in ['smf','bridge_pitch']:
  dest=tmp/sub;dest.mkdir();shutil.copy(R/sub/'moon.pkg',dest/'moon.pkg')
  for p in (R/sub).glob('*.mbt'):
   if not p.name.endswith('test.mbt'):shutil.copy(p,dest/p.name)
 subprocess.run(['moon','build','bridge_pitch','--target','js','--release','--deny-warn'],cwd=tmp,check=True)
 shutil.copy(next((tmp/'_build/js/release/build/bridge_pitch').glob('*.js')),tmp/'pitch.mjs')
 (tmp/'runner.mjs').write_text(RUNNER)
def control_sample(mido,p):
 m=mido.MidiFile(type=0,ticks_per_beat=240);t=m.add_track('wide-band test')
 for typ,data in [
 ('note_on',dict(note=70,velocity=72)),('control_change',dict(control=101,value=0)),
 ('control_change',dict(control=100,value=0)),('control_change',dict(control=6,value=24)),
 ('pitchwheel',dict(pitch=4096,time=120)),('control_change',dict(control=38,value=50,time=60)),
 ('control_change',dict(control=64,value=127)),('note_off',dict(note=70,time=60)),
 ('pitchwheel',dict(pitch=-8192,time=120)),('control_change',dict(control=64,value=0,time=120))]:
  t.append(mido.Message(typ,channel=0,**data))
 m.save(p)
def compare(mido,temp,path,custom):
 out=temp/'segments.json';subprocess.run(['node',str(temp/'runner.mjs'),str(path),str(out),'custom' if custom else 'equal'],check=True)
 kt=json.loads(out.read_text());assert 'error' not in kt,kt.get('error');m=mido.MidiFile(path);events=[]
 for tr,track in enumerate(m.tracks):
  t=0
  for j,e in enumerate(track):t+=e.time;events.append((t,tr,j,e))
 events.sort(key=lambda x:x[:3]);notes=[];pressed=collections.defaultdict(collections.deque);held=collections.defaultdict(list);pedal=collections.defaultdict(bool)
 tempos=[(0,0.,500000)];bends=[[(0,0.)] for _ in range(16)];sens=[2.]*16;semitones=[2]*16;cents=[0]*16;wheel=[0]*16
 selectors=[[127,127] for _ in range(16)];bend_events=0
 for tick,items in itertools.groupby(events,key=lambda v:v[0]):
  for _,tr,j,e in items:
   if e.type=='set_tempo':
    st,s0,old=tempos[-1];tempos.append((tick,s0+mido.tick2second(tick-st,m.ticks_per_beat,old),e.tempo))
   elif not e.is_meta and hasattr(e,'channel'):
    c=e.channel
    if e.type=='pitchwheel':wheel[c]=e.pitch;bend_events+=1
    if e.type=='control_change':
     if e.control in [98,99]:selectors[c]=[127,127]
     if e.control==100:selectors[c][1]=e.value
     if e.control==101:selectors[c][0]=e.value
     if e.control in [6,38] and selectors[c]==[0,0]:
      if e.control==6:semitones[c]=e.value
      else:cents[c]=e.value
     if e.control==64:
      pedal[c]=e.value>=64
      if not pedal[c]:
       for ix in held.pop(c,[]):notes[ix]['end']=tick
    if e.type=='note_on' and e.velocity:
     pressed[c,e.note].append(len(notes));notes.append(dict(ch=c,key=e.note,start=tick,end=None,track=tr))
    elif e.type in ['note_on','note_off'] and pressed[c,e.note]:
     ix=pressed[c,e.note].popleft()
     if pedal[c]:held[c].append(ix)
     else:notes[ix]['end']=tick
  for c in range(16):
   offset=wheel[c]*(semitones[c]+cents[c]/100)/8192
   if bends[c][-1][1]!=offset:
    if bends[c][-1][0]==tick:bends[c][-1]=(tick,offset)
    else:bends[c].append((tick,offset))
 def sec(t):
  st,s0,v=tempos[bisect.bisect_right([x[0] for x in tempos],t)-1]
  return s0+mido.tick2second(t-st,m.ticks_per_beat,v)
 ref=[]
 for i,n in enumerate(notes):
  if n['ch']==9:continue
  key=n['key'];base=(440*2**((key-69)/12)) if not custom else (440*2**((key-69)//2)*(1.5 if (key-69)%2 else 1))
  a=n['start'];b=n['end'] if n['end'] is not None else events[-1][0]
  vec=bends[n['ch']]
  for k,(when,offset) in enumerate(vec):
   left=max(a,when);right=min(b,vec[k+1][0]) if k+1<len(vec) else b
   if left<right:ref.append((i,n['track'],n['ch'],key,left,right,base*2**(offset/12),sec(left),sec(right)))
 assert len(ref)==len(kt['segments'])
 max_delta=0.
 for want,got in zip(ref,kt['segments']):
  assert want[:6]==tuple(got[k] for k in ['noteIndex','track','channel','key','startTick','stopTick'])
  max_delta=max(max_delta,abs(got['hz']-want[6]))
  for ix,key in [(6,'hz'),(7,'startSeconds'),(8,'stopSeconds')]:assert math.isclose(want[ix],got[key],rel_tol=1e-11,abs_tol=5e-10),(want,got)
 if custom:
  assert len(ref)==4
  assert math.isclose(kt['segments'][0]['hz'],660.)
  assert math.isclose(kt['segments'][1]['hz'],1320.)
 return dict(file=path.name,sha256=hashlib.sha256(path.read_bytes()).hexdigest(),decoded_bend_events=bend_events,segments=len(ref),max_abs_error_hz=max_delta,ignored_device_sysex=kt['sysexEvents'],skipped_channel_10_notes=kt['skippedPercussion'])
def main():
 a=argparse.ArgumentParser();a.add_argument('--fetch',action='store_true');a.add_argument('--report',type=Path);args=a.parse_args()
 check_smf.stage(args.fetch);import mido
 with tempfile.TemporaryDirectory(dir=check_smf.CACHE) as t:
  tmp=Path(t);harness(tmp);synthetic=tmp/'custom-sensitivity.mid';control_sample(mido,synthetic)
  result=dict(result='pass',method='Mido 1.3.3 independent decoder, grouped event tick sweep, analytic semitone ratios. Commanded pitch only; not microphone output.',public=compare(mido,tmp,check_smf.CACHE/'upstream.mid',False),custom=compare(mido,tmp,synthetic,True))
 if args.report:args.report.write_text(json.dumps(result,indent=2)+'\n',encoding='utf8')
 print(json.dumps(result))
if __name__=='__main__':main()
