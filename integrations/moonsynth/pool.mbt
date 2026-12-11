///|
/// A lane owns an upstream synthesizer because its oscillator detune controls
/// apply to every voice in that instrument. Mutating one shared control while
/// other notes sustain would also retune notes that are already playing.
priv struct Lane {
  synth : @host.Synth
  mut key : Int32
  mut held : Bool
  mut age : Int32
}

///|
pub struct Instrument {
  priv lanes : Array[Lane]
  priv tuning : Array[Double?]
  priv sample_rate : Int32
  priv mut clock : Int32
  priv mut steals : Int32
}

///|
pub(all) suberror AdapterError {
  BadInstrument(String)
}

///|
pub fn instrument(
  tuning : Array[Double?],
  sample_rate : Int32,
  polyphony : Int32,
) -> Instrument raise AdapterError {
  validate_table(tuning)
  guard sample_rate >= 8000 && sample_rate <= 96000 else {
    raise BadInstrument("rate must be 8000..96000")
  }
  guard polyphony >= 1 && polyphony <= 8 else {
    raise BadInstrument("upstream lane count must be 1..8")
  }
  let lanes : Array[Lane] = []
  for _ in 0..<polyphony {
    let synth = @host.Synth::new(sample_rate.to_double())
    // Set an unmodulated, dry sine patch suitable for direct pitch comparison.
    for
      setting in [
        (0, 0.0),
        (2, 0.0),
        (4, 0.0),
        (6, sample_rate.to_double() * 0.35),
        (8, 0.007),
        (9, 0.03),
        (10, 0.9),
        (11, 0.035),
        (14, 0.0),
        (15, 0.7),
        (18, 0.0),
        (21, 0.0),
      ] {
      let (id, value) = setting
      ignore(synth.set_param(id, value))
    }
    lanes.push({ synth, key: -1, held: false, age: 0, })
  }
  { lanes, tuning: tuning.copy(), sample_rate, clock: 0, steals: 0, }
}

///|
pub fn Instrument::stolen(self : Instrument) -> Int32 {
  self.steals
}

///|
/// Returns false for an empty or ultrasonic key. A repeated key retriggers its
/// lane. At capacity, released voices are stolen before the oldest held voice.
pub fn Instrument::note_on(
  self : Instrument,
  key : Int32,
  velocity : Int32,
) -> Bool raise AdapterError {
  guard key >= 0 && key < 128 && velocity >= 0 && velocity <= 127 else {
    raise BadInstrument("invalid MIDI key or velocity")
  }
  if velocity == 0 {
    self.note_off(key)
    return false
  }
  guard self.tuning[key] is Some(hz) else { return false }
  if hz >= self.sample_rate.to_double() * 0.5 {
    return false
  }
  let mut chosen = 0
  let mut rank = 5
  for i, lane in self.lanes {
    let r = if lane.key == key {
      0
    } else if lane.key < 0 || lane.synth.active_voices() == 0 {
      1
    } else if !lane.held {
      2
    } else {
      3
    }
    if r < rank || (r == rank && lane.age < self.lanes[chosen].age) {
      chosen = i
      rank = r
    }
  }
  let lane = self.lanes[chosen]
  if rank >= 2 {
    self.steals += 1
  }
  lane.synth.panic()
  set_lane_pitch(lane, key, hz)

  lane.synth.note_on(key, velocity)
  lane.held = true
  lane.key = key
  lane.age = self.clock
  self.clock += 1
  true
}

///|
pub fn Instrument::note_off(self : Instrument, key : Int32) -> Unit {
  for lane in self.lanes {
    if lane.held && lane.key == key {
      lane.synth.note_off(key)
      lane.held = false
    }
  }
}

///|
pub fn Instrument::all_sound_off(self : Instrument) -> Unit {
  for lane in self.lanes {
    lane.synth.panic()
    lane.held = false
    lane.key = -1
  }
}

///|
/// Mix exactly n upstream stereo output frames, bounded by MoonSynth's own
/// 4096-frame scratch capacity. No synthetic substitute signal is generated.
pub fn Instrument::render(
  self : Instrument,
  n : Int32,
) -> (FixedArray[Double], FixedArray[Double]) raise AdapterError {
  guard n >= 0 && n <= 4096 else {
    raise BadInstrument("upstream block must have 0..4096 frames")
  }
  let left = FixedArray::make(n, 0.0)
  let right = FixedArray::make(n, 0.0)
  let gain = 1.0 / self.lanes.length().to_double()
  for lane in self.lanes {
    if lane.key < 0 {
      continue
    }
    let (l, r) = lane.synth.render(n)
    for i = 0; i < n; i = i + 1 {
      left[i] += l[i] * gain
      right[i] += r[i] * gain
    }
  }
  (left, right)
}
