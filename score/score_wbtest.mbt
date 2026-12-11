///|
fn piece() -> @smf.Song {
  {
    format: 0,
    ppqn: 100,
    tracks: [
      [
        { tick: 0, message: Channel(0x90, 69, 100), },
        { tick: 10, message: Channel(0xb0, 64, 127), },
        { tick: 20, message: Channel(0x80, 69, 1), },
        { tick: 40, message: Channel(0xb0, 64, 0), },
        { tick: 100, message: Meta(0x2f, b""), },
      ],
    ],
  }
}

///|
test "crop a held pedal note that was already released" {
  let table = Array::make(128, Some(440.0))
  let result = excerpt(piece(), table, {
    from_seconds: 0.12,
    until_seconds: 0.18,
    channel: None,
    semitones: 0,
    drums: Omit,
    simplify: false,
  })
  assert_eq(result.clipped_before, 1)
  assert_eq(result.clipped_after, 1)
  assert_eq(result.notes[0].start_seconds, 0.0)
  assert_true((result.notes[0].end_seconds - 0.06).abs() < 1.0e-14)
}

///|
test "retuned file note durations retain baked hold" {
  let table = Array::make(128, Some(444.0))
  let a = retune(piece(), table)
  let p = @smf.performance(@smf.parse(@smf.encode(a.song)))
  assert_eq(p.notes[0].end_tick, 40)
  assert_eq(a.summary.sent_notes, 1)
  assert_true(a.summary.cents_error < 0.013)
}

///|
test "existing explicit bend fails unless projection is requested" {
  let p = piece()
  p.tracks[0][1] = { tick: 10, message: Channel(0xe0, 77, 100), }
  let t = Array::make(128, Some(440.0))
  assert_true(
    try {
      let _ = retune(p, t)
      false
    } catch {
      _ => true
    },
  )
  assert_eq(
    retune(p, t, options={ ..defaults(), simplify: true, }).summary.removed_messages,
    1,
  )
}
