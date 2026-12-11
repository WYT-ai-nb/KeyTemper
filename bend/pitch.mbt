///|
pub(all) suberror BendError {
  BadPitch(String)
  Sequence(Int32, String)
  Capacity(Int32, Int32)
}

///|
pub fn BendError::describe(self : BendError) -> String {
  match self {
    BadPitch(reason) => reason
    Sequence(t, reason) => "tick " + t.to_string() + ": " + reason
    Capacity(t, n) =>
      "tick " +
      t.to_string() +
      ": incompatible simultaneous notes exhaust " +
      n.to_string() +
      " channels"
  }
}

///|
pub(all) struct Pitch {
  base : Int32
  wheel : Int32
  target_hz : Double
  realized_hz : Double
  error_cents : Double
}

///|
fn span_check(span : Int32) -> Unit raise BendError {
  guard span >= 1 && span <= 24 else {
    raise BadPitch("bend range must be 1..24 whole semitones")
  }
}

///|
pub fn frequency(
  base : Int32,
  wheel : Int32,
  span : Int32,
) -> Double raise BendError {
  span_check(span)
  guard base >= 0 && base <= 127 && wheel >= 0 && wheel <= 16383 else {
    raise BadPitch("invalid MIDI note or pitch wheel")
  }
  let pos = base.to_double() +
    (wheel - 8192).to_double() / 8192.0 * span.to_double()
  440.0 * @math.pow(2.0, (pos - 69.0) / 12.0)
}

///|
pub fn quantize(
  hz : Double,
  span : Int32,
  fixed_base? : Int32,
) -> Pitch raise BendError {
  span_check(span)
  guard hz > 0.0 && !hz.is_inf() && !hz.is_nan() else {
    raise BadPitch("finite positive frequency required")
  }
  let pos = 69.0 + 12.0 * (@math.log2(hz) - @math.log2(440.0))
  let base = match fixed_base {
    Some(n) => {
      guard n >= 0 && n <= 127 else { raise BadPitch("invalid fixed note") }
      n
    }
    None => {
      let n = @math.floor(pos + 0.5).to_int()
      if n < 0 {
        0
      } else if n > 127 {
        127
      } else {
        n
      }
    }
  }
  let offset = (pos - base.to_double()) * 8192.0 / span.to_double()
  guard offset >= -8192.5 && offset < 8191.5 else {
    raise BadPitch("frequency outside selected bend range")
  }
  let wheel = @math.floor(offset + 0.5).to_int() + 8192
  let realized = frequency(base, wheel, span)
  {
    base,
    wheel,
    target_hz: hz,
    realized_hz: realized,
    error_cents: 1200.0 * @math.log2(realized / hz),
  }
}

///|
pub(all) struct Capability {
  mapped : Int32
  center : Int32
  outside : Array[Int32]
  worst_cents : Double
}

///|
fn check_frequency_table(hz : Array[Double?]) -> Unit raise BendError {
  guard hz.length() == 128 else {
    raise BadPitch("expected 128 tuning entries")
  }
  for k, entry in hz {
    if entry is Some(f) && (f <= 0.0 || f.is_inf() || f.is_nan()) {
      raise BadPitch("invalid frequency at note " + k.to_string())
    }
  }
}

///|
pub fn capabilities(
  hz : Array[Double?],
  span : Int32,
  fixed_keys~ : Bool = false,
) -> Capability raise BendError {
  span_check(span)
  check_frequency_table(hz)
  let outside = []
  let mut mapped = 0
  let mut center = 0
  let mut largest = 0.0
  for k in 0..<128 {
    if hz[k] is Some(f) {
      mapped += 1
      let p = Some(
        if fixed_keys {
          quantize(f, span, fixed_base=k)
        } else {
          quantize(f, span)
        },
      ) catch {
        _ => None
      }
      match p {
        None => outside.push(k)
        Some(p) => {
          if p.wheel == 8192 {
            center += 1
          }
          if p.error_cents.abs() > largest {
            largest = p.error_cents.abs()
          }
        }
      }
    }
  }
  { mapped, center, outside, worst_cents: largest, }
}
