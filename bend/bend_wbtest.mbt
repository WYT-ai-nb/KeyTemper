///|
fn evt(start : Int32, stop : Int32, key : Int32) -> Voice {
  {
    start_tick: start,
    end_tick: stop,
    input_key: key,
    velocity: 100,
    program: 1,
    bank_msb: 0,
    bank_lsb: 0,
    pan: 64,
    volume: 100,
    expression: 127,
  }
}

///|
test "share compatible channels and reuse at exact release" {
  let t = Array::make(128, None)
  t[69] = Some(440.0)
  t[81] = Some(880.0)
  let a = allocate([evt(0, 10, 69), evt(0, 20, 81), evt(10, 12, 69)], t, 2, channels=[
    2,
  ])
  assert_eq(a.peak_channels, 1)
  assert_eq(a.peak_voices, 2)
  assert_eq(a.assignments.length(), 3)
  assert_eq(a.assignments[0].pitch.wheel, 8192)
}

///|
test "overlapping unisons and silent notes" {
  let t = Array::make(128, None)
  t[69] = Some(445.0)
  let v = [evt(0, 2, 69), evt(1, 3, 69), evt(2, 3, 1)]
  let a = allocate(v, t, 2)
  assert_eq(a.peak_channels, 2)
  assert_eq(a.silent, [2])
  assert_true(
    try {
      let _ = allocate(v, t, 2, channels=[0])
      false
    } catch {
      _ => true
    },
  )
}

///|
test "absolute bend errors respect half a wheel step" {
  for i in 0..<1600 {
    let hz = 29.0 + i.to_double() * 6.1
    let p = quantize(hz, 2)
    let f = frequency(p.base, p.wheel, 2)
    assert_true((1200.0 * @math.log2(f / hz)).abs() <= 0.0123)
  }
}

///|
test "unplayed invalid key cannot pass allocation but an omitted key can" {
  let t = Array::make(128, Some(440.0))
  t[1] = Some(-4.0)
  let selected = [evt(0, 10, 69)]
  assert_true(
    try {
      ignore(allocate(selected, t, 2))
      false
    } catch {
      _ => true
    },
  )
  assert_true(
    try {
      ignore(capabilities(t, 2))
      false
    } catch {
      _ => true
    },
  )
  t[1] = None
  assert_eq(allocate(selected, t, 2).assignments.length(), 1)
  assert_eq(capabilities(t, 2).mapped, 127)
}
