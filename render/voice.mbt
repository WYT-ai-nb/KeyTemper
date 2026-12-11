///|
fn step_residual(phase : Double, dt : Double) -> Double {
  if phase < dt {
    let x = phase / dt
    x + x - x * x - 1.0
  } else if phase > 1.0 - dt {
    let x = (phase - 1.0) / dt
    x * x + x + x + 1.0
  } else {
    0.0
  }
}

///|
fn oscillator(shape : Wave, phase : Double, dt : Double) -> Double {
  match shape {
    Sine => @math.sin(phase * 6.283185307179586)
    Triangle =>
      if phase < 0.25 {
        phase * 4.0
      } else if phase < 0.75 {
        2.0 - phase * 4.0
      } else {
        phase * 4.0 - 4.0
      }
    Saw => 2.0 * phase - 1.0 - step_residual(phase, dt)
    Square => {
      let shift = if phase < 0.5 { phase + 0.5 } else { phase - 0.5 }
      let base = if phase < 0.5 { 1.0 } else { -1.0 }
      base + step_residual(phase, dt) - step_residual(shift, dt)
    }
  }
}

///|
priv struct Shape {
  attack : Int32
  decay : Int32
  sustain : Double
  release : Int32
}

///|
fn envelope_shape(e : Envelope, sr : Int32) -> Shape {
  {
    attack: frame_index(e.attack, sr),
    decay: frame_index(e.decay, sr),
    sustain: e.sustain,
    release: frame_index(e.release, sr),
  }
}

///|
fn gate_gain(s : Shape, age : Int32) -> Double {
  if age < s.attack {
    age.to_double() / s.attack.to_double()
  } else {
    let d = age - s.attack
    if d < s.decay {
      1.0 - (1.0 - s.sustain) * d.to_double() / s.decay.to_double()
    } else {
      s.sustain
    }
  }
}

///|
priv struct Trigger {
  on : Int32
  off : Int32
  end : Int32
  increment : Double
  left : Double
  right : Double
  velocity : Double
  order : Int32
}

///|
priv struct Voice {
  target : Trigger
  release_level : Double
  mut emitted : Bool
  mut phase : Double
}

///|
fn voice_level(v : Voice, s : Shape, i : Int32) -> Double {
  let t = v.target
  if i < t.off {
    gate_gain(s, i - t.on)
  } else if i < t.end && s.release > 0 {
    v.release_level * (t.end - i).to_double() / s.release.to_double()
  } else {
    0.0
  }
}

///|
fn voice_sample(v : Voice, shape : Wave, env : Shape, frame : Int32) -> Double {
  let t = v.target
  let x = oscillator(shape, v.phase, t.increment) *
    voice_level(v, env, frame) *
    t.velocity
  let next = v.phase + t.increment
  v.phase = if next >= 1.0 { next - 1.0 } else { next }
  x
}

///|
/// Prefer releasing voices; within a group choose softest then oldest.
fn should_steal(a : Voice, b : Voice, s : Shape, frame : Int32) -> Bool {
  let ar = frame >= a.target.off
  let br = frame >= b.target.off
  if ar != br {
    return ar
  }
  let av = voice_level(a, s, frame) * a.target.velocity
  let bv = voice_level(b, s, frame) * b.target.velocity
  if av != bv {
    return av < bv
  }
  if a.target.on != b.target.on {
    return a.target.on < b.target.on
  }
  a.target.order < b.target.order
}
