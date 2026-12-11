///|
fn bad_scale(content : String) -> Bool {
  try {
    ignore(@keytemper.parse_scl(content))
    false
  } catch {
    _ => true
  }
}

///|
fn bad_map(content : String) -> Bool {
  try {
    ignore(@keytemper.parse_kbm(content))
    false
  } catch {
    _ => true
  }
}

///|
test "SCL counts entries, interprets integer as ratio, and keeps descriptions" {
  let s = @keytemper.parse_scl(
    "! demo.scl\r\nMeantone / 平均律!\r\n6\r\n100.0 cents\r\n408.\r\n -5.0\r\n 10/20 desc\r\n 5/4 E\r\n 2 ! final",
  )
  assert_eq(s.description, "Meantone / 平均律!")
  assert_eq(s.cents.length(), 6)
  assert_eq(s.cents[0], 100.0)
  assert_eq(s.cents[1], 408.0)
  assert_eq(s.cents[2], -5.0)
  assert_eq(s.cents[3], -1200.0)
  assert_true((s.cents[4] - 386.3137138648348).abs() < 1.0e-10)
  assert_eq(s.cents[5], 1200.0)
}

///|
test "SCL empty description, zero count, comments, BOM and lone CR" {
  let s = @keytemper.parse_scl("\uFEFF! comment\r\r0\r! final")
  assert_eq(s.description, "")
  assert_eq(s.cents.length(), 0)
  let s = @keytemper.parse_scl(
    "\n! blank description above\n 2 \n\t\n +.50\u0020remarks\n -1.5e1",
  )
  assert_eq(s.cents[0], 0.5)
  assert_eq(s.cents[1], -15.0)
}

///|
test "SCL full 31-bit ratio range including nearly unison" {
  let s = @keytemper.parse_scl(
    "range\n6\n2147483647/2147483646\n2147483646/2147483647\n1/2147483647\n2147483647\n1/1\n2/1",
  )
  assert_true((s.cents[0] - 0.00000080616867649).abs() < 1.0e-12)
  assert_true((s.cents[0] + s.cents[1]).abs() < 1.0e-15)
  assert_true((s.cents[2] + s.cents[3]).abs() < 1.0e-9)
  assert_eq(s.cents[4], 0.0)
  assert_eq(s.cents[5], 1200.0)
}

///|
test "SCL rejects malformed numbers instead of swallowing structural errors" {
  for
    p in [
      "-1", "1/0", "0/1", "1/-2", "1/2/3", "1.0/2", "/2", "2/", "1..2", "1.0e", "1.0e9999",
      "1.0e-9999", "nan", "Infinity", "0xDEAD", "1tail", "1e2", "2147483648/0", ".",
      "+", "1.5.",
    ] {
    assert_true(bad_scale("bad\n1\n" + p), msg=p)
  }
  for
    s in [
      "", "only description", "d\n4097", "d\n-1", "d\n1", "d\n0\n2", "d\n2\n100.",
      "d\n1\n100.0\n200.0", "d\u0000\n1\n2",
    ] {
    assert_true(bad_scale(s), msg=s)
  }
}

///|
test "KBM retains holes, negative degrees, formal octave and unrestricted anchor" {
  let m = @keytemper.parse_kbm(
    "! kb\n 4\n24\n32\n60\n69\n4.40E2\n-12\n! mapping\n-1\n x \n12\nX",
  )
  assert_eq(m.size, 4)
  assert_eq(m.first_midi, 24)
  assert_eq(m.last_midi, 32)
  assert_eq(m.middle_midi, 60)
  assert_eq(m.reference_midi, 69)
  assert_eq(m.reference_hz, 440.0)
  assert_eq(m.formal_octave, -12)
  assert_eq(m.mapping[0], Some(-1))
  assert_eq(m.mapping[1], None)
  assert_eq(m.mapping[2], Some(12))
  assert_eq(m.mapping[3], None)
}

