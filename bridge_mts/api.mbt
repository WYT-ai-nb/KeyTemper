///|
fn failure(e : Error) -> String {
  match e {
    @mts.InvalidMts(s) => ({ "error": Json(s) } : Json).stringify()
    @mts.InvalidFrame(offset, s) =>
      ({ "error": Json(s), "offset": Json(offset) } : Json).stringify()
    _ => ({ "error": "invalid JSON data or argument type" } : Json).stringify()
  }
}

///|
fn address(bank : Int32, program : Int32) -> @mts.Address raise @mts.MtsError {
  guard bank >= -1 && bank <= 127 && program >= 0 && program <= 127 else {
    raise @mts.InvalidMts("expected bank -1..127 and program 0..127")
  }
  { bank: if bank < 0 { None } else { Some(bank) }, program, }
}

///|
fn numbers(json : String) -> Array[Double?] raise {
  guard json.length() <= 16384 else {
    raise @mts.InvalidMts("pitch JSON exceeds 16 KiB")
  }
  guard @json.parse(json) is Array(items) && items.length() == 128 else {
    raise @mts.InvalidMts("pitch array needs exactly 128 values")
  }
  items.map(x => {
    match x {
      Null => None
      Number(n, ..) => Some(n)
      _ => raise @mts.InvalidMts("each pitch must be a number or null")
    }
  })
}

///|
fn packed(frames : Array[@mts.Frame], unchanged : Int32) -> String raise {
  let b = @mts.encode_stream(frames)
  (
    {
      "hex": Json(@mts.to_hex(b)),
      "frames": Json(frames.length()),
      "bytes": Json(b.length()),
      "unchanged": Json(unchanged),
    } : Json).stringify()
}

///|
#export_name("mts_encode")
pub fn mts_encode(
  hz : String,
  name : String,
  device : Int32,
  bank : Int32,
  program : Int32,
  changes : Bool,
) -> String {
  try {
    let input = numbers(hz)
    let a = address(bank, program)
    let table = @mts.quantize_table(input)
    let mut unchanged = 0
    for p in table {
      if p is None {
        unchanged += 1
      }
    }
    if changes {
      let edits = @mts.changed_keys(Array::make(128, None), table)
      guard edits.length() > 0 else {
        raise @mts.InvalidMts("no defined tunings to transmit")
      }
      packed(@mts.change_frames(device, a, edits, true, 127), unchanged)
    } else {
      let frame : @mts.Frame = {
        device,
        realtime: false,
        command: KeyDump(a, name, table),
      }
      packed([frame], unchanged)
    }
  } catch {
    e => failure(e)
  }
}

///|
fn snapshot(prog : @mts.Program) -> Json {
  {
    "bank": Json(prog.bank),
    "program": Json(prog.number),
    "name": Json(prog.name),
    "hz": hz_array(prog.hz()),
  }
}

///|
fn program_id(a : @mts.Address) -> Int32 {
  let bank = match a.bank {
    None => 0
    Some(n) => n
  }
  bank * 128 + a.program
}

///|
/// Detect ambiguous captures before exposing a receiver's materialized table.
/// A broadcast also reaches each concrete target. Requests and channel-only
/// overlays do not write persistent programs.
fn addressed_writers(frames : Array[@mts.Frame]) -> Map[Int32, Array[Int32]] {
  let targets : Map[Int32, Array[Int32]] = Map([])
  for f in frames {
    if f.device == 127 {
      continue
    }
    let a = match f.command {
      KeyDump(a, _, _) | Changes(a, _) | OctaveDump(a, _, _) => a
      Request(_) | ChannelOffsets(_, _) => continue
    }
    let id = program_id(a)
    match targets.get(id) {
      None => targets[id] = [f.device]
      Some(ids) => if !ids.contains(f.device) { ids.push(f.device) }
    }
  }
  targets
}

///|
#export_name("mts_decode")
pub fn mts_decode(
  hex : String,
  device : Int32,
  bank : Int32,
  program : Int32,
) -> String {
  try {
    guard device >= -1 else { raise @mts.InvalidMts("device must be -1..127") }
    let a = address(bank, program)
    let r = @mts.receiver(if device < 0 { None } else { Some(device) })
    let frames = @mts.decode_stream(@mts.from_hex(hex))
    if device < 0 &&
      addressed_writers(frames).get(program_id(a)) is Some(ids) &&
      ids.length() > 1 {
      raise @mts.InvalidMts(
        "multiple devices write this program; choose --device",
      )
    }
    let mut accepted = 0
    for f in frames {
      if r.apply(f) {
        accepted += 1
      }
    }
    guard r.program(a) is Some(p) else {
      raise @mts.InvalidMts("requested program not defined in stream")
    }
    (
      {
        "bank": Json(p.bank),
        "program": Json(p.number),
        "name": Json(p.name),
        "hz": hz_array(p.hz()),
        "frames": Json(frames.length()),
        "accepted": Json(accepted),
      } : Json).stringify()
  } catch {
    e => failure(e)
  }
}

