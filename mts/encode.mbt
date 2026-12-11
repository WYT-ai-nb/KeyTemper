///|
/// Choose a single block with the original MIDI numbering conventions.
pub fn bulk_from_hz(
  device : Int32,
  address : Address,
  name : String,
  hz : Array[Double?],
) -> Frame raise MtsError {
  check_data7(device, "device")
  validate_address(address)
  let pitches = quantize_table(hz)
  let _ = encode_name(name)
  { device, realtime: false, command: KeyDump(address, name, pitches), }
}

///|
/// Produce legal changes (1..127 edits per SysEx). Even with 128 edits only
/// two frames are needed; the caller controls the max for a particular device.
pub fn change_frames(
  device : Int32,
  address : Address,
  edits : Array[NoteChange],
  realtime : Bool,
  chunk : Int32,
) -> Array[Frame] raise MtsError {
  check_data7(device, "device")
  validate_address(address)
  guard realtime || address.bank is Some(_) else {
    raise InvalidMts("non-realtime changes need a bank")
  }
  guard chunk >= 1 && chunk <= 127 else {
    raise InvalidMts("single-note chunk must be in 1..127")
  }
  guard edits.length() <= 131072 else { raise InvalidMts("too many changes") }
  let frames = []
  let mut group = []
  for change in edits {
    check_data7(change.key, "key")
    group.push(change)
    if group.length() == chunk {
      frames.push({ device, realtime, command: Changes(address, group), })
      group = []
    }
  }
  if group.length() > 0 {
    frames.push({ device, realtime, command: Changes(address, group), })
  }
  frames
}

///|
fn encode_name(name : String) -> Array[Byte] raise MtsError {
  guard name.length() <= 16 else {
    raise InvalidMts("tuning name exceeds sixteen ASCII bytes")
  }
  let data = []
  for c in name.iter() {
    let i = c.to_int()
    guard i >= 32 && i <= 126 else {
      raise InvalidMts("tuning name must be printable ASCII")
    }
    data.push(i.to_byte())
  }
  while data.length() < 16 {
    data.push(32)
  }
  data
}

///|
fn write_address(dest : Array[Byte], a : Address) -> Unit raise MtsError {
  validate_address(a)
  if a.bank is Some(bank) {
    dest.push(bank.to_byte())
  }
  dest.push(a.program.to_byte())
}

///|
fn write_pitch(dest : Array[Byte], p : Pitch?) -> Unit {
  let n = match p {
    None => 2097151
    Some(pitch) => pitch.units
  }
  dest.push((n >> 14).to_byte())
  dest.push(((n >> 7) & 127).to_byte())
  dest.push((n & 127).to_byte())
}

///|
fn write_octave(dest : Array[Byte], octave : Octave) -> Unit raise MtsError {
  validate_octave(octave)
  for offset in octave.offsets {
    match octave.precision {
      Coarse => dest.push((64 + offset).to_byte())
      Fine => {
        let q = 8192 + offset
        dest.push((q >> 7).to_byte())
        dest.push((q & 127).to_byte())
      }
    }
  }
}

///|
fn checksum(data : Array[Byte], first : Int32, end : Int32) -> Byte {
  let mut x = 0
  for i in first..<end {
    x = x ^ data[i].to_int()
  }
  (x & 127).to_byte()
}

///|
pub fn encode(frame : Frame) -> Bytes raise MtsError {
  check_data7(frame.device, "device")
  let data : Array[Byte] = [
    240,
    if frame.realtime {
      127
    } else {
      126
    },
    frame.device.to_byte(),
    8,
  ]
  match frame.command {
    Request(a) => {
      guard !frame.realtime else {
        raise InvalidMts("dump request must be non-realtime")
      }
      data.push(if a.bank is None { 0 } else { 3 })
      write_address(data, a)
    }
    KeyDump(a, name, table) => {
      guard !frame.realtime && table.length() == 128 else {
        raise InvalidMts(
          "bulk dump must be non-realtime and contain 128 pitches",
        )
      }
      data.push(if a.bank is None { 1 } else { 4 })
      write_address(data, a)
      for b in encode_name(name) {
        data.push(b)
      }
      for p in table {
        write_pitch(data, p)
      }
      data.push(checksum(data, 1, data.length()))
    }
    Changes(a, edits) => {
      guard frame.realtime || a.bank is Some(_) else {
        raise InvalidMts("bankless edits must be realtime")
      }
      guard edits.length() > 0 && edits.length() <= 127 else {
        raise InvalidMts("single-note count must be in 1..127")
      }
      data.push(if a.bank is None { 2 } else { 7 })
      write_address(data, a)
      data.push(edits.length().to_byte())
      for edit in edits {
        check_data7(edit.key, "key")
        data.push(edit.key.to_byte())
        write_pitch(data, edit.pitch)
      }
    }
    OctaveDump(a, name, octave) => {
      guard !frame.realtime && a.bank is Some(_) else {
        raise InvalidMts("octave dump requires non-realtime and bank")
      }
      data.push(
        match octave.precision {
          Coarse => 5
          Fine => 6
        },
      )
      write_address(data, a)
      for b in encode_name(name) {
        data.push(b)
      }
      write_octave(data, octave)
      data.push(checksum(data, 1, data.length()))
    }
    ChannelOffsets(channels, octave) => {
      guard channels >= 0 && channels <= 65535 else {
        raise InvalidMts("channel mask exceeds 16 bits")
      }
      data.push(
        match octave.precision {
          Coarse => 8
          Fine => 9
        },
      )
      data.push((channels >> 14).to_byte())
      data.push(((channels >> 7) & 127).to_byte())
      data.push((channels & 127).to_byte())
      write_octave(data, octave)
    }
  }
  data.push(247)
  Bytes::from_array(data)
}

///|
/// Encode a whole .syx in memory, refusing oversized output before appending
/// any partially written frame to the result returned to the caller.
pub fn encode_stream(frames : Array[Frame]) -> Bytes raise MtsError {
  guard frames.length() > 0 && frames.length() <= 8192 else {
    raise InvalidMts("stream needs 1..8192 frames")
  }
  let out : Array[Byte] = []
  for frame in frames {
    let b = encode(frame)
    guard out.length() + b.length() <= 4194304 else {
      raise InvalidMts("SysEx file exceeds 4 MiB")
    }
    for byte in b {
      out.push(byte)
    }
  }
  Bytes::from_array(out)
}
