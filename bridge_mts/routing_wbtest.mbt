///|
test "two device-specific edits must not appear as a single tuning" {
  let a = "f07f01080200013c3c0000f7"
  let b = "f07f02080200013d3d0000f7"
  let all = a + b
  guard @json.parse(mts_decode(all, -1, -1, 0)) is Object(result) else {
    fail("no readback")
  }
  assert_true(result.get("error") is Some(String(_)))
  guard @json.parse(mts_inspect(all, false)) is Object(info) else {
    fail("no inspection")
  }
  assert_true(info.get("programs") is Some(Array([])))
  assert_true(info.get("ambiguousPrograms") is Some(Array([_])))
  for device in [1, 2] {
    guard @json.parse(mts_decode(all, device, -1, 0)) is Object(obj) &&
      obj.get("hz") is Some(Array(keys)) else {
      fail("device-specific read failed")
    }
    assert_true(keys[59 + device] is Number(_, ..))
    assert_true(keys[62 - device] is Null)
  }
}

///|
test "broadcast messages, queries and other bank writes do not create an ambiguous program" {
  let stream = "f07f01080200013c3c0000f7" +
    "f07f7f080200013d3d0000f7" +
    "f07e02080000f7" +
    "f07f0208070100013e3e0000f7"
  guard @json.parse(mts_decode(stream, -1, -1, 0)) is Object(obj) &&
    obj.get("hz") is Some(Array(keys)) else {
    fail("read failed")
  }
  assert_true(keys[60] is Number(_, ..))
  assert_true(keys[61] is Number(_, ..))
  assert_true(keys[62] is Null)
  guard @json.parse(mts_inspect(stream, false)) is Object(info) else {
    fail("no inspection")
  }
  assert_true(info.get("programs") is Some(Array([_, _])))
}
