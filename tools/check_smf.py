"""Compare the local SMF core against a pinned Mido and a public upstream score."""
from pathlib import Path
import argparse, base64, hashlib, io, json, math, shutil, subprocess, sys, tempfile
from urllib.request import Request, urlopen
ROOT=Path(__file__).resolve().parents[1]
CACHE=ROOT/'.work/smf-reference'
WHEEL='mido-1.3.3-py3-none-any.whl'
RESOURCES={
 WHEEL:('https://files.pythonhosted.org/packages/fd/28/45deb15c11859d2f10702b32e71de9328a9fa494f989626916db39a9617f/'+WHEEL,'01033c9b10b049e4436fca2762194ca839b09a4334091dd3c34e7f4ae674fd8a'),
 'upstream.mid':('https://api.github.com/repos/craffel/pretty-midi/git/blobs/8e0f81fe144584359c297aa41e0330c4657a163d','b40fa34940cef2a8ac30d5f6a3dc4a81b0166cec94f68885e0ec13b39e8edc5a')}
BRIDGE='''
#export_name("canonical")
pub fn canonical(data : Bytes) -> Bytes {
  try { @smf.encode(@smf.parse(data)) } catch { e => abort(e.describe()) }
}
#export_name("metrics")
pub fn metrics(data : Bytes) -> String {
  try {
    let song=@smf.parse(data)
    let p=@smf.performance(song)
    let clock=@smf.tempo_map(song)
    let ons : Array[Json]=[]
    for n in p.notes {
      ons.push([Json(n.track),Json(n.channel),Json(n.key),Json(n.velocity),Json(n.start_tick),Json(n.end_tick),Json(n.start_seconds),Json(n.end_seconds)])
    }
    let grid : Array[Json]=[]
    for i in 0..<129 {
      let tick=((p.end_tick.to_int64()*i.to_int64())/128L).to_int()
      let sec=clock.seconds_at_tick(tick)
      grid.push([Json(tick),Json(sec),Json(clock.tick_at_seconds(sec))])
    }
    ({"grid":Json(grid),"notes":Json(ons),"duration":Json(p.duration_seconds)} : Json).stringify()
  } catch {e => abort(e.describe())}
}
'''
RUNNER="""import {readFileSync,writeFileSync} from 'node:fs';import {canonical,metrics} from './library.mjs';
const [raw,rewritten,summary]=process.argv.slice(2);const bytes=new Uint8Array(readFileSync(raw));
writeFileSync(rewritten,canonical(bytes));writeFileSync(summary,metrics(bytes));"""
def stage(fetch):
 CACHE.mkdir(parents=True,exist_ok=True)
 for name,(url,digest) in RESOURCES.items():
  dest=CACHE/name
  if not dest.exists() and fetch:
   b=urlopen(Request(url,headers={'User-Agent':'KeyTemper-SMF-conformance'}),timeout=45).read()
   if name.endswith('.mid'):b=base64.b64decode(json.loads(b)['content'])
   if hashlib.sha256(b).hexdigest()!=digest:raise ValueError('changed reference: '+name)
   dest.write_bytes(b)
  if not dest.exists():raise SystemExit('Use --fetch once to populate cached reference inputs')
  if hashlib.sha256(dest.read_bytes()).hexdigest()!=digest:raise ValueError('bad reference fingerprint: '+name)
 sys.path.insert(0,str(CACHE/WHEEL))
def harness(temp):
 (temp/'smf').mkdir();(temp/'driver').mkdir()
 for p in (ROOT/'smf').glob('*.mbt'):
  if not p.name.endswith(('test.mbt','_test.mbt')):shutil.copyfile(p,temp/'smf'/p.name)
 shutil.copy(ROOT/'smf/moon.pkg',temp/'smf/moon.pkg')
 (temp/'moon.mod').write_text('name = "check/reference"\nversion = "0.0.1"\n')
 (temp/'driver/moon.pkg').write_text('import { "check/reference/smf" @smf }\npkgtype(kind: "foreign_library")\nsupported_targets = "+js"\noptions(link: { "js": { "format": "esm" } })\n')
 (temp/'driver/adapter.mbt').write_text(BRIDGE)
 subprocess.run(['moon','build','driver','--target','js','--release','--deny-warn'],cwd=temp,check=True)
 shutil.copy(next((temp/'_build/js/release/build/driver').glob('*.js')),temp/'library.mjs')
 (temp/'runner.mjs').write_text(RUNNER)
