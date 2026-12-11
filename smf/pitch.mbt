///|
/// A constant commanded pitch in a sounding interval. Never interpolated.
pub struct PitchSegment {
  note_index : Int32
  track : Int32
  channel : Int32
  key : Int32
  velocity : Int32
  program : Int32
  start_tick : Int32
  stop_tick : Int32
  start_seconds : Double
  stop_seconds : Double
  base_hz : Double
  offset_semitones : Double
  hz : Double
}

///|
pub struct PitchTrack {
  segments : Array[PitchSegment]
  skipped_unmapped : Int32
  skipped_percussion : Int32
  zero_duration_notes : Int32
  sysex_events : Int32
  unhandled_data_changes : Int32
  duration_seconds : Double
}

///|
pub fn equal_tempered_hz() -> Array[Double?] {
  Array::makei(128, i => {
    Some(440.0 * @math.pow(2.0, (i - 69).to_double() / 12.0))
  })
}

///|
fn expression_index(row : ReadOnlyArray[Expression], tick : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = row.length()
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if row[mid].tick <= tick {
      lo = mid
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn make_segment(
  clock : TempoMap,
  id : Int32,
  n : Note,
  f : Double,
  offset : Double,
  start : Int32,
  stop : Int32,
) -> PitchSegment raise MidiError {
  let hz = f * @math.pow(2.0, offset / 12.0)
  guard hz > 0.0 && !hz.is_inf() && !hz.is_nan() else {
    raise InvalidMidi(
      -1, "bent frequency exceeds finite positive numeric domain",
    )
  }
  {
    note_index: id,
    track: n.track,
    channel: n.channel,
    key: n.key,
    velocity: n.velocity,
    program: n.program,
    start_tick: start,
    stop_tick: stop,
    start_seconds: clock.seconds_unchecked(start),
    stop_seconds: clock.seconds_unchecked(stop),
    base_hz: f,
    offset_semitones: offset,
    hz,
  }
}

///|
/// Realize channel pitch commands on a 128-entry base tuning table.
/// Ordering is note onset then ascending segment time within each note.
/// Equal offsets across unrelated volume and pan changes produce one segment.
/// Reports device-specific SysEx and unsupported data changes separately.
pub fn pitch_track(
  song : Song,
  hz : Array[Double?],
  include_drums~ : Bool = false,
  max_segments~ : Int32 = 32768,
) -> PitchTrack raise MidiError {
  guard max_segments > 0 && max_segments <= 131072 else {
    raise InvalidMidi(-1, "pitch segment limit must be in 1..131072")
  }
  guard hz.length() == 128 else {
    raise InvalidMidi(-1, "pitch track requires exactly 128 base frequencies")
  }
  for f in hz {
    if f is Some(value) && (value <= 0.0 || value.is_inf() || value.is_nan()) {
      raise InvalidMidi(-1, "invalid base frequency")
    }
  }
  let p = performance(song)
  let a = automation(song)
  let clock = tempo_map(song)
  // Keep only pitch changes. A sustained chord during a long volume sweep
  // should not generate one independent calculation per note per CC.
  let pitch_rows : Array[ReadOnlyArray[Expression]] = Array::makei(16, ch => {
    let kept : Array[Expression] = []
    for state in a.channels[ch] {
      if kept.is_empty() ||
        kept[kept.length() - 1].offset_semitones() != state.offset_semitones() {
        kept.push(state)
      }
    }
    ReadOnlyArray::from_array(kept)
  })
  let mut sysex = 0
  for tr in song.tracks {
    for ev in tr {
      if ev.message is SysEx(_, _) {
        sysex += 1
      }
    }
  }
  let out : Array[PitchSegment] = []
  let mut skipped_unmapped = 0
  let mut skipped_percussion = 0
  let mut zero_duration_notes = 0
  for i in 0..<p.notes.length() {
    let n = p.notes[i]
    if n.channel == 9 && !include_drums {
      skipped_percussion += 1
      continue
    }
    guard hz[n.key] is Some(base) else {
      skipped_unmapped += 1
      continue
    }
    if n.end_tick == n.start_tick {
      zero_duration_notes += 1
      continue
    }
    let row = pitch_rows[n.channel]
    let mut j = expression_index(row, n.start_tick)
    let mut start = n.start_tick
    while start < n.end_tick {
      let stop = if j + 1 < row.length() && row[j + 1].tick < n.end_tick {
        row[j + 1].tick
      } else {
        n.end_tick
      }
      guard out.length() < max_segments else {
        raise InvalidMidi(-1, "pitch segment limit exceeded")
      }
      out.push(
        make_segment(clock, i, n, base, row[j].offset_semitones(), start, stop),
      )
      start = stop
      j += 1
    }
  }
  {
    segments: out,
    skipped_unmapped,
    skipped_percussion,
    zero_duration_notes,
    sysex_events: sysex,
    unhandled_data_changes: a.unhandled_data_changes,
    duration_seconds: p.duration_seconds,
  }
}
