import {openSync,readSync,fstatSync,closeSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {resolve} from 'node:path';
export {table,asCsv,decodeTuning};
function readInput(name){
  const fd=openSync(name,'r');
  try {const stat=fstatSync(fd);if(!stat.isFile()||stat.size>byteLimit)throw Error('需要不超过 1 MiB 的常规文件');
    const buf=new Uint8Array(stat.size);let n=0;while(n<buf.length){const k=readSync(fd,buf,n,buf.length-n,null);if(!k)throw Error('读取期间文件长度变化');n+=k;}
    if(readSync(fd,new Uint8Array(1),0,1,null))throw Error('读取期间文件长度变化');
    return decodeTuning(buf);
  } finally {closeSync(fd);}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  try {let args=process.argv.slice(2);
    if(args.length===1&&args[0]==='--help'){console.log('node KeyTemper.mjs [--json|--csv] SCALE.scl [KEYBOARD.kbm]');}
    else {const flag=args[0]?.startsWith('--')?args.shift():'--json';
      if(!['--json','--csv'].includes(flag)||args.length<1||args.length>2)throw Error('用法见 --help');
      const r=table(readInput(args[0]),args.length===2?readInput(args[1]):null);
      process.stdout.write(flag==='--csv'?asCsv(r):JSON.stringify(r)+'\n');
    }
  } catch(e){console.error('KeyTemper · '+e.message);process.exitCode=2;}
}