def sample(mido,temp):
 s=mido.MidiFile(type=1,ticks_per_beat=240);conductor=s.add_track('tempo');tr=s.add_track('pedal')
 conductor.extend([mido.MetaMessage('set_tempo',tempo=500000),mido.MetaMessage('set_tempo',tempo=750000,time=240),mido.MetaMessage('end_of_track',time=480)])
 tr.extend([mido.Message('sysex',data=[0x7d,1,2]),mido.Message('program_change',program=35),mido.Message('control_change',control=64,value=127),mido.Message('note_on',note=64,velocity=100),mido.Message('note_on',note=64,velocity=80,time=120),mido.Message('note_off',note=64,time=120),mido.Message('note_on',note=64,velocity=0,time=120),mido.Message('control_change',control=64,value=0,time=120)])
 p=temp/'sustain.mid';s.save(p);return p
def verify(mido,temp,p):
 mid=mido.MidiFile(p);rew=temp/'rewrite.mid';stats=temp/'stats.json'
 subprocess.run(['node',temp/'runner.mjs',p,rew,stats],cwd=temp,check=True)
 other=mido.MidiFile(rew);actual=json.loads(stats.read_text())
 assert mid.type==other.type and mid.ticks_per_beat==other.ticks_per_beat
 assert [[x.dict() for x in t] for t in mid.tracks]==[[x.dict() for x in t] for t in other.tracks]
 moments=[]
 for ti,tr in enumerate(mid.tracks):
  t=0
  for j,e in enumerate(tr):t+=e.time;moments.append((t,ti,j,e))
 moments.sort(key=lambda m:m[:3]);changes=[(0,0.,500000)];want=[]
 elapsed=0.;last=0;tempo=500000
 from collections import defaultdict,deque
 active=defaultdict(deque);held=defaultdict(list);pedal=defaultdict(bool)
 for tick,ti,j,e in moments:
  elapsed+=mido.tick2second(tick-last,mid.ticks_per_beat,tempo);last=tick
  if e.type=='set_tempo':tempo=e.tempo;changes.append((tick,elapsed,tempo))
  elif e.type=='note_on' and e.velocity>0:
   active[e.channel,e.note].append(len(want));want.append([ti,e.channel,e.note,e.velocity,tick,None,elapsed,None])
  elif e.type in ('note_on','note_off'):
   q=active[e.channel,e.note]
   if q:
    ix=q.popleft()
    if pedal[e.channel]:held[e.channel].append(ix)
    else:want[ix][5]=tick;want[ix][7]=elapsed
  elif e.type=='control_change' and e.control==64:
   pedal[e.channel]=e.value>=64
   if not pedal[e.channel]:
    for ix in held.pop(e.channel,[]):want[ix][5]=tick;want[ix][7]=elapsed
  elif e.type=='control_change' and e.control in [120,121,123,124,125,126,127]:
   if e.control!=121:
    for (ch,key),queue in active.items():
     if ch==e.channel:
      while queue:
       ix=queue.popleft()
       if e.control!=120 and pedal[ch]:held[ch].append(ix)
       else:want[ix][5]=tick;want[ix][7]=elapsed
   if e.control in [120,121]:
    for ix in held.pop(e.channel,[]):want[ix][5]=tick;want[ix][7]=elapsed
    if e.control==121:pedal[e.channel]=False
 for n in want:
  if n[5] is None:n[5]=last;n[7]=elapsed
 assert len(want)==len(actual['notes'])>0
 close=lambda a,b:math.isclose(a,b,rel_tol=1e-11,abs_tol=5e-10)
 for n,a in zip(want,actual['notes']):assert n[:6]==a[:6] and close(n[6],a[6]) and close(n[7],a[7]),(n,a)
 assert close(actual['duration'],mid.length)
 for tick,sec,roundtrip in actual['grid']:
  start,s0,t=next(x for x in reversed(changes) if x[0]<=tick)
  assert tick==roundtrip and close(sec,s0+mido.tick2second(tick-start,mid.ticks_per_beat,t))
 return dict(file=p.name,sha256=hashlib.sha256(p.read_bytes()).hexdigest(),tracks=len(mid.tracks),events=len(moments),notes=len(want),duration_seconds=mid.length,grid_positions=len(actual['grid']))
def main():
 a=argparse.ArgumentParser();a.add_argument('--fetch',action='store_true');a.add_argument('--report',type=Path)
 args=a.parse_args();stage(args.fetch);import mido
 with tempfile.TemporaryDirectory(dir=CACHE) as t:
  temp=Path(t);harness(temp);result=dict(result='pass',reference='Mido 1.3.3',resources=RESOURCES,public=verify(mido,temp,CACHE/'upstream.mid'),generated=verify(mido,temp,sample(mido,temp)))
 if args.report:args.report.write_text(json.dumps(result,indent=2)+'\n',encoding='utf8')
 print(json.dumps(result,ensure_ascii=False))
if __name__=='__main__':main()
