///|
pub struct MeterPoint {
  tick : Int32
  first_bar : Int64
  numerator : Int32
  denominator : Int32
  clocks_per_click : Int32
  thirty_seconds_per_quarter : Int32
}

///|
pub struct BarMap {
  ppqn : Int32
  points : ReadOnlyArray[MeterPoint]
}

///|
pub struct BarPosition {
  bar : Int64
  beat : Int32
  // Fraction of this notated beat as exact nonnegative rational.
  fraction_numerator : Int64
  fraction_denominator : Int64
}

///|
fn beat_units(p : MeterPoint) -> Int64 {
  p.denominator.to_int64() * p.thirty_seconds_per_quarter.to_int64()
}

///|
fn beat_base(ppqn : Int32) -> Int64 {
  ppqn.to_int64() * 32L
}

///|
/// Notated beats use the SMF's notated 32nds-per-MIDI-quarter field.
/// An off-barline signature change starts a new (possibly partial) bar. The
/// default in the absence of a signature is 4/4, 24 clocks, 8 thirty-seconds.
pub fn bar_map(song : Song) -> BarMap raise MidiError {
  let points : Array[MeterPoint] = [
    {
      tick: 0,
      first_bar: 1L,
      numerator: 4,
      denominator: 4,
      clocks_per_click: 24,
      thirty_seconds_per_quarter: 8,
    },
  ]
  for m in merged_events(song) {
    if m.event.message is Meta(0x58, b) {
      let power = b[1].to_int()
      guard power <= 10 && b[3].to_int() > 0 else {
        raise InvalidMidi(
          -1, "notation conversion requires nonzero MIDI-quarter length and denominator at most 1024",
        )
      }
      let at = m.event.tick
      let last = points[points.length() - 1]
      let bar = if last.tick == at {
        last.first_bar
      } else {
        let consumed = (at - last.tick).to_int64() * beat_units(last)
        let width = beat_base(song.ppqn) * last.numerator.to_int64()
        last.first_bar + (consumed + width - 1L) / width
      }
      let p : MeterPoint = {
        tick: at,
        first_bar: bar,
        numerator: b[0].to_int(),
        denominator: 1 << power,
        clocks_per_click: b[2].to_int(),
        thirty_seconds_per_quarter: b[3].to_int(),
      }
      if last.tick == at {
        points[points.length() - 1] = p
      } else {
        points.push(p)
      }
    }
  }
  { ppqn: song.ppqn, points: ReadOnlyArray::from_array(points), }
}

///|
/// Return one-based bar and beat plus exact fractional progress through it.
pub fn BarMap::position(
  self : BarMap,
  tick : Int32,
) -> BarPosition raise MidiError {
  guard tick >= 0 else { raise InvalidMidi(-1, "negative bar lookup") }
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
  let p = self.points[lo]
  let elapsed = (tick - p.tick).to_int64() * beat_units(p)
  let base = beat_base(self.ppqn)
  let whole = elapsed / base
  {
    bar: p.first_bar + whole / p.numerator.to_int64(),
    beat: (whole % p.numerator.to_int64()).to_int() + 1,
    fraction_numerator: elapsed % base,
    fraction_denominator: base,
  }
}

///|
/// First integral tick at or following the requested notated beat onset.
/// Returns None when it falls beyond the end of a shortened bar or never
/// lands on the MIDI grid before the next beat.
pub fn BarMap::first_tick(self : BarMap, bar : Int64, beat : Int32) -> Int32? {
  if bar < 1L || beat < 1 {
    return None
  }
  let mut lo = 0
  let mut hi = self.points.length()
  while lo + 1 < hi {
    let mid = lo + (hi - lo) / 2
    if self.points[mid].first_bar <= bar {
      lo = mid
    } else {
      hi = mid
    }
  }
  let p = self.points[lo]
  if beat > p.numerator {
    return None
  }
  let base = beat_base(self.ppqn)
  let unit = beat_units(p)
  let max_units = (2147483647 - p.tick).to_int64() * unit
  let bar_offset = bar - p.first_bar
  if bar_offset > max_units / (base * p.numerator.to_int64()) {
    return None
  }
  let start = (bar_offset * p.numerator.to_int64() + (beat - 1).to_int64()) *
    base
  if start > max_units {
    return None
  }
  let distance = (start + unit - 1L) / unit
  if distance * unit >= start + base {
    return None
  }
  let tick = p.tick + distance.to_int()
  if lo + 1 < self.points.length() && tick >= self.points[lo + 1].tick {
    None
  } else {
    Some(tick)
  }
}