///|
test "KBM zero-size linear layout and all seven required fields" {
  let m = @keytemper.parse_kbm("0\r0\r127\r60\r69\r440\r0\r")
  assert_eq(m.size, 0)
  assert_eq(m.mapping.length(), 0)
  for
    text in [
      "", "0\n0\n127\n60\n69\n440\n0\n0", "0\n0\n127\n60\n69\n440", "129\n0\n127\n60\n69\n440\n0",
      "0\n-1\n127\n60\n69\n440\n0", "0\n60\n59\n60\n69\n440\n0", "0\n0\n127\n128\n69\n440\n0",
      "0\n0\n127\n60\n69\n0\n0", "0\n0\n127\n60\n69\n1e-999\n0", "0\n0\n127\n60\n69\nInf\n0",
      "0\n0\n127\n60\n69\n440\n32768", "1\n0\n127\n60\n69\n440\n0\n-32768", "1\n0\n127\n60\n69\n440\n0\n1.0",
    ] {
    assert_true(bad_map(text), msg=text)
  }
}

///|
test "physical line number identifies the rejected entry" {
  let msg = try {
    ignore(
      @keytemper.parse_scl(
        "! comment\nDemo\r\n2\r! inline source text\r 100.0\n0/2",
      ),
    )
    ""
  } catch {
    e => e.describe()
  }
  assert_true(msg.contains("line 6:"))
}

///|
test "parser caps enforce the published row limits" {
  let b = StringBuilder()
  b.write_string("full\n4096\n")
  for _ in 0..<4096 {
    b.write_string("1/1\n")
  }
  assert_eq(@keytemper.parse_scl(b.to_string()).cents.length(), 4096)
  b.write_string("1/1\n")
  assert_true(bad_scale(b.to_string()))
  let m = StringBuilder()
  m.write_string("128\n0\n127\n60\n69\n440\n0\n")
  for _ in 0..<128 {
    m.write_string("x\n")
  }
  assert_eq(@keytemper.parse_kbm(m.to_string()).mapping.length(), 128)
  m.write_string("127\n")
  assert_true(bad_map(m.to_string()))
}

///|
test "large real-world fraction widths and exact near-unison subtraction" {
  let s = @keytemper.parse_scl(
    "w\n4\n0002147483648/1\n1000000000000000000000001/1000000000000000000000000\n1000000000000000000000000/1000000000000000000000001\n+0012/+006",
  )
  assert_eq(s.cents[0], 37200.0)
  assert_true((s.cents[1] / 1.731234049066756e-21 - 1.0).abs() < 1.0e-13)
  assert_true((s.cents[2] / -1.731234049066756e-21 - 1.0).abs() < 1.0e-13)
  assert_eq(s.cents[3], 1200.0)
  let digits = StringBuilder()
  for _ in 0..<96 {
    digits.write_char('9')
  }
  let maximum = digits.to_string()
  assert_eq(
    @keytemper.parse_scl("b\n1\n" + maximum + "/" + maximum).cents[0],
    0.0,
  )
  assert_true(bad_scale("b\n1\n" + maximum + "9/1"))
}

///|
test "KBM permits omitted trailing holes with the declared repeat width" {
  let header = "4\n0\n127\n60\n60\n440.0\n7\n"
  let short_map = @keytemper.parse_kbm(
    header + "0\nx\n! trailing holes omitted",
  )
  let explicit = @keytemper.parse_kbm(header + "0\nx\nx\nx")
  assert_eq(short_map.size, 4)
  for i in 0..<4 {
    assert_eq(short_map.mapping[i], explicit.mapping[i])
  }
  let empty = @keytemper.parse_kbm(header)
  assert_eq(empty.mapping.length(), 4)
  for v in empty.mapping {
    assert_eq(v, None)
  }
  assert_true(bad_map(header + "0\nx\nx\nx\nx"))
}
