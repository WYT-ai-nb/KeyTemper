///|
pub(all) struct Note {
  key : Int32
  velocity : Int32
  start_seconds : Double
  end_seconds : Double
  pan : Double
}

///|
pub(all) enum Wave {
  Sine
  Triangle
  Saw
  Square
}

///|
pub(all) struct Envelope {
  attack : Double
  decay : Double
  sustain : Double
  release : Double
}

///|
pub(all) struct Config {
  sample_rate : Int32
  channels : Int32
  wave : Wave
  envelope : Envelope
  gain : Double
  polyphony : Int32
}

///|
pub(all) struct Stats {
  total_notes : Int32
  sounding_notes : Int32
  contributing_notes : Int32
  nonzero_samples : Int32
  unmapped_notes : Int32
  out_of_band_notes : Int32
  zero_length_notes : Int32
  muted_notes : Int32
  stolen_voices : Int32
  peak_voices : Int32
  clipped_samples : Int32
  peak : Double
  frames : Int32
}

///|
pub(all) suberror RenderError {
  BadRender(String)
}

///|
pub fn defaults() -> Config {
  {
    sample_rate: 48000,
    channels: 2,
    wave: Sine,
    envelope: { attack: 0.008, decay: 0.055, sustain: 0.8, release: 0.09, },
    gain: 0.22,
    polyphony: 32,
  }
}

///|
fn finite(x : Double) -> Bool {
  !x.is_nan() && !x.is_inf()
}

///|
fn in_range(x : Double, lo : Double, hi : Double) -> Bool {
  finite(x) && x >= lo && x <= hi
}

///|
fn check_config(c : Config) -> Unit raise RenderError {
  guard c.sample_rate >= 8000 && c.sample_rate <= 192000 else {
    raise BadRender("sample_rate must be 8000..192000 Hz")
  }
  guard c.channels == 1 || c.channels == 2 else {
    raise BadRender("PCM channel count must be 1 or 2")
  }
  guard c.polyphony >= 1 && c.polyphony <= 128 else {
    raise BadRender("polyphony must be 1..128")
  }
  guard in_range(c.gain, 0.0, 1.0) else {
    raise BadRender("gain must be in 0..1")
  }
  let e = c.envelope
  guard in_range(e.attack, 0.0, 10.0) &&
    in_range(e.decay, 0.0, 10.0) &&
    in_range(e.release, 0.0, 10.0) else {
    raise BadRender("envelope time must be in 0..10 seconds")
  }
  guard in_range(e.sustain, 0.0, 1.0) else {
    raise BadRender("sustain must be in 0..1")
  }
}

///|
fn check_note(n : Note) -> Unit raise RenderError {
  guard n.key >= 0 && n.key < 128 && n.velocity >= 0 && n.velocity <= 127 else {
    raise BadRender("note key and velocity must be MIDI 0..127")
  }
  guard in_range(n.pan, -1.0, 1.0) else {
    raise BadRender("pan must be in -1..1")
  }
  guard in_range(n.start_seconds, 0.0, 1800.0) &&
    in_range(n.end_seconds, n.start_seconds, 1800.0) else {
    raise BadRender("note times must satisfy 0 <= start <= end <= 1800s")
  }
}

///|
fn frame_index(t : Double, sr : Int32) -> Int32 {
  @math.floor(t * sr.to_double() + 0.5).to_int()
}
