///|
test "a fixed receiver cannot answer a request addressed to another endpoint" {
  let r = receiver(Some(4))
  let a : Address = { bank: Some(7), program: 3, }
  r.seed(a, "Concert", standard_hz())
  let wrong : Frame = { device: 9, realtime: false, command: Request(a), }
  assert_false(r.apply(wrong))
  assert_true(r.reply(wrong, 9, None, 0.01) is None)
  let broad : Frame = { device: 127, realtime: false, command: Request(a), }
  assert_true(r.reply(broad, 9, None, 0.01) is None)
  guard r.reply(broad, 4, None, 0.01) is Some(frame) else {
    fail("broadcast request should reach device four")
  }
  assert_eq(decode(encode(frame)).device, 4)
}

///|
test "a failed stream fragment cannot be silently spliced out of an open frame" {
  let r = stream_reader()
  ignore(r.feed(from_hex("f0 7e 7f")))
  let oversize = Bytes::from_array(Array::make(65537, 248))
  assert_true(expect_error(() => ignore(r.feed(oversize))))
  assert_eq(r.position(), 3)
  assert_true(expect_error(() => ignore(r.feed(from_hex("08 00 00 f7")))))
  assert_true(expect_error(() => r.finish()))
  assert_eq(r.frame_count(), 0)
  r.reset()
  assert_eq(r.feed(from_hex("f0 7e 7f 08 00 00 f7")).length(), 1)
  r.finish()
}

///|
test "invalid program name cannot poison an existing reply or channel selection" {
  let r = receiver(Some(2))
  let a : Address = { bank: Some(7), program: 3, }
  r.seed(a, "Concert", standard_hz())
  assert_true(r.select_program(0, a))
  let before = r.channel_cents(0)
  let changed = standard_hz()
  changed[69] = Some(442.0)
  assert_true(expect_error(() => r.seed(a, "not a valid MIDI label", changed)))
  assert_eq(r.channel_cents(0), before)
  let req : Frame = { device: 2, realtime: false, command: Request(a), }
  guard r.reply(req, 2, None, 0.01) is Some(reply) else {
    fail("missing reply")
  }
  assert_true(decode(encode(reply)).command is KeyDump(_, "Concert", _))
}

///|
test "octave dump at both wire limits can be read back and replied to" {
  let r = receiver(Some(3))
  let a : Address = { bank: Some(0), program: 0, }
  let req : Frame = { device: 3, realtime: false, command: Request(a), }
  for depth in [Coarse, Fine] {
    let (low, high) = match depth {
      Coarse => (-64, 63)
      Fine => (-8192, 8191)
    }
    let o : Octave = {
      precision: depth,
      offsets: Array::makei(12, i => if i % 2 == 0 { low } else { high }),
    }
    let dump : Frame = {
      device: 3,
      realtime: false,
      command: OctaveDump(a, "At boundaries", o),
    }
    let bytes = encode(dump)
    assert_true(r.apply(decode(bytes)))
    guard r.reply(req, 3, Some(depth), 0.000001) is Some(reply) else {
      fail("missing octave response")
    }
    assert_eq(encode(reply), bytes)
  }
}
