"""Build the offline viewer and relocatable Node module from the same MoonBit bridge."""
from pathlib import Path
import json, html, re, subprocess, hashlib
R=Path(__file__).resolve().parents[1]
def read(p):return (R/p).read_text(encoding='utf8')
def build():
    subprocess.run(['moon','build','--target','js','--release','--deny-warn'],cwd=R,check=True)
    paths=[p for p in (R/'_build/js/release/build/bridge').glob('*.js')]
    if len(paths)!=1:raise RuntimeError(str(paths))
    js=paths[0].read_text(encoding='utf8')
    end=re.search(r'export\s*\{([^{}]*)\}\s*;?\s*$',js)
    if not end:raise RuntimeError('Unexpected MoonBit JS export syntax')
    entry=end[1].strip().strip(',').split()
    if (len(entry)!=3 or entry[1:]!=['as','tune_json']) and entry!=['tune_json']:raise RuntimeError(str(entry))
    js=js[:end.start()]+'\nconst tuneBridge='+entry[0]+';\n'+read('tools/shared.js')
    notices='\n\n'.join(read(n) for n in ['LICENSE']+sorted(str(p.relative_to(R)) for p in (R/'licenses').glob('*.txt')))
    presets={'just':{'s':read('examples/just-five.scl'),'k':read('examples/white-keys.kbm')},'equal':{'s':read('examples/equal.scl'),'k':None}}
    app=read('web/app.js').replace('%%PRESETS%%',json.dumps(presets,ensure_ascii=True))
    if '</script' in (js+app).lower():raise RuntimeError('unexpected script terminator')
    page=read('web/page.html').replace('%%NOTICES%%',html.escape(notices)).replace('%%SCRIPT%%',js+'\n'+app)
    out=R/'artifacts';out.mkdir(exist_ok=True)
    for name,data in [('KeyTemper.html',page),('KeyTemper.mjs',js+'\n'+read('tools/cli.js')+'\n'+'\n'.join('// '+line for line in notices.splitlines())+'\n')]:
        b=data.encode();(out/name).write_bytes(b);print(name,len(b),hashlib.sha256(b).hexdigest())
if __name__=='__main__':build()
