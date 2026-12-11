///|
priv struct Cursor {
  raw : Bytes
  mut pos : Int32
  limit : Int32
}

///|
fn Cursor::byte(self : Cursor) -> Int32 raise MidiError {
  guard self.pos < self.limit else {
    raise InvalidMidi(self.pos, "truncated file or track")
  }
  let n = self.raw[self.pos].to_int()
  self.pos += 1
  n
}

///|
fn Cursor::u16(self : Cursor) -> Int32 raise MidiError {
  let a = self.byte()
  (a << 8) | self.byte()
}

///|
fn Cursor::u32_length(self : Cursor) -> Int32 raise MidiError {
  let at = self.pos
  let hi = self.u16()
  let lo = self.u16()
  guard hi <= MAX_FILE >> 16 else {
    raise InvalidMidi(at, "chunk length exceeds file size limit")
  }
  let n = (hi << 16) | lo
  guard n <= self.limit - self.pos else {
    raise InvalidMidi(at, "chunk extends beyond input")
  }
  n
}

///|
fn Cursor::tag(self : Cursor, name : Bytes) -> Unit raise MidiError {
  let at = self.pos
  for n in name {
    if self.byte() != n.to_int() {
      raise InvalidMidi(at, "unexpected chunk signature")
    }
  }
}

///|
fn Cursor::vlq(self : Cursor) -> Int32 raise MidiError {
  let at = self.pos
  let mut n = 0
  for _ in 0..<4 {
    let b = self.byte()
    n = (n << 7) | (b & 127)
    if b < 128 {
      return n
    }
  }
  raise InvalidMidi(at, "variable-length quantity exceeds four bytes")
}

///|
fn Cursor::payload(self : Cursor) -> Bytes raise MidiError {
  let at = self.pos
  let n = self.vlq()
  guard n <= MAX_PAYLOAD && n <= self.limit - self.pos else {
    raise InvalidMidi(at, "payload exceeds track or 1 MiB limit")
  }
  let start = self.pos
  self.pos += n
  self.raw[start:self.pos].to_owned()
}

///|
fn Cursor::data7(self : Cursor) -> Int32 raise MidiError {
  let at = self.pos
  let b = self.byte()
  guard b < 128 else {
    raise InvalidMidi(at, "status byte found where data was required")
  }
  b
}

///|
fn parse_track(cursor : Cursor, budget : Int32) -> Array[Event] raise MidiError {
  let mut tick = 0
  let mut running = 0
  let events : Array[Event] = []
  while cursor.pos < cursor.limit {
    let at = cursor.pos
    guard events.length() < budget else {
      raise InvalidMidi(at, "event budget exceeded")
    }
    let delta = cursor.vlq()
    guard tick <= 2147483647 - delta else {
      raise InvalidMidi(at, "absolute tick exceeds 31 bits")
    }
    tick += delta
    let flag = cursor.byte()
    let msg : Message = if flag < 0xf0 {
      let status = if flag < 128 { running } else { flag }
      guard status >= 128 else {
        raise InvalidMidi(
          at, "running status without a preceding channel message",
        )
      }
      let a = if flag < 128 { flag } else { cursor.data7() }
      let b = if data_width(status) == 2 { cursor.data7() } else { 0 }
      running = status
      Channel(status, a, b)
    } else if flag == 0xff {
      running = 0
      let kind = cursor.data7()
      let b = cursor.payload()
      check_meta(kind, b, at)
      Meta(kind, b)
    } else if flag == 0xf0 || flag == 0xf7 {
      running = 0
      SysEx(flag, cursor.payload())
    } else {
      raise InvalidMidi(at, "system status not legal in an SMF track")
    }
    events.push({ tick, message: msg, })
    if msg is Meta(0x2f, _) {
      guard cursor.pos == cursor.limit else {
        raise InvalidMidi(cursor.pos, "unexpected bytes after End-of-Track")
      }
      return events
    }
  }
  raise InvalidMidi(cursor.pos, "missing End-of-Track")
}

///|
/// Read SMF 0 or 1. Header extensions and unknown wrapper chunks are rejected
/// so no unsupported bytes silently disappear when writing the same song.
pub fn parse(data : Bytes) -> Song raise MidiError {
  guard data.length() <= MAX_FILE else {
    raise InvalidMidi(0, "file exceeds 16 MiB")
  }
  let c : Cursor = { raw: data, pos: 0, limit: data.length(), }
  c.tag(b"MThd")
  guard c.u32_length() == 6 else {
    raise InvalidMidi(4, "unsupported MThd length")
  }
  let format = c.u16()
  let count = c.u16()
  let ppqn = c.u16()
  check_header(format, count, ppqn, 8)
  let mut budget = MAX_EVENTS
  let tracks : Array[Array[Event]] = []
  for _ in 0..<count {
    c.tag(b"MTrk")
    let length = c.u32_length()
    let limit = c.pos + length
    let track = parse_track({ raw: data, pos: c.pos, limit, }, budget)
    budget -= track.length()
    tracks.push(track)
    c.pos = limit
  }
  guard c.pos == c.limit else {
    raise InvalidMidi(c.pos, "unconsumed data after declared tracks")
  }
  { format, ppqn, tracks, }
}

///|
fn put16(out : Array[Byte], n : Int32) -> Unit {
  out.push((n >> 8).to_byte())
  out.push(n.to_byte())
}

///|
fn put_vlq(out : Array[Byte], n : Int32) -> Unit {
  if n >= 0x200000 {
    out.push(((n >> 21) | 128).to_byte())
  }
  if n >= 0x4000 {
    out.push((((n >> 14) & 127) | 128).to_byte())
  }
  if n >= 128 {
    out.push((((n >> 7) & 127) | 128).to_byte())
  }
  out.push((n & 127).to_byte())
}

///|
/// Canonical re-encoding. Payload bytes and decoded event times are preserved.
/// Redundant status bytes and nonminimal VLQ representations need not match.
pub fn encode(
  song : Song,
  running_status~ : Bool = true,
) -> Bytes raise MidiError {
  validate(song)
  let out : Array[Byte] = b"MThd\x00\x00\x00\x06".to_array()
  put16(out, song.format)
  put16(out, song.tracks.length())
  put16(out, song.ppqn)
  for track in song.tracks {
    for v in b"MTrk" {
      out.push(v)
    }
    let mark = out.length()
    put16(out, 0)
    put16(out, 0)
    let mut last = 0
    let mut status = 0
    for e in track {
      put_vlq(out, e.tick - last)
      last = e.tick
      match e.message {
        Channel(s, a, b) => {
          if !running_status || s != status {
            out.push(s.to_byte())
          }
          out.push(a.to_byte())
          if data_width(s) == 2 {
            out.push(b.to_byte())
          }
          status = s
        }
        Meta(kind, payload) => {
          out.push(b'\xff')
          out.push(kind.to_byte())
          put_vlq(out, payload.length())
          for v in payload {
            out.push(v)
          }
          status = 0
        }
        SysEx(flag, payload) => {
          out.push(flag.to_byte())
          put_vlq(out, payload.length())
          for v in payload {
            out.push(v)
          }
          status = 0
        }
      }
      guard out.length() <= MAX_FILE else {
        raise InvalidMidi(-1, "encoded file exceeds 16 MiB")
      }
    }
    let length = out.length() - mark - 4
    out[mark] = (length >> 24).to_byte()
    out[mark + 1] = (length >> 16).to_byte()
    out[mark + 2] = (length >> 8).to_byte()
    out[mark + 3] = length.to_byte()
  }
  Bytes::from_array(out)
}
