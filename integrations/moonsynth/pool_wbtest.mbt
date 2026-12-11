///|
test "silent and Nyquist keys, atomic validation and held-note policies" {
  let t : Array[Double?] = Array::make(128, Some(440.0))
  let a = instrument(t, 12000, 2)
  assert_true(a.note_on(60, 90))
  assert_eq(a.held_keys(), [60])
  t[60] = None
  a.retune(t, NextNote)
  assert_eq(a.held_keys(), [60])
  a.retune(t, HeldNow)
  assert_eq(a.held_keys(), [])
  assert_false(a.note_on(60, 90))
  t[63] = Some(6000.0)
  a.retune(t, HeldNow)
  assert_false(a.note_on(63, 90))
  assert_true(a.note_on(62, 70))
  try {
    a.retune([], HeldNow)
    fail("bad table")
  } catch {
    BadInstrument(_) => ()
    e => raise e
  }
  assert_eq(a.held_keys(), [62])
  a.all_sound_off()
  assert_eq(a.held_keys(), [])
}

///|
test "sustained voices keep independent slots and accept a typed patch" {
  let a = instrument(Array::make(128, Some(333.0)), 24000, 2)
  a.set_patch({
    wave_a: Tri,
    wave_b: Sin,
    osc_mix: 0.0,
    attack: 0.01,
    decay: 0.03,
    sustain: 0.9,
    release: 0.04,
    cutoff_hz: 8000.0,
    resonance_q: 0.71,
    level: 0.7,
  })
  assert_true(a.note_on(61, 100))
  assert_true(a.note_on(62, 100))
  let (l, _) = a.render(1024)
  assert_true(l[70] != 0.0)
  a.note_off(61)
  assert_true(a.note_on(63, 100))
  assert_eq(a.stolen(), 1)
  assert_eq(a.held_keys(), [62, 63])
}
