"""Fetch only the pinned test oracle JS; never install it as a dependency."""
import hashlib, io, tarfile, urllib.request
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
if __name__ == '__main__':
    data = urllib.request.urlopen('https://registry.npmjs.org/jzz/-/jzz-1.9.6.tgz', timeout=60).read()
    if hashlib.sha256(data).hexdigest() != '24ceb602fada5eedb16b6f28af394bcfad6c69d51fa32b720e63312b2ab1ee37':
        raise ValueError('unexpected archive')
    with tarfile.open(fileobj=io.BytesIO(data)) as tg:
        js = tg.extractfile('package/javascript/JZZ.js').read()
    if hashlib.sha256(js).hexdigest() != '33a333215fb82db776ebca4a3c966fc4e06cc15248238f1bc5e2d141f915d5da':
        raise ValueError('unexpected independent oracle')
    path = ROOT / '.work/mts/JZZ.cjs'
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(js)
    print(path)
