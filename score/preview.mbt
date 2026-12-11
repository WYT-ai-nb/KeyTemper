///|
pub(all) struct Excerpt {
  from_seconds : Double
  until_seconds : Double
  channel : Int32?
  semitones : Int32
  drums : DrumMode
  simplify : Bool
}

///|
pub(all) struct Sound {
  key : Int32
  velocity : Int32
  pan : Double
  start_seconds : Double
  end_seconds : Double
  original_channel : Int32
  original_track : Int32
  original_key : Int32
}

///|
pub(all) struct Preview {
  notes : Array[Sound]
  duration : Double
  clipped_before : Int32
  clipped_after : Int32
  silent : Int32
  omitted_drums : Int32
  simplified_messages : Int32
}

///|
fn seconds_ok(v : Double) -> Bool {
  v >= 0.0 && !v.is_nan() && !v.is_inf()
}

///|
/// Crop the sounding intervals, including notes held by sustain before the left
/// boundary. A clipped tail is re-attacked by the synthesis host at zero.
pub fn excerpt(
  input : @smf.Song,
  table : Array[Double?],
  slice : Excerpt,
) -> Preview raise ScoreError {
  check_table(table)
  guard seconds_ok(slice.from_seconds) &&
    seconds_ok(slice.until_seconds) &&
    slice.until_seconds > slice.from_seconds else {
    raise CannotArrange("invalid preview time window")
  }
  guard slice.semitones >= -127 && slice.semitones <= 127 else {
    raise CannotArrange("invalid semitone transposition")
  }
  if slice.channel is Some(c) && (c < 0 || c >= 16) {
    raise CannotArrange("invalid channel filter")
  }
  if slice.drums is Keep {
    raise CannotArrange(
      "waveform synth has no percussion patches; choose omit or tune",
    )
  }
  let perf = @smf.performance(input) catch {
    e => raise CannotArrange(e.describe())
  }
  let moments = @smf.merged_events(input) catch {
    e => raise CannotArrange(e.describe())
  }
  let last = if perf.duration_seconds < slice.until_seconds {
    perf.duration_seconds
  } else {
    slice.until_seconds
  }
  guard last > slice.from_seconds else {
    raise CannotArrange("time window contains no song time")
  }
  // Find the first excluded tick using the very same monotonic time map as
  // the notes. Rounding the boundary to the nearest tick drops valid controls.
  let mut lo = 0
  let mut hi = perf.end_tick
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let secs = perf.tempo.seconds_at_tick(mid) catch {
      e => raise CannotArrange(e.describe())
    }
    if secs < last {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let (mix, gaps) = snapshots(
    moments,
    { ..defaults(), simplify: slice.simplify, drums: slice.drums, },
    perf,
    [],
    [],
    selected=slice.channel,
    stop_tick=Some(lo),
  )
  let mut before = 0
  let mut after = 0
  let mut silent = 0
  let mut percussion = 0
  let list = []
  for i in 0..<perf.notes.length() {
    let n = perf.notes[i]
    if n.end_seconds <= slice.from_seconds ||
      n.start_seconds >= last ||
      n.end_seconds <= n.start_seconds {
      continue
    }
    if slice.channel is Some(c) && n.channel != c {
      continue
    }
    if slice.drums is Omit && n.channel == 9 {
      percussion += 1
      continue
    }
    let k = adjusted_key(n.key, slice.semitones)
    if table[k] is None {
      silent += 1
      continue
    }
    let m = mix[i]
    let scaled = (n.velocity * m.volume * m.expression + 8064) / (127 * 127)
    if scaled == 0 {
      silent += 1
      continue
    }
    let onset = if n.start_seconds < slice.from_seconds {
      before += 1
      0.0
    } else {
      n.start_seconds - slice.from_seconds
    }
    let end = if n.end_seconds > last {
      after += 1
      last - slice.from_seconds
    } else {
      n.end_seconds - slice.from_seconds
    }
    let pan = if m.pan < 64 {
      (m.pan - 64).to_double() / 64.0
    } else {
      (m.pan - 64).to_double() / 63.0
    }
    list.push({
      key: k,
      velocity: scaled,
      pan,
      start_seconds: onset,
      end_seconds: end,
      original_channel: n.channel,
      original_track: n.track,
      original_key: n.key,
    })
  }
  {
    notes: list,
    duration: last - slice.from_seconds,
    clipped_before: before,
    clipped_after: after,
    silent,
    omitted_drums: percussion,
    simplified_messages: gaps,
  }
}
