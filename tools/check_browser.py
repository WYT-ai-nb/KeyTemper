"""Exercise the shipped single-file HTML with real controls, downloads and Web Audio.

Requires an installed Chromium-family browser, Node.js and Python Playwright. No
server or network. Tests copy the two release files to a unique temporary folder.
Use --public for already cached, pinned samples and --screenshot for the demo.
"""
from __future__ import annotations
import argparse, csv, hashlib, importlib.metadata, io, json, math, os, platform
from pathlib import Path
import shutil, subprocess, tempfile, time
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
HOOK = r"""(() => {
  window.__ktReads = {gates: new Set(), waiters: new Map()};
  const read = File.prototype.arrayBuffer;
  File.prototype.arrayBuffer = async function(...a){
    if (__ktReads.gates.has(this.name)) {
      await new Promise(ok => __ktReads.waiters.set(this.name,ok));
    }
    return read.apply(this,a);
  };
  window.__ktTones = [];
  const start = OscillatorNode.prototype.start;
  OscillatorNode.prototype.start = function(...a) {
    const ret = start.apply(this,a);
    __ktTones.push({hz:this.frequency.value, type:this.type,
                    state:this.context.state, sampleRate:this.context.sampleRate});
    return ret;
  };
})()"""

def digest(data):
    return hashlib.sha256(data).hexdigest()

def wait(page, predicate, message, seconds=8):
    until=time.monotonic()+seconds
    while time.monotonic()<until:
        if predicate():
            return
        page.wait_for_timeout(25)
    raise AssertionError(f"{message} (browser status: {page.locator('#status').inner_text()})")

def cli_result(cli, scl, kbm):
    args=[str(scl)]+([str(kbm)] if kbm else [])
    def run(fmt):
        return subprocess.check_output(['node',str(cli),fmt,*args],cwd=cli.parent,timeout=12)
    return json.loads(run('--json')),run('--csv')

def capture(page, ext, folder):
    with page.expect_download(timeout=6000) as pending:
        page.locator('#'+ext).click()
    d=pending.value
    assert d.suggested_filename=='KeyTemper.'+ext
    f=folder/('received.'+ext)
    d.save_as(f)
    return f.read_bytes()

def compare(page, cli, scl, kbm, folder):
    compare_to, raw_csv=cli_result(cli,scl,kbm)
    wait(page,lambda: page.locator('#results').is_visible() and page.locator('#caption').inner_text()==(compare_to['description'] or '（无音阶名称）'),'ready to read table')
    raw_json=capture(page,'json',folder)
    actual=json.loads(raw_json)
    assert actual==compare_to
    downloaded_csv=capture(page,'csv',folder)
    assert downloaded_csv==raw_csv
    records=list(csv.DictReader(io.StringIO(downloaded_csv.decode('utf8'))))
    assert len(records)==128 and len(actual['hz'])==128
    cells=page.locator('#rows tr').evaluate_all('(rs)=>rs.map(r=>[...r.cells].map(c=>c.textContent))')
    assert len(cells)==128
    mapped=0
    for i,(f,item,columns) in enumerate(zip(actual['hz'],records,cells,strict=True)):
        assert item['midi']==columns[0]==str(i)
        if f is None:
            assert item['mapped']=='false' and item['hz']=='' and columns[1:]==['空键','—']
        else:
            mapped+=1
            assert item['mapped']=='true' and float(item['hz'])==f
            assert math.isclose(float(columns[1]),f,rel_tol=5.1e-10,abs_tol=0)
            expected_cents=(math.log2(f/440.)-(i-69)/12)*1200
            assert abs(float(columns[2])-expected_cents)<0.005001
    assert page.locator('#mapped').inner_text()==f'{mapped} / 128'
    info={'scale':scl.name,'scale_sha256':digest(scl.read_bytes()),
          'keyboard':kbm.name if kbm else None,'keyboard_sha256':digest(kbm.read_bytes()) if kbm else None,
          'mapped':mapped,'csv_sha256':digest(raw_csv),'ui_rows_and_cli_json_matched':128,
          'csv_bytes_and_json_values_match_cli':True}
    return actual,info

