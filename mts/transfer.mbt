///|
/// A transfer plan for a file/device with known contents. Only changed,
/// representable mapped notes are written. No MIDI I/O is performed.
pub(all) enum TransferMode {
  ChangesOnly
  DumpOnly
  Shortest
}

///|
pub struct Transfer {
  frames : Array[Frame]
  bytes : Int32
  changed_keys : Int32
  unchanged_targets : Int32
  preserved_holes : Int32
  use_bulk : Bool
}

///|
pub fn plan_transfer(
  previous : Array[Double?],
  desired : Array[Double?],
  device : Int32,
  address : Address,
  name : String,
  mode : TransferMode,
  chunk : Int32,
  realtime : Bool,
) -> Transfer raise MtsError {
  check_data7(device, "device")
  validate_address(address)
  guard chunk >= 1 && chunk <= 127 else {
    raise InvalidMts("invalid maximum change count")
  }
  let target = quantize_table(desired)
  let old = quantize_table(previous)
  let edits = changed_keys(old, target)
  let mut holes = 0
  for p in target {
    if p is None {
      holes += 1
    }
  }
  let same = 128 - holes - edits.length()
  if edits.is_empty() && !(mode is DumpOnly) {
    return {
      frames: [],
      bytes: 0,
      changed_keys: 0,
      unchanged_targets: same,
      preserved_holes: holes,
      use_bulk: false,
    }
  }
  let mut bulk = false
  let mut bytes = 0
  let mut frames = []
  let dump : Frame = {
    device,
    realtime: false,
    command: KeyDump(address, name, target),
  }
  match mode {
    DumpOnly => {
      guard !realtime else {
        raise InvalidMts(
          "a persistent dump cannot substitute for realtime edits",
        )
      }
      bytes = encode(dump).length()
      frames = [dump]
      bulk = true
    }
    _ =>
      if !realtime && address.bank is None && mode is Shortest {
        bytes = encode(dump).length()
        frames = [dump]
        bulk = true
      } else {
        frames = change_frames(device, address, edits, realtime, chunk)
        for f in frames {
          bytes += encode(f).length()
        }
        // Realtime changes and a setup-time dump are not equivalent while
        // notes sound. Never promote the former to the latter on size alone.
        if !realtime && mode is Shortest {
          let bulk_size = encode(dump).length()
          if bulk_size < bytes {
            frames = [dump]
            bytes = bulk_size
            bulk = true
          }
        }
      }
  }
  {
    frames,
    bytes,
    changed_keys: edits.length(),
    unchanged_targets: same,
    preserved_holes: holes,
    use_bulk: bulk,
  }
}

///|
pub struct Transmission {
  index : Int32
  begins_us : Int64
  ends_us : Int64
  bytes : Bytes
}

///|
/// MIDI DIN uses a start and stop bit for every 8 data bits at 31250 baud.
/// An optional gap is device-specific; elapsed times are serializer estimates.
pub fn schedule_din(
  frames : Array[Frame],
  gap_us : Int32,
) -> Array[Transmission] raise MtsError {
  guard gap_us >= 0 && gap_us <= 60000000 else {
    raise InvalidMts("gap must be 0..60000000 us")
  }
  guard frames.length() <= 8192 else {
    raise InvalidMts("too many scheduled messages")
  }
  let result = []
  let mut now = 0L
  for i in 0..<frames.length() {
    let bytes = encode(frames[i])
    let end = now + 320L * bytes.length().to_int64()
    result.push({ index: i, begins_us: now, ends_us: end, bytes, })
    now = end + gap_us.to_int64()
  }
  result
}
