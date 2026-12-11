"""Bundle independently compiled MoonBit bridges with no compiler or runtime install for consumers."""
import base64,hashlib,html,json,re,subprocess
from pathlib import Path
R=Path(__file__).resolve().parents[1]
def read(p):return (R/p).read_text(encoding='utf8')
def wrapped(pkg,label):
    root=R/'_build/js/release/build'/pkg
    js=(root/(pkg+'.js')).read_text(encoding='utf8')
    m=re.search(r'export\s*\{([^{}]*)\}\s*;?\s*$',js)
    if not m:raise ValueError('Cannot isolate '+pkg)
    fields=[]
    for item in m[1].split(','):
        bits=item.strip().split()
        if not bits:continue
        if len(bits)==1:fields.append(bits[0])
        elif len(bits)==3 and bits[1]=='as':fields.append(bits[2]+':'+bits[0])
        else:raise ValueError(item)
    return 'const '+label+'=(()=>{\n'+js[:m.start()]+'\nreturn {'+','.join(fields)+'};\n})();\n'
def main():
    pkg={'bridge':'KT','bridge_score':'SCORE','bridge_mts':'MTS','bridge_render':'AUDIO'}
    if (R/'bridge_pitch/moon.pkg').is_file():pkg['bridge_pitch']='CURVES'
    for k in pkg:subprocess.run(['moon','build',k,'--target','js','--release','--deny-warn'],cwd=R,check=True)
    engine='\n'.join(wrapped(k,v) for k,v in pkg.items())+'\n'+read('studio/runtime.mjs')
    notices='\n\n'.join(read(n) for n in ['docs/studio-licenses.txt','LICENSE']+sorted(str(p.relative_to(R)) for p in (R/'licenses').glob('*.txt') if p.name!='SOURCES.txt'))
    cli=engine+'\n'+read('studio/cli.mjs')+'\n'+'\n'.join('// '+line for line in notices.splitlines())+'\n'
    pres={'s31':read('examples/studio31.scl'),'k31':read('examples/studio31.kbm'),'s12':read('examples/equal.scl'),'song':base64.b64encode((R/'examples/phrase.mid').read_bytes()).decode()}
    worker=engine+'\n'+read('studio/worker.js')
    app=read('studio/browser.js').replace('%%INPUTS%%',json.dumps(pres)).replace('%%WORKER%%',json.dumps(worker,ensure_ascii=True).replace('<','\\u003c'))
    if '</script' in app.lower():raise RuntimeError('Unsafe inline terminator')
    page=read('studio/page.html').replace('%%APP%%',app).replace('%%LICENSE%%',html.escape(notices))
    out=R/'artifacts';out.mkdir(exist_ok=True)
    for n,s in [('KeyTemper-Studio.html',page),('KeyTemper-Studio.mjs',cli)]:
        b=s.encode();(out/n).write_bytes(b);print(n,len(b),hashlib.sha256(b).hexdigest())
if __name__=='__main__':main()
