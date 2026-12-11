const byteLimit=1048576;
function decodeTuning(bytes) {
  if(bytes.byteLength>byteLimit)throw Error('输入文件超过 1 MiB');
  if(bytes.includes(0))throw Error('文件含 NUL，需使用文本 SCL/KBM');
  try {return new TextDecoder('utf-8',{fatal:true}).decode(bytes);}
  catch {let text=''; for(let i=0;i<bytes.length;i+=8192)text+=String.fromCharCode(...bytes.subarray(i,i+8192));return text;}
}
function table(scl,kbm=null){
  if(typeof scl!=='string'||(kbm!==null&&typeof kbm!=='string'))throw TypeError('SCL / KBM 应为文本');
  if(scl.includes('\0')||kbm?.includes('\0'))throw Error('不接受含 NUL 的文本');
  const r=JSON.parse(tuneBridge(scl,kbm??'',kbm!==null));
  if(r.error)throw Error((r.line?'第 '+r.line+' 行 · ':'')+r.error);
  if(!Array.isArray(r.hz)||r.hz.length!==128||r.hz.some(f=>f!==null&&(!Number.isFinite(f)||f<=0)))throw Error('无效的频率表');
  return r;
}
function asCsv(r){return 'midi,hz,mapped\n'+r.hz.map((f,i)=>[i,f??'',f===null?'false':'true'].join(',')).join('\n')+'\n';}
