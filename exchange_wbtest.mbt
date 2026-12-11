///|
test "arbitrary edited table roundtrips through both Scala documents" {
  let hz : Array[Double?] = Array::makei(128, k => {
    if k % 5 == 0 {
      None
    } else {
      Some(40.0 + (k * 91 % 103).to_double() * 3.0)
    }
  })
  let doc = table_to_scala(hz, "Irregular table")
  let back = tuning_table(parse_scl(doc.scl), parse_kbm(doc.kbm))
  let diff = compare_tables(hz, back)
  assert_eq(diff.newly_mapped + diff.newly_silent, 0)
  assert_eq(diff.same, diff.common)
  assert_eq(read_table_csv(write_table_csv(hz)), hz)
}

///|
test "degree selection and rotation preserve non-octave periods" {
  let edo = divide_period(13, 3.0, "Bohlen-Pierce")
  let mode = rotate_mode(
    select_degrees(edo, [2, 5, 8], "four steps"),
    -1,
    "rotated",
  )
  assert_eq(mode.cents.length(), 4)
  assert_eq(mode.cents[3], edo.cents[12])
  assert_true((mode.cents[0] - (edo.cents[12] - edo.cents[7])).abs() < 1.0e-10)
  assert_true(
    try {
      let _ = select_degrees(edo, [2, 2], "bad")
      false
    } catch {
      _ => true
    },
  )
}

///|
test "holes and invalid table inputs are not invented" {
  let empty : Array[Double?] = Array::make(128, None)
  assert_true(
    try {
      let _ = table_to_scala(empty, "x")
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      let _ = read_table_csv("midi,hz,mapped\n69,,true")
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      let _ = divide_period(12, 2.0, "!comment masquerading as title")
      false
    } catch {
      _ => true
    },
  )
  empty[68] = Some(440.0)
  empty[70] = Some(440.0)
  assert_eq(table_to_scala(empty, "ties").anchor, 68)
}
