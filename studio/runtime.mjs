// Host adapters for applications, the CLI and the offline workbench.
const DEFAULT_SCALE = 'Twelve equal steps\n12\n'+Array.from({length:12},(_,i)=>((i+1)*100)+'.0').join('\n')+'\n';
const MIDI_LIMIT=16*1024*1024;
const SYSEX_LIMIT=4*1024*1024;
function finiteNumber(v,label,min,max){
  if(typeof v!=='number'||!Number.isFinite(v)||v<min||v>max)throw Error(label+' must be a finite number in '+min+'..'+max);
  return v;
}
function integer(v,label,min,max){
  finiteNumber(v,label,min,max);
  if(!Number.isInteger(v))throw Error(label+' must be an integer');
  return v;
}
function checkedJson(text){
  const value=JSON.parse(text);
  if(value.error)throw Error(value.error+(Number.isInteger(value.offset)?' (byte '+value.offset+')':''));
  return value;
}
function midiBytes(b){
  if(!(b instanceof Uint8Array)||b.byteLength>MIDI_LIMIT)throw Error('Expected a MIDI file of at most 16 MiB');
  return b;
}
function selectedScale(scl=DEFAULT_SCALE,kbm=null){
  if(typeof scl!=='string'||scl.length>1048576)throw Error('SCL must be text of at most 1 Mi characters');
  if(kbm!==null&&(typeof kbm!=='string'||kbm.length>1048576))throw Error('KBM must be text or null');
  return [scl,kbm??'',kbm!==null];
}
function pitchTable(scl=DEFAULT_SCALE,kbm=null){
  return checkedJson(KT.tune_json(...selectedScale(scl,kbm)));
}
function pitchCsv(hz){
  if(!Array.isArray(hz)||hz.length!==128)throw Error('128-key array required');
  return 'midi,hz,mapped\n'+hz.map((f,n)=>{
    if(f===null)return n+',,false';
    if(typeof f!=='number'||!Number.isFinite(f)||f<=0)throw Error('Invalid Hz at MIDI '+n);
    return n+','+String(f)+',true';
  }).join('\n')+'\n';
}
function analyzeMidi(midi,scl=DEFAULT_SCALE,kbm=null){
  return checkedJson(SCORE.score_json(midiBytes(midi),...selectedScale(scl,kbm)));
}
function bendKeyboard(scl,kbm,range=2,preserveKeys=false){
  return checkedJson(SCORE.keyboard_bends(...selectedScale(scl,kbm),integer(range,'range',1,24),preserveKeys===true));
}
function retunedMidi(midi,scl,kbm=null,options={}){
  const args=[midiBytes(midi),...selectedScale(scl,kbm),integer(options.range??2,'range',1,24),
    options.drums??'keep',options.simplify===true,options.fixedKeys===true,integer(options.transpose??0,'transpose',-127,127)];
  const report=checkedJson(SCORE.retune_summary(...args));
  const bytes=SCORE.retuned_midi(...args);
  return {bytes,report};
}
function retunedStems(midi,scl,kbm=null,options={}){
  return SCORE.stem_files(midiBytes(midi),...selectedScale(scl,kbm),integer(options.range??2,'range',1,24),
    options.drums??'keep',options.simplify===true,options.fixedKeys===true,integer(options.transpose??0,'transpose',-127,127));
}
function previewNotes(midi,scl,kbm,options={}){
  const start=finiteNumber(options.start??0,'start',0,86400*365);
  const stop=finiteNumber(options.stop??start+15,'stop',0,86400*365);
  if(stop<=start)throw Error('stop must be greater than start in seconds');
  if(stop-start>1800)throw Error('preview limited to 1800 seconds');
  const chan=integer(options.channel??0,'channel',0,16);
  return checkedJson(SCORE.excerpt_json(midiBytes(midi),...selectedScale(scl,kbm),start,stop,chan,
    options.drums??'omit',options.simplify===true,integer(options.transpose??0,'transpose',-127,127)));
}
function renderMidi(midi,scl,kbm=null,options={}){
  const notes=previewNotes(midi,scl,kbm,options);
  const config={};
  for(const k of ['sample_rate','channels','wave','polyphony','gain','attack','decay','sustain','release']){
    if(options[k]!==undefined)config[k]=options[k];
  }
  const json=JSON.stringify({...notes,...config});
  if(json.length>8*1024*1024)throw Error('Audio segment contains too many events; shorten the window');
  const {bytes,stats}=AUDIO.render_detailed(...selectedScale(scl,kbm),json);
  const {notes: list,...report}=notes;
  return {bytes,report:{...report,...stats,input_notes:list.length,
    audible_notes:stats.contributing_notes,has_signal:stats.nonzero_samples>0,pcm_bytes:bytes.length}};
}
function textInput(bytes){
  if(!(bytes instanceof Uint8Array)||bytes.length>1048576||bytes.includes(0))throw Error('Invalid or oversized tuning text');
  try{return new TextDecoder('utf-8',{fatal:true}).decode(bytes);}
  catch{let chunks=[];for(let n=0;n<bytes.length;n+=8192)chunks.push(String.fromCharCode(...bytes.subarray(n,n+8192)));return chunks.join('');}
}
function binaryHex(b){
  if(!(b instanceof Uint8Array)||b.length>SYSEX_LIMIT)throw Error('SysEx input exceeds 4 MiB');
  const alphabet='0123456789abcdef',parts=[];
  for(let start=0;start<b.length;start+=8192){let text='';for(const n of b.subarray(start,start+8192))text+=alphabet[n>>4]+alphabet[n&15];parts.push(text);}
  return parts.join('');
}
function hexBinary(s){
  if(typeof s!=='string'||s.length%2||!/^([a-f0-9]{2})*$/i.test(s))throw Error('Invalid wire bytes');
  const b=new Uint8Array(s.length/2);
  for(let i=0;i<b.length;i++)b[i]=parseInt(s.slice(i*2,i*2+2),16);
  return b;
}
function toSysEx(scl,kbm=null,opt={}){
  const table=pitchTable(scl,kbm);
  const args=[JSON.stringify(table.hz),opt.name??'KeyTemper',integer(opt.device??127,'device',0,127),
    integer(opt.bank??-1,'bank',-1,127),integer(opt.program??0,'program',0,127)];
  if(opt.skipOutside&&opt.changes)throw Error('--skip-outside applies to bulk export only');
  const p=checkedJson(opt.changes?MTS.mts_encode(...args,true):MTS.mts_export(...args,opt.skipOutside===true));
  const {hex,...report}=p;
  return {bytes:hexBinary(hex),report};
}
function fromSysEx(bytes,opt={}){
  return checkedJson(MTS.mts_decode(binaryHex(bytes),integer(opt.device??-1,'device',-1,127),
    integer(opt.bank??-1,'bank',-1,127),integer(opt.program??0,'program',0,127)));
}
function inspectSysEx(bytes,legacy=false){
  return checkedJson(MTS.mts_inspect(binaryHex(bytes),legacy===true));
}
function fromCsv(csv,title='Imported tuning',anchor=69){
  return checkedJson(SCORE.csv_pair(csv,title,integer(anchor,'anchor',0,127)));
}
function compareTuningCsv(a,b,tolerance=0.001){
  return checkedJson(SCORE.compare_csv(a,b,finiteNumber(tolerance,'tolerance',0,1e6)));
}
function makeScale(steps,ratio,name){
  return SCORE.division(integer(steps,'steps',1,4096),finiteNumber(ratio,'ratio',1+Number.EPSILON,Number.MAX_VALUE),name??'Equal divisions');
}
function transformScale(scl,mode,arg,title){
  if(mode==='rotate')return SCORE.rotate(scl,integer(arg,'degree',-2147483647,2147483647),title);
  if(mode==='select'){
    if(!Array.isArray(arg)||arg.length>4095)throw Error('Degree list required');
    return SCORE.degree_subset(scl,arg.map(v=>integer(v,'degree',1,4095)).join(','),title);
  }
  throw Error('Unknown transformation');
}
function newAnchor(kbm=null,key,hz){
  return SCORE.anchor_kbm(kbm??'',kbm!==null,integer(key,'anchor',0,127),finiteNumber(hz,'reference Hz',Number.MIN_VALUE,Number.MAX_VALUE));
}
function waveInfo(bytes,first=0,count=-1){
  return checkedJson(AUDIO.wav_info(bytes,integer(first,'first frame',0,2147483647),integer(count,'frame count',-1,2147483647)));
}
function waveTone(bytes,opt={}){
  return checkedJson(AUDIO.wav_tone(bytes,integer(opt.first??0,'first frame',0,2147483647),integer(opt.count??-1,'count',-1,2147483647),
    integer(opt.channel??0,'PCM channel',0,1),finiteNumber(opt.low??40,'low Hz',0.01,100000),finiteNumber(opt.high??2000,'high Hz',0.02,100000)));
}

