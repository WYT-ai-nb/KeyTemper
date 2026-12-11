"""First-party production physical source lines. Git snapshots, working trees or unpacked source archives."""
from pathlib import Path
import argparse, collections, hashlib, json, os, re, subprocess
ROOT=Path(__file__).resolve().parents[1]
# Only shipped library/runtime and user-facing CLI code. Omit static markup/style,
# build, verification, test fixtures, generated, vendored and integration examples.
KT_HOST={'tools/shared.js','tools/cli.js','web/app.js','studio/cli.mjs','studio/runtime.mjs','studio/browser.js','studio/worker.js'}
EDF_HOST={'host/edfseek.mjs','viewer/worker.js','viewer/ui.js'}
SKIP={'_build','.work','.git','.moon','examples','test','tests','evidence','docs','licenses','third_party','vendor','integrations','artifacts','archive','fixtures','node_modules','demos','bench','benchmarks'}
def role(p,other):
    a=Path(p);parts=set(a.parts);n=a.name
    if SKIP & parts or n.endswith(('_test.mbt','_wbtest.mbt','.mbti')) or any(k in n for k in ['.generated.','.gen.']):return None
    if a.suffix=='.mbt' and not parts & {'tools','scripts'}:return 'MoonBit'
    if p in (EDF_HOST if other else KT_HOST):return 'JS'
    return None
def scan(s):
    block=False;total=logic=0
    # Line-oriented lexer for // and /* ... */. Preserve quoted comment markers.
    for raw in s.splitlines():
        line='';q='';esc=False;i=0
        while i<len(raw):
            c=raw[i];pair=raw[i:i+2]
            if block:
                if pair=='*/':block=False;i+=2
                else:i+=1
            elif q:
                line+=c;i+=1
                if esc:esc=False
                elif c=='\\':esc=True
                elif c==q:q=''
            elif pair=='//':break
            elif pair=='/*':block=True;i+=2
            else:
                line+=c;i+=1
                if c in ('"',"'","`"):q=c
        if line.strip():
            total+=1
            if re.search(r'[\w+*/=!<>?&|@#\-]',line):logic+=1
    return total,logic
def archive_paths(root):
    # A release source tree has no Git index. Do not follow symlinks/junctions
    # or count package-manager caches and build outputs when re-running later.
    skip=SKIP | {'.mooncakes','target','__pycache__'}
    def link(p):
        return p.is_symlink() or getattr(p,'is_junction',lambda:False)()
    for here,dirs,files in os.walk(root,followlinks=False):
        here=Path(here)
        dirs[:]=[d for d in dirs if d not in skip and not link(here/d)]
        for name in files:
            p=here/name
            if not link(p):
                yield p.relative_to(root).as_posix()

def report(repo,rev=None):
    repo=Path(repo).resolve()
    def git(*args):return subprocess.check_output(['git','-C',str(repo),*args])
    # Worktrees and submodules can have a .git *file*. Absence at the source
    # root selects pure-filesystem mode, even if an ancestor has its own repo.
    own_git=(repo/'.git').exists()
    if own_git:
        top=Path(git('rev-parse','--show-toplevel').decode().strip()).resolve()
        if top!=repo:raise ValueError('the specified directory is not the Git checkout root')
    if rev and not own_git:
        raise ValueError('--revision requires a Git checkout at the specified root')
    if rev:
        names=git('ls-tree','-r','-z','--name-only',rev).decode().split('\0')
    elif own_git:
        names=git('ls-files','-z','--cached','--others','--exclude-standard').decode().split('\0')
    else:
        names=archive_paths(repo)
    # A ZIP can be extracted under any name; the module manifest identifies
    # which published host file whitelist applies. Keep the legacy fallback.
    other=repo.name.lower()=='edfseek'
    if rev:
        mod=git('show',rev+':moon.mod').decode('utf-8-sig') if 'moon.mod' in names else ''
    else:
        manifest=repo/'moon.mod'
        mod=manifest.read_text(encoding='utf-8-sig') if manifest.is_file() else ''
    module=re.search(r'^\s*name\s*=\s*"([^"]+)"',mod,re.M)
    if module:other=module[1].rsplit('/',1)[-1].lower()=='edfseek'
    d={};by=collections.Counter();strict=collections.Counter()
    groups={c:{'sloc':0,'without_punctuation_only':0} for c in
            ('moonbit_library','moonbit_js_bridge','handwritten_js')}
    for name in sorted(set(names)):
        r=role(name,other)
        if not r or (not rev and not (repo/name).is_file()):continue
        raw=git('show',rev+':'+name) if rev else (repo/name).read_bytes()
        s=raw.decode('utf-8-sig');n,k=scan(s);by[r]+=n;strict[r]+=k
        folder=name.split('/',1)[0]
        component='handwritten_js' if r=='JS' else (
            'moonbit_js_bridge' if folder=='bridge' or folder.startswith('bridge_') else 'moonbit_library')
        groups[component]['sloc']+=n
        groups[component]['without_punctuation_only']+=k
        d[name]={'language':r,'sloc':n,'without_punctuation_only':k,'sha256_lf':hashlib.sha256(s.replace('\r\n','\n').encode()).hexdigest()}
    return {'repo':repo.name,'revision':git('rev-parse',rev).decode().strip() if rev else ('working tree' if own_git else 'source archive'),
            'production_sloc':sum(by.values()),'per_language':dict(by),'per_component':groups,
            'also_excluding_punctuation_only':dict(strict),'files':d}
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--repo',type=Path,default=ROOT);p.add_argument('--revision');p.add_argument('--json',type=Path);a=p.parse_args()
    try:x=report(a.repo,a.revision)
    except ValueError as e:p.error(str(e))
    if a.json:a.json.write_bytes((json.dumps(x,indent=2)+'\n').encode())
    print({k:v for k,v in x.items() if k!='files'})
