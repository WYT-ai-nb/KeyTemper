///|
fn map_test_regular() -> Scale {
  {
    description: "12 EDO",
    cents: [
      100.0, 200.0, 300.0, 400.0, 500.0, 600.0, 700.0, 800.0, 900.0, 1000.0, 1100.0,
      1200.0,
    ],
  }
}

///|
fn map_test_hz(t : Array[Double?], k : Int32) -> Double raise {
  guard t[k] is Some(hz) else {
    fail("expected a mapped frequency for key " + k.to_string())
  }
  hz
}

///|
fn map_test_near(t : Array[Double?], k : Int32, hz : Double) -> Unit raise {
  assert_true((map_test_hz(t, k) / hz - 1.0).abs() < 3.0e-13)
}

///|
test "default 12 EDO covers all 128 keys and preserves concert A exactly" {
  let t = tuning_table(map_test_regular(), default_mapping())
  assert_eq(t.length(), 128)
  assert_eq(t[69], Some(440.0))
  for
    (k, frequency) in [
      (0, 8.175798915643707),
      (21, 27.5),
      (57, 220.0),
      (60, 261.6255653005986),
      (81, 880.0),
      (127, 12543.853951415975),
    ] {
    map_test_near(t, k, frequency)
  }
  for k in 0..<116 {
    let lo = map_test_hz(t, k)
    let hi = map_test_hz(t, k + 12)
    assert_true((hi / lo - 2.0).abs() < 1.0e-13)
  }
}

///|
test "projected keyboard degrees reproduce Scala issue 68 table, not an octave per map" {
  // A posted Scala printout with M=4, formal=7 and S=12. Printed frequencies
  // are rounded, and the supplied 261.625565 Hz anchor is itself rounded.
  // https://github.com/surge-synthesizer/tuning-library/issues/68
  let map : KeyboardMap = {
    ..default_mapping(),
    size: 4,
    reference_midi: 60,
    reference_hz: 261.625565,
    formal_octave: 7,
    mapping: [Some(0), Some(2), Some(4), Some(5)],
  }
  let t = tuning_table(map_test_regular(), map)
  for
    (k, hz) in [
      (0, 0.607670),
      (52, 116.540940),
      (59, 233.081881),
      (60, 261.625565),
      (64, 391.995436),
      (65, 440.000000),
      (72, 880.000000),
      (127, 225280.000000),
    ] {
    assert_true((map_test_hz(t, k) - hz).abs() <= 7.0e-7 + 2.0e-9 * hz)
  }
}

///|
test "negative Euclidean positions, tritave and off-range reference with skipped slots" {
  let scale : Scale = {
    description: "just tritave",
    cents: [1200.0, 1200.0 * @math.log2(3.0)],
  }
  let map : KeyboardMap = {
    ..default_mapping(),
    first_midi: 54,
    last_midi: 66,
    size: 3,
    reference_midi: 69,
    reference_hz: 2700.0,
    formal_octave: 0,
    mapping: [Some(0), None, Some(1)],
  }
  let t = tuning_table(scale, map)
  for
    (k, hz) in [
      (54, 100.0 / 9.0),
      (56, 200.0 / 9.0),
      (57, 100.0 / 3.0),
      (59, 200.0 / 3.0),
      (60, 100.0),
      (62, 200.0),
      (63, 300.0),
      (65, 600.0),
      (66, 900.0),
    ] {
    map_test_near(t, k, hz)
  }
  for k in [0, 53, 55, 58, 61, 64, 67, 69, 127] {
    assert_eq(t[k], None)
  }
}

///|
test "negative explicit degree, negative formal octave, repeats and nonmonotonic positions" {
  let scale : Scale = { description: "crossed", cents: [900.0, 300.0, 1200.0], }
  let map : KeyboardMap = {
    ..default_mapping(),
    size: 3,
    reference_midi: 60,
    reference_hz: 100.0,
    formal_octave: -3,
    mapping: [Some(0), Some(-1), Some(-1)],
  }
  let t = tuning_table(scale, map)
  map_test_near(t, 57, 200.0)
  map_test_near(t, 63, 50.0)
  map_test_near(t, 61, 100.0 * @math.pow(2.0, -0.75))
  assert_eq(t[61], t[62])
}

