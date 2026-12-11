///|
/// Raised for invalid writer input, incomplete imports or loss of representability.
pub(all) suberror ExchangeError {
  BadExchange(String)
}

///|
pub fn ExchangeError::describe(self : ExchangeError) -> String {
  let BadExchange(s) = self
  s
}

///|
fn exchange_line(out : StringBuilder, s : String) -> Unit {
  out.write_string(s)
  out.write_char('\n')
}

///|
fn exchange_title(s : String) -> Unit raise ExchangeError {
  guard s.length() <= 4096 && !s.trim(chars=" \t").has_prefix("!") else {
    raise BadExchange(
      "description must be one non-comment text line up to 4096 characters",
    )
  }
  for i in 0..<s.length() {
    guard kt_line_unit(s[i].to_int()) else {
      raise BadExchange("description contains a control character")
    }
  }
}

///|
fn exchange_decimal(n : Double) -> String raise ExchangeError {
  guard !n.is_inf() && !n.is_nan() else {
    raise BadExchange("cannot export a nonfinite number")
  }
  let s = n.to_string()
  // An integer without a dot would be interpreted as a ratio, not as cents.
  if s.contains_char('.') {
    return s
  }
  match s.split_once("e") {
    Some((mant, exp)) => mant.to_owned() + ".0e" + exp.to_owned()
    None =>
      match s.split_once("E") {
        Some((mant, exp)) => mant.to_owned() + ".0e" + exp.to_owned()
        None => s + ".0"
      }
  }
}

///|
/// Canonical pitch-in-cents export. Does not promise to reproduce original ratio
/// spellings, comments or authorship.
pub fn write_scl(scale : Scale) -> String raise ExchangeError {
  exchange_title(scale.description)
  guard scale.cents.length() <= 4096 else {
    raise BadExchange("scale exceeds parser limit")
  }
  let b = StringBuilder()
  exchange_line(b, "! KeyTemper - intervals from implicit unison, in cents")
  exchange_line(b, scale.description)
  exchange_line(b, scale.cents.length().to_string())
  for value in scale.cents {
    exchange_line(b, exchange_decimal(value))
  }
  b.to_string()
}

///|
pub fn write_kbm(map : KeyboardMap) -> String raise ExchangeError {
  guard map.size == map.mapping.length() && map.size <= 128 else {
    raise BadExchange("invalid keyboard map size")
  }
  guard map.reference_hz > 0.0 else {
    raise BadExchange("invalid reference frequency")
  }
  let b = StringBuilder()
  exchange_line(b, "! KeyTemper - MIDI key to scale degree")
  for
    n in [
      map.size,
      map.first_midi,
      map.last_midi,
      map.middle_midi,
      map.reference_midi,
    ] {
    exchange_line(b, n.to_string())
  }
  exchange_line(b, exchange_decimal(map.reference_hz))
  exchange_line(b, map.formal_octave.to_string())
  for slot in map.mapping {
    match slot {
      None => exchange_line(b, "x")
      Some(d) => exchange_line(b, d.to_string())
    }
  }
  let text = b.to_string()
  let _ = parse_kbm(text) catch { e => raise BadExchange(e.describe()) }
  text
}

///|
pub(all) struct DocumentPair {
  scl : String
  kbm : String
  anchor : Int32
  max_error_cents : Double
}

///|
fn hz_valid(hz : Array[Double?]) -> Unit raise ExchangeError {
  guard hz.length() == 128 else {
    raise BadExchange("expected exactly 128 MIDI entries")
  }
  for i in 0..<128 {
    if hz[i] is Some(f) && (f <= 0.0 || f.is_inf() || f.is_nan()) {
      raise BadExchange("invalid frequency at MIDI " + i.to_string())
    }
  }
}

///|
fn near_anchor(
  hz : Array[Double?],
  prefer : Int32,
) -> Int32 raise ExchangeError {
  guard prefer >= 0 && prefer <= 127 else {
    raise BadExchange("requested anchor must be a MIDI key")
  }
  for delta in 0..<128 {
    let lower = prefer - delta
    if lower >= 0 && hz[lower] is Some(_) {
      return lower
    }
    let upper = prefer + delta
    if upper <= 127 && hz[upper] is Some(_) {
      return upper
    }
  }
  raise BadExchange("no mapped note to use as a reference")
}

///|
/// Stable even for close frequencies or frequencies whose direct ratio overflows.
fn exchange_cents(f : Double, refhz : Double) -> Double {
  if f == refhz {
    return 0.0
  }
  let relative = (f - refhz) / refhz
  if relative.abs() < 0.25 {
    return 1200.0 * @math.ln_1p(relative) / @math.ln(2.0)
  }
  1200.0 * (@math.log2(f) - @math.log2(refhz))
}

