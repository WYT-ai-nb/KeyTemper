"""Download fixed third-party inputs and reference headers into .work only."""
from pathlib import Path
import hashlib, io, json, urllib.request, zipfile
from urllib.parse import quote
R=Path(__file__).resolve().parents[1]
SHA='d6fcc08f938cc2ad812b82f83e59e2b4070afdb7'
SURGE='4bf71e6ad022e2b6d57e535cd67b404a4718f331'
FOLDER='resources/data/tuning_library/Equal Linear Temperaments 17-71/'
def pull(url):
    return urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'KeyTemper-local-verification'}),timeout=90).read()
def main():
    store=R/'.work';store.mkdir(exist_ok=True)
    path=store/('tuning-library-'+SHA)
    if not path.exists():
        blob=pull('https://codeload.github.com/surge-synthesizer/tuning-library/zip/'+SHA)
        assert hashlib.sha256(blob).hexdigest()=='41eeaf74884a6a1113d4923382bdb368e95b05301619d063e34f5f87d85e88bc'
        with zipfile.ZipFile(io.BytesIO(blob)) as z:
            assert all(not n.startswith('/') and '..' not in Path(n).parts for n in z.namelist())
            z.extractall(store)
    for fname,local in [('Pythagorean 12.scl','factory.scl'),('Halberstadt 60-440-69.kbm','factory.kbm')]:
        b=pull('https://raw.githubusercontent.com/surge-synthesizer/surge/'+SURGE+'/'+quote(FOLDER+fname))
        expected={'factory.scl':'5ebd9f6af27cb7b9d30f436f4f445ff0893fbbe5398cd1c3510f29e1e53dc6fe','factory.kbm':'4b5bf36b3982f53b42f57ef4249ec839ac5e962d4373a2723e34f53d2c45eeda'}
        if hashlib.sha256(b).hexdigest()!=expected[local]:raise ValueError('fixed source input checksum mismatch')
        print(local,len(b),hashlib.sha256(b).hexdigest());(store/local).write_bytes(b)
if __name__=='__main__':main()
