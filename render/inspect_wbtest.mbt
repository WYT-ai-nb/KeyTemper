///|
fn mono_file(samples : Array[Int32], rate : Int32) -> Bytes raise RenderError {
  let b = Buffer()
  b.write_bytesview(pcm_header(samples.length(), 1, rate))
  for x in samples {
    b.write_uint16_le(x.to_uint16())
  }
  b.to_bytes()
}

///|
test "fixed RIFF words, asymmetric full scale, true peak location and RMS" {
  let w = open_pcm(mono_file([-32768, 32767, 0, 0, 0], 8000))
  assert_eq(w.frames, 5)
  assert_eq(w.sample(1, 0), 32767)
  let m = w.levels(0, -1, 0)
  assert_eq(m.peak_frame, Some(0))
  assert_eq(m.minimum, Some(-32768))
  assert_eq(m.maximum, Some(32767))
  assert_eq(m.rail_hits, 2)
  assert_eq(m.peak, 1.0)
  assert_eq(m.mean, -1.0 / 163840.0)
  assert_true((m.rms - 0.63244588).abs() < 0.000002)
  let end = w.levels(5, 0, 0)
  assert_eq(end.maximum, None)
  try {
    ignore(w.levels(4, 2, 0))
    fail("overread")
  } catch {
    BadRender(_) => ()
    e => raise e
  }
}

///|
test "odd auxiliary chunks and malformed boundary handling" {
  let h = pcm_header(1, 1, 8000)
  let raw = b"RIFF\x30\x00\x00\x00WAVEJUNK\x01\x00\x00\x00A\x00" +
    h[12:].to_owned() +
    b"\x01\x00"
  let w = open_pcm(raw)
  assert_eq(w.ancillary_chunks, 1)
  assert_eq(w.sample(0, 0), 1)
  for
    bad in [
      b"RF64",
      b"RIFF\xff\xff\xff\xffWAVE",
      raw[:raw.length() - 1].to_owned(),
      raw + b"\x01",
    ] {
    try {
      ignore(open_pcm(bad))
      fail("corruption accepted")
    } catch {
      BadRender(_) => ()
      e => raise e
    }
  }
}

///|
test "tone confidence, DC-only and insufficient context" {
  let sr = 16000
  let signal = Array::makei(16000, i => {
    let t = i.to_double() / 16000.0
    (10000.0 * @math.sin(6.283185307179586 * 230.3 * t) +
    6000.0 * @math.sin(6.283185307179586 * 460.6 * t) +
    1700.0).to_int()
  })
  let w = open_pcm(mono_file(signal, sr))
  let r = w.tone(0, -1, 0, 90.0, 1000.0)
  assert_eq(r.status, "pitched")
  guard r.hz is Some(hz) else { fail("missing pitch") }
  assert_true((hz - 230.3).abs() < 0.2)
  assert_true(r.periodicity > 0.99)
  assert_eq(w.tone(0, -1, 0, 40.0, 150.0).status, "unpitched")
  assert_eq(w.tone(8, 100, 0, 90.0, 1000.0).status, "insufficient-context")
  let dc = open_pcm(mono_file(Array::make(2048, 9000), sr))
  assert_eq(dc.tone(0, -1, 0, 90.0, 1000.0).status, "silence")
}

///|
test "unvoiced noise is not promoted to an arbitrary pitch" {
  let mut state = 1729U
  let noise : Array[Int32] = []
  for _ in 0..<4096 {
    state = 1664525U * state + 1013904223U
    noise.push((state >> 20).reinterpret_as_int() - 2048)
  }
  let r = open_pcm(mono_file(noise, 16000)).tone(0, -1, 0, 65.0, 1200.0)
  assert_eq(r.status, "unpitched")
  assert_eq(r.hz, None)
}
