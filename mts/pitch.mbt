///|
/// Absolute tuning uses 16,384 steps per equal-tempered semitone, MIDI 69 = 440 Hz.
pub(all) suberror MtsError {
  InvalidMts(String)
  InvalidFrame(Int32, String)
}

///|
/// A validated 21-bit address, excluding the reserved "no change" word.
pub struct Pitch {
  units : Int32
}

///|
pub fn pitch_from_units(units : Int32) -> Pitch raise MtsError {
  guard units >= 0 && units <= 2097150 else {
    raise InvalidMts("pitch outside the absolute MTS range or reserved")
  }
  { units, }
}

///|
pub fn Pitch::cents(self : Pitch) -> Double {
  self.units.to_double() * 100.0 / 16384.0
}

///|
pub fn Pitch::hz(self : Pitch) -> Double {
  440.0 * @math.pow(2.0, (self.cents() - 6900.0) / 1200.0)
}

///|
pub fn pitch_from_hz(hz : Double) -> Pitch raise MtsError {
  guard hz > 0.0 && !hz.is_inf() else {
    raise InvalidMts("frequency must be finite and positive")
  }
  let semi = 69.0 + 12.0 * @math.log2(hz / 440.0)
  // Test the grid coordinate before converting to Int, including very small
  // subnormal inputs for which hz/440 can underflow to zero.
  let raw = semi * 16384.0
  guard raw >= -0.00000001 && raw <= 2097150.00000001 else {
    raise InvalidMts("frequency is outside the representable MTS grid")
  }
  pitch_from_units(@math.floor(raw + 0.5).to_int())
}

///|
pub fn equal_temperament() -> Array[Pitch?] {
  Array::makei(128, i => Some({ units: i * 16384, }))
}

///|
/// Only quantise pitches representable by MTS. No wrapping or clamping.
pub fn quantize_table(hz : Array[Double?]) -> Array[Pitch?] raise MtsError {
  guard hz.length() == 128 else { raise InvalidMts("expected 128 MIDI keys") }
  let result = []
  for i in 0..<128 {
    match hz[i] {
      None => result.push(None)
      Some(f) => {
        let p = pitch_from_hz(f) catch {
          InvalidMts(reason) =>
            raise InvalidMts("MIDI key " + i.to_string() + ": " + reason)
          e => raise e
        }
        result.push(Some(p))
      }
    }
  }
  result
}

///|
pub struct Quantization {
  mapped : Int32
  unchanged : Int32
  worst_key : Int32?
  max_cents_error : Double
  rms_cents_error : Double
}

///|
pub fn quantization_report(hz : Array[Double?]) -> Quantization raise MtsError {
  let table = quantize_table(hz)
  let mut max_error = 0.0
  let mut energy = 0.0
  let mut mapped = 0
  let mut worst = None
  for i in 0..<128 {
    match (hz[i], table[i]) {
      (Some(f), Some(p)) => {
        let error = (1200.0 * @math.log2(p.hz() / f)).abs()
        if worst is None || error > max_error {
          worst = Some(i)
          max_error = error
        }
        mapped += 1
        energy += error * error
      }
      _ => ()
    }
  }
  {
    mapped,
    unchanged: 128 - mapped,
    worst_key: worst,
    max_cents_error: max_error,
    rms_cents_error: if mapped == 0 {
      0.0
    } else {
      (energy / mapped.to_double()).sqrt()
    },
  }
}

///|
/// Build a delta for a known receiver state. A missing desired key cannot
/// silence a synth via MTS; it is deliberately left unchanged.
pub fn changed_keys(
  previous : Array[Pitch?],
  target : Array[Pitch?],
) -> Array[NoteChange] raise MtsError {
  guard previous.length() == 128 && target.length() == 128 else {
    raise InvalidMts("delta requires two 128-key tables")
  }
  let edits = []
  for key in 0..<128 {
    if target[key] is Some(p) &&
      previous[key].map(x => x.units) != Some(p.units) {
      edits.push({ key, pitch: Some(p), })
    }
  }
  edits
}
