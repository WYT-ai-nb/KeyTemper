///|
pub(all) struct Voice {
  start_tick : Int32
  end_tick : Int32
  input_key : Int32
  velocity : Int32
  program : Int32
  bank_msb : Int32
  bank_lsb : Int32
  pan : Int32
  volume : Int32
  expression : Int32
}

///|
pub(all) struct Packet {
  tick : Int32
  status : Int32
  data1 : Int32
  data2 : Int32
}

///|
pub(all) struct Assignment {
  voice_index : Int32
  channel : Int32
  pitch : Pitch
}

///|
pub(all) struct Allocation {
  packets : Array[Packet]
  assignments : Array[Assignment]
  silent : Array[Int32]
  peak_voices : Int32
  peak_channels : Int32
  worst_cents : Double
}

///|
priv struct Slot {
  channel : Int32
  mut count : Int32
  mut initialized : Bool
  mut wheel : Int32
  mut program : Int32
  mut bank_msb : Int32
  mut bank_lsb : Int32
  mut pan : Int32
  mut volume : Int32
  mut expression : Int32
  keys : Array[Bool]
}

///|
fn valid7(x : Int32) -> Bool {
  x >= 0 && x <= 127
}

///|
fn voice_ok(v : Voice) -> Unit raise BendError {
  guard v.start_tick >= 0 && v.end_tick > v.start_tick else {
    raise Sequence(v.start_tick, "positive note duration required")
  }
  guard valid7(v.input_key) && v.velocity >= 1 && v.velocity <= 127 else {
    raise Sequence(v.start_tick, "invalid note number or velocity")
  }
  guard valid7(v.program) && valid7(v.bank_msb) && valid7(v.bank_lsb) else {
    raise Sequence(v.start_tick, "invalid bank/program")
  }
  guard valid7(v.pan) && valid7(v.volume) && valid7(v.expression) else {
    raise Sequence(v.start_tick, "invalid pan, volume or expression")
  }
}

///|
fn make_slots(channels : Array[Int32]) -> Array[Slot] raise BendError {
  guard channels.length() > 0 && channels.length() <= 16 else {
    raise BadPitch("channel pool needs 1..16 members")
  }
  let seen = Array::make(16, false)
  let slots = []
  for ch in channels {
    guard ch >= 0 && ch <= 15 && !seen[ch] else {
      raise BadPitch("invalid or duplicate output channel")
    }
    seen[ch] = true
    slots.push({
      channel: ch,
      count: 0,
      initialized: false,
      wheel: 8192,
      program: 0,
      bank_msb: 0,
      bank_lsb: 0,
      pan: 64,
      volume: 100,
      expression: 127,
      keys: Array::make(128, false),
    })
  }
  slots
}

///|
pub fn melodic_channels() -> Array[Int32] {
  let out = []
  for i in 0..<16 {
    if i != 9 {
      out.push(i)
    }
  }
  out
}

///|
fn compatible(s : Slot, v : Voice, p : Pitch) -> Bool {
  s.initialized &&
  s.wheel == p.wheel &&
  s.program == v.program &&
  s.bank_msb == v.bank_msb &&
  s.bank_lsb == v.bank_lsb &&
  s.pan == v.pan &&
  s.volume == v.volume &&
  s.expression == v.expression &&
  !s.keys[p.base]
}

///|
fn choose_slot(slots : Array[Slot], v : Voice, p : Pitch) -> Int32? {
  // Equal bends/instruments can share a sounding channel; overlapping unisons cannot.
  for i in 0..<slots.length() {
    if slots[i].count > 0 && compatible(slots[i], v, p) {
      return Some(i)
    }
  }
  for i in 0..<slots.length() {
    if slots[i].count == 0 && compatible(slots[i], v, p) {
      return Some(i)
    }
  }
  for i in 0..<slots.length() {
    if slots[i].count == 0 {
      return Some(i)
    }
  }
  None
}

///|
fn emit(
  out : Array[Packet],
  tick : Int32,
  status : Int32,
  a : Int32,
  b : Int32,
) -> Unit {
  out.push({ tick, status, data1: a, data2: b, })
}