///|
test "linear ignores formal octave; a zero cent period may legitimately repeat" {
  let scale : Scale = { description: "repeated", cents: [1200.0, 0.0], }
  let map : KeyboardMap = {
    ..default_mapping(),
    reference_midi: 60,
    reference_hz: 100.0,
    formal_octave: 77,
  }
  let t = tuning_table(scale, map)
  for k in 0..<128 {
    map_test_near(t, k, if k % 2 == 0 { 100.0 } else { 200.0 })
  }
}

///|
test "transpose can rescue an out-of-range ratio; failure for unrepresentable final Hz is atomic" {
  let scale : Scale = { description: "giant stride", cents: [1320000.0], }
  let map : KeyboardMap = {
    ..default_mapping(),
    first_midi: 60,
    last_midi: 61,
    reference_midi: 60,
    reference_hz: 0x1.0p-1000,
  }
  let t = tuning_table(scale, map)
  assert_eq(t[60], Some(0x1.0p-1000))
  assert_eq(t[61], Some(0x1.0p100))
  let map_down : KeyboardMap = {
    ..map,
    first_midi: 59,
    last_midi: 60,
    reference_hz: 0x1.0p1000,
  }
  let td = tuning_table(scale, map_down)
  assert_eq(td[59], Some(0x1.0p-100))
  let huge : KeyboardMap = { ..map, reference_hz: 1.0, }
  let tiny : KeyboardMap = { ..map_down, reference_hz: 1.0, }
  for invalid in [huge, tiny] {
    let msg = try {
      ignore(tuning_table(scale, invalid))
      ""
    } catch {
      e => e.describe()
    }
    assert_true(msg.contains("outside Double range at MIDI"))
  }
}

///|
test "cancelling very high scale offsets preserve a 100 cent interval" {
  let scale : Scale = { description: "wide", cents: [1.2e308, 100.0, 1.2e308], }
  let map : KeyboardMap = {
    ..default_mapping(),
    size: 5,
    first_midi: 61,
    last_midi: 62,
    reference_midi: 61,
    reference_hz: 220.0,
    mapping: [None, Some(1), Some(5), None, None],
  }
  let t = tuning_table(scale, map)
  assert_eq(t[61], Some(220.0))
  map_test_near(t, 62, 233.08188075904496)
}

///|
test "empty scale and unmapped reference explicitly fail, including off-range reference" {
  let map : KeyboardMap = {
    ..default_mapping(),
    size: 2,
    reference_midi: 69,
    first_midi: 50,
    last_midi: 60,
    mapping: [Some(0), None],
  }
  let msg = try {
    ignore(tuning_table(map_test_regular(), map))
    ""
  } catch {
    e => e.describe()
  }
  assert_true(msg.contains("unmapped slot"))
  let empty : Scale = { description: "empty", cents: [], }
  let no_scale = try {
    ignore(tuning_table(empty, default_mapping()))
    false
  } catch {
    _ => true
  }
  assert_true(no_scale)
}

///|
test "subtract mapped degrees in cents before conversion, including integer cycle products" {
  let layout = "2\n60\n61\n60\n60\n440\n3\n1\n"
  // The inputs are all exactly representable. Early conversion of the
  // positions to octaves once reduced this 100-cent step to 99.609375 cents.
  let a = parse_scl("wide\n3\n9007199254740992.0\n9007199254741092.0\n1200.0")
  let pairs = parse_kbm(layout + "2")
  map_test_near(tuning_table(a, pairs), 61, 466.1637615180899)
  // 3 * 9007199254740994 - 27021597764222880 = 102. The intermediate
  // product is not itself a representable Double.
  let b = parse_scl("wrapped\n2\n27021597764222880.0\n9007199254740994.0")
  let repeated = tuning_table(b, parse_kbm(layout + "6"))
  map_test_near(repeated, 61, 440.0 * @math.pow(2.0, 102.0 / 1200.0))
  // The cycle product overflows in cents, but the final difference is zero.
  let c = parse_scl("wrap\n3\n1.0e308\n-1.0e308\n1.0e308")
  assert_eq(tuning_table(c, parse_kbm(layout + "8"))[61], Some(440.0))
}
