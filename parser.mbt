///|
/// One-based physical line number, or zero for a whole-input error.
pub(all) suberror ParseError {
  Invalid(Int32, String)
}

///|
pub fn ParseError::describe(self : ParseError) -> String {
  let Invalid(line, message) = self
  if line == 0 {
    message
  } else {
    "line \{line}: \{message}"
  }
}

///|
/// Cents are absolute intervals from degree zero. The implicit unison is not
/// stored. Input order is retained, including repeated and descending degrees.
pub struct Scale {
  description : String
  cents : ReadOnlyArray[Double]
}

///|
/// Map entries are signed scale degrees; None represents an unmapped key.
pub struct KeyboardMap {
  size : Int32
  first_midi : Int32
  last_midi : Int32
  middle_midi : Int32
  reference_midi : Int32
  reference_hz : Double
  formal_octave : Int32
  mapping : ReadOnlyArray[Int32?]
}

///|
fn kt_digit(s : StringView, i : Int32) -> Bool {
  i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57
}

///|
fn kt_integer(
  word : StringView,
  low : Int32,
  high : Int32,
  line : Int32,
) -> Int32 raise ParseError {
  let n = word.length()
  guard n >= 1 && n <= 96 else { raise Invalid(line, "invalid integer length") }
  let neg = word[0].to_int() == 45
  let mut i = if neg || word[0].to_int() == 43 { 1 } else { 0 }
  guard i < n else { raise Invalid(line, "integer requires digits") }
  let mut a = 0
  while i < n {
    guard kt_digit(word, i) else {
      raise Invalid(line, "expected a decimal integer")
    }
    let d = word[i].to_int() - 48
    // Accumulate in Int with a precondition checked before multiplication.
    guard a <= (2147483647 - d) / 10 else {
      raise Invalid(line, "integer exceeds supported range")
    }
    a = a * 10 + d
    i += 1
  }
  let v = if neg { -a } else { a }
  guard v >= low && v <= high else {
    raise Invalid(line, "integer outside \{low}..\{high}")
  }
  v
}

///|
fn kt_float(word : StringView, line : Int32) -> Double raise ParseError {
  let n = word.length()
  guard n > 0 && n <= 96 else { raise Invalid(line, "invalid decimal length") }
  let mut i = if word[0].to_int() == 45 || word[0].to_int() == 43 {
    1
  } else {
    0
  }
  let mut digits = 0
  let mut nonzero = false
  while kt_digit(word, i) {
    digits += 1
    nonzero = nonzero || word[i].to_int() != 48
    i += 1
  }
  if i < n && word[i].to_int() == 46 {
    i += 1
    while kt_digit(word, i) {
      digits += 1
      nonzero = nonzero || word[i].to_int() != 48
      i += 1
    }
  }
  guard digits > 0 else { raise Invalid(line, "decimal requires a mantissa") }
  if i < n && (word[i].to_int() == 69 || word[i].to_int() == 101) {
    i += 1
    if i < n && (word[i].to_int() == 43 || word[i].to_int() == 45) {
      i += 1
    }
    guard kt_digit(word, i) else {
      raise Invalid(line, "decimal exponent requires digits")
    }
    while kt_digit(word, i) {
      i += 1
    }
  }
  guard i == n else { raise Invalid(line, "invalid decimal suffix") }
  let v = @string.parse_double(word) catch {
    _ => raise Invalid(line, "invalid decimal")
  }
  guard !v.is_nan() && !v.is_inf() && (v != 0.0 || !nonzero) else {
    raise Invalid(line, "decimal not representable as finite binary64")
  }
  v
}

///|
fn kt_line_unit(c : Int32) -> Bool {
  c == 9 || (c >= 32 && c != 127)
}

///|
/// Keep a genuinely empty first content line for the optional SCL description.
/// Other blank lines are harmless. Numeric fields are parsed separately.
fn kt_lines(
  text : String,
  scl : Bool,
) -> Array[(Int32, StringView)] raise ParseError {
  guard text.length() <= 1048576 else {
    raise Invalid(0, "input exceeds 1048576 UTF-16 code units")
  }
  let kept = []
  let mut i = if text.length() > 0 && text[0].to_int() == 65279 { 1 } else { 0 }
  let mut line = 0
  while i < text.length() {
    line += 1
    let start = i
    while i < text.length() && text[i].to_int() != 10 && text[i].to_int() != 13 {
      let c = text[i].to_int()
      guard kt_line_unit(c) else {
        raise Invalid(line, "unexpected control character")
      }
      i += 1
    }
    let s = text[start:i].trim(chars=" \t")
    if i < text.length() {
      let cr = text[i].to_int() == 13
      i += 1
      if cr && i < text.length() && text[i].to_int() == 10 {
        i += 1
      }
    }
    if s.has_prefix("!") || (s.length() == 0 && !(scl && kept.is_empty())) {
      continue
    }
    guard kept.length() < (if scl { 4098 } else { 135 }) else {
      raise Invalid(line, "too many content lines")
    }
    kept.push((line, s))
  }
  kept
}

