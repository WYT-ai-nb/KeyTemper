///|
/// Merged position including an unambiguous ordering for simultaneous events.
pub struct Moment {
  track : Int32
  index : Int32
  event : Event
}

///|
pub fn merged_events(song : Song) -> Array[Moment] raise MidiError {
  validate(song)
  let xs : Array[Moment] = []
  for i in 0..<song.tracks.length() {
    for j in 0..<song.tracks[i].length() {
      xs.push({ track: i, index: j, event: song.tracks[i][j], })
    }
  }
  xs.sort_by(fn(a, b) {
    if a.event.tick != b.event.tick {
      a.event.tick - b.event.tick
    } else if a.track != b.track {
      a.track - b.track
    } else {
      a.index - b.index
    }
  })
  xs
}

///|
pub struct TempoPoint {
  tick : Int32
  micros_per_quarter : Int32
  numerator : Int64
}

///|
pub struct TempoMap {
  ppqn : Int32
  points : ReadOnlyArray[TempoPoint]
}

///|
fn clock_from(ppqn : Int32, moments : Array[Moment]) -> TempoMap {
  let points : Array[TempoPoint] = [
    { tick: 0, micros_per_quarter: 500000, numerator: 0L, },
  ]
  for m in moments {
    if m.event.message is Meta(0x51, b) {
      let p = points[points.length() - 1]
      let t = m.event.tick
      let tempo = read_be3(b)
      let q : TempoPoint = {
        tick: t,
        micros_per_quarter: tempo,
        numerator: p.numerator +
        (t - p.tick).to_int64() * p.micros_per_quarter.to_int64(),
      }
      if t == p.tick {
        points[points.length() - 1] = q
      } else if tempo != p.micros_per_quarter {
        points.push(q)
      }
    }
  }
  { ppqn, points: ReadOnlyArray::from_array(points), }
}

///|
pub fn tempo_map(song : Song) -> TempoMap raise MidiError {
  clock_from(song.ppqn, merged_events(song))
}

///|
fn TempoMap::index_at(self : TempoMap, tick : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = self.points.length()
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if self.points[mid].tick <= tick {
      lo = mid
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn TempoMap::seconds_unchecked(self : TempoMap, tick : Int32) -> Double {
  let p = self.points[self.index_at(tick)]
  let n = p.numerator +
    (tick - p.tick).to_int64() * p.micros_per_quarter.to_int64()
  n.to_double() / (1000000.0 * self.ppqn.to_double())
}

///|
pub fn TempoMap::seconds_at_tick(
  self : TempoMap,
  tick : Int32,
) -> Double raise MidiError {
  guard tick >= 0 else { raise InvalidMidi(-1, "negative tick") }
  self.seconds_unchecked(tick)
}

///|
pub fn TempoMap::tempo_at_tick(
  self : TempoMap,
  tick : Int32,
) -> Int32 raise MidiError {
  guard tick >= 0 else { raise InvalidMidi(-1, "negative tick") }
  self.points[self.index_at(tick)].micros_per_quarter
}

///|
/// Round to the nearest integral tick, continuing the last tempo if needed.
pub fn TempoMap::tick_at_seconds(
  self : TempoMap,
  seconds : Double,
) -> Int32 raise MidiError {
  guard seconds >= 0.0 && seconds <= self.seconds_unchecked(2147483647) else {
    raise InvalidMidi(-1, "time exceeds tick domain")
  }
  let n = seconds * self.ppqn.to_double() * 1000000.0
  let mut lo = 0
  let mut hi = self.points.length()
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if self.points[mid].numerator.to_double() <= n {
      lo = mid
    } else {
      hi = mid
    }
  }
  let p = self.points[lo]
  let t = p.tick.to_double() +
    (n - p.numerator.to_double()) / p.micros_per_quarter.to_double()
  if t >= 2147483647.0 {
    2147483647
  } else {
    (t + 0.5).to_int()
  }
}
