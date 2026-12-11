///|
/// Atomic tuning change. NextNote leaves all ringing lanes as they are.
/// HeldNow changes the held lanes' oscillator offsets without retriggering
/// their envelopes; released tails retain their previous pitch. A held key
/// whose replacement is a hole or beyond Nyquist receives a release.
pub(all) enum ApplyTuning {
  NextNote
  HeldNow
}

///|
fn validate_table(table : Array[Double?]) -> Unit raise AdapterError {
  guard table.length() == 128 else {
    raise BadInstrument("tuning must contain exactly 128 keys")
  }
  for f in table {
    if f is Some(hz) && (hz <= 0.0 || hz.is_nan() || hz.is_inf()) {
      raise BadInstrument("invalid tuned Hz")
    }
  }
}

///|
fn set_lane_pitch(lane : Lane, key : Int32, hz : Double) -> Unit {
  let cents = 1200.0 * (@math.log2(hz) - @math.log2(@host.note_freq(key)))
  ignore(lane.synth.set_param(1, cents))
  ignore(lane.synth.set_param(3, cents))
}

///|
pub fn Instrument::retune(
  self : Instrument,
  table : Array[Double?],
  policy : ApplyTuning,
) -> Unit raise AdapterError {
  validate_table(table)
  for key in 0..<128 {
    self.tuning[key] = table[key]
  }
  match policy {
    NextNote => ()
    HeldNow =>
      for lane in self.lanes {
        if !lane.held {
          continue
        }
        match table[lane.key] {
          Some(hz) if hz < self.sample_rate.to_double() * 0.5 =>
            set_lane_pitch(lane, lane.key, hz)
          _ => {
            lane.synth.note_off(lane.key)
            lane.held = false
          }
        }
      }
  }
}

///|
pub fn Instrument::held_keys(self : Instrument) -> Array[Int32] {
  let keys : Array[Int32] = []
  for lane in self.lanes {
    if lane.held {
      keys.push(lane.key)
    }
  }
  keys.sort()
  keys
}

///|
pub(all) struct Patch {
  wave_a : @host.Waveform
  wave_b : @host.Waveform
  osc_mix : Double
  attack : Double
  decay : Double
  sustain : Double
  release : Double
  cutoff_hz : Double
  resonance_q : Double
  level : Double
}

///|
fn inside(x : Double, lo : Double, hi : Double) -> Bool {
  !x.is_nan() && !x.is_inf() && x >= lo && x <= hi
}

///|
/// Update all instruments consistently, preserving the independent pitch
/// offsets of sounding voices. Envelope parameter changes use the upstream
/// synth's own event semantics.
pub fn Instrument::set_patch(
  self : Instrument,
  patch : Patch,
) -> Unit raise AdapterError {
  guard inside(patch.cutoff_hz, 20.0, self.sample_rate.to_double() * 0.45) &&
    inside(patch.resonance_q, 0.1, 10.0) else {
    raise BadInstrument("filter cutoff or resonance outside patch limits")
  }
  guard inside(patch.osc_mix, 0.0, 1.0) &&
    inside(patch.sustain, 0.0, 1.0) &&
    inside(patch.level, 0.0, 1.0) else {
    raise BadInstrument("mix, sustain and output level must be within 0..1")
  }
  guard inside(patch.attack, 0.0, 10.0) &&
    inside(patch.decay, 0.0, 10.0) &&
    inside(patch.release, 0.0, 10.0) else {
    raise BadInstrument("envelope times must be within 0..10 seconds")
  }
  let settings = [
    (0, patch.wave_a.to_id().to_double()),
    (2, patch.wave_b.to_id().to_double()),
    (4, patch.osc_mix),
    (6, patch.cutoff_hz),
    (7, patch.resonance_q),
    (8, patch.attack),
    (9, patch.decay),
    (10, patch.sustain),
    (11, patch.release),
    (15, patch.level),
  ]
  for lane in self.lanes {
    for entry in settings {
      let (id, value) = entry
      ignore(lane.synth.set_param(id, value))
    }
  }
}