///|
/// Canonical positive base-10 integer, at most 96 digits before dropping zeros.
fn kt_ratio_part(s : StringView, line : Int32) -> StringView raise ParseError {
  let first = if s.has_prefix("+") { 1 } else { 0 }
  guard s.length() - first >= 1 && s.length() - first <= 96 else {
    raise Invalid(line, "ratio part requires 1..96 decimal digits")
  }
  let mut significant = s.length()
  for i in first..<s.length() {
    guard kt_digit(s, i) else {
      raise Invalid(line, "ratio parts must be positive decimal integers")
    }
    if significant == s.length() && s[i].to_int() != 48 {
      significant = i
    }
  }
  guard significant < s.length() else { raise Invalid(line, "zero ratio part") }
  s[significant:]
}

///|
/// Form a-b in decimal before conversion, so nearby 96-digit integers do not
/// collapse to the same Double. Arguments are canonical and a >= b.
fn kt_difference(a : StringView, b : StringView) -> Double {
  let mut borrow = 0
  let digits = Array::make(a.length(), 0)
  for k in 0..<a.length() {
    let di = a.length() - 1 - k
    let bj = b.length() - 1 - k
    let av = a[di].to_int() - 48
    let bv = if bj < 0 { 0 } else { b[bj].to_int() - 48 }
    let v = av - borrow - bv
    if v < 0 {
      digits[di] = v + 10
      borrow = 1
    } else {
      digits[di] = v
      borrow = 0
    }
  }
  let mut result = 0.0
  for d in digits {
    result = result * 10.0 + d.to_double()
  }
  result
}

///|
fn kt_pitch(line : Int32, field : StringView) -> Double raise ParseError {
  let mut end = 0
  while end < field.length() &&
        field[end].to_int() != 32 &&
        field[end].to_int() != 9 &&
        field[end].to_int() != 33 {
    end += 1
  }
  let v = field[:end]
  if v.contains(".") {
    return kt_float(v, line)
  }
  let (n, d) : (StringView, StringView) = match v.split_once("/") {
    Some((numer, denom)) =>
      (kt_ratio_part(numer, line), kt_ratio_part(denom, line))
    None => (kt_ratio_part(v, line), "1")
  }
  let den = kt_float(d, line)
  let ratio = kt_float(n, line) / den
  if ratio > 0.75 && ratio < 1.25 {
    if n == d {
      return 0.0
    }
    let positive = n.length() > d.length() ||
      (n.length() == d.length() && n > d)
    let delta = if positive {
      kt_difference(n, d) / den
    } else {
      -kt_difference(d, n) / den
    }
    1200.0 * (@math.ln_1p(delta) / @math.ln(2.0))
  } else {
    1200.0 * @math.log2(ratio)
  }
}

///|
/// Parse a Scala scale in the documented bounded text profile. Degree zero is
/// implicit; a valid empty scale can be inspected but cannot define a period.
pub fn parse_scl(text : String) -> Scale raise ParseError {
  let lines = kt_lines(text, true)
  guard lines.length() >= 2 else {
    raise Invalid(0, "missing SCL description or pitch count")
  }
  let count = kt_integer(lines[1].1, 0, 4096, lines[1].0)
  guard lines.length() >= count + 2 else {
    raise Invalid(lines[1].0, "fewer pitch lines than declared")
  }
  guard lines.length() == count + 2 else {
    raise Invalid(lines[count + 2].0, "extra pitch line")
  }
  let cents = ReadOnlyArray::makei(count, i => {
    kt_pitch(lines[i + 2].0, lines[i + 2].1)
  })
  { description: lines[0].1.to_owned(), cents, }
}

///|
/// Parse a seven-field Scala keyboard mapping and its declared number of keys.
/// Ranges and holes are retained for the separate note mapping calculation.
pub fn parse_kbm(text : String) -> KeyboardMap raise ParseError {
  let lines = kt_lines(text, false)
  guard lines.length() >= 7 else {
    raise Invalid(0, "missing KBM header fields")
  }
  let size = kt_integer(lines[0].1, 0, 128, lines[0].0)
  let first = kt_integer(lines[1].1, 0, 127, lines[1].0)
  let last = kt_integer(lines[2].1, 0, 127, lines[2].0)
  guard first <= last else {
    raise Invalid(lines[2].0, "last MIDI note precedes first note")
  }
  let middle = kt_integer(lines[3].1, 0, 127, lines[3].0)
  let reference = kt_integer(lines[4].1, 0, 127, lines[4].0)
  let hz = kt_float(lines[5].1, lines[5].0)
  guard hz > 0.0 else {
    raise Invalid(lines[5].0, "reference frequency must be positive")
  }
  let octave = kt_integer(lines[6].1, -32767, 32767, lines[6].0)
  guard lines.length() <= size + 7 else {
    raise Invalid(lines[size + 7].0, "extra mapping entry")
  }
  let mapping : ReadOnlyArray[Int32?] = ReadOnlyArray::makei(size, i => {
    // Scala permits the final unmapped slots to be omitted from the text.
    if i + 7 >= lines.length() {
      return None
    }
    let (line, v) = lines[i + 7]
    if v.equal_to_string("x") || v.equal_to_string("X") {
      None
    } else {
      Some(kt_integer(v, -32767, 32767, line))
    }
  })
  {
    size,
    first_midi: first,
    last_midi: last,
    middle_midi: middle,
    reference_midi: reference,
    reference_hz: hz,
    formal_octave: octave,
    mapping,
  }
}
