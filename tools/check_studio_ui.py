"""Offline, black-box Studio acceptance, on the shipped HTML and equivalent CLI.
Use --html/--cli to validate copies extracted from a release. Requires installed
Python Playwright, Node, and a Chromium-family browser; no network access.
"""
from pathlib import Path
import argparse, hashlib, importlib.metadata, json, os, platform, shutil, struct, subprocess, tempfile, time, wave
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[1]
def hashb(b):return hashlib.sha256(b).hexdigest()
def cli(app,*args):
    r=subprocess.run(['node',str(app),*map(str,args)],cwd=app.parent,check=True,capture_output=True,encoding='utf8',timeout=40)
    return r.stdout
def until(p,check,why):
    stop=time.monotonic()+15
    while time.monotonic()<stop:
        if check():return
        p.wait_for_timeout(20)
    raise AssertionError(why+' | '+p.locator('#status').inner_text())
def state(p):return p.locator('#status').inner_text()
def report(p):return json.loads(p.locator('#details').text_content())
def ready(p):
    return p.locator('#inspect').is_enabled() and p.locator('#status').get_attribute('data-error')!='true'
def done(p):
    return p.locator('#status').get_attribute('data-error')=='true' or bool(p.locator('#details').text_content().strip())
def inspect_pair(p,expected):
    p.locator('#inspect').click()
    until(p,lambda:done(p),'inspection completed')
    assert report(p)==expected
    assert p.locator('#tracks').inner_text()==str(expected['tracks'])
    assert p.locator('#n').inner_text()==str(sum(part['attacks'] for part in expected['parts']))
    assert p.locator('#output').is_hidden()
def export(p,tmp,app,op,song,scl,kbm,tag,extra=None):
    extra=extra or []
    ext={'bend':'mid','render':'wav','syx':'syx'}[op]
    cmd='syx-export' if op=='syx' else op
    name=tmp/(tag+'-expected.'+ext)
    args=([song] if op!='syx' else [])+['--scl',scl]+(['--kbm',kbm] if kbm else [])+extra
    cli(app,cmd,*args,'--out',name)
    p.locator('#'+op).click()
    until(p,lambda:done(p),op+' completed')
    assert p.locator('#status').get_attribute('data-error')!='true',state(p)
    assert p.locator('#audio').is_visible()==(op=='render')
    with p.expect_download(timeout=8000) as down:p.locator('#save').click()
    dl=down.value;assert dl.suggested_filename=='KeyTemper.'+ext
    seen=tmp/(tag+'-actual.'+ext);dl.save_as(seen)
    b=seen.read_bytes();assert b==name.read_bytes(),(tag,ext,hashb(b),hashb(name.read_bytes()))
    row={'bytes':len(b),'sha256':hashb(b),'cli_byte_identical':True}
    if op=='render':
        with wave.open(str(seen),'rb') as wf:
            row.update(frames=wf.getnframes(),rate=wf.getframerate(),channels=wf.getnchannels());assert wf.getframerate()==44100 and wf.getsampwidth()==2
        # Start an actual media element after a genuine Playwright button click.
        # Inspect decoding/playback state; headless mode cannot verify a loudspeaker.
        play=p.locator('#audio').evaluate('async a=>{await a.play();return {paused:a.paused,duration:a.duration}}')
        assert not play['paused'] and abs(play['duration']-row['frames']/row['rate'])<.002
        until(p,lambda:p.locator('#audio').evaluate('x=>x.currentTime')>0,'media time advances')
        p.locator('#audio').evaluate('a=>a.pause()')
    if op=='bend':
        assert b.startswith(b'MThd') and json.loads(cli(app,'inspect',seen))['tracks']>=1
    if op=='syx':
        assert b[0]==0xf0 and b[-1]==0xf7
        assert json.loads(cli(app,'syx-inspect',seen))
    return row
def find_browser(explicit):
    if explicit:return explicit.resolve()
    for base in [os.environ.get('ProgramFiles(x86)',''),os.environ.get('ProgramFiles','')]:
        for child in ['Microsoft/Edge/Application/msedge.exe','Google/Chrome/Application/chrome.exe']:
            q=Path(base)/child
            if q.is_file():return q
    for cmd in ['chromium','chromium-browser','google-chrome','microsoft-edge']:
        if x:=shutil.which(cmd):return Path(x)
    raise SystemExit('Pass --browser /path/to/chromium')
