"""Check the official Scala scale archive through the standalone MoonBit parser.
Usage: python -B tools/check_archive.py .work/scales.raw.zip --report evidence/scala-archive.json
Reads a local zip only. No member is extracted; source files are not distributed.
"""
from __future__ import annotations
import argparse, collections, decimal, hashlib, json, math, re, shutil, subprocess, tempfile, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
URL = "https://www.huygens-fokker.org/docs/scales.zip"
PIN = "d2218f2fa6acd3b11c116e0626bd178af927636e2ed26d0ab7a4c27741b97b9a"
BRIDGE = '''///|
#export_name("parse_one")
pub fn parse_one(text : String) -> String {
  try {
    let scale = @kt.parse_scl(text)
    let cents : Array[Json] = []
    for c in scale.cents { cents.push(Json(c)) }
    ({"cents": Json(cents), "description": Json(scale.description)} : Json).stringify()
  } catch {
    @kt.Invalid(line, reason) => ({"line": Json(line), "reason": Json(reason)} : Json).stringify()
  }
}
'''
MOON_PKG = '''import { "local/keytemper" @kt }
pkgtype(kind: "foreign_library")
supported_targets = "+js"
options(link: { "js": { "format": "esm" } })
'''

def compare(text, result):
    # Independent direct reading of the archive's declared intervals. Decimal
    # logarithms are evaluated before converting the scalar oracle to binary64.
    lines = [v.strip() for v in text.splitlines() if not v.lstrip().startswith("!")]
    if not lines: raise ValueError("empty")
    desc = lines[0]
    body = [v for v in lines[1:] if v]
    n = int(body[0]); pitches = body[1:]
    if desc != result["description"] or n != len(pitches) or n != len(result["cents"]):
        raise ValueError("description/count mismatch")
    maximum = 0
    with decimal.localcontext() as ctx:
        ctx.prec = 38
        D = decimal.Decimal
        log2 = D(2).ln()
        for idx,(p,c) in enumerate(zip(pitches,result["cents"])):
            token = re.split(r"[\t !]",p,maxsplit=1)[0]
            if "." in token: want = D(token)
            else:
                ratio = token.split("/")
                want = (D(ratio[0])/(D(ratio[1]) if len(ratio)>1 else D(1))).ln()/log2*1200
            diff = abs(float(want)-c)
            if not math.isfinite(c) or not math.isclose(float(want), c, rel_tol=1e-13, abs_tol=1e-9):
                raise ValueError(f"degree {idx+1} numeric mismatch")
            maximum = max(maximum,diff)
    return maximum,n

def run(path,report,allow_updated):
    raw = path.read_bytes(); digest = hashlib.sha256(raw).hexdigest()
    if digest != PIN and not allow_updated: raise ValueError("archive fingerprint differs; --allow-updated is required to survey a new snapshot")
    limit = 64*1024*1024
    if len(raw)>limit:raise ValueError("oversized archive")
    with zipfile.ZipFile(path) as z:
        members = sorted((i for i in z.infolist() if i.filename.lower().endswith(".scl")),key=lambda e:e.filename)
        if not members or len(members)>20000 or sum(i.file_size for i in members)>limit:
            raise ValueError("unexpected archive member count or size")
        if max(i.file_size for i in members)>1048576:raise ValueError("oversized scale member")
        if len({i.filename for i in members})!=len(members):raise ValueError("duplicate member name")
        names = [m.filename for m in members]
        docs = [z.read(m).decode("latin1") for m in members]
    base=ROOT/".work";base.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=base) as d:
        tmp=Path(d);(tmp/"driver").mkdir()
        (tmp/"moon.mod").write_text('name = "local/keytemper"\nversion = "0.1.0"\npreferred_target = "js"\n',encoding="utf8")
        (tmp/"moon.pkg").write_text('import { "moonbitlang/core/math", "moonbitlang/core/string" }\n',encoding="utf8")
        shutil.copyfile(ROOT/"parser.mbt",tmp/"parser.mbt")
        (tmp/"driver"/"driver.mbt").write_text(BRIDGE,encoding="utf8")
        (tmp/"driver"/"moon.pkg").write_text(MOON_PKG,encoding="utf8")
        subprocess.run(["moon","build","--target","js","--release","--deny-warn"],cwd=tmp,check=True)
        entry=next((tmp/"_build").rglob("driver.js"))
        checked=subprocess.run(["node",ROOT/"tools"/"check_archive.mjs",entry],cwd=tmp,input=json.dumps(docs).encode(),stdout=subprocess.PIPE,check=True)
        fetched=json.loads(checked.stdout)
    fail=[]; mismatch=[]; counter=collections.Counter(); total=0; maxerr=0.; maxfile=""; parsed=0
    if len(docs)!=len(fetched):raise AssertionError("driver output count")
    for name,doc,item in zip(names,docs,fetched):
        if "reason" in item:
            counter[item["reason"]]+=1; fail.append({"file":name,**item});continue
        parsed+=1
        try:
            error,count=compare(doc,item)
        except (ValueError,ArithmeticError,IndexError) as e:
            mismatch.append({"file":name,"error":str(e)});continue
        total+=count
        if error>maxerr:maxerr,maxfile=error,name
    result={
      "source":URL,"archive_sha256":digest,"archive_bytes":len(raw),"members":len(names),
      "encoding":"ISO-8859-1 per Scala archive guidance; archive kept outside release. No source lines or complete scales are embedded in this report.",
      "method":"Fresh JS release build of parser.mbt alone. Each .scl passes directly to parse_scl. For successful parses Python Decimal (38 digits) independently checks the description, count and every interval in cents. Bounds rel=1e-13, abs=1e-9 cents.",
      "accepted_files":parsed,"rejected_files":len(fail),"rejection_causes":dict(counter),"rejections":fail,
      "oracle_mismatches":mismatch,"intervals_compared":total,"maximum_abs_error_cents":maxerr,"maximum_error_file":maxfile,
      "limits":"Parsing and numeric comparison only; no claim all scales are playable, no coverage of .kbm files from this archive.",
      "tools":{"node":subprocess.check_output(["node","--version"],text=True).strip(),"moon":subprocess.check_output(["moon","version"],text=True).strip()},
      "parser_sha256":hashlib.sha256((ROOT/"parser.mbt").read_bytes().replace(b"\r\n",b"\n")).hexdigest()
    }
    report.parent.mkdir(parents=True,exist_ok=True)
    report.write_text(json.dumps(result,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    print(json.dumps({k:result[k] for k in ["members","accepted_files","rejected_files","rejection_causes","intervals_compared","maximum_abs_error_cents"]},ensure_ascii=False))
    if mismatch:raise SystemExit("independent oracle mismatches: "+str(mismatch[:5]))
    if digest==PIN and (parsed!=5401 or fail):raise SystemExit("pinned archive compatibility regression")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("archive",type=Path);p.add_argument("--report",type=Path,default=ROOT/".work"/"scala-archive.json")
    p.add_argument("--allow-updated",action="store_true")
    a=p.parse_args();run(a.archive.resolve(),a.report.resolve(),a.allow_updated)
