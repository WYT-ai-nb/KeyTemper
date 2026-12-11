///|
fn expect_error(f : () -> Unit raise MtsError) -> Bool {
  try {
    f()
    false
  } catch {
    _ => true
  }
}

///|
fn standard_hz() -> Array[Double?] {
  equal_temperament().map(p => p.map(x => x.hz()))
}

///|
test "grid endpoints, reserved word, subnormal input and pitch conversion" {
  assert_eq(pitch_from_hz(440.0).units, 69 * 16384)
  for n in [0, 1, 16383, 16384, 1130496, 2097150] {
    let v = pitch_from_units(n)
    assert_eq(pitch_from_hz(v.hz()).units, n)
  }
  for v in [-1.0, 0.0, 1.0e-320, 1.0, 1.0e50] {
    assert_true(expect_error(() => ignore(pitch_from_hz(v))))
  }
  assert_true(expect_error(() => ignore(pitch_from_units(2097151))))
  assert_true(expect_error(() => ignore(pitch_from_units(-1))))
  assert_true(expect_error(() => ignore(quantize_table([]))))
  let input = standard_hz()
  input[69] = Some(442.0)
  input[89] = None
  let report = quantization_report(input)
  assert_eq(report.unchanged, 1)
  assert_eq(report.mapped, 127)
  assert_eq(report.worst_key, Some(69))
  assert_true(report.max_cents_error <= 100.0 / 32768.0)
}

///|
test "published layouts for requests and a quarter-tone change" {
  let a = { bank: None, program: 16, }
  assert_eq(
    to_hex(encode({ device: 1, realtime: false, command: Request(a), })),
    "f07e01080010f7",
  )
  let b = { bank: Some(5), program: 16, }
  assert_eq(
    to_hex(encode({ device: 1, realtime: false, command: Request(b), })),
    "f07e0108030510f7",
  )
  let changes = [
    { key: 69, pitch: Some(pitch_from_units(69 * 16384 + 8192)), },
    { key: 70, pitch: None, },
  ]
  let k = change_frames(127, a, changes, true, 127)
  assert_eq(to_hex(encode_stream(k)), "f07f7f0802100245454000467f7f7ff7")
  let q = decode_stream(from_hex("f0 7f 7f 08 07 05 10 01 3c 3c 00 20 f7"))
  let r = receiver(Some(5))
  assert_true(r.apply(q[0]))
  guard r.program(b) is Some(v) else { fail("no memory") }
  assert_eq(v.cents[60], Some(6000.0 + 100.0 / 512.0))
}

///|
test "all 128 key edits split without wrapping their seven-bit count" {
  let edits = changed_keys(Array::make(128, None), equal_temperament())
  let frames = change_frames(
    1,
    { bank: Some(127), program: 0, },
    edits,
    false,
    127,
  )
  assert_eq(frames.length(), 2)
  assert_eq(encode(frames[0]).length(), 517)
  let back = decode_stream(encode_stream(frames))
  assert_eq(back.length(), 2)
  let r = receiver(Some(2))
  assert_false(r.apply(back[0]))
  assert_true(r.programs().is_empty())
  let r = receiver(None)
  for f in back {
    assert_true(r.apply(f))
  }
  guard r.program({ bank: Some(127), program: 0, }) is Some(s) else {
    fail("missing")
  }
  assert_eq(s.cents[127], Some(12700.0))
  assert_eq(encode_stream(back), encode_stream(frames))
}

///|
test "legacy 01 compatibility only relaxes original checksums" {
  for bank in [None, Some(12)] {
    let f = bulk_from_hz(0, { bank, program: 0, }, "name", standard_hz())
    let b = encode(f).to_array()
    b[b.length() - 2] = b[b.length() - 2] ^ 1
    let damaged = Bytes::from_array(b)
    assert_true(expect_error(() => ignore(decode(damaged))))
    if bank is None {
      ignore(decode(damaged, policy=AllowLegacy01))
    } else {
      assert_true(
        expect_error(() => ignore(decode(damaged, policy=AllowLegacy01))),
      )
    }
  }
  let all = standard_hz()
  assert_true(
    expect_error(() => {
      ignore(bulk_from_hz(0, { bank: None, program: 0, }, "非ASCII", all))
    }),
  )
}

///|
test "accept MIDI realtime transport interleave; .syx file parser is strict" {
  let data = from_hex("f8 f0 7e 01 08 fa 00 10 f7 fe")
  for split in 0..<(data.length() + 1) {
    let reader = stream_reader()
    let a = reader.feed(data[0:split].to_owned())
    let b = reader.feed(data[split:].to_owned())
    let events = a + b
    assert_eq(events.length(), 4)
    assert_true(events[0] is RealtimeByte(0, 248))
    assert_true(events[1] is RealtimeByte(5, 250))
    assert_true(events[2] is TuningFrame(1, _))
    assert_true(events[3] is RealtimeByte(9, 254))
    assert_eq(reader.frame_count(), 1)
    reader.finish()
  }
  assert_true(expect_error(() => ignore(decode_stream(data))))
  let r = stream_reader()
  ignore(r.feed(from_hex("f0 7e")))
  assert_true(expect_error(() => r.finish()))
  assert_true(expect_error(() => ignore(r.feed(b""))))
  r.reset()
  assert_eq(r.position(), 0)
}