def run(args,tmp):
    app=tmp/'moved studio.mjs';html=tmp/'offline music.html';shutil.copy(args.cli,app);shutil.copy(args.html,html)
    ex=ROOT/'examples';song=ex/'phrase.mid';scl=ex/'studio31.scl';kbm=ex/'studio31.kbm'
    # Independent type-0 input: C, F, overlapping G, three different velocities/sustain durations.
    events=bytes.fromhex('00 ff 51 03 07 a1 20 00 90 3c 50 30 80 3c 00 00 90 41 40 18 90 43 64 30 80 41 00 18 80 43 00 00 ff 2f 00')
    own=tmp/'short.mid';own.write_bytes(b'MThd'+struct.pack('>IHHH',6,0,1,96)+b'MTrk'+struct.pack('>I',len(events))+events)
    own_s=tmp/'scale.scl';own_s.write_text('Custom twelve\n12\n'+'\n'.join(str(100*i)+'.0' for i in range(1,12))+'\n2/1\n',encoding='utf8')
    own_k=tmp/'map.kbm';own_k.write_bytes(b'0\n0\n127\n60\n69\n442\n0\n')
    bad_s=tmp/'bad.scl';bad_s.write_bytes(b'bad\0data')
    bad_m=tmp/'broken.mid';bad_m.write_bytes(b'MThd\0\0')
    remote=[];errors=[]
    result={'status':'pass','html_sha256':hashb(html.read_bytes()),'cli_sha256':hashb(app.read_bytes()),'platform':platform.system(),'node':subprocess.check_output(['node','-v'],text=True).strip(),'playwright':importlib.metadata.version('playwright'),'protocol':'relocated file:// HTML, offline context; distinct real CLI process; browser downloads verified byte-for-byte','inputs':{p.name:hashb(p.read_bytes()) for p in [song,scl,kbm,own,own_s,own_k]},'downloads':{}}
    with sync_playwright() as pw:
        ctx=pw.chromium.launch_persistent_context(str(tmp/'profile'),headless=True,executable_path=str(find_browser(args.browser)),offline=True,viewport={'width':1380,'height':940},accept_downloads=True,downloads_path=str(tmp/'downloads'),args=['--disable-background-networking','--disable-sync','--disk-cache-dir='+str(tmp/'cache')])
        ctx.on('request',lambda req: remote.append(req.url) if urlsplit(req.url).scheme in ('https','http','ws','wss') else None)
        p=ctx.pages[0] if ctx.pages else ctx.new_page();p.set_default_timeout(9000)
        p.on('pageerror',lambda e:errors.append(str(e)));p.on('websocket',lambda ws:remote.append(ws.url))
        p.goto(html.as_uri(),wait_until='load')
        assert p.url==html.as_uri() and not p.evaluate('navigator.onLine')
        assert "connect-src 'none'" in p.locator('meta[http-equiv="Content-Security-Policy"]').get_attribute('content')
        until(p,lambda:done(p),'first auto inspect')
        expected=json.loads(cli(app,'inspect',song,'--scl',scl,'--kbm',kbm))
        assert report(p)==expected
        result['edge_version']=ctx.browser.version;result['initial_inspect_matches_cli']=True
        for op in ['render','bend','syx']:
            extra=['--start','0','--stop','5','--sample-rate','44100','--wave','sine'] if op=='render' else []
            result['downloads']['demo_'+op]=export(p,tmp,app,op,song,scl,kbm,'demo-'+op,extra)
            if args.screenshot and op=='render':
                args.screenshot.parent.mkdir(parents=True,exist_ok=True);p.screenshot(path=str(args.screenshot),full_page=False)
        # The real worker is launched, then the preset is changed in the same
        # event-loop turn, before any worker result can be delivered to the DOM.
        race=p.evaluate("""()=>{document.getElementById('render').click();const was=document.getElementById('status').textContent;const sel=document.getElementById('preset');sel.value='12';sel.dispatchEvent(new Event('change'));return was;}""")
        assert '处理中' in race
        p.wait_for_timeout(200)
        assert p.locator('#output').is_hidden() and p.locator('#details').text_content()=='' and p.locator('#save').get_attribute('href') is None and not p.locator('#audio').get_attribute('src')
        inspect_pair(p,json.loads(cli(app,'inspect',song,'--scl',ex/'equal.scl')))
        result['cancel_running_render_on_preset_switch']=True
        # A nonempty silent interval must not be described as heard notes.
        quiet=tmp/'rest.mid'
        eot=bytes.fromhex('60 ff 2f 00')
        quiet.write_bytes(b'MThd'+struct.pack('>IHHH',6,0,1,96)+b'MTrk'+struct.pack('>I',len(eot))+eot)
        p.locator('#song').set_input_files(quiet)
        until(p,lambda:ready(p),'silent input loaded')
        p.locator('#render').click()
        until(p,lambda:done(p),'silent render finished')
        assert '静音' in state(p) and p.locator('#audio').is_visible()
        assert report(p)['nonzero_samples']==0 and not report(p)['has_signal']
        result['silent_wav_identified']=True
        p.locator('#song').set_input_files(own)
        until(p,lambda:ready(p) and p.locator('#source').inner_text()==own.name,'custom song loaded')
        p.locator('#preset').select_option('custom')
        assert not p.locator('#inspect').is_enabled()
        p.locator('#scale').set_input_files(own_s);p.locator('#mapping').set_input_files(own_k)
        until(p,lambda:ready(p),'custom Scala pair accepted')
        expected=json.loads(cli(app,'inspect',own,'--scl',own_s,'--kbm',own_k))
        inspect_pair(p,expected)
        p.locator('#from').fill('0.05');p.locator('#until').fill('0.6');p.locator('#wave').select_option('triangle')
        assert p.locator('#details').text_content()==''
        result['downloads']['custom_render']=export(p,tmp,app,'render',own,own_s,own_k,'custom',['--start','0.05','--stop','0.6','--sample-rate','44100','--wave','triangle'])
        result['downloads']['custom_bend']=export(p,tmp,app,'bend',own,own_s,own_k,'custom')
        result['downloads']['custom_syx']=export(p,tmp,app,'syx',own,own_s,own_k,'custom')
        p.locator('#nomap').click()
        inspect_pair(p,json.loads(cli(app,'inspect',own,'--scl',own_s)))
        p.locator('#scale').set_input_files(bad_s)
        until(p,lambda:p.locator('#status').get_attribute('data-error')=='true','reject binary Scala')
        assert not p.locator('#inspect').is_enabled() and p.locator('#output').is_hidden()
        p.locator('#scale').set_input_files(own_s)
        until(p,lambda:ready(p),'SCL recovery')
        p.locator('#song').set_input_files(bad_m)
        until(p,lambda:ready(p),'bad MIDI passed to decoder')
        p.locator('#inspect').click()
        until(p,lambda:p.locator('#status').get_attribute('data-error')=='true','MIDI decoder rejects truncated input')
        assert p.locator('#details').text_content()=='' and p.locator('#output').is_hidden()
        p.locator('#song').set_input_files(own);until(p,lambda:ready(p),'valid MIDI recovery')
        inspect_pair(p,json.loads(cli(app,'inspect',own,'--scl',own_s)))
        p.locator('#until').fill('100');p.locator('#render').click()
        assert p.locator('#status').get_attribute('data-error')=='true' and p.locator('#output').is_hidden()
        p.locator('#reset').click();until(p,lambda:done(p),'reset auto-inspect');assert report(p)==json.loads(cli(app,'inspect',song,'--scl',scl,'--kbm',kbm))
        assert not errors and not remote,(errors,remote)
        result.update(rejected_and_recovered=['binary SCL','truncated SMF','beyond 60 s browser window'],requests_outside_device=remote,page_errors=errors,hw='Audio element decoded and played WAV with advancing playback clock. No human listening or physical hardware/MIDI testing.')
        ctx.close()
    return result
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--html',type=Path,default=ROOT/'artifacts/KeyTemper-Studio.html');a.add_argument('--cli',type=Path,default=ROOT/'artifacts/KeyTemper-Studio.mjs');a.add_argument('--report',type=Path,default=ROOT/'evidence/studio-browser.json');a.add_argument('--browser',type=Path);a.add_argument('--screenshot',type=Path)
    opt=a.parse_args();cache=ROOT/'.work';cache.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as d:result=run(opt,Path(d))
    opt.report.parent.mkdir(parents=True,exist_ok=True);opt.report.write_bytes((json.dumps(result,indent=2,ensure_ascii=False)+'\n').encode())
    print('PASS offline Studio, six binary outputs, media decode and playback, stale worker result cancellation, error recovery')