///|
/// Represent an arbitrary 128-key table with one non-repeating KBM pattern.
/// An inaudible hole stays x. Duplicate frequencies share an explicit degree.
pub fn table_to_scala(
  hz : Array[Double?],
  title : String,
  preferred_anchor~ : Int32 = 69,
) -> DocumentPair raise ExchangeError {
  hz_valid(hz)
  exchange_title(title)
  let anchor = near_anchor(hz, preferred_anchor)
  guard hz[anchor] is Some(refhz) else { raise BadExchange("missing anchor") }
  let source : Array[Double] = [refhz]
  let cents : Array[Double] = []
  let slots : Array[Int32?] = []
  for row in hz {
    match row {
      None => slots.push(None)
      Some(f) => {
        let mut index = -1
        for i in 0..<source.length() {
          if source[i] == f {
            index = i
            break
          }
        }
        if index < 0 {
          index = source.length()
          source.push(f)
          cents.push(exchange_cents(f, refhz))
        }
        slots.push(Some(index))
      }
    }
  }
  // One full 128-key pattern spans the whole domain, so the wrap period cannot
  // affect this keyboard. Include a conventional period even in the one-tone case.
  cents.push(1200.0)
  let scale : Scale = {
    description: title,
    cents: ReadOnlyArray::makei(cents.length(), i => cents[i]),
  }
  let mapping : KeyboardMap = {
    size: 128,
    first_midi: 0,
    last_midi: 127,
    middle_midi: 0,
    reference_midi: anchor,
    reference_hz: refhz,
    formal_octave: cents.length(),
    mapping: ReadOnlyArray::makei(128, i => slots[i]),
  }
  let scl = write_scl(scale)
  let kbm = write_kbm(mapping)
  let back = tuning_table(parse_scl(scl), parse_kbm(kbm)) catch {
    _ =>
      raise BadExchange("table cannot be reconstructed in this numeric profile")
  }
  let mut maxerr = 0.0
  for i in 0..<128 {
    match (back[i], hz[i]) {
      (Some(a), Some(b)) => {
        let e = exchange_cents(a, b).abs()
        if e > maxerr {
          maxerr = e
        }
      }
      (None, None) => ()
      _ => raise BadExchange("keyboard hole changed on reconstruction")
    }
  }
  guard maxerr <= 1.0e-7 else {
    raise BadExchange("reconstructed table exceeds 1e-7 cent tolerance")
  }
  { scl, kbm, anchor, max_error_cents: maxerr, }
}

///|
/// Strictly import the same midi,hz,mapped schema exported by KeyTemper.
/// Rows may be shuffled; duplicates and partial keyboards are errors.
pub fn read_table_csv(text : String) -> Array[Double?] raise ExchangeError {
  guard text.length() <= 65536 else {
    raise BadExchange("CSV exceeds 64 Ki characters")
  }
  let result : Array[Double?] = Array::make(128, None)
  let seen = Array::make(128, false)
  let mut header = false
  let mut row = 0
  let mut count = 0
  for line in text.split("\n") {
    row += 1
    let l = line.trim()
    if l.length() == 0 {
      continue
    }
    if !header {
      guard l.equal_to_string("midi,hz,mapped") else {
        raise BadExchange("expected CSV header midi,hz,mapped")
      }
      header = true
      continue
    }
    let cols = l.split(",").collect()
    guard cols.length() == 3 else {
      raise BadExchange("expected three CSV fields at row " + row.to_string())
    }
    let key = kt_integer(cols[0].trim(), 0, 127, row) catch {
      e => raise BadExchange(e.describe())
    }
    guard !seen[key] else {
      raise BadExchange("duplicate MIDI key " + key.to_string())
    }
    seen[key] = true
    count += 1
    if cols[2].trim().equal_to_string("false") {
      guard cols[1].trim().length() == 0 else {
        raise BadExchange("unmapped key must have an empty Hz field")
      }
    } else if cols[2].trim().equal_to_string("true") {
      let hz = kt_float(cols[1].trim(), row) catch {
        e => raise BadExchange(e.describe())
      }
      guard hz > 0.0 else {
        raise BadExchange("mapped frequency must be positive")
      }
      result[key] = Some(hz)
    } else {
      raise BadExchange("mapped must be true or false")
    }
  }
  guard header && count == 128 else {
    raise BadExchange("CSV must cover each of the 128 keys exactly once")
  }
  result
}

///|
pub fn write_table_csv(hz : Array[Double?]) -> String raise ExchangeError {
  hz_valid(hz)
  let b = StringBuilder()
  exchange_line(b, "midi,hz,mapped")
  for i in 0..<128 {
    b.write_string(i.to_string())
    match hz[i] {
      None => exchange_line(b, ",,false")
      Some(f) => exchange_line(b, "," + f.to_string() + ",true")
    }
  }
  b.to_string()
}
