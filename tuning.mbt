///|
/// A parsed scale/map combination cannot supply a representable tuning.
pub(all) suberror TuningError {
  UnusableTuning(String)
}

///|
pub fn TuningError::describe(self : TuningError) -> String {
  match self {
    UnusableTuning(message) => message
  }
}

///|
/// A defined application default: middle C is degree zero, MIDI 69 is 440 Hz,
/// and every key advances one scale degree through the entire MIDI range.
pub fn default_mapping() -> KeyboardMap {
  {
    size: 0,
    first_midi: 0,
    last_midi: 127,
    middle_midi: 60,
    reference_midi: 69,
    reference_hz: 440.0,
    formal_octave: 0,
    mapping: [],
  }
}

///|
/// Euclidean quotient and nonnegative remainder, including to the left of
/// the middle key. Both inputs are bounded, and the divisor is positive.
fn tuning_divmod(value : Int32, width : Int32) -> (Int32, Int32) {
  let remainder = value % width
  let quotient = value / width
  if remainder < 0 {
    (quotient - 1, remainder + width)
  } else {
    (quotient, remainder)
  }
}

///|
fn tuning_finite(value : Double) -> Bool {
  !value.is_nan() && !value.is_inf()
}

///|
/// Locate a degree even outside the retune range, since the reference anchor
/// may be outside that range. Only the output table clips to the range.
fn tuning_degree(key : Int32, map : KeyboardMap, step : Int32) -> Int32? {
  let offset = key - map.middle_midi
  if map.size == 0 {
    return Some(offset)
  }
  let (repeat, slot) = tuning_divmod(offset, map.size)
  match map.mapping[slot] {
    None => None
    Some(d) => Some(d + step * repeat)
  }
}

///|
/// Convert a relative distance in octaves without first materializing a
/// potentially unrepresentable ratio. For example, 2^1100 overflows by itself
/// even though the product with a sufficiently small reference Hz is finite.
fn tuning_transpose(
  anchor : Double,
  delta : Double,
  key : Int32,
) -> Double raise TuningError {
  if delta == 0.0 {
    return anchor
  }
  guard tuning_finite(delta) && delta >= -2200.0 && delta <= 2200.0 else {
    raise UnusableTuning(
      "frequency is outside Double range at MIDI " + key.to_string(),
    )
  }
  let anchor_exponent = @math.floor(@math.log2(anchor)).to_int()
  let normalized_anchor = @math.scalbn(anchor, -anchor_exponent)
  let whole = @math.floor(delta).to_int()
  let fraction = delta - whole.to_double()
  let hz = @math.scalbn(
    normalized_anchor * @math.pow(2.0, fraction),
    anchor_exponent + whole,
  )
  guard tuning_finite(hz) && hz > 0.0 else {
    raise UnusableTuning(
      "frequency is outside Double range at MIDI " + key.to_string(),
    )
  }
  hz
}

///|
/// Produce exactly 128 entries, indexed by MIDI note. None indicates a keyboard
/// hole or a key outside the inclusive retuning range. The map's reference key
/// must have a degree, including when the reference lies outside that range.
/// A non-empty scale may be non-monotonic and its period need not be 1200 cents.
pub fn tuning_table(
  scale : Scale,
  mapping : KeyboardMap,
) -> Array[Double?] raise TuningError {
  let count = scale.cents.length()
  guard count > 0 && count <= 4096 else {
    raise UnusableTuning("tuning needs a scale of 1 to 4096 degrees")
  }
  for cents in scale.cents {
    guard tuning_finite(cents) else {
      raise UnusableTuning("scale cents must be finite")
    }
  }
  guard mapping.size >= 0 &&
    mapping.size <= 128 &&
    mapping.mapping.length() == mapping.size else {
    raise UnusableTuning(
      "keyboard map size does not match its entries or exceeds 128",
    )
  }
  guard mapping.first_midi >= 0 &&
    mapping.first_midi <= mapping.last_midi &&
    mapping.last_midi <= 127 &&
    mapping.middle_midi >= 0 &&
    mapping.middle_midi <= 127 &&
    mapping.reference_midi >= 0 &&
    mapping.reference_midi <= 127 else {
    raise UnusableTuning("invalid MIDI anchor or retune range")
  }
  guard tuning_finite(mapping.reference_hz) && mapping.reference_hz > 0.0 else {
    raise UnusableTuning("reference frequency must be finite and positive")
  }
  guard mapping.formal_octave >= -32767 && mapping.formal_octave <= 32767 else {
    raise UnusableTuning("formal octave degree outside supported range")
  }
  for entry in mapping.mapping {
    if entry is Some(d) {
      guard d >= -32767 && d <= 32767 else {
        raise UnusableTuning("mapped degree outside supported range")
      }
    }
  }
  let step = if mapping.formal_octave == 0 {
    count
  } else {
    mapping.formal_octave
  }
  guard tuning_degree(mapping.reference_midi, mapping, step) is Some(ref_degree) else {
    raise UnusableTuning("the reference MIDI key falls on an unmapped slot")
  }
  let (ref_cycle, ref_pos) = tuning_divmod(ref_degree, count)
  let ref_cents = if ref_pos == 0 { 0.0 } else { scale.cents[ref_pos - 1] }
  let period = scale.cents[count - 1]
  let result : Array[Double?] = []
  for key in 0..<128 {
    if key < mapping.first_midi || key > mapping.last_midi {
      result.push(None)
    } else {
      match tuning_degree(key, mapping, step) {
        None => result.push(None)
        Some(d) => {
          let (cycle, pos) = tuning_divmod(d, count)
          let cents = if pos == 0 { 0.0 } else { scale.cents[pos - 1] }
          let delta = tuning_octaves(
            cycle - ref_cycle,
            period,
            cents,
            ref_cents,
          )
          result.push(Some(tuning_transpose(mapping.reference_hz, delta, key)))
        }
      }
    }
  }
  result
}

///|
/// Return the rounded sum and its binary64 residual. Inputs to this helper
/// are power-of-two scaled to leave enough headroom for the sum.
fn tuning_add(a : Double, b : Double) -> (Double, Double) {
  let sum = a + b
  let recovered_b = sum - a
  (sum, a - (sum - recovered_b) + (b - recovered_b))
}

///|
/// Subtract absolute degree positions in cents before converting to octaves.
/// Different large positions can be only a few audible cents apart.
fn tuning_octaves(
  cycles : Int32,
  period : Double,
  cents : Double,
  reference : Double,
) -> Double {
  if cycles == 0 || period == 0.0 {
    return (cents - reference) / 1200.0
  }
  // At most 127 repeats of a 32767-degree stride plus two endpoint
  // offsets fit in 23 bits. Scaling by a power of two prevents overflowing
  // the product before cancellation, even for near-maximum finite periods.
  let n = cycles.to_double()
  let p = period * 0x1.0p-26
  let high = (p.reinterpret_as_uint64() >> 24 << 24).reinterpret_as_double()
  // Each part has at most 29 significant bits, so both products are exact.
  let (whole, whole_err) = tuning_add(high * n, (p - high) * n)
  let (part, part_err) = tuning_add(cents * 0x1.0p-26, -reference * 0x1.0p-26)
  let (sum, sum_err) = tuning_add(whole, part)
  let (low, low_err) = tuning_add(whole_err, part_err)
  (sum + low + (sum_err + low_err)) * 0x1.0p26 / 1200.0
}
