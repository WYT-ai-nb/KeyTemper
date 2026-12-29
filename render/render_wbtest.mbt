///|
fn tune() -> Array[Double?] {
  Array::makei(128, i => {
    if i == 0 {
      None
    } else if i == 1 {
      Some(48000.0)
    } else {
      Some(440.0)
    }
  })
}

///|
fn event(
  key : Int32,
  from : Double,
  to : Double,
  pan~ : Double = 0.0,
  velocity~ : Int32 = 100,
) -> Note {
  { key, velocity, start_seconds: from, end_seconds: to, pan, }
}

///|
test "stream partitions are byte-identical and repeated EOF is stable" {
  let c = defaults()
  let notes = [
    event(69, 0.1, 0.17),
    event(68, 0.04, 0.13),
    event(70, 0.04, 0.11),
  ]
  let expected = wav(tune(), notes, c)
  let a = prepare(tune(), notes, c)
  let b = Buffer()
  b.write_bytesview(a.header())
  let chunks = [1, 59, 511, 7, 2051]
  let mut i = 0
  while a.remaining() > 0 {
    b.write_bytesview(a.read_pcm(chunks[i % 5]))
    i += 1
  }
  assert_true(b.to_bytes() == expected)
  assert_eq(a.read_pcm(1).length(), 0)
  assert_eq(a.read_pcm(1).length(), 0)
  assert_eq(a.statistics().peak_voices, 3)
}

///|
test "rests and unrepresentable pitches do not spawn voices" {
  let notes = [
    event(0, 0.0, 0.05),
    event(1, 0.0, 0.05),
    event(69, 0.1, 0.1),
    event(69, 0.0, 0.05, velocity=0),
  ]
  let a = prepare(tune(), notes, defaults(), duration_seconds=0.2)
  let b = a.read_pcm(20000)
  for x in b {
    assert_eq(x, 0)
  }
  let s = a.statistics()
  assert_eq(s.unmapped_notes, 1)
  assert_eq(s.out_of_band_notes, 1)
  assert_eq(s.zero_length_notes, 1)
  assert_eq(s.muted_notes, 1)
  assert_eq(s.frames, 9600)
}

///|
test "stereo extremes, clipping accounting, mono ignores pan" {
  let d = defaults()
  let cfg = {
    ..d,
    gain: 1.0,
    envelope: { attack: 0.0, decay: 0.0, sustain: 1.0, release: 0.0, },
  }
  let left = event(69, 0.0, 0.012, pan=-1.0, velocity=127)
  let render = prepare(tune(), [left, left, left], cfg)
  let b = render.read_pcm(1000)
  let s = render.statistics()
  assert_true(s.clipped_samples > 0)
  assert_true(s.peak > 2.9)
  for i in 0..<s.frames {
    assert_eq(b[i * 4 + 2], 0)
    assert_eq(b[i * 4 + 3], 0)
  }
  let mono = { ..cfg, channels: 1, }
  assert_true(
    wav(tune(), [left], mono) == wav(tune(), [{ ..left, pan: 1.0, }], mono),
  )
}

///|
test "release while attacking starts at actual gate level" {
  let a : Shape = { attack: 20, decay: 5, sustain: 0.5, release: 8, }
  let t : Trigger = {
    on: 10,
    off: 15,
    end: 23,
    increment: 0.1,
    left: 1.0,
    right: 1.0,
    velocity: 1.0,
    order: 0,
  }
  let v : Voice = {
    target: t,
    release_level: gate_gain(a, 5),
    emitted: false,
    phase: 0.0,
  }
  assert_eq(voice_level(v, a, 10), 0.0)
  assert_eq(voice_level(v, a, 14), 0.2)
  assert_eq(voice_level(v, a, 15), 0.25)
  assert_eq(voice_level(v, a, 19), 0.125)
  assert_eq(voice_level(v, a, 23), 0.0)
}

///|
test "capacity and exact event-order accounting" {
  let config = { ..defaults(), polyphony: 1, }
  let a = prepare(
    tune(),
    [event(61, 0.0, 0.05), event(62, 0.01, 0.04), event(63, 0.0, 0.05)],
    config,
  )
  ignore(a.read_pcm(65000))
  assert_eq(a.statistics().peak_voices, 1)
  assert_eq(a.statistics().stolen_voices, 2)
}

///|
test "wave shape and oscillator phase" {
  assert_eq(oscillator(Sine, 0.0, 0.05), 0.0)
  assert_eq(oscillator(Triangle, 0.25, 0.05), 1.0)
  assert_eq(oscillator(Saw, 0.0, 0.05), 0.0)
  assert_eq(oscillator(Square, 0.5, 0.05), 0.0)
  for shape in [Sine, Triangle, Saw, Square] {
    for n in 0..<100 {
      let f = oscillator(shape, n.to_double() / 100.0, 0.1)
      assert_true(f >= -1.0000001 && f <= 1.0000001)
    }
  }
}

///|
test "empty WAV, RIFF fields and resource limits" {
  let h = pcm_header(0, 2, 48000)
  assert_eq(h.length(), 44)
  assert_true(h[:4].to_owned() == b"RIFF")
  assert_true(h[8:16].to_owned() == b"WAVEfmt ")
  assert_true(h[36:40].to_owned() == b"data")
  try {
    ignore(pcm_header(2147483647, 2, 48000))
    fail("overflow")
  } catch {
    BadRender(_) => ()
    e => raise e
  }
  try {
    ignore(prepare([], [], defaults()))
    fail("table")
  } catch {
    BadRender(_) => ()
    e => raise e
  }
  try {
    ignore(prepare(tune(), [event(128, 0.0, 0.1)], defaults()))
    fail("key")
  } catch {
    BadRender(_) => ()
    e => raise e
  }
  let r = prepare(tune(), [], defaults())
  try {
    ignore(r.read_pcm(0))
    fail("zero block")
  } catch {
    BadRender(_) => ()
    e => raise e
  }
}