function mtsCoverage(scl,kbm=null){
  return checkedJson(MTS.mts_preflight(JSON.stringify(pitchTable(scl,kbm).hz)));
}
function mtsDifference(oldScl,oldKbm,newScl,newKbm,options={}){
  const a=pitchTable(oldScl,oldKbm),b=pitchTable(newScl,newKbm);
  const p=checkedJson(MTS.mts_delta(JSON.stringify(a.hz),JSON.stringify(b.hz),options.name??'KeyTemper',
    integer(options.device??127,'device',0,127),integer(options.bank??-1,'bank',-1,127),integer(options.program??0,'program',0,127),
    integer(options.chunk??127,'chunk',1,127),options.realtime===true));
  const {hex,...report}=p;
  return {bytes:hexBinary(hex),report};
}
function pitchTrack(midi,scl=DEFAULT_SCALE,kbm=null,drums=false){
  return checkedJson(CURVES.pitch_segments(midiBytes(midi),...selectedScale(scl,kbm),drums===true));
}
function trajectoryCsv(p){
  const fields=['noteIndex','track','channel','key','velocity','program','startTick','stopTick','startSeconds','stopSeconds','baseHz','offsetSemitones','hz'];
  return fields.join(',')+'\n'+p.segments.map(row=>fields.map(f=>{
    if(typeof row[f]!=='number'||!Number.isFinite(row[f]))throw Error('Invalid numerical trajectory field '+f);
    return String(row[f]);
  }).join(',')).join('\n')+(p.segments.length?'\n':'');
}
