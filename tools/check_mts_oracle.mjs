// Exercise actual distribution bridges, a separate MIDI encoder and a software synth.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const opt=new Map();for(let i=2;i<process.argv.length;i+=2){if(!process.argv[i+1])throw Error('missing flag argument');opt.set(process.argv[i],process.argv[i+1]);}
const cache=path.join(root,'.work/mts');fs.mkdirSync(cache,{recursive:true});
const jjs=opt.get('--jjs')||process.env.JJS||'jjs';
const file=opt.get('--module')||path.join(root,'_build/js/release/build/bridge_mts/bridge_mts.js');
const lib=await import(pathToFileURL(path.resolve(file)).href);
const hash=f=>createHash('sha256').update(fs.readFileSync(f)).digest('hex');
const jzzFile=path.join(cache,'JZZ.cjs');
assert.equal(hash(jzzFile),'33a333215fb82db776ebca4a3c966fc4e06cc15248238f1bc5e2d141f915d5da');
const JZZ=createRequire(import.meta.url)(jzzFile), midi=JZZ.MIDI.sxId(42);
const ok=x=>{const r=JSON.parse(x);assert.ok(!r.error,r.error);return r;};
const wire=x=>Buffer.from(x).toString('hex');
const hz=c=>440*Math.pow(2,(c-6900)/1200);
const equal=Array.from({length:128},(_,i)=>100*i);
const requested=[], tests=[];
function collect(label,hex,want) {
  const msg=hex.match(/f0(?:[0-7][0-9a-f])*f7/g);assert.ok(msg);assert.equal(msg.join(''),hex);
  tests.push({label,messages:msg,want});
}
function keystuning(label,values,bank,changes){
  const packet=ok(lib.mts_encode(JSON.stringify(values),'Host test',42,bank,7,changes));
  const known=ok(lib.mts_decode(packet.hex,42,bank,7));
  assert.equal(known.hz.length,128);
  const want=values.map((f,i)=>f===null?equal[i]:6900+1200*Math.log2(f/440));
  for(let i=0;i<128;i++){
    if(values[i]===null)assert.equal(known.hz[i],null);
    else assert.ok(Math.abs(1200*Math.log2(known.hz[i]/values[i]))<0.003052);
  }
  collect(label,packet.hex,want);
  return packet;
}
// Compare independent JZZ-produced bytes, and then decode JZZ output too.
for(const bank of [-1,25]){
  const expected=wire(bank===-1?midi.sxTuningDumpRequest(7):midi.sxTuningDumpRequest(bank,7));
  const got=ok(lib.mts_request(42,bank,7)).hex;assert.equal(got,expected);
  const meta=ok(lib.mts_inspect(expected,false)).messages[0];assert.equal(meta.type,'request');assert.equal(meta.bank,bank<0?null:25);
  requested.push(expected);
}
const values=equal.map((c,i)=>i%9===0?null:hz(c+(i%13)/8));
for(const bank of [-1,25])for(const changes of [false,true])keystuning('sparse-'+bank+'-'+changes,values,bank,changes);
const sparse=Array(128).fill(null);sparse[20]=hz(2050);sparse[70]=hz(7100);
for(const bank of [-1,25]){
  const packet=keystuning('two-'+bank,sparse,bank,true);
  const dict={20:20*16384+8192,70:71*16384};
  const expected=wire(bank<0?midi.sxNoteTuning(7,dict):midi.sxNoteTuning(25,7,dict,true));
  assert.equal(packet.hex,expected);
  const imported=ok(lib.mts_decode(expected,42,bank,7));assert.ok(Math.abs(imported.hz[20]-sparse[20])<1e-8);
}
const noChange=ok(lib.mts_delta(JSON.stringify(sparse),JSON.stringify(sparse),'',42,25,7,127,true));
assert.equal(noChange.hex,'');assert.equal(noChange.frames,0);
const altered=sparse.slice();altered[20]=hz(2060);
const delta=ok(lib.mts_delta(JSON.stringify(sparse),JSON.stringify(altered),'',42,25,7,127,true));
assert.equal(delta.frames,1);assert.equal(delta.changed,1);assert.equal(delta.dinMicroseconds,delta.bytes*320);
const octaveBytes=[];
for(const fine of [false,true]){
  const raw=Array.from({length:12},(_,i)=>fine?i*1435:5+i*11);
  const cents=raw.map(n=>fine?(n-8192)*100/8192:n-64);
  for(const mask of [0x8001,-1])for(const rt of mask<0?[false]:[false,true]){
    const wireOct=ok(lib.mts_octave(JSON.stringify(cents),fine,42,25,7,'Pattern',mask,rt)).hex;
    const summary=ok(lib.mts_inspect(wireOct,false));
    assert.deepEqual(summary.messages[0].cents,cents);
    if(mask>=0){
      const expected=wire(fine?midi.sxScaleTuning2(mask,raw,rt):midi.sxScaleTuning1(mask,raw,rt));
      assert.equal(wireOct,expected);octaveBytes.push(expected);
      const read=ok(lib.mts_inspect(expected,false));assert.equal(read.messages[0].channelMask,mask);
    }
    collect('octave-'+fine+'-'+mask+'-'+rt,wireOct,equal.map((n,i)=>n+cents[i%12]));
  }
}
let publicCase=null;
const source=path.join(root,'.work/factory.scl'),mapping=path.join(root,'.work/factory.kbm');
if(opt.has('--public')){
  assert.equal(hash(source),'5ebd9f6af27cb7b9d30f436f4f445ff0893fbbe5398cd1c3510f29e1e53dc6fe');
  assert.equal(hash(mapping),'4b5bf36b3982f53b42f57ef4249ec839ac5e962d4373a2723e34f53d2c45eeda');
  const kt=await import(pathToFileURL(path.join(root,'_build/js/release/build/bridge/bridge.js')).href);
  const tune=ok(kt.tune_json(fs.readFileSync(source,'utf8'),fs.readFileSync(mapping,'utf8'),true));
  // Use exactly the in-range portion: an instrument cannot represent pitches
  // lower than the MTS absolute minimum; no frequency is silently clamped.
  const pre=ok(lib.mts_preflight(JSON.stringify(tune.hz)));
  assert.deepEqual(pre.issues,[{key:0,reason:"below"}]);
  const strict=JSON.parse(lib.mts_export(JSON.stringify(tune.hz),"Factory",42,9,7,false));
  assert.ok(strict.error);
  const projected=ok(lib.mts_export(JSON.stringify(tune.hz),"Host test",42,9,7,true));
  assert.deepEqual(projected.skippedKeys,[0]);
  const keep=tune.hz.map((x,i)=>i===0?null:x);
  assert.equal(keystuning('surge-factory-Pythagorean',keep,9,false).hex,projected.hex);
  publicCase={scl:hash(source),kbm:hash(mapping),in_range:keep.filter(x=>x!==null).length,omitted_keys:keep.flatMap((x,i)=>x===null?[i]:[])};
}
const temp=fs.mkdtempSync(path.join(cache,'jjs-'));
const canonical=path.join(temp,'messages.json');
try{
 fs.writeFileSync(canonical,JSON.stringify(tests.map(t=>({messages:t.messages}))));
 const result=spawnSync(jjs,[path.join(root,'tools/check_mts_java.js'),'--',canonical],{encoding:'utf8',timeout:45000});
 assert.equal(result.status,0,(result.error?.message??'')+result.stderr);
 const java=JSON.parse(result.stdout.trim());assert.equal(java.cents.length,tests.length);
 let worst=0;
 for(const [k,t] of tests.entries()){
   assert.equal(java.cents[k].length,128);
   for(let i=0;i<128;i++){
     const d=Math.abs(java.cents[k][i]-t.want[i]);worst=Math.max(worst,d);
     assert.ok(d<=0.003052,t.label+' key '+i+' error '+d);
   }
 }
 const evidence={result:'pass',node:process.version,java:java.version,receiver:'com.sun.media.sound.SoftTuning.load/getTuning; no audio device',bridge_sha256:hash(file),jzz_version:'1.9.6',jzz_js_sha256:hash(jzzFile),wire_comparisons:{request:requested.length,single_key_messages:2,channel_octave:octaveBytes.length},java_tables:tests.map(t=>t.label),java_keys:128*tests.length,max_abs_error_cents:worst,max_allowed_cents:0.003052,public_case:publicCase};
 if(opt.has('--report'))fs.writeFileSync(opt.get('--report'),JSON.stringify(evidence,null,2)+'\n');
 console.log(JSON.stringify(evidence));
}finally{fs.rmSync(canonical,{force:true});fs.rmdirSync(temp);}