///|
fn prepare(
  out : Array[Packet],
  tick : Int32,
  s : Slot,
  v : Voice,
  p : Pitch,
  span : Int32,
) -> Unit {
  let cc = 0xb0 + s.channel
  if !s.initialized {
    emit(out, tick, cc, 101, 0)
    emit(out, tick, cc, 100, 0)
    emit(out, tick, cc, 6, span)
    emit(out, tick, cc, 38, 0)
    emit(out, tick, cc, 101, 127)
    emit(out, tick, cc, 100, 127)
  }
  if !s.initialized ||
    v.bank_msb != s.bank_msb ||
    v.bank_lsb != s.bank_lsb ||
    v.program != s.program {
    emit(out, tick, cc, 0, v.bank_msb)
    emit(out, tick, cc, 32, v.bank_lsb)
    emit(out, tick, 0xc0 + s.channel, v.program, 0)
    s.bank_msb = v.bank_msb
    s.bank_lsb = v.bank_lsb
    s.program = v.program
  }
  if !s.initialized || s.pan != v.pan {
    emit(out, tick, cc, 10, v.pan)
    s.pan = v.pan
  }
  if !s.initialized || s.volume != v.volume {
    emit(out, tick, cc, 7, v.volume)
    s.volume = v.volume
  }
  if !s.initialized || s.expression != v.expression {
    emit(out, tick, cc, 11, v.expression)
    s.expression = v.expression
  }
  if !s.initialized || s.wheel != p.wheel {
    emit(out, tick, 0xe0 + s.channel, p.wheel % 128, p.wheel / 128)
    s.wheel = p.wheel
  }
  s.initialized = true
}

///|
priv struct Edge {
  tick : Int32
  index : Int32
  down : Bool
}

///|
fn edge_cmp(a : Edge, b : Edge) -> Int32 {
  if a.tick != b.tick {
    return a.tick.compare(b.tick)
  }
  if a.down != b.down {
    return if a.down { 1 } else { -1 }
  }
  a.index.compare(b.index)
}

///|
/// Build the complete sequence before returning. The allocator cannot change the
/// tuning of a key already sounding on a reused channel.
pub fn allocate(
  voices : Array[Voice],
  hz : Array[Double?],
  span : Int32,
  channels~ : Array[Int32] = melodic_channels(),
  fixed_keys~ : Bool = false,
) -> Allocation raise BendError {
  span_check(span)
  guard voices.length() <= 120000 && hz.length() == 128 else {
    raise BadPitch("note-count limit or invalid frequency table")
  }
  let slots = make_slots(channels)
  let cache : Array[Pitch?] = Array::make(128, None)
  let edges = []
  let silent = []
  for i in 0..<voices.length() {
    let v = voices[i]
    voice_ok(v)
    match hz[v.input_key] {
      None => silent.push(i)
      Some(f) => {
        if cache[v.input_key] is None {
          cache[v.input_key] = Some(
            if fixed_keys {
              quantize(f, span, fixed_base=v.input_key)
            } else {
              quantize(f, span)
            },
          )
        }
        edges.push({ tick: v.start_tick, index: i, down: true, })
        edges.push({ tick: v.end_tick, index: i, down: false, })
      }
    }
  }
  edges.sort_by(edge_cmp)
  let owners = Array::make(voices.length(), -1)
  let packets = []
  let assignments = []
  let mut live = 0
  let mut busy = 0
  let mut peak = 0
  let mut top = 0
  let mut worst = 0.0
  for e in edges {
    let v = voices[e.index]
    guard cache[v.input_key] is Some(p) else {
      raise Sequence(e.tick, "missing computed pitch")
    }
    if e.down {
      guard choose_slot(slots, v, p) is Some(i) else {
        raise Capacity(e.tick, slots.length())
      }
      let s = slots[i]
      if s.count == 0 {
        busy += 1
        prepare(packets, e.tick, s, v, p, span)
      }
      emit(packets, e.tick, 0x90 + s.channel, p.base, v.velocity)
      owners[e.index] = i
      s.keys[p.base] = true
      s.count += 1
      live += 1
      if live > peak {
        peak = live
      }
      if busy > top {
        top = busy
      }
      if p.error_cents.abs() > worst {
        worst = p.error_cents.abs()
      }
      assignments.push({ voice_index: e.index, channel: s.channel, pitch: p, })
    } else {
      let i = owners[e.index]
      guard i >= 0 else { raise Sequence(e.tick, "unpaired release") }
      let s = slots[i]
      emit(packets, e.tick, 0x80 + s.channel, p.base, 0)
      s.keys[p.base] = false
      s.count -= 1
      live -= 1
      if s.count == 0 {
        busy -= 1
      }
      owners[e.index] = -1
    }
  }
  let end = if edges.length() > 0 { edges[edges.length() - 1].tick } else { 0 }
  for s in slots {
    if s.initialized && s.wheel != 8192 {
      emit(packets, end, 0xe0 + s.channel, 0, 64)
    }
  }
  {
    packets,
    assignments,
    silent,
    peak_voices: peak,
    peak_channels: top,
    worst_cents: worst,
  }
}
