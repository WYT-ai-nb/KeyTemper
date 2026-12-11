///|
/// All addresses use wire numbering 0..127. None denotes original bankless MTS.
pub(all) struct Address {
  bank : Int32?
  program : Int32
}

///|
pub(all) struct NoteChange {
  key : Int32
  pitch : Pitch?
}

///|
pub(all) enum Precision {
  Coarse
  Fine
}

///|
/// Octave entries are kept as wire units so that re-encoding is exact.
/// Coarse units are integer cents, fine units are 100/8192 cents.
pub(all) struct Octave {
  precision : Precision
  offsets : Array[Int32]
}

///|
pub(all) enum Command {
  Request(Address)
  KeyDump(Address, String, Array[Pitch?])
  Changes(Address, Array[NoteChange])
  OctaveDump(Address, String, Octave)
  ChannelOffsets(Int32, Octave)
}

///|
pub(all) struct Frame {
  device : Int32
  realtime : Bool
  command : Command
}

///|
fn check_data7(value : Int32, label : String) -> Unit raise MtsError {
  if value < 0 || value > 127 {
    raise InvalidMts(label + " must be in 0..127")
  }
}

///|
fn validate_address(address : Address) -> Unit raise MtsError {
  check_data7(address.program, "tuning program")
  if address.bank is Some(bank) {
    check_data7(bank, "tuning bank")
  }
}

///|
pub fn make_octave(
  cents : Array[Double],
  precision : Precision,
) -> Octave raise MtsError {
  guard cents.length() == 12 else {
    raise InvalidMts("expected twelve octave offsets")
  }
  let offsets = []
  for value in cents {
    let scaled = match precision {
      Coarse => value
      Fine => value * 8192.0 / 100.0
    }
    let (lo, hi) = match precision {
      Coarse => (-64, 63)
      Fine => (-8192, 8191)
    }
    guard scaled >= lo.to_double() && scaled <= hi.to_double() else {
      raise InvalidMts("octave offset outside selected precision range")
    }
    offsets.push(@math.floor(scaled + 0.5).to_int())
  }
  { precision, offsets, }
}

///|
fn validate_octave(octave : Octave) -> Unit raise MtsError {
  guard octave.offsets.length() == 12 else {
    raise InvalidMts("expected twelve octave offsets")
  }
  let (lo, hi) = match octave.precision {
    Coarse => (-64, 63)
    Fine => (-8192, 8191)
  }
  for value in octave.offsets {
    guard value >= lo && value <= hi else {
      raise InvalidMts("octave offset does not fit its wire encoding")
    }
  }
}

///|
pub fn Octave::cents(self : Octave) -> Array[Double] raise MtsError {
  validate_octave(self)
  self.offsets.map(v => {
    match self.precision {
      Coarse => v.to_double()
      Fine => v.to_double() * 100.0 / 8192.0
    }
  })
}

///|
/// Test if all octaves share the same twelve offsets to within a specified
/// cents error. Do not average away disagreements or fill missing pitches.
pub fn fit_octave(
  hz : Array[Double?],
  precision : Precision,
  tolerance_cents : Double,
) -> Octave raise MtsError {
  guard hz.length() == 128 && tolerance_cents >= 0 && !tolerance_cents.is_inf() else {
    raise InvalidMts("expected a full table and a finite nonnegative tolerance")
  }
  let offsets = []
  for key in 0..<128 {
    guard hz[key] is Some(f) && f > 0 && !f.is_inf() else {
      raise InvalidMts(
        "octave messages cannot represent an empty or invalid key",
      )
    }
    let offset = 1200.0 * @math.log2(f / 440.0) + (69 - key).to_double() * 100.0
    if key < 12 {
      offsets.push(offset)
    } else if (offset - offsets[key % 12]).abs() > tolerance_cents {
      raise InvalidMts(
        "offset does not repeat every twelve keys at MIDI " + key.to_string(),
      )
    }
  }
  let result = make_octave(offsets, precision)
  let actual = result.cents()
  for key in 0..<128 {
    guard hz[key] is Some(f) else { raise InvalidMts("unmapped key") }
    let wanted = 1200.0 * @math.log2(f / 440.0) + (69 - key).to_double() * 100.0
    guard (wanted - actual[key % 12]).abs() <= tolerance_cents else {
      raise InvalidMts(
        "quantized octave exceeds tolerance at MIDI " + key.to_string(),
      )
    }
  }
  result
}
