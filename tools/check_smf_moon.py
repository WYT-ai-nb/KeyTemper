"""Registry baseline and data-level interoperability; no source from CAIMEOX is compiled."""
from pathlib import Path
import argparse,hashlib,json,tempfile,urllib.request,zipfile
import check_smf
R=Path(__file__).resolve().parents[1];CACHE=R/'.work/smf-reference'
URL='https://download.mooncakes.io/user/CAIMEOX/midi/0.1.0.zip'
SHA='2306c0068efb481f03bd339216184c22e9bb8c1c5e52af06d4dd0e396006dad4'
def main():
 a=argparse.ArgumentParser();a.add_argument('--fetch',action='store_true');a.add_argument('--report',type=Path);o=a.parse_args()
 check_smf.stage(o.fetch);import mido
 pkg=CACHE/'moon-midi.zip'
 if not pkg.exists() and o.fetch:
  b=urllib.request.urlopen(URL,timeout=45).read()
  if hashlib.sha256(b).hexdigest()!=SHA:raise ValueError('unexpected registry ZIP')
  pkg.write_bytes(b)
 assert hashlib.sha256(pkg.read_bytes()).hexdigest()==SHA
 with tempfile.TemporaryDirectory(dir=CACHE) as td:
  tmp=Path(td);check_smf.harness(tmp)
  with zipfile.ZipFile(pkg) as z:
   meta=json.loads(z.read('src/moon.pkg.json'))
   assert meta['targets']['*.mbt']==['native']
   assert z.read('resources/star_wars.mid')==z.read('src/test/star-wars.mid')
   tune=tmp/'registry-fixture.mid';tune.write_bytes(z.read('resources/star_wars.mid'))
  case=check_smf.verify(mido,tmp,tune)
 result={'result':'pass','mode':'data-level interoperability with the published sample; no cross-backend upstream adoption claim','module':'CAIMEOX/midi@0.1.0','registry_source':URL,'sha256':SHA,'library_source_targets_in_published_manifest':meta['targets'],'fixture_path':'resources/star_wars.mid','case':case,'limitations':'The unchanged legacy package contains moon.mod.json and *.mbt targets native only; not represented here as a JS/Wasm integration. External package/fixture stay in ignored cache.'}
 if o.report:o.report.write_text(json.dumps(result,indent=2)+'\n',encoding='utf8')
 print(json.dumps(result))
if __name__=='__main__':main()
