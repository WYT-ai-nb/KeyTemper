import {openSync,readSync,fstatSync,closeSync,writeFileSync,linkSync,unlinkSync,mkdirSync,rmdirSync} from 'node:fs';
import {dirname,join,resolve} from 'node:path';
import {randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';
export {mtsCoverage,mtsDifference,pitchTrack,trajectoryCsv,pitchTable,pitchCsv,analyzeMidi,bendKeyboard,retunedMidi,retunedStems,previewNotes,renderMidi,toSysEx,fromSysEx,inspectSysEx,fromCsv,compareTuningCsv,makeScale,transformScale,newAnchor,waveInfo,waveTone};
const HELP=`KeyTemper Studio 0.2.1
node KeyTemper-Studio.mjs COMMAND INPUT [--scl FILE] [--kbm FILE] [other options]
inspect FILE.mid                         score, tempo, meter, channels and note usage
bend FILE.mid --out NEW.mid              microtuned SMF, 15 melodic channels
stems FILE.mid --out NEW_DIR             separate synchronized MIDI files for independent receivers
render FILE.mid --out NEW.wav            offline PCM, default first 15 seconds
notes FILE.mid                           note schedule for the requested window
table [--scl FILE] [--csv]               128 keyboard pitches (default 12 equal steps)
keyboard [--range N] [--fixed-keys]      pitch-wheel coverage
syx-export --out NEW.syx                 bulk dump or --changes; bulk may explicitly --skip-outside
syx-range                                keys representable by absolute MTS\nsyx-delta OLD.scl --scl NEW.scl --out NEW.syx [--old-kbm FILE] [--realtime] [--chunk N]\npitch-track FILE.mid [--csv]             actual pitch intervals with original bend/RPN\nsyx-inspect FILE.syx                     decode and validate MTS frames
syx-read FILE.syx                        selected program JSON or --csv
scala-from-csv TABLE.csv --out NEW_DIR   write tuning.scl and tuning.kbm
compare A.csv B.csv [--tolerance 0.001]  table difference in cents
divide --steps 31 --ratio 2              equal division SCL on stdout
rotate SCALE.scl --degree 1              rotate mode
select SCALE.scl --degrees 2,5,7         retain chosen degrees plus the period
anchor --key 69 --hz 442                 write KBM on stdout
wav-info FILE.wav                        inspect PCM16 statistics
tone FILE.wav                            estimate a single fundamental on channel 0

render/notes: --start SEC --stop SEC --channel 1..16 --drums omit|tune --transpose N --simplify
render: --sample-rate 48000 --channels 2 --wave sine|triangle|square|saw --polyphony N --gain N
bend: --range 1..24 --drums keep|omit|tune --fixed-keys --simplify --transpose N
syx-export/read: --bank -1..127 --program 0..127 --device N; export also --name ASCII
wav-info/tone: --first FRAME --count N; tone also --channel 0|1 --low HZ --high HZ
Text results go to stdout or --out NEW_FILE. No file overwrite. Binary outputs require --out.
MTS no-change is not silence; a receiver retains its prior tuning. No hardware I/O.`;
const bools=new Set(['csv','changes','simplify','fixed-keys','legacy','realtime','include-drums','skip-outside']);
const tuneOpts=['scl','kbm'], addressOpts=['bank','program','device'];
const timeline=['start','stop','channel','drums','transpose','simplify'];
const specs={
  inspect:[1,tuneOpts],bend:[1,[...tuneOpts,'range','fixed-keys','drums','simplify','transpose']],
  stems:[1,[...tuneOpts,'range','fixed-keys','drums','simplify','transpose']],
  render:[1,[...tuneOpts,...timeline,'sample-rate','channels','wave','polyphony','gain','attack','decay','sustain','release']],
  notes:[1,[...tuneOpts,...timeline]],table:[0,[...tuneOpts,'csv']],keyboard:[0,[...tuneOpts,'range','fixed-keys']],
  'syx-range':[0,tuneOpts],'syx-delta':[1,[...tuneOpts,...addressOpts,'name','chunk','realtime','old-kbm']],'pitch-track':[1,[...tuneOpts,'include-drums','csv']],'syx-export':[0,[...tuneOpts,...addressOpts,'name','changes','skip-outside']],'syx-inspect':[1,['legacy']],
  'syx-read':[1,[...addressOpts,'csv']],'scala-from-csv':[1,['name','key']],compare:[2,['tolerance']],
  divide:[0,['steps','ratio','name']],rotate:[1,['degree','name']],select:[1,['degrees','name']],
  anchor:[0,['kbm','key','hz']],'wav-info':[1,['first','count']],tone:[1,['first','count','channel','low','high']]};
function parseArgs(av){
  const [cmd,...args]=av;
  if(!Object.hasOwn(specs,cmd))throw Error('Unknown command. Use --help');
  const [count,allowed]=specs[cmd], flags=Object.create(null),inputs=[];
  for(let i=0;i<args.length;i++){
    let val=args[i];
    if(val==='--'){inputs.push(...args.slice(i+1));break;}
    if(!val.startsWith('--')){inputs.push(val);continue;}
    const k=val.slice(2);
    if(k!=='out'&&!allowed.includes(k))throw Error('Unknown option for '+cmd+': '+val);
    if(Object.hasOwn(flags,k))throw Error('Duplicate --'+k);
    if(bools.has(k)){flags[k]=true;continue;}
    if(i+1>=args.length||args[i+1].startsWith('--'))throw Error('Missing value for --'+k);
    flags[k]=args[++i];
  }
  if(inputs.length!==count)throw Error(cmd+' expects '+count+' input file(s)');
  return {cmd,flags,inputs};
}
function readRegular(path,limit){
  const fd=openSync(path,'r');
  try{
    const stat=fstatSync(fd);
    if(!stat.isFile()||stat.size>limit)throw Error('Input is not a regular file within '+limit+' bytes: '+path);
    const buf=new Uint8Array(stat.size);let n=0;
    while(n<buf.length){
      const k=readSync(fd,buf,n,buf.length-n,null);
      if(!k)throw Error('Input truncated while reading: '+path);
      n+=k;
    }
    if(readSync(fd,new Uint8Array(1),0,1,null))throw Error('Input grew while reading: '+path);
    return buf;
  }finally{closeSync(fd);}
}
function readText(p){return textInput(readRegular(p,1048576));}
function numberFlag(f,k,d){
  if(f[k]===undefined)return d;
  if(!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(f[k])||!Number.isFinite(Number(f[k])))throw Error('Invalid number for --'+k);
  return Number(f[k]);
}
function newFile(file,data){
  // Publish only the completed file; hard-link creation fails on existing targets.
  const dest=resolve(file),temp=join(dirname(dest),'.keytemper-'+randomUUID()+'.tmp');
  try{writeFileSync(temp,data,{flag:'wx'});linkSync(temp,dest);}
  finally{try{unlinkSync(temp);}catch(e){if(e.code!=='ENOENT')throw e;}}
}
function result(f,data){
  const text=typeof data==='string'?data:JSON.stringify(data,null,2)+'\n';
  if(f.out)newFile(f.out,text);else process.stdout.write(text);
}
function outputBytes(f,b,report){
  if(!f.out)throw Error('Binary output needs --out NEW_FILE');
  newFile(f.out,b);
  process.stdout.write(JSON.stringify(report)+'\n');
}
function newPair(dir,p){
  if(!dir)throw Error('--out must name a new directory');
  writeDirectory(dir,[['tuning.scl',p.scl],['tuning.kbm',p.kbm]]);
  process.stdout.write(JSON.stringify({anchor:p.anchor,max_error_cents:p.max_error_cents})+'\n');
}
function writeDirectory(dir,entries){
  mkdirSync(dir);const mine=[];
  try{
    for(const [name,text] of entries){
      const dst=join(dir,name);newFile(dst,text);mine.push(dst);
    }
  }catch(e){for(const dst of mine)unlinkSync(dst);try{rmdirSync(dir);}catch{}throw e;}
}
function main(av){
  if(av.length===1&&av[0]==='--help'){console.log(HELP);return;}
  const {cmd,flags:f,inputs}=parseArgs(av);
  const [input,second]=inputs;
  const scl=f.scl?readText(f.scl):DEFAULT_SCALE,kbm=f.kbm?readText(f.kbm):null;
  const num=(k,d)=>numberFlag(f,k,d);
  if(f.channel!==undefined)integer(num('channel',0),'channel',1,16);
  const opt={range:num('range',2),fixedKeys:f['fixed-keys'],transpose:num('transpose',0),simplify:f.simplify,drums:f.drums,
    bank:num('bank',-1),program:num('program',0),device:num('device',undefined),name:f.name,changes:f.changes,skipOutside:f['skip-outside'],
    start:num('start',0),stop:num('stop',undefined),channel:num('channel',0),sample_rate:num('sample-rate',48000),
    channels:num('channels',2),wave:f.wave,polyphony:num('polyphony',32),gain:num('gain',0.22),
    attack:num('attack',undefined),decay:num('decay',undefined),sustain:num('sustain',undefined),release:num('release',undefined),
    first:num('first',0),count:num('count',-1),low:num('low',40),high:num('high',2000)};
  if(['bend','render','stems','syx-export','scala-from-csv'].includes(cmd)&&!f.out)throw Error(cmd+' requires --out');
  const midi=()=>readRegular(input,MIDI_LIMIT),syx=()=>readRegular(input,SYSEX_LIMIT);
  switch(cmd){
    case 'syx-range':return result(f,mtsCoverage(scl,kbm));
    case 'syx-delta':{
      if(!f.out||!f.scl)throw Error('syx-delta requires --scl new-scale and --out');
      const d=mtsDifference(readText(input),f['old-kbm']?readText(f['old-kbm']):null,scl,kbm,{...opt,realtime:f.realtime,chunk:num('chunk',127)});
      if(!d.report.frames)return result({}, {...d.report,written:false});
      return outputBytes(f,d.bytes,{...d.report,written:true});}
    case 'pitch-track':{const p=pitchTrack(midi(),scl,kbm,f['include-drums']);return result(f,f.csv?trajectoryCsv(p):p);}
    case 'inspect':return result(f,analyzeMidi(midi(),scl,kbm));
    case 'table':{const t=pitchTable(scl,kbm);return result(f,f.csv?pitchCsv(t.hz):t);}
    case 'keyboard':return result(f,bendKeyboard(scl,kbm,opt.range,opt.fixedKeys));
    case 'bend':{const v=retunedMidi(midi(),scl,kbm,opt);return outputBytes(f,v.bytes,v.report);}
    case 'stems':{
      const {report,data}=retunedStems(midi(),scl,kbm,opt);
      const entries=report.stems.map((stem,i)=>[stem.file,data[i]]);
      const manifest=JSON.stringify(report,null,2)+'\n';
      writeDirectory(f.out,[...entries,['manifest.json',manifest]]);
      process.stdout.write(manifest);
      return;
    }
    case 'notes':return result(f,previewNotes(midi(),scl,kbm,opt));
    case 'render':{const v=renderMidi(midi(),scl,kbm,opt);return outputBytes(f,v.bytes,v.report);}
    case 'syx-export':{const v=toSysEx(scl,kbm,opt);return outputBytes(f,v.bytes,v.report);}
    case 'syx-inspect':return result(f,inspectSysEx(syx(),f.legacy));
    case 'syx-read':{const p=fromSysEx(syx(),opt);
      if(f.csv&&p.hz.some(x=>x===null))throw Error('Partial MTS program leaves keys unchanged. Use JSON to retain unknown state.');
      return result(f,f.csv?pitchCsv(p.hz):p);}
    case 'scala-from-csv':return newPair(f.out,fromCsv(readText(input),f.name,num('key',69)));
    case 'compare':return result(f,compareTuningCsv(readText(input),readText(second),num('tolerance',0.001)));
    case 'divide':return result(f,makeScale(num('steps',12),num('ratio',2),f.name));
    case 'rotate':return result(f,transformScale(readText(input),'rotate',num('degree',1),f.name??'Rotated mode'));
    case 'select':{
      if(typeof f.degrees!=='string'||!/^\d+(,\d+)*$/.test(f.degrees))throw Error('--degrees expects a comma-separated list');
      return result(f,transformScale(readText(input),'select',f.degrees.split(',').map(Number),f.name??'Selected scale degrees'));}
    case 'anchor':return result(f,newAnchor(kbm,num('key',69),num('hz',440)));
    case 'wav-info':return result(f,waveInfo(readRegular(input,256*1024*1024),opt.first,opt.count));
    case 'tone':return result(f,waveTone(readRegular(input,256*1024*1024),opt));
  }
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  try{main(process.argv.slice(2));}catch(e){console.error('KeyTemper: '+e.message);process.exitCode=2;}
}
