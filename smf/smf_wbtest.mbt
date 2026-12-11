///|
fn seq0(events : Array[Event]) -> Song {
  { format: 0, ppqn: 120, tracks: [events], }
}

///|
fn chan(t : Int32, s : Int32, a : Int32, b : Int32) -> Event {
  { tick: t, message: Channel(s, a, b), }
}

///|
fn eot(t : Int32) -> Event {
  { tick: t, message: Meta(0x2f, b""), }
}

///|
fn bad_parse(input : Bytes) -> Bool {
  try {
    ignore(parse(input))
    false
  } catch {
    InvalidMidi(at, _) => at >= 0
  }
}

///|
test "running status is cancelable and canonical" {
  let song = seq0([
    chan(0, 0x91, 60, 127),
    chan(127, 0x91, 61, 100),
    chan(255, 0x91, 60, 0),
    eot(300),
  ])
  let plain = encode(song, running_status=false)
  let small = encode(song)
  assert_eq(plain.length() - small.length(), 2)
  let again = parse(small)
  assert_eq(encode(again), small)
  assert_eq(encode(parse(plain)), small)
  for size in 0..<small.length() {
    assert_true(bad_parse(small[0:size].to_owned()))
  }
}

///|
test "decoder rejects invalid status, lengths, variable-length times and excess bytes" {
  let head = b"MThd\x00\x00\x00\x06\x00\x00\x00\x01\x00\x60MTrk"
  let tails : Array[Bytes] = [
    b"\x00\x00\x00\x03\x00\x40\x40", b"\x00\x00\x00\x05\x81\x80\x80\x80\x00", b"\x00\x00\x00\x05\x00\xff\x2f\x00\x00",
    b"\x00\x00\x00\x04\x00\x90\x40\xf1", b"\x00\x00\x00\x03\x00\xff\x80", b"\x00\x00\x00\x07\x00\xff\x51\x03\x00\x00\x00",
    b"\x00\x00\x00\x04\x00\xf0\x02\x7f", b"\x00\x00\x00\x02\x00\xfd", b"\x00\x00\x00\x0b\x00\x90\x3c\x40\x00\xff\x01\x00\x00\x3c\x00",
    b"\xff\xff\xff\xff",
  ]
  for b in tails {
    assert_true(bad_parse(head + b))
  }
  assert_true(bad_parse(b"MThd\x00\x00\x00\x06\x00\x02\x00\x01\x00\x60"))
  assert_true(bad_parse(b"MThd\x00\x00\x00\x06\x00\x00\x00\x01\xe7\x28"))
  assert_true(bad_parse(encode(seq0([eot(0)])) + b"!"))
}

///|
test "four-byte deltas and unknown meta events are preserved" {
  let s = seq0([
    { tick: 128, message: Meta(0x77, b"\xff\x00"), },
    { tick: 16512, message: SysEx(0xf0, b"\x7d\xf7"), },
    { tick: 2113664, message: SysEx(0xf7, b"\xf8"), },
    chan(270549119, 0xc3, 7, 0),
    eot(270549119),
  ])
  let p = parse(encode(s))
  assert_eq(p.tracks[0][3].tick, 270549119)
  assert_true(p.tracks[0][0].message is Meta(0x77, b) && b == b"\xff\x00")
  assert_eq(encode(p), encode(s))
}

///|
test "writer refuses malformed caller data incl unclosed tracks" {
  for
    s in [
      seq0([]),
      seq0([chan(0, 0xff, 0, 0), eot(1)]),
      seq0([eot(0), eot(1)]),
      seq0([chan(0, 0xc0, 10, 3), eot(0)]),
      seq0([chan(10, 0x90, 3, 4), eot(5)]),
      seq0([{ tick: 0, message: Meta(0x2f, b"1"), }]),
      seq0([{ tick: 0, message: Meta(0x20, b"\x10"), }, eot(0)]),
      seq0([chan(268435456, 0xe0, 0, 0), eot(268435456)]),
    ] {
    assert_true(
      try {
        ignore(encode(s))
        false
      } catch {
        InvalidMidi(_, _) => true
      },
    )
  }
}

///|
test "tempo integration and inverse seek with two simultaneous tempo updates" {
  let s : Song = {
    format: 1,
    ppqn: 120,
    tracks: [
      [{ tick: 120, message: Meta(0x51, b"\x07\xa1\x20"), }, eot(240)],
      [{ tick: 120, message: Meta(0x51, b"\x0f\x42\x40"), }, eot(240)],
    ],
  }
  let map = tempo_map(s)
  assert_eq(map.tempo_at_tick(119), 500000)
  assert_eq(map.tempo_at_tick(120), 1000000)
  assert_eq(map.seconds_at_tick(120), 0.5)
  assert_eq(map.seconds_at_tick(240), 1.5)
  assert_eq(map.tick_at_seconds(0.5), 120)
  assert_eq(map.tick_at_seconds(1.5), 240)
  for t in 0..<600 {
    assert_eq(map.tick_at_seconds(map.seconds_at_tick(t)), t)
  }
  assert_true(
    try {
      ignore(map.tick_at_seconds(-1.0))
      false
    } catch {
      _ => true
    },
  )
}

