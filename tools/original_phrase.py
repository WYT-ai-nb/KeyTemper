"""Generate our short two-track demo song, no external scores or assets."""
from pathlib import Path
import struct
R=Path(__file__).resolve().parents[1]
def vlq(n):
    v=[n&127]; n>>=7
    while n:v.append(128|(n&127));n>>=7
    return bytes(reversed(v))
def track(items):
    buf=bytearray();prev=0
    for tick,ev in sorted(items,key=lambda row:row[0]):
        buf.extend(vlq(tick-prev));buf.extend(ev);prev=tick
    buf.extend(bytes.fromhex('00ff2f00'))
    return b'MTrk'+struct.pack('>I',len(buf))+buf
def phrase():
    conductor=track([(0,bytes.fromhex('ff510307a120')),(0,bytes.fromhex('ff580404021808')),(960,bytes.fromhex('ff51030927c0'))])
    notes=[(0,180,69),(240,420,70),(480,660,71),(720,900,69),(960,1620,69),(960,1620,73),(960,1620,76)]
    events=[(0,bytes([0xc0,0])),(0,bytes([0xb0,10,64]))]
    for a,b,k in notes:events.extend([(a,bytes([0x90,k,90])),(b,bytes([0x80,k,0]))])
    return b'MThd'+struct.pack('>IHHH',6,1,2,240)+conductor+track(events)
if __name__=='__main__':(R/'examples/phrase.mid').write_bytes(phrase())
