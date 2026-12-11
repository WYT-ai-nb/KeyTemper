const builtIn=%%INPUTS%%;
const $=id=>document.getElementById(id);
const config={song:null,scl:null,kbm:null};
let generation=0,worker=null,objectURL=null,ticket=0;
const pending=new Set(),versions={song:0,scl:0,kbm:0},problems=new Map();
const ops=['inspect','render','bend','syx'];
function status(s,error=false){$('status').textContent=s;$('status').dataset.error=String(error);}
function unhook(){
  if(worker)worker.terminate();
  worker=null;ticket++;
  if(objectURL)URL.revokeObjectURL(objectURL);
  objectURL=null;
  $('save').removeAttribute('href');$('output').hidden=true;
  $('audio').pause();$('audio').removeAttribute('src');$('audio').hidden=true;$('audio').load();
  $('details').textContent='';
  for(const x of ['dur','tracks','n'])$(x).textContent='—';
}
function ready(){
  const custom=$('preset').value==='custom';
  if(pending.has('song')||problems.has('song'))return false;
  return !custom||(!pending.has('scl')&&!pending.has('kbm')&&!problems.has('scl')&&!problems.has('kbm')&&config.scl!==null);
}
function enabled(){for(const id of ops)$(id).disabled=!ready();}
function stale(){
  generation++;unhook();enabled();
  const relevant=[...problems].filter(([k])=>k==='song'||$('preset').value==='custom');
  if(relevant.length)status(relevant.map(([,v])=>v).join(' / '),true);
  else status(ready()?'输入就绪。请选择读取、试听或导出。':'等待有效的输入文件。');
}
async function readFile(id,kind,limit){
  const f=$(id).files[0];if(!f)return;
  const version=++versions[kind];
  pending.add(kind);problems.delete(kind);config[kind]=null;
  if(kind==='song')$('source').textContent=f.name;
  stale();$(id).value='';
  try{
    if(f.size>limit)throw Error('文件超过大小上限');
    const bytes=new Uint8Array(await f.arrayBuffer());
    if(version!==versions[kind])return;
    config[kind]=kind==='song'?bytes:loadText(bytes);
  }catch(e){if(version===versions[kind])problems.set(kind,f.name+' · '+e.message);}
  finally{if(version===versions[kind]){pending.delete(kind);stale();}}
}
function loadText(b){
  if(b.includes(0))throw Error('文件含有 NUL，无法作为音阶文本读取');
  try{return new TextDecoder('utf-8',{fatal:true}).decode(b);}
  catch{const a=[];for(let i=0;i<b.length;i+=8192)a.push(String.fromCharCode(...b.subarray(i,i+8192)));return a.join('');}
}
function payload(verb){
  const preset=$('preset').value;
  const midi=config.song??Uint8Array.from(atob(builtIn.song),c=>c.charCodeAt(0));
  const scl=preset==='custom'?config.scl:preset==='31'?builtIn.s31:builtIn.s12;
  const kbm=preset==='custom'?config.kbm:preset==='31'?builtIn.k31:null;
  const start=$('from').valueAsNumber,stop=$('until').valueAsNumber;
  if(verb==='render'&&(!Number.isFinite(start)||!Number.isFinite(stop)||start<0||stop<=start||stop-start>60))throw Error('网页单次试听请选择最多 60 秒');
  return {verb,midi,scl,kbm,start,stop,wave:$('wave').value,simplify:$('reduce').checked};
}
function launch(verb){
  if(!ready())return;
  unhook();
  const token=ticket,g=generation;
  try{
    const p=payload(verb);
    worker=new Worker(workerURL);
    status('处理中…');
    worker.onerror=()=>{if(token===ticket&&g===generation){unhook();status('本地处理线程未能完成。',true);}};
    worker.onmessage=e=>{
      if(g!==generation||token!==ticket)return;
      worker.terminate();worker=null;
      const m=e.data;
      if(m.error){status(m.error,true);return;}
      const r=m.report;
      if(m.info){const i=m.info;$('dur').textContent=i.duration_seconds.toFixed(2)+' s';$('tracks').textContent=i.tracks;$('n').textContent=i.parts.reduce((sum,row)=>sum+row.attacks,0);}
      $('details').textContent=JSON.stringify(r,null,2);
      if(m.bytes){
        objectURL=URL.createObjectURL(new Blob([m.bytes],{type:m.type}));
        $('save').href=objectURL;$('save').download=m.name;$('save').textContent='保存 '+m.name;
        $('output').hidden=false;
        if(verb==='render'){$('audio').src=objectURL;$('audio').hidden=false;}
      }
      if(verb==='render'){
        if(!r.has_signal)status('已生成静音 WAV。请检查音高范围、音量和选定片段。');
        else if(r.out_of_band_notes||r.stolen_voices||r.clipped_samples)status('试听已生成。部分音符超出采样频率或复音上限，或出现削波。详情见本次结果。');
        else status('试听已生成，按播放即可听。');
      }else status(verb==='inspect'?'已读取原曲事件和调律键位。':'已生成可保存的文件。');
    };
    worker.postMessage(p);
  }catch(e){unhook();status(e.message,true);}
}
for(const op of ops)$(op).onclick=()=>launch(op);
$('song').onchange=()=>readFile('song','song',16*1024*1024);
$('scale').onchange=()=>readFile('scale','scl',1048576);
$('mapping').onchange=()=>readFile('mapping','kbm',1048576);
$('nomap').onclick=()=>{versions.kbm++;pending.delete('kbm');problems.delete('kbm');config.kbm=null;stale();};
$('preset').onchange=()=>{$('inputs').hidden=$('preset').value!=='custom';stale();};
for(const id of ['from','until','wave','reduce'])$(id).oninput=stale;
$('reset').onclick=()=>{
  for(const k of Object.keys(versions)){versions[k]++;config[k]=null;}
  pending.clear();problems.clear();$('preset').value='31';$('inputs').hidden=true;$('source').textContent='已载入随附的原创短句。';
  $('from').value='0';$('until').value='5';$('wave').value='sine';$('reduce').checked=false;stale();launch('inspect');
};
const workerURL=URL.createObjectURL(new Blob([%%WORKER%%],{type:'application/javascript'}));
window.addEventListener('pagehide',()=>{unhook();URL.revokeObjectURL(workerURL);},{once:true});
$('reset').click();