///|
test "reject unsupported status, malformed length and stream boundaries" {
  for
    bad in [
      "", "f0", "7e 7f 08 00 00 f7", "f0 7e 7f 08 00 00", "f0 7f 7f 08 00 00 f7",
      "f0 7e 7f 08 02 00 01 3c 3c 00 00 f7", "f0 7f 7f 08 02 00 00 f7", "f0 7e 7f 08 03 01 f7",
      "f0 7e 7f 09 00 00 f7", "f0 7e 7f 08 7b 00 f7", "f0 7e 7f 08 00 80 f7", "f0 f0 7e 7f 08 00 01 f7",
      "f0 7e 7f 08 00 00 f7 00",
    ] {
    assert_true(expect_error(() => ignore(decode_stream(from_hex(bad)))))
  }
  for bad in ["d", "0 0", "gg", "0x01"] {
    assert_true(expect_error(() => ignore(from_hex(bad))))
  }
}

///|
test "channel masks, tuning RPN, edits overlay original memory without double application" {
  let r = receiver(Some(3))
  let a = { bank: Some(5), program: 2, }
  let z = standard_hz()
  z[11] = None
  r.seed(a, "test", z)
  let before = r.channel_cents(15)
  assert_eq(before[11], Some(1100.0))
  assert_true(r.controller(15, 101, 0))
  assert_true(r.controller(15, 100, 4))
  assert_true(r.controller(15, 6, 5))
  assert_true(r.controller(15, 100, 3))
  assert_true(r.controller(15, 6, 2))
  assert_eq(r.channel_cents(15)[11], None)
  assert_false(r.controller(15, 6, 99))
  assert_false(r.controller(15, 99, 2))
  assert_false(r.controller(15, 6, 2))
  let o = make_octave(Array::make(12, 1.5), Fine)
  let f = { device: 127, realtime: true, command: ChannelOffsets(32769, o), }
  assert_true(r.apply(decode(encode(f))))
  assert_eq(r.channel_cents(0)[0], Some(1.50146484375))
  assert_eq(r.channel_cents(1)[0], Some(0.0))
  assert_true(r.apply(f))
  assert_eq(r.channel_cents(0)[0], Some(1.50146484375))
  assert_eq(r.channel_cents(15)[11], None)
  let bad = encode(f).to_array()
  bad[5] = 4
  assert_true(expect_error(() => ignore(decode(Bytes::from_array(bad)))))
}

///|
test "saved octave programs, initial unknowns, duplicate edits and dump requests" {
  let r = receiver(None)
  let a = { bank: Some(40), program: 6, }
  let o = make_octave(Array::makei(12, i => i.to_double() - 6), Coarse)
  let f = { device: 12, realtime: false, command: OctaveDump(a, "coarse", o), }
  assert_true(r.apply(decode(encode(f))))
  guard r.program(a) is Some(v) else { fail("missing") }
  assert_eq(v.cents[0], Some(-6.0))
  assert_eq(v.cents[127], Some(12701.0))
  let req = { device: 12, realtime: false, command: Request(a), }
  assert_true(r.reply(req, 13, Some(Coarse), 0.01) is None)
  assert_true(r.reply(req, 12, Some(Coarse), 0.01) is Some(_))
  assert_true(expect_error(() => ignore(r.reply(req, 12, None, 0.1))))
  let edits = [
    { key: 0, pitch: Some(pitch_from_units(0)), },
    { key: 0, pitch: None, },
    { key: 0, pitch: Some(pitch_from_units(16384)), },
  ]
  assert_true(
    r.apply({ device: 12, realtime: true, command: Changes(a, edits), }),
  )
  guard r.program(a) is Some(after) else { fail("missing") }
  assert_eq(after.cents[0], Some(100.0))
  assert_true(expect_error(() => ignore(fit_octave(after.hz(), Coarse, 0.02))))
}

///|
test "choose transfer by wire length and preserve realtime semantics" {
  let old = standard_hz()
  let a = { bank: Some(0), program: 2, }
  let all = old.map(f => f.map(v => v * 1.001))
  let p = plan_transfer(old, all, 1, a, "test", Shortest, 20, false)
  assert_true(p.use_bulk)
  let rt = plan_transfer(old, all, 1, a, "test", Shortest, 20, true)
  assert_false(rt.use_bulk)
  let times = schedule_din(rt.frames, 1000)
  assert_eq(times[0].begins_us, 0L)
  assert_eq(times[1].begins_us, times[0].ends_us + 1000L)
  all[127] = None
  all[0] = old[0]
  let delta = plan_transfer(old, all, 1, a, "test", ChangesOnly, 10, true)
  assert_eq(delta.preserved_holes, 1)
  assert_eq(delta.unchanged_targets, 1)
  assert_eq(delta.changed_keys, 126)
  assert_eq(plan_transfer(old, old, 1, a, "", Shortest, 12, true).bytes, 0)
}
