///|
/// Hex interchange for text-only hosts. Accept blanks between bytes but
/// never join two incomplete nibbles across whitespace.
pub fn from_hex(text : String) -> Bytes raise MtsError {
  guard text.length() <= 12582912 else {
    raise InvalidMts("hex input too large")
  }
  let out : Array[Byte] = []
  let mut high = -1
  let mut offset = 0
  for c in text.iter() {
    let v = c.to_int()
    if v == 32 || v == 10 || v == 13 || v == 9 {
      guard high < 0 else { raise InvalidFrame(offset, "incomplete hex pair") }
    } else {
      let digit = if v >= 48 && v <= 57 {
        v - 48
      } else if v >= 65 && v <= 70 {
        v - 55
      } else if v >= 97 && v <= 102 {
        v - 87
      } else {
        -1
      }
      guard digit >= 0 else { raise InvalidFrame(offset, "not a hex digit") }
      if high < 0 {
        high = digit
      } else {
        guard out.length() < 4194304 else {
          raise InvalidMts("decoded file exceeds 4 MiB")
        }
        out.push((16 * high + digit).to_byte())
        high = -1
      }
    }
    offset += 1
  }
  guard high < 0 else { raise InvalidFrame(offset, "trailing half byte") }
  Bytes::from_array(out)
}

///|
pub fn to_hex(data : Bytes) -> String {
  let buf = StringBuilder(size_hint=data.length() * 2)
  let alphabet = b"0123456789abcdef"
  for b in data {
    buf.write_char(alphabet[b.to_int() >> 4].to_char())
    buf.write_char(alphabet[b.to_int() & 15].to_char())
  }
  buf.to_string()
}
