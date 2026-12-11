onmessage=e=>{
  try{
    const {verb,midi,scl,kbm,start,stop,wave,simplify}=e.data;
    const info=verb==='syx'?null:analyzeMidi(midi,scl,kbm);
    if(verb==='inspect'){postMessage({info,report:info});return;}
    let v,type,name;
    if(verb==='render'){v=renderMidi(midi,scl,kbm,{start,stop,wave,simplify,sample_rate:44100});type='audio/wav';name='KeyTemper.wav';}
    else if(verb==='bend'){v=retunedMidi(midi,scl,kbm,{simplify});type='audio/midi';name='KeyTemper.mid';}
    else if(verb==='syx'){v=toSysEx(scl,kbm);type='application/octet-stream';name='KeyTemper.syx';}
    else throw Error('不支持的操作');
    postMessage({info,report:v.report,bytes:v.bytes,type,name},[v.bytes.buffer]);
  }catch(error){postMessage({error:String(error.message??error)});}
};
