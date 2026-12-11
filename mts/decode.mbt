///|
/// Reject ambiguous legacy checksums by default. When explicitly requested
/// preserve compatibility with original 01 dumps; never skip other checksums.
pub(all) enum ChecksumPolicy {
  Strict
  AllowLegacy01
}

///|
fn verify_sum(data : Bytes, allow_legacy : Bool) -> Unit raise MtsError {
  let end = data.length() - 2
  let mut xor = 0
  for i in 1..<end {
    xor = xor ^ data[i].to_int()
  }
  guard (xor & 127) == data[end].to_int() || allow_legacy else {
    raise InvalidFrame(end, "dump checksum mismatch")
  }
}

///|
fn need_size(data : Bytes, length : Int32) -> Unit raise MtsError {
  guard data.length() == length else {
    raise InvalidFrame(
      data.length(),
      "wrong length, expected " + length.to_string(),
    )
  }
}

///|
fn name_at(data : Bytes, pos : Int32) -> String raise MtsError {
  let buf = StringBuilder()
  let mut end = pos + 16
  while end > pos && (data[end - 1] == 0 || data[end - 1] == 32) {
    end -= 1
  }
  for i in pos..<end {
    guard data[i] >= 32 && data[i] <= 126 else {
      raise InvalidFrame(i, "non-printable name")
    }
    buf.write_char(data[i].to_char())
  }
  buf.to_string()
}

///|
fn pitch_at(data : Bytes, pos : Int32) -> Pitch? {
  let n = (data[pos].to_int() << 14) |
    (data[pos + 1].to_int() << 7) |
    data[pos + 2].to_int()
  if n == 2097151 {
    None
  } else {
    Some({ units: n, })
  }
}

///|
fn octave_at(data : Bytes, pos : Int32, precise : Bool) -> Octave {
  if precise {
    let offsets = Array::makei(12, i => {
      (data[pos + i * 2].to_int() << 7) + data[pos + i * 2 + 1].to_int() - 8192
    })
    { precision: Fine, offsets, }
  } else {
    let offsets = Array::makei(12, i => data[pos + i].to_int() - 64)
    { precision: Coarse, offsets, }
  }
}

///|
/// Decode exactly one F0..F7 message; all body octets must be 7-bit.
pub fn decode(
  data : Bytes,
  policy~ : ChecksumPolicy = Strict,
) -> Frame raise MtsError {
  guard data.length() >= 7 && data.length() <= 520 else {
    raise InvalidFrame(0, "invalid MTS frame length")
  }
  guard data[0] == 240 else { raise InvalidFrame(0, "missing F0") }
  guard data[data.length() - 1] == 247 else {
    raise InvalidFrame(data.length() - 1, "missing F7")
  }
  for i in 1..<(data.length() - 1) {
    guard data[i] < 128 else {
      raise InvalidFrame(i, "non-data byte inside SysEx")
    }
  }
  guard data[1] == 126 || data[1] == 127 else {
    raise InvalidFrame(1, "not a universal SysEx")
  }
  guard data[3] == 8 else { raise InvalidFrame(3, "not MIDI tuning") }
  let realtime = data[1] == 127
  let id = data[4].to_int()
  let device = data[2].to_int()
  let banked = id >= 3 && id <= 7
  let address : Address = if banked {
    guard data.length() >= 8 else {
      raise InvalidFrame(5, "missing bank or program")
    }
    { bank: Some(data[5].to_int()), program: data[6].to_int(), }
  } else {
    { bank: None, program: data[5].to_int(), }
  }
  let body = if banked { 7 } else { 6 }
  let command = match id {
    0 | 3 => {
      guard !realtime else {
        raise InvalidFrame(1, "request in realtime envelope")
      }
      need_size(data, body + 1)
      Request(address)
    }
    1 | 4 => {
      guard !realtime else {
        raise InvalidFrame(1, "dump in realtime envelope")
      }
      need_size(data, body + 16 + 384 + 2)
      verify_sum(data, id == 1 && policy is AllowLegacy01)
      let name = name_at(data, body)
      let pitches = Array::makei(128, i => pitch_at(data, body + 16 + 3 * i))
      KeyDump(address, name, pitches)
    }
    2 | 7 => {
      guard realtime || banked else {
        raise InvalidFrame(1, "bankless changes must be realtime")
      }
      let count = data[body].to_int()
      guard count >= 1 && count <= 127 else {
        raise InvalidFrame(body, "invalid change count")
      }
      need_size(data, body + 2 + 4 * count)
      let edits = Array::makei(count, i => {
        let offset = body + 1 + 4 * i
        { key: data[offset].to_int(), pitch: pitch_at(data, offset + 1), }
      })
      Changes(address, edits)
    }
    5 | 6 => {
      guard !realtime else {
        raise InvalidFrame(1, "octave dump must be non-realtime")
      }
      need_size(data, body + 16 + (if id == 5 { 12 } else { 24 }) + 2)
      verify_sum(data, false)
      OctaveDump(
        address,
        name_at(data, body),
        octave_at(data, body + 16, id == 6),
      )
    }
    8 | 9 => {
      need_size(data, 8 + (if id == 8 { 12 } else { 24 }) + 1)
      guard data[5] <= 3 else {
        raise InvalidFrame(5, "reserved channel-mask bits are set")
      }
      let mask = (data[5].to_int() << 14) |
        (data[6].to_int() << 7) |
        data[7].to_int()
      ChannelOffsets(mask, octave_at(data, 8, id == 9))
    }
    _ => raise InvalidFrame(4, "unknown MTS command")
  }
  { device, realtime, command, }
}

///|
/// A .syx is a concatenation of raw messages. Do not silently strip stray
/// MIDI events, clock bytes, padding or non-MTS messages in a file import.
pub fn decode_stream(
  data : Bytes,
  policy~ : ChecksumPolicy = Strict,
) -> Array[Frame] raise MtsError {
  guard data.length() > 0 && data.length() <= 4194304 else {
    raise InvalidFrame(0, "stream must be 1 byte to 4 MiB")
  }
  let result = []
  let mut start = 0
  while start < data.length() {
    guard result.length() < 8192 else {
      raise InvalidFrame(start, "too many frames")
    }
    guard data[start] == 240 else {
      raise InvalidFrame(start, "expected F0 at message boundary")
    }
    let mut end = start + 1
    while end < data.length() && data[end] != 247 {
      guard data[end] < 128 else {
        raise InvalidFrame(end, "unexpected status byte before F7")
      }
      guard end - start < 519 else {
        raise InvalidFrame(start, "message exceeds maximum size")
      }
      end += 1
    }
    guard end < data.length() else {
      raise InvalidFrame(start, "truncated SysEx stream")
    }
    let message = decode(data[start:end + 1].to_owned(), policy~) catch {
      InvalidFrame(at, msg) => raise InvalidFrame(start + at, msg)
      e => raise e
    }
    result.push(message)
    start = end + 1
  }
  result
}