///|
test "FIFO note offences across pedal and same-key overlap" {
  let s = seq0([
    chan(0, 0xb1, 0, 3),
    chan(0, 0xb1, 32, 4),
    chan(0, 0xc1, 2, 0),
    chan(0, 0x91, 60, 120),
    chan(1, 0x91, 60, 10),
    chan(2, 0xb1, 64, 127),
    chan(3, 0x81, 60, 0),
    chan(5, 0x91, 60, 0),
    chan(6, 0x81, 60, 0),
    chan(8, 0xb1, 64, 0),
    chan(9, 0x91, 62, 90),
    eot(20),
  ])
  let p = performance(s)
  assert_eq(p.notes.length(), 3)
  assert_eq(p.unmatched_offs, 1)
  assert_eq(p.closed_at_end, 1)
  assert_eq(p.notes[0].release_tick, 3)
  assert_eq(p.notes[1].release_tick, 5)
  assert_eq(p.notes[0].end_tick, 8)
  assert_eq(p.notes[1].end_tick, 8)
  assert_eq(p.notes[0].velocity, 120)
  assert_eq(p.notes[1].program, 2)
  assert_eq(p.notes[1].bank_msb, 3)
  assert_eq(p.notes[1].bank_lsb, 4)
  assert_eq(p.notes[2].end_tick, 20)
}

///|
test "all sound off, reset and channel modes release correctly under pedal" {
  let s = seq0([
    chan(0, 0xb0, 64, 127),
    chan(0, 0x90, 61, 64),
    chan(1, 0xb0, 123, 0),
    chan(2, 0xb0, 121, 0),
    chan(3, 0x90, 62, 4),
    chan(4, 0xb0, 64, 127),
    chan(5, 0xb0, 120, 0),
    eot(8),
  ])
  let p = performance(s)
  assert_eq(p.notes[0].end_tick, 2)
  assert_eq(p.notes[1].end_tick, 5)
  assert_eq(p.closed_at_end, 0)
}

///|
test "RPN pitch range and NRPN isolation, expression spans are half-open" {
  let s = seq0([
    chan(0, 0xb0, 101, 0),
    chan(0, 0xb0, 100, 0),
    chan(0, 0xb0, 6, 12),
    chan(0, 0xb0, 38, 50),
    chan(7, 0xe0, 0, 0),
    chan(8, 0xb0, 99, 1),
    chan(8, 0xb0, 6, 123),
    chan(10, 0xb0, 11, 42),
    chan(11, 0xb0, 121, 0),
    eot(20),
  ])
  let a = automation(s)
  assert_eq(a.at(0, 6).offset_semitones(), 0.0)
  assert_eq(a.at(0, 7).offset_semitones(), -12.5)
  assert_eq(a.at(0, 8).offset_semitones(), -12.5)
  assert_eq(a.at(0, 10).expression, 42)
  assert_eq(a.at(0, 11).expression, 127)
  assert_eq(a.at(1, 7).offset_semitones(), 0.0)
  let spans = a.spans(0, 6, 11)
  assert_eq(spans.length(), 3)
  assert_eq(spans[0].stop_tick, 7)
  assert_eq(spans[2].stop_tick, 11)
  assert_eq(a.unhandled_data_changes, 1)
}

///|
test "notation handles midbar signature changes and fractional grid" {
  let s = seq0([
    { tick: 240, message: Meta(0x58, b"\x03\x03\x0c\x08"), },
    eot(720),
  ])
  let bars = bar_map(s)
  assert_eq(bars.position(239).bar, 1L)
  assert_eq(bars.position(240).bar, 2L)
  assert_eq(bars.position(300).beat, 2)
  assert_eq(bars.position(420).bar, 3L)
  assert_eq(bars.first_tick(1L, 3), None)
  assert_eq(bars.first_tick(3L, 1), Some(420))
  assert_eq(bars.first_tick(3L, 4), None)
}

///|
test "multiple MIDI ports retain raw flags but fail single port projections" {
  let s = seq0([{ tick: 0, message: Meta(0x21, b"\x02"), }, eot(10)])
  ignore(parse(encode(s)))
  assert_true(
    try {
      ignore(performance(s))
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      ignore(automation(s))
      false
    } catch {
      _ => true
    },
  )
}
