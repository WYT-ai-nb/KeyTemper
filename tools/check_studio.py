"""Check the shipped CLI with public music, analytical pitch, and independent MIDI decoding."""
from pathlib import Path
import argparse, csv, hashlib, io, json, math, shutil, struct, subprocess, tempfile, wave, sys
R=Path(__file__).resolve().parents[1]
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main(args):
    cli=args.cli.resolve();w=R/'.work';w.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=w) as d:
        tmp=Path(d);app=tmp/'music tool.mjs';shutil.copyfile(cli,app)
        for f in ['phrase.mid','equal.scl','studio31.scl','studio31.kbm','just-five.scl','white-keys.kbm']:
            shutil.copyfile(R/'examples'/f,tmp/f)
        cmds=[]
        def call(*parts,ok=True):
            q=subprocess.run(['node',str(app),*map(str,parts)],cwd=tmp,capture_output=True,encoding='utf8',errors='replace',timeout=90)
            cmds.append([list(map(str,parts)),q.returncode])
            if ok:
                assert q.returncode==0,(str(parts),q.stderr)
            else:
                assert q.returncode==2 and not q.stdout,(str(parts),q.stderr,q.stdout)
            return q.stdout
        def data(*args):return json.loads(call(*args))
        tuning=['--scl','studio31.scl','--kbm','studio31.kbm']; midi='phrase.mid'
        info=data('inspect',midi,*tuning)
        assert info['ppqn']==240 and info['tracks']==2 and info['duration_seconds']==3.65
        assert sum(x['attacks'] for x in info['keys'])==7
        assert abs(next(x for x in info['keys'] if x['midi']==70)['hz']-440*2**(3/31))<1e-7
        table=data('table',*tuning)['hz'];call('table',*tuning,'--csv','--out','before.csv')
        call('scala-from-csv','before.csv','--out','reimport')
        call('table','--scl','reimport/tuning.scl','--kbm','reimport/tuning.kbm','--csv','--out','after.csv')
        diff=data('compare','before.csv','after.csv')
        assert diff['both_mapped']==128 and diff['unchanged_within_tolerance']==128 and isinstance(diff['rms_cents'],(int,float))
        pitch=data('keyboard',*tuning)
        assert len(pitch['keys'])==128 and pitch['worst_cents']<=.01221
        rep=data('bend',midi,*tuning,'--out','out.mid')
        assert rep['sent_notes']==7 and rep['peak_voices']==3 and rep['worst_quantization_cents']<.01221
        before=digest(tmp/'out.mid');call('bend',midi,*tuning,'--out','out.mid',ok=False);assert digest(tmp/'out.mid')==before
        track=data('pitch-track','out.mid')
        targets=[69,70,71,69,69,73,76]
        assert len(track['segments'])==7
        for seg,k in zip(track['segments'],targets):assert abs(1200*math.log2(seg['hz']/table[k]))<=.01221
        csvrows=list(csv.DictReader(io.StringIO(call('pitch-track','out.mid','--csv'))))
        assert len(csvrows)==7 and abs(float(csvrows[1]['hz'])-table[70])<.01
        # Re-render an already-bent score only after explicit note-level simplification.
        call('render','out.mid','--out','bad.wav',ok=False);assert not (tmp/'bad.wav').exists()
        out=data('render',midi,*tuning,'--sample-rate','24000','--channels','1','--out','heard.wav')
        assert out['audible_notes']==7
        with wave.open(str(tmp/'heard.wav')) as f:
            assert (f.getframerate(),f.getnchannels(),f.getsampwidth())==(24000,1,2)
            f.setpos(15000);samples=struct.unpack('<3600h',f.readframes(3600))
        crossings=[i-samples[i]/(samples[i+1]-samples[i]) for i in range(len(samples)-1) if samples[i]<=0<samples[i+1]]
        observed=(len(crossings)-1)*24000/(crossings[-1]-crossings[0]);assert abs(observed-table[70])<.08,observed
        quiet=data('render',midi,*tuning,'--gain','0','--out','mute.wav')
        assert quiet['audible_notes']==0 and quiet['scheduled_notes']==7 and quiet['nonzero_samples']==0 and not quiet['has_signal']
        quiet_info=data('wav-info','mute.wav')
        assert all(ch['peak']==0 for ch in quiet_info['levels'])
        high=data('render',midi,'--sample-rate','8000','--transpose','47','--out','above.wav')
        assert high['out_of_band_notes']==7 and high['audible_notes']==0 and not high['has_signal']
        cut=data('render',midi,*tuning,'--polyphony','1','--out','mono-voice.wav')
        assert cut['stolen_voices']>0 and cut['peak_voices']==1 and cut['has_signal']
        stems=data('stems',midi,*tuning,'--out','stems')
        manifest=(tmp/'stems'/'manifest.json').read_bytes()
        assert json.loads(manifest)==stems and stems['requires_independent_receivers']
        assert sum(row['summary']['sent_notes'] for row in stems['stems'])==7
        for row in stems['stems']:
            assert data('inspect','stems/'+row['file'])['duration_seconds']==info['duration_seconds']
        call('stems',midi,*tuning,'--out','stems',ok=False)
        assert (tmp/'stems'/'manifest.json').read_bytes()==manifest
        call('notes',midi,'--channel','0',ok=False)
        assert data('notes',midi,'--channel','1')['notes']
        wi=data('wav-info','heard.wav');tn=data('tone','heard.wav','--first','15000','--count','3600','--low','300','--high','800')
        assert tn['status']=='pitched' and abs(tn['hz']-observed)<2
        bank=['--bank','9','--program','3'];sy=data('syx-export','--scl','equal.scl',*bank,'--out','tuning.syx')
        assert sy['frames']==1
        hx=data('syx-read','tuning.syx',*bank);assert len(hx['hz'])==128 and abs(hx['hz'][69]-440)<1e-8
        assert len(data('syx-inspect','tuning.syx')['messages'])==1
        assert data('syx-range','--scl','just-five.scl','--kbm','white-keys.kbm')['issues']
        call('syx-export','--scl','just-five.scl','--kbm','white-keys.kbm','--out','outside.syx',ok=False)
        assert not (tmp/'outside.syx').exists()
        delta=data('syx-delta','equal.scl','--scl','equal.scl','--out','zero.syx')
        assert delta['changed']==0 and not (tmp/'zero.syx').exists() and delta['written'] is False
        call('divide','--steps','13','--ratio','3','--out','third.scl')
        call('select','third.scl','--degrees','2,5,8','--out','four.scl');call('rotate','four.scl','--degree','1','--out','mode.scl')
        call('anchor','--key','60','--hz','220','--out','t.kbm');mode=data('table','--scl','mode.scl','--kbm','t.kbm')
        assert mode['steps']==4 and mode['hz'][60]==220 and math.isclose(mode['hz'][64],660,rel_tol=1e-12)
        for argv in [('inspect','bad.mid'),('render',midi,'--out','x','--wave','noise'),('render',midi,'--stop','0','--out','x'),
                     ('bend',midi,'--range','0','--out','r'),('table','--unrecognized'),('table','--csv','--csv'),
                     ('select','equal.scl','--degrees','1x,4'),('scala-from-csv','before.csv','--out','reimport')]:
            call(*argv,ok=False)
        real={}
        if args.public:
            wh=w/'smf-reference/mido-1.3.3-py3-none-any.whl';sys.path.insert(0,str(wh));import mido
            score=w/'smf-reference/upstream.mid';shutil.copyfile(score,tmp/'public.mid')
            public=mido.MidiFile(str(score));parsed=data('inspect','public.mid')
            assert len(public.tracks)==parsed['tracks'] and public.ticks_per_beat==parsed['ppqn']
            assert math.isclose(public.length,parsed['duration_seconds'],abs_tol=1e-6)
            preview=data('render','public.mid','--start','6','--stop','8','--simplify','--sample-rate','24000','--out','public.wav')
            assert preview['audible_notes']>0
            with wave.open(str(tmp/'public.wav')) as f: assert f.getnframes()>=48000 and f.getframerate()==24000
            mid=mido.MidiFile(str(tmp/'out.mid'));bend=[0]*16;rpn=[[127,127] for _ in range(16)];limits=[None]*16;actual=[]
            for msg in mido.merge_tracks(mid.tracks):
                if msg.type=='pitchwheel':bend[msg.channel]=msg.pitch
                if msg.type=='control_change':
                    c=msg.channel
                    if msg.control==101:rpn[c][0]=msg.value
                    if msg.control==100:rpn[c][1]=msg.value
                    if msg.control==6 and rpn[c]==[0,0]:limits[c]=msg.value
                if msg.type=='note_on' and msg.velocity:
                    c=msg.channel;assert limits[c]==2
                    actual.append(440.*2**((msg.note-69+bend[c]*limits[c]/8192)/12))
            errors=[abs(1200*math.log2(f/table[k])) for f,k in zip(actual,targets)]
            assert len(actual)==7 and max(errors)<.01221
            real={'source_sha256':digest(score),'duration_seconds':public.length,'events':sum(map(len,public.tracks)),
                'preview_notes':preview['audible_notes'],'original_demo_mido_readback_notes':len(actual),'max_bend_error_cents':max(errors)}
        result={'result':'pass','studio_cli_sha256':digest(app),'node':subprocess.check_output(['node','-v'],text=True).strip(),
                'command_count':len(cmds),'expected_error_commands':sum(1 for _,code in cmds if code==2),
                'measured_wav_hz':observed,'expected_hz':table[70],'public_checks':real,'commands':cmds}
        if args.report:args.report.write_bytes((json.dumps(result,ensure_ascii=False,indent=2)+'\n').encode())
        print('PASS',len(cmds),'CLI invocations, WAV',round(observed,6),'Hz, public',bool(real))
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('--cli',type=Path,default=R/'artifacts/KeyTemper-Studio.mjs');a.add_argument('--report',type=Path);a.add_argument('--public',action='store_true');main(a.parse_args())
