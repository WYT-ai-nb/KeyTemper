///|
/// Offset for parse faults is zero-based; -1 denotes a caller-created song.
pub(all) suberror MidiError {
  InvalidMidi(Int32, String)
}

///|
pub fn MidiError::describe(self : MidiError) -> String {
  let InvalidMidi(offset, why) = self
  if offset < 0 {
    why
  } else {
    "SMF byte \{offset}: \{why}"
  }
}

///|
/// Musical channel events retain complete status and data bytes. For 1-byte
/// Cn/Dn messages the unused second byte must be zero.
pub(all) enum Message {
  Channel(Int32, Int32, Int32)
  Meta(Int32, Bytes)
  SysEx(Int32, Bytes)
}

///|
pub(all) struct Event {
  tick : Int32
  message : Message
}

///|
pub(all) struct Song {
  format : Int32
  ppqn : Int32
  tracks : Array[Array[Event]]
}

///|
const MAX_FILE : Int32 = 16777216

///|
const MAX_EVENTS : Int32 = 250000

///|
const MAX_TRACKS : Int32 = 256

///|
const MAX_PAYLOAD : Int32 = 1048576

///|
const MAX_VLQ : Int32 = 268435455

///|
fn data_width(status : Int32) -> Int32 {
  if status >> 4 == 12 || status >> 4 == 13 {
    1
  } else {
    2
  }
}

///|
fn read_be3(b : Bytes) -> Int32 {
  (b[0].to_int() << 16) | (b[1].to_int() << 8) | b[2].to_int()
}

///|
fn check_header(
  format : Int32,
  tracks : Int32,
  ppqn : Int32,
  at : Int32,
) -> Unit raise MidiError {
  guard format == 0 || format == 1 else {
    raise InvalidMidi(at, "only synchronous SMF formats 0 and 1 are supported")
  }
  guard tracks >= 1 && tracks <= MAX_TRACKS && (format != 0 || tracks == 1) else {
    raise InvalidMidi(at, "invalid track count for this format")
  }
  guard ppqn >= 1 && ppqn <= 32767 else {
    raise InvalidMidi(
      at, "only positive PPQN timing is supported; SMPTE division requires another clock",
    )
  }
}

///|
fn check_meta(kind : Int32, data : Bytes, at : Int32) -> Unit raise MidiError {
  guard kind >= 0 && kind <= 127 else {
    raise InvalidMidi(at, "invalid meta-event type")
  }
  let expected : Int32? = match kind {
    0 => Some(2)
    0x20 | 0x21 => Some(1)
    0x2f => Some(0)
    0x51 => Some(3)
    0x54 => Some(5)
    0x58 => Some(4)
    0x59 => Some(2)
    _ => None
  }
  if expected is Some(n) && n != data.length() {
    raise InvalidMidi(at, "wrong payload length for meta-event \{kind}")
  }
  if kind == 0x51 && read_be3(data) == 0 {
    raise InvalidMidi(at, "tempo must be positive")
  }
  if kind == 0x20 && data[0].to_int() > 15 {
    raise InvalidMidi(at, "invalid MIDI channel prefix")
  }
  if kind == 0x58 && data[0].to_int() == 0 {
    raise InvalidMidi(at, "zero time signature numerator")
  }
}

///|
fn check_message(m : Message, at : Int32) -> Unit raise MidiError {
  match m {
    Channel(s, a, b) => {
      guard s >= 0x80 && s <= 0xef && a >= 0 && a <= 127 && b >= 0 && b <= 127 else {
        raise InvalidMidi(at, "invalid channel message")
      }
      if data_width(s) == 1 && b != 0 {
        raise InvalidMidi(at, "nonzero unused data byte")
      }
    }
    Meta(kind, b) => {
      if b.length() > MAX_PAYLOAD {
        raise InvalidMidi(at, "meta payload exceeds 1 MiB")
      }
      check_meta(kind, b, at)
    }
    SysEx(status, b) => {
      if status != 0xf0 && status != 0xf7 {
        raise InvalidMidi(at, "invalid SysEx status")
      }
      if b.length() > MAX_PAYLOAD {
        raise InvalidMidi(at, "SysEx payload exceeds 1 MiB")
      }
    }
  }
}

///|
/// Verify an editable in-memory song before serialization or playback.
pub fn validate(song : Song) -> Unit raise MidiError {
  check_header(song.format, song.tracks.length(), song.ppqn, -1)
  let mut remaining = MAX_EVENTS
  for track in song.tracks {
    guard track.length() > 0 && track.length() <= remaining else {
      raise InvalidMidi(-1, "empty track or too many events")
    }
    remaining -= track.length()
    let mut last = 0
    for i in 0..<track.length() {
      let e = track[i]
      guard e.tick >= last && e.tick - last <= MAX_VLQ else {
        raise InvalidMidi(-1, "invalid event time in track")
      }
      check_message(e.message, -1)
      if (e.message is Meta(0x2f, _)) != (i == track.length() - 1) {
        raise InvalidMidi(
          -1, "each track must end with exactly one End-of-Track event",
        )
      }
      last = e.tick
    }
  }
}