def run(args, tmp, out):
    if not __debug__: raise RuntimeError('Use Python without -O')
    app=tmp/'viewer only.html'; cli=tmp/'renamed cli.mjs'
    shutil.copyfile(args.html,app);shutil.copyfile(args.cli,cli)
    if not args.browser:
        paths=[Path(os.environ.get('PROGRAMFILES(X86)',r'C:\Program Files (x86)'))/'Microsoft/Edge/Application/msedge.exe',
               Path(os.environ.get('PROGRAMFILES',r'C:\Program Files'))/'Microsoft/Edge/Application/msedge.exe']
        paths += [Path(p) for n in ['chromium','chromium-browser','google-chrome'] if (p:=shutil.which(n))]
        args.browser=next((p for p in paths if p.is_file()),None)
    if not args.browser or not args.browser.is_file():
        raise SystemExit('Supply --browser pointing to an installed Chromium-family browser')
    sparse=tmp/'sparse-ratios.scl'; keys=tmp/'range-gaps.kbm'; old=tmp/'old.scl'
    sparse.write_bytes('! test fixture\nIndependent tritave\n3\n5/4\n3/2\n3/1\n'.encode())
    keys.write_bytes(b'4\n57\n72\n60\n60\n200\n3\n0\nx\n1\n2\n')
    old.write_bytes(b'Previous scale\n1\n2/1\n')
    bad=tmp/'bad.scl';bad.write_bytes(b'bad\0data')
    net=[];errors=[]
    out.update({'html_sha256':digest(app.read_bytes()),'cli_sha256':digest(cli.read_bytes()),
                'playwright':importlib.metadata.version('playwright'),'platform':platform.system(),
                'node':subprocess.check_output(['node','--version'],text=True).strip(),
                'mode':'relocated file:// HTML, offline browser context, no server; real downloads and DOM; real Web Audio API instrumented at oscillator start',
                'hearing':'No human listening or physical speaker measurement was performed. OscillatorNode.start and its requested waveform/frequency were observed.'})
    with sync_playwright() as p:
        ctx=p.chromium.launch_persistent_context(str(tmp/'profile'),headless=True,executable_path=str(args.browser),offline=True,
                viewport={'width':1280,'height':960},accept_downloads=True,downloads_path=str(tmp/'downloads'),
                args=['--disk-cache-dir='+str(tmp/'disk-cache'),'--disable-background-networking','--disable-sync'])
        ctx.add_init_script(HOOK)
        ctx.on('request',lambda r: net.append(r.url) if urlsplit(r.url).scheme in ('http','https','ws','wss') else None)
        page=ctx.pages[0] if ctx.pages else ctx.new_page()
        page.on('pageerror',lambda err: errors.append(str(err)))
        page.on('websocket',lambda ws: net.append(ws.url))
        page.set_default_timeout(6500)
        page.goto(app.as_uri(),wait_until='load')
        out['browser_user_agent']=page.evaluate('navigator.userAgent')
        out['browser_version']=ctx.browser.version if ctx.browser else None
        assert not page.evaluate('navigator.onLine') and page.url==app.as_uri()
        assert "connect-src 'none'" in page.locator('meta[http-equiv="Content-Security-Policy"]').get_attribute('content')
        demo,info=compare(page,cli,ROOT/'examples/just-five.scl',ROOT/'examples/white-keys.kbm',tmp)
        assert demo['hz'][69]==440 and demo['hz'][63] is None
        assert page.locator('button[data-note="63"]').is_disabled()
        page.locator('button[data-note="69"]').click()
        wait(page,lambda:page.evaluate('__ktTones.length')>0,'actual audio node start')
        tone=page.evaluate('__ktTones[0]')
        assert tone['type']=='sine' and tone['state']=='running' and tone['hz']==440
        out['tone']=tone;out['default_demo']=info
        if args.screenshot:
            args.screenshot.parent.mkdir(parents=True,exist_ok=True)
            page.screenshot(path=str(args.screenshot),full_page=True)
        # Select files through the real input elements. Confirm dropping the demonstration mapping on a new SCL.
        page.locator('#sfile').set_input_files(sparse)
        wait(page,lambda:page.locator('#caption').inner_text()=='Independent tritave','SCL-only loaded')
        assert not page.locator('#custom').is_checked()
        _,out['scl_only']=compare(page,cli,sparse,None,tmp)
        def install_kbm(k):
            if not page.locator('#custom').is_checked():page.locator('#custom').check()
            page.locator('#kfile').set_input_files(k)
            wait(page,lambda: k.name in page.locator('#status').inner_text() and page.locator('#results').is_visible(),'keyboard applied')
        install_kbm(keys)
        used,out['restricted_tritave']=compare(page,cli,sparse,keys,tmp)
        expected={56:None,57:None,58:200*1.25/3,59:100,60:200,61:None,62:250,63:300,64:600,72:5400,73:None}
        for i,v in expected.items():
            assert (used['hz'][i] is None) if v is None else math.isclose(used['hz'][i],v,rel_tol=1e-14)
        # This mapped, audible key differs from its ordinary equal-temperament pitch.
        page.locator('button[data-note="62"]').click();wait(page,lambda:page.evaluate('__ktTones.length')==2,'custom oscillator')
        assert page.evaluate('__ktTones[1].hz')==250
        out['hand_checked_keys']=sorted(expected)
        out['custom_tone']=page.evaluate('__ktTones[1]')
        def gate(name):
            page.evaluate('(n)=>__ktReads.gates.add(n)&&true',name)
        def entered(name):
            wait(page,lambda:page.evaluate('(n)=>__ktReads.waiters.has(n)',name),'entered file read '+name)
        def release(name):
            page.evaluate('(n)=>{__ktReads.gates.delete(n);__ktReads.waiters.get(n)();__ktReads.waiters.delete(n)}',name)
            page.wait_for_timeout(55)
        # Delay reads of real file bytes to force deterministic completion order.
        for reverse in [False,True]:
            page.select_option('#preset','just');page.locator('#load').click()
            gate(sparse.name);gate(keys.name)
            page.locator('#sfile').set_input_files(sparse);entered(sparse.name)
            if not page.locator('#custom').is_checked():page.locator('#custom').check()
            page.locator('#kfile').set_input_files(keys);entered(keys.name)
            a,b=(sparse.name,keys.name) if reverse else (keys.name,sparse.name)
            release(a)
            assert page.locator('#results').is_hidden() and page.locator('#run').is_disabled()
            release(b); compare(page,cli,sparse,keys,tmp)
        gate(old.name);page.locator('#sfile').set_input_files(old);entered(old.name)
        page.locator('#sfile').set_input_files(sparse)
        wait(page,lambda:page.locator('#results').is_visible(),'newer same field')
        release(old.name)
        assert 'Independent tritave' in page.locator('#scl').input_value()
        compare(page,cli,sparse,keys,tmp)
        page.locator('#sfile').set_input_files(bad)
        wait(page,lambda:page.locator('#status').get_attribute('data-kind')=='error','NUL rejection')
        assert page.locator('#results').is_hidden() and page.locator('#rows tr').count()==0 and page.locator('#run').is_disabled()
        page.locator('#kfile').set_input_files(keys)
        wait(page,lambda:page.evaluate("document.querySelector('#kfile').files.length===0"),'file selection cleared')
        page.wait_for_timeout(80)
        assert page.locator('#results').is_hidden() and page.locator('#run').is_disabled()
        page.locator('#sfile').set_input_files(sparse);compare(page,cli,sparse,keys,tmp)
        page.locator('#scl').fill('bad count\n2\n3/2');page.locator('#run').click()
        assert page.locator('#status').get_attribute('data-kind')=='error' and page.locator('#results').is_hidden()
        page.select_option('#preset','equal');page.locator('#load').click()
        equal,out['equal_recovery']=compare(page,cli,ROOT/'examples/equal.scl',None,tmp)
        assert equal['hz'][69]==440 and len([n for n in equal['hz'] if n])==128
        out['ui_regressions']=['SCL alone releases demonstration KBM','both cross-field completion orders wait and use the selected pair',
            'same-field replacement ignores stale completion','NUL file blocks stale results even after a different field is loaded',
            'file replacement recovers','syntax error clears output, preset recovers']
        if args.public:
            pairs=[(ROOT/'.work/factory.scl',ROOT/'.work/factory.kbm'),
                   tuple(ROOT/'.work/tuning-library-d6fcc08f938cc2ad812b82f83e59e2b4070afdb7/tests/data'/n for n in ('31edo.scl','31edo_meantone.kbm'))]
            expected_hashes={'factory.scl':'5ebd9f6af27cb7b9d30f436f4f445ff0893fbbe5398cd1c3510f29e1e53dc6fe',
                'factory.kbm':'4b5bf36b3982f53b42f57ef4249ec839ac5e962d4373a2723e34f53d2c45eeda',
                '31edo.scl':'70fbcf5ea1cb73ff3b76bbbc1164c51048159ac77d5c7f62f2769aae65164855',
                '31edo_meantone.kbm':'a0042084e47b5b7c988e481bcee9966297e61080659f94ba1d56e9e44c350475'}
            out['public']=[]
            for scale,keymap in pairs:
                if not scale.is_file() or not keymap.is_file():raise SystemExit('Run tools/public_samples.py first for --public')
                assert all(digest(p.read_bytes())==expected_hashes[p.name] for p in (scale,keymap))
                page.locator('#sfile').set_input_files(scale)
                wait(page,lambda:scale.name in page.locator('#status').inner_text(),'public SCL loaded')
                install_kbm(keymap); _,info=compare(page,cli,scale,keymap,tmp)
                out['public'].append(info)
        page.wait_for_timeout(150);ctx.close()
    assert not net and not errors,(net,errors)
    out['remote_page_requests']=net;out['page_errors']=errors;out['result']='pass'

def main():
    arg=argparse.ArgumentParser(description=__doc__)
    arg.add_argument('--html',type=Path,default=ROOT/'artifacts/KeyTemper.html')
    arg.add_argument('--cli',type=Path,default=ROOT/'artifacts/KeyTemper.mjs')
    arg.add_argument('--report',type=Path,default=ROOT/'.work/browser.json')
    arg.add_argument('--screenshot',type=Path)
    arg.add_argument('--browser',type=Path)
    arg.add_argument('--public',action='store_true')
    args=arg.parse_args();work=ROOT/'.work';work.mkdir(exist_ok=True)
    report={}
    with tempfile.TemporaryDirectory(dir=work) as td:run(args,Path(td),report)
    args.report.parent.mkdir(parents=True,exist_ok=True)
    args.report.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print('PASS offline browser, 128 rows per case, cross/same-field races, Web Audio and exports; public sets:',len(report.get('public',[])))
if __name__=='__main__':
    main()
