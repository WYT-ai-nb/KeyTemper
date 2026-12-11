///|
fn mini_score(events : Array[@smf.Event]) -> @smf.Song {
  { format: 0, ppqn: 96, tracks: [events], }
}

///|
fn whole() -> Excerpt {
  {
    from_seconds: 0.0,
    until_seconds: 1.0,
    channel: None,
    semitones: 0,
    drums: Omit,
    simplify: false,
  }
}

///|
test "reset controller restores expression but leaves pan and volume unchanged" {
  let score = mini_score([
    { tick: 0, message: Channel(0xb0, 10, 0), },
    { tick: 0, message: Channel(0xb0, 7, 63), },
    { tick: 0, message: Channel(0xb0, 11, 0), },
    { tick: 0, message: Channel(0xb0, 121, 0), },
    { tick: 0, message: Channel(0x90, 60, 127), },
    { tick: 96, message: Channel(0x80, 60, 0), },
    { tick: 96, message: Meta(0x2f, b""), },
  ])
  let t = @smf.equal_tempered_hz()
  let p = excerpt(score, t, whole())
  assert_eq(p.notes[0].pan, -1.0)
  assert_eq(p.notes[0].velocity, 63)
  let original = @smf.automation(score).at(0, 0)
  let result = @smf.parse(@smf.encode(retune(score, t).song))
  let actual = @smf.automation(result).at(0, 0)
  assert_eq(actual.pan, original.pan)
  assert_eq(actual.volume, original.volume)
  assert_eq(actual.expression, 127)
}

///|
test "reset during sounding note rejects only an effective expression change" {
  let input = mini_score([
    { tick: 0, message: Channel(0xb0, 11, 127), },
    { tick: 0, message: Channel(0x90, 60, 110), },
    { tick: 48, message: Channel(0xb0, 121, 0), },
    { tick: 96, message: Channel(0x90, 60, 0), },
    { tick: 96, message: Meta(0x2f, b""), },
  ])
  let t = @smf.equal_tempered_hz()
  assert_eq(retune(input, t).summary.removed_messages, 0)
  input.tracks[0][0] = { tick: 0, message: Channel(0xb0, 11, 90), }
  assert_true(
    try {
      ignore(retune(input, t))
      false
    } catch {
      _ => true
    },
  )
  let a = retune(input, t, options={ ..defaults(), simplify: true, })
  assert_eq(a.summary.removed_messages, 1)
}

///|
test "preview filters unrelated channel expression without moving note indexes" {
  let input = mini_score([
    { tick: 0, message: Channel(0xe1, 0, 0), },
    { tick: 0, message: Channel(0x91, 61, 110), },
    { tick: 0, message: Channel(0xb0, 10, 127), },
    { tick: 0, message: Channel(0x90, 60, 110), },
    { tick: 96, message: Channel(0x91, 61, 0), },
    { tick: 96, message: Channel(0x90, 60, 0), },
    { tick: 96, message: Meta(0x2f, b""), },
  ])
  let t = @smf.equal_tempered_hz()
  let solo = { ..whole(), channel: Some(0), }
  let p = excerpt(input, t, solo)
  assert_eq(p.notes.length(), 1)
  assert_eq(p.notes[0].key, 60)
  assert_eq(p.notes[0].pan, 1.0)
  assert_eq(p.simplified_messages, 0)
  assert_true(
    try {
      ignore(excerpt(input, t, whole()))
      false
    } catch {
      _ => true
    },
  )
  input.tracks[0][0] = { tick: 0, message: SysEx(0xf0, b"\x7d\xf7"), }
  assert_true(
    try {
      ignore(excerpt(input, t, solo))
      false
    } catch {
      _ => true
    },
  )
}

///|
test "an invalid tuning must not pass as a mapped note in previews" {
  let t = @smf.equal_tempered_hz()
  t[69] = Some(-10.0)
  assert_true(
    try {
      ignore(excerpt(piece(), t, whole()))
      false
    } catch {
      _ => true
    },
  )
  t[69] = None
  assert_eq(excerpt(piece(), t, whole()).silent, 1)
}

///|
test "preview ignores later automation at the exact stop time across a tempo change" {
  let score = mini_score([
    { tick: 0, message: Channel(0x90, 60, 127), },
    { tick: 96, message: Meta(0x51, b"\x0f\x42\x40"), },
    { tick: 144, message: Channel(0xe0, 0, 20), },
    { tick: 192, message: Channel(0x80, 60, 0), },
    { tick: 192, message: Meta(0x2f, b""), },
  ])
  let t = @smf.equal_tempered_hz()
  let first = excerpt(score, t, whole())
  assert_eq(first.notes[0].end_seconds, 1.0)
  assert_eq(first.clipped_after, 1)
  assert_eq(first.simplified_messages, 0)
  let longer = { ..whole(), until_seconds: 1.0005, }
  assert_true(
    try {
      ignore(excerpt(score, t, longer))
      false
    } catch {
      _ => true
    },
  )
  let after = { ..longer, from_seconds: 1.01, until_seconds: 1.3, }
  assert_true(
    try {
      ignore(excerpt(score, t, after))
      false
    } catch {
      _ => true
    },
  )
  assert_eq(
    excerpt(score, t, { ..after, simplify: true, }).simplified_messages,
    1,
  )
}

///|
test "all score entry points reject a corrupt map even outside the played range" {
  let t = @smf.equal_tempered_hz()
  t[0] = Some(0.0)
  assert_true(
    try {
      ignore(excerpt(piece(), t, whole()))
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      ignore(profile(piece(), t))
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      ignore(retune(piece(), t))
      false
    } catch {
      _ => true
    },
  )
  t[0] = None
  assert_eq(profile(piece(), t).keys.length(), 1)
  assert_eq(excerpt(piece(), t, whole()).notes.length(), 1)
  assert_eq(retune(piece(), t).summary.sent_notes, 1)
}

///|
test "the actual end of playback bounds previews even for an oversized window" {
  let song = mini_score([
    { tick: 0, message: Channel(0x90, 60, 127), },
    { tick: 96, message: Channel(0x80, 60, 0), },
    { tick: 96, message: Channel(0xe0, 0, 33), },
    { tick: 96, message: Meta(0x2f, b""), },
  ])
  let t = @smf.equal_tempered_hz()
  assert_eq(excerpt(song, t, whole()).duration, 0.5)
  assert_eq(excerpt(song, t, { ..whole(), until_seconds: 0.5, }).duration, 0.5)
  // Whole-file rewriting remains strict about the final controller state.
  assert_true(
    try {
      ignore(retune(song, t))
      false
    } catch {
      _ => true
    },
  )
}