///|
fn add_address(obj : Map[String, Json], a : @mts.Address) -> Unit {
  obj["bank"] = match a.bank {
    None => Json::null()
    Some(n) => Json(n)
  }
  obj["program"] = Json(a.program)
}

///|
fn summary(f : @mts.Frame) -> Json raise {
  let obj : Map[String, Json] = {
    "device": Json(f.device),
    "realtime": Json(f.realtime),
  }
  match f.command {
    Request(a) => {
      obj["type"] = "request"
      add_address(obj, a)
    }
    KeyDump(a, name, pitches) => {
      obj["type"] = "bulk"
      add_address(obj, a)
      obj["name"] = Json(name)
      let mut count = 0
      for p in pitches {
        if p is Some(_) {
          count += 1
        }
      }
      obj["updatedKeys"] = Json(count)
    }
    Changes(a, edits) => {
      obj["type"] = "changes"
      add_address(obj, a)
      obj["keys"] = Json(edits.map(e => e.key))
    }
    OctaveDump(a, name, octave) => {
      obj["type"] = "octave-dump"
      add_address(obj, a)
      obj["name"] = Json(name)
      obj["cents"] = Json(octave.cents())
    }
    ChannelOffsets(mask, octave) => {
      obj["type"] = "channel-offsets"
      obj["channelMask"] = Json(mask)
      obj["cents"] = Json(octave.cents())
    }
  }
  Json(obj)
}

///|
#export_name("mts_inspect")
pub fn mts_inspect(hex : String, legacy : Bool) -> String {
  try {
    let frames = @mts.decode_stream(
      @mts.from_hex(hex),
      policy=if legacy { AllowLegacy01 } else { Strict },
    )
    let metas : Array[Json] = []
    let r = @mts.receiver(None)
    for f in frames {
      metas.push(summary(f))
      let _ = r.apply(f)
    }
    let targets = addressed_writers(frames)
    let progs : Array[Json] = []
    let ambiguous : Array[Json] = []
    for a in r.programs() {
      if targets.get(program_id(a)) is Some(ids) && ids.length() > 1 {
        ids.sort()
        let detail : Map[String, Json] = { "devices": Json(ids) }
        add_address(detail, a)
        ambiguous.push(Json(detail))
      } else if r.program(a) is Some(p) {
        progs.push(snapshot(p))
      }
    }
    (
      {
        "messages": Json(metas),
        "programs": Json(progs),
        "ambiguousPrograms": Json(ambiguous),
        "legacy01ChecksumsUnchecked": Json(legacy),
      } : Json).stringify()
  } catch {
    e => failure(e)
  }
}

///|
#export_name("mts_octave")
pub fn mts_octave(
  cents : String,
  fine : Bool,
  device : Int32,
  bank : Int32,
  program : Int32,
  name : String,
  channel_mask : Int32,
  realtime : Bool,
) -> String {
  try {
    guard cents.length() < 4096 else {
      raise @mts.InvalidMts("too much octave data")
    }
    let values : Array[Double] = @json.from_json(@json.parse(cents))
    let octave = @mts.make_octave(values, if fine { Fine } else { Coarse })
    guard channel_mask >= -1 else {
      raise @mts.InvalidMts("invalid channel mask")
    }
    let command : @mts.Command = if channel_mask < 0 {
      OctaveDump(address(bank, program), name, octave)
    } else {
      ChannelOffsets(channel_mask, octave)
    }
    packed([{ device, realtime, command, }], 0)
  } catch {
    e => failure(e)
  }
}

///|
#export_name("mts_request")
pub fn mts_request(device : Int32, bank : Int32, program : Int32) -> String {
  packed(
    [{ device, realtime: false, command: Request(address(bank, program)), }],
    0,
  ) catch {
    e => failure(e)
  }
}

///|
fn hz_array(v : Array[Double?]) -> Json {
  Json(
    v.map(x => {
      match x {
        None => Json::null()
        Some(f) => Json(f)
      }
    }),
  )
}
