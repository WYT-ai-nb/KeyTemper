///|
/// Build regular divisions of any positive repeat interval, including 3/1.
/// period_ratio is the frequency multiplier of the last entry of the scale.
pub fn divide_period(
  count : Int32,
  period_ratio : Double,
  name : String,
) -> Scale raise ExchangeError {
  exchange_title(name)
  guard count >= 1 && count <= 4096 else {
    raise BadExchange("division count must be 1..4096")
  }
  guard period_ratio > 1.0 && !period_ratio.is_inf() && !period_ratio.is_nan() else {
    raise BadExchange("period ratio must be finite and greater than one")
  }
  let cents = exchange_cents(period_ratio, 1.0)
  {
    description: name,
    cents: ReadOnlyArray::makei(count, i => {
      if i + 1 == count {
        cents
      } else {
        cents * ((i + 1).to_double() / count.to_double())
      }
    }),
  }
}

///|
fn scale_ascending(s : Scale) -> Double raise ExchangeError {
  let n = s.cents.length()
  guard n > 0 && n <= 4096 else { raise BadExchange("expected nonempty scale") }
  let mut last = 0.0
  for step in s.cents {
    guard step > last && !step.is_inf() else {
      raise BadExchange("operation requires strictly increasing intervals")
    }
    last = step
  }
  last
}

///|
/// Rotate a mode so one original degree becomes the new unison. The final
/// period stays exact even when the rotated mode crosses the original boundary.
pub fn rotate_mode(
  scale : Scale,
  degree : Int32,
  name : String,
) -> Scale raise ExchangeError {
  exchange_title(name)
  let period = scale_ascending(scale)
  let n = scale.cents.length()
  let offset = (degree % n + n) % n
  let base = if offset == 0 { 0.0 } else { scale.cents[offset - 1] }
  let notes = ReadOnlyArray::makei(n, i => {
    if i + 1 == n {
      period
    } else {
      let d = offset + i + 1
      if d <= n {
        scale.cents[d - 1] - base
      } else {
        period - base + scale.cents[d - n - 1]
      }
    }
  })
  // Translation can round two adjacent degrees to the same binary64 value.
  // A collapsed mode cannot be rotated back or used in degree selection.
  let rotated : Scale = { description: name, cents: notes, }
  let _ = scale_ascending(rotated)
  rotated
}

///|
/// Pick ordered scale degrees while retaining the original period. Degree zero
/// is implicit and must not be supplied among the explicit interior degrees.
pub fn select_degrees(
  scale : Scale,
  degrees : Array[Int32],
  name : String,
) -> Scale raise ExchangeError {
  exchange_title(name)
  let period = scale_ascending(scale)
  guard degrees.length() < scale.cents.length() else {
    raise BadExchange("too many interior degrees")
  }
  let mut prev = 0
  for d in degrees {
    guard d > prev && d < scale.cents.length() else {
      raise BadExchange(
        "interior degrees must increase between unison and period",
      )
    }
    prev = d
  }
  {
    description: name,
    cents: ReadOnlyArray::makei(degrees.length() + 1, i => {
      if i == degrees.length() {
        period
      } else {
        scale.cents[degrees[i] - 1]
      }
    }),
  }
}

///|
/// Move the anchor without silently filling keyboard holes. An inactive key at
/// the reference (even outside the retuned range) is an error at computation.
pub fn anchor_map(
  mapping : KeyboardMap,
  key : Int32,
  hz : Double,
) -> KeyboardMap raise ExchangeError {
  guard key >= 0 && key <= 127 && hz > 0.0 && !hz.is_inf() && !hz.is_nan() else {
    raise BadExchange("invalid MIDI reference or reference Hz")
  }
  { ..mapping, reference_midi: key, reference_hz: hz, }
}

///|
pub(all) struct Difference {
  key : Int32
  before : Double?
  after : Double?
  cents : Double?
}

///|
pub(all) struct Comparison {
  notes : Array[Difference]
  common : Int32
  newly_mapped : Int32
  newly_silent : Int32
  same : Int32
  rms_cents : Double?
  largest_key : Int32?
}

///|
pub fn compare_tables(
  a : Array[Double?],
  b : Array[Double?],
  tolerance~ : Double = 0.001,
) -> Comparison raise ExchangeError {
  hz_valid(a)
  hz_valid(b)
  guard tolerance >= 0.0 && !tolerance.is_inf() && !tolerance.is_nan() else {
    raise BadExchange("invalid cents tolerance")
  }
  let notes = []
  let mut common = 0
  let mut added = 0
  let mut lost = 0
  let mut same = 0
  let mut maxerr = -1.0
  let mut largest = None
  let mut sum = 0.0
  for k in 0..<128 {
    let delta = match (a[k], b[k]) {
      (Some(left), Some(right)) => {
        let v = exchange_cents(right, left)
        common += 1
        if v.abs() <= tolerance {
          same += 1
        }
        if v.abs() > maxerr {
          maxerr = v.abs()
          largest = Some(k)
        }
        sum += v * v
        Some(v)
      }
      (None, Some(_)) => {
        added += 1
        None
      }
      (Some(_), None) => {
        lost += 1
        None
      }
      (None, None) => None
    }
    notes.push({ key: k, before: a[k], after: b[k], cents: delta, })
  }
  {
    notes,
    common,
    newly_mapped: added,
    newly_silent: lost,
    same,
    rms_cents: if common > 0 {
      Some((sum / common.to_double()).sqrt())
    } else {
      None
    },
    largest_key: largest,
  }
}
