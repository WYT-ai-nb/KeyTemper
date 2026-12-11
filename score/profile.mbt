///|
/// Summarize the sounding keys a performance will actually use, with independent
/// durations for a held pedal and a held physical key.
pub(all) struct KeyUsage {
  key : Int32
  attacks : Int32
  sounding_seconds : Double
  depressed_ticks : Int64
  min_velocity : Int32
  max_velocity : Int32
  target_hz : Double?
}

///|
pub(all) struct Part {
  channel : Int32
  attacks : Int32
  silent : Int32
  low_key : Int32?
  high_key : Int32?
  total_sounding_seconds : Double
}

///|
pub(all) struct Profile {
  keys : Array[KeyUsage]
  channels : Array[Part]
  max_polyphony : Int32
  duration : Double
  unmatched_releases : Int32
  unterminated_notes : Int32
}

///|
priv struct Occupation {
  t : Int32
  delta : Int32
}

///|
pub fn profile(
  song : @smf.Song,
  table : Array[Double?],
) -> Profile raise ScoreError {
  guard table.length() == 128 else {
    raise CannotArrange("expected a complete MIDI keyboard")
  }
  let p = @smf.performance(song) catch {
    e => raise CannotArrange(e.describe())
  }
  let attacks = Array::make(128, 0)
  let seconds = Array::make(128, 0.0)
  let ticks = Array::make(128, 0L)
  let lo = Array::make(128, 128)
  let hi = Array::make(128, 0)
  let channels = Array::make(16, 0)
  let holes = Array::make(16, 0)
  let chlo = Array::make(16, 128)
  let chhi = Array::make(16, -1)
  let durations = Array::make(16, 0.0)
  let edges : Array[Occupation] = []
  for n in p.notes {
    let k = n.key
    let c = n.channel
    attacks[k] += 1
    seconds[k] += n.end_seconds - n.start_seconds
    ticks[k] += (n.release_tick - n.start_tick).to_int64()
    if n.velocity < lo[k] {
      lo[k] = n.velocity
    }
    if n.velocity > hi[k] {
      hi[k] = n.velocity
    }
    channels[c] += 1
    if k < chlo[c] {
      chlo[c] = k
    }
    if k > chhi[c] {
      chhi[c] = k
    }
    durations[c] += n.end_seconds - n.start_seconds
    match table[k] {
      None => holes[c] += 1
      Some(f) => {
        guard f > 0.0 && !f.is_inf() && !f.is_nan() else {
          raise CannotArrange("invalid pitch at key " + k.to_string())
        }
        if n.end_tick > n.start_tick {
          edges.push({ t: n.start_tick, delta: 1, })
          edges.push({ t: n.end_tick, delta: -1, })
        }
      }
    }
  }
  edges.sort_by(fn(a, b) {
    if a.t == b.t {
      a.delta.compare(b.delta)
    } else {
      a.t.compare(b.t)
    }
  })
  let mut live = 0
  let mut peak = 0
  for e in edges {
    live += e.delta
    if live > peak {
      peak = live
    }
  }
  let keys = []
  for k in 0..<128 {
    if attacks[k] > 0 {
      keys.push({
        key: k,
        attacks: attacks[k],
        sounding_seconds: seconds[k],
        depressed_ticks: ticks[k],
        min_velocity: lo[k],
        max_velocity: hi[k],
        target_hz: table[k],
      })
    }
  }
  let parts = []
  for c in 0..<16 {
    if channels[c] > 0 {
      parts.push({
        channel: c,
        attacks: channels[c],
        silent: holes[c],
        low_key: Some(chlo[c]),
        high_key: Some(chhi[c]),
        total_sounding_seconds: durations[c],
      })
    }
  }
  {
    keys,
    channels: parts,
    max_polyphony: peak,
    duration: p.duration_seconds,
    unmatched_releases: p.unmatched_offs,
    unterminated_notes: p.closed_at_end,
  }
}
