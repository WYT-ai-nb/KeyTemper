///|
test "bend segmentation uses exact control interval boundaries and original base" {
  let s = seq0([
    chan(0, 0x90, 69, 90),
    chan(1, 0xb0, 7, 90),
    chan(5, 0xe0, 0, 96),
    chan(7, 0xb0, 101, 0),
    chan(7, 0xb0, 100, 0),
    chan(7, 0xb0, 6, 24),
    chan(9, 0xb0, 64, 127),
    chan(10, 0x80, 69, 0),
    chan(12, 0xe0, 0, 64),
    chan(13, 0xb0, 64, 0),
    eot(15),
  ])
  let table = equal_tempered_hz()
  table[69] = Some(500.0)
  let p = pitch_track(s, table)
  assert_eq(p.segments.length(), 4)
  assert_eq(p.segments[0].start_tick, 0)
  assert_eq(p.segments[0].stop_tick, 5)
  assert_eq(p.segments[1].offset_semitones, 1.0)
  assert_eq(p.segments[2].hz, 1000.0)
  assert_eq(p.segments[2].stop_tick, 12)
  assert_eq(p.segments[3].hz, 500.0)
  assert_eq(p.segments[3].stop_tick, 13)
  assert_true(
    try {
      ignore(pitch_track(s, table, max_segments=3))
      false
    } catch {
      _ => true
    },
  )
}

///|
test "pitch projection reports silent, drum and zero-duration notes separately" {
  let s = seq0([
    chan(0, 0x99, 36, 80),
    chan(0, 0x90, 65, 70),
    chan(0, 0x91, 60, 80),
    chan(0, 0x81, 60, 0),
    eot(5),
  ])
  let table = equal_tempered_hz()
  table[65] = None
  let p = pitch_track(s, table)
  assert_eq(p.skipped_percussion, 1)
  assert_eq(p.skipped_unmapped, 1)
  assert_eq(p.zero_duration_notes, 1)
  assert_eq(p.segments.length(), 0)
  assert_eq(pitch_track(s, table, include_drums=true).segments[0].key, 36)
  assert_true(
    try {
      ignore(pitch_track(s, []))
      false
    } catch {
      _ => true
    },
  )
}
