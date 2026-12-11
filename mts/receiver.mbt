///|
/// A materialized memory program, measured in absolute cents from MIDI 0.
/// Untouched keys are unknown until a baseline or a concrete update is given.
pub struct Program {
  bank : Int32
  number : Int32
  name : String
  cents : Array[Double?]
}

///|
priv struct Slot {
  mut name : String
  cents : Array[Double?]
}

///|
/// No MIDI device or audio hardware is involved. This object interprets
/// routing, persistent table edits, bankless bank zero and channel overlays.
pub struct Receiver {
  priv device : Int32?
  priv slots : Map[Int32, Slot]
  priv selected : Array[Int32?]
  priv overlays : Array[Array[Double]?]
  priv rpn_hi : Array[Int32]
  priv rpn_lo : Array[Int32]
  priv pending_bank : Array[Int32]
}

///|
pub fn receiver(device : Int32?) -> Receiver raise MtsError {
  if device is Some(d) {
    check_data7(d, "device")
  }
  {
    device,
    slots: {},
    selected: Array::make(16, None),
    overlays: Array::make(16, None),
    rpn_hi: Array::make(16, 127),
    rpn_lo: Array::make(16, 127),
    pending_bank: Array::make(16, 0),
  }
}

///|
fn bank_number(a : Address) -> Int32 {
  match a.bank {
    None => 0
    Some(b) => b
  }
}

///|
fn packed(a : Address) -> Int32 {
  128 * bank_number(a) + a.program
}

///|
fn Receiver::writable(self : Receiver, a : Address) -> Slot raise MtsError {
  let id = packed(a)
  match self.slots.get(id) {
    Some(s) => s
    None => {
      // Constrain sparse programs as well as file size (each contains 128 keys).
      guard self.slots.length() < 2048 else {
        raise InvalidMts("receiver exceeds 2048 tuning programs")
      }
      let slot : Slot = { name: "", cents: Array::make(128, None), }
      self.slots[id] = slot
      slot
    }
  }
}

///|
/// Give no-change words a known initial context when the actual device's
/// baseline is known. Values are copied, never aliased to caller storage.
pub fn Receiver::seed(
  self : Receiver,
  a : Address,
  name : String,
  hz : Array[Double?],
) -> Unit raise MtsError {
  validate_address(a)
  // A seed must leave future dump replies with an encodable program label.
  let _ = encode_name(name)
  guard hz.length() == 128 else {
    raise InvalidMts("seed requires 128 pitches")
  }
  let values = []
  for f in hz {
    match f {
      None => values.push(None)
      Some(value) => {
        guard value > 0 && !value.is_inf() else {
          raise InvalidMts("invalid initial frequency")
        }
        values.push(
          Some(6900.0 + 1200.0 * (@math.log2(value) - @math.log2(440.0))),
        )
      }
    }
  }
  let slot = self.writable(a)
  slot.name = name
  for key in 0..<128 {
    slot.cents[key] = values[key]
  }
}

///|
/// Returns whether the message was accepted by the receiver's device filter.
/// Requests are valid but have no effect on state.
pub fn Receiver::apply(self : Receiver, frame : Frame) -> Bool raise MtsError {
  // Frames are publicly constructible, including arrays that callers can edit.
  // Validate the entire command before it can change a single memory location.
  let _ = encode(frame)
  if self.device is Some(d) && frame.device != 127 && d != frame.device {
    return false
  }
  match frame.command {
    Request(_) => ()
    KeyDump(a, label, values) => {
      let slot = self.writable(a)
      slot.name = label
      for key in 0..<128 {
        if values[key] is Some(p) {
          slot.cents[key] = Some(p.cents())
        }
      }
    }
    Changes(a, notes) => {
      let slot = self.writable(a)
      for n in notes {
        if n.pitch is Some(p) {
          slot.cents[n.key] = Some(p.cents())
        }
      }
    }
    OctaveDump(a, name, octave) => {
      let offsets = octave.cents()
      let slot = self.writable(a)
      slot.name = name
      for key in 0..<128 {
        slot.cents[key] = Some(key.to_double() * 100.0 + offsets[key % 12])
      }
    }
    ChannelOffsets(mask, octave) => {
      let offsets = octave.cents()
      for ch in 0..<16 {
        if (mask & (1 << ch)) != 0 {
          self.overlays[ch] = Some(offsets)
        }
      }
    }
  }
  true
}

///|
pub fn Receiver::program(
  self : Receiver,
  address : Address,
) -> Program? raise MtsError {
  validate_address(address)
  match self.slots.get(packed(address)) {
    None => None
    Some(slot) =>
      Some({
        bank: bank_number(address),
        number: address.program,
        name: slot.name,
        cents: slot.cents.copy(),
      })
  }
}

///|
pub fn Receiver::programs(self : Receiver) -> Array[Address] {
  let ids = self.slots.keys().collect()
  ids.sort()
  ids.map(id => { bank: Some(id / 128), program: id % 128, })
}

///|
fn midi_channel(channel : Int32) -> Unit raise MtsError {
  guard channel >= 0 && channel < 16 else {
    raise InvalidMts("channel must be 0..15")
  }
}

///|
pub fn Receiver::select_program(
  self : Receiver,
  channel : Int32,
  address : Address,
) -> Bool raise MtsError {
  midi_channel(channel)
  validate_address(address)
  let id = packed(address)
  if self.slots.contains(id) {
    self.selected[channel] = Some(id)
    self.pending_bank[channel] = bank_number(address)
    true
  } else {
    false
  }
}

///|
/// Interpret standard RPN 00/03 and 00/04 selection and Data Entry MSB.
/// Other controllers, NRPN selection and null RPN cannot edit a tuning.
/// This deliberately does not implement controller increment/decrement.
pub fn Receiver::controller(
  self : Receiver,
  channel : Int32,
  controller : Int32,
  value : Int32,
) -> Bool raise MtsError {
  midi_channel(channel)
  check_data7(controller, "controller")
  check_data7(value, "controller value")
  match controller {
    101 => {
      self.rpn_hi[channel] = value
      true
    }
    100 => {
      self.rpn_lo[channel] = value
      true
    }
    98 | 99 => {
      self.rpn_hi[channel] = 127
      self.rpn_lo[channel] = 127
      false
    }
    6 => {
      if self.rpn_hi[channel] != 0 {
        return false
      }
      match self.rpn_lo[channel] {
        3 =>
          self.select_program(channel, {
            bank: Some(self.pending_bank[channel]),
            program: value,
          })
        4 => {
          self.pending_bank[channel] = value
          true
        }
        _ => false
      }
    }
    _ => false
  }
}

///|
/// Channel overlays replace any earlier overlay and always refer to the
/// original program. An unselected channel starts at twelve-tone equal tuning.
pub fn Receiver::channel_cents(
  self : Receiver,
  channel : Int32,
) -> Array[Double?] raise MtsError {
  midi_channel(channel)
  let base : Array[Double?] = match self.selected[channel] {
    None => Array::makei(128, key => Some(key.to_double() * 100.0))
    Some(id) => self.slots[id].cents.copy()
  }
  if self.overlays[channel] is Some(offsets) {
    for key in 0..<128 {
      if base[key] is Some(c) {
        base[key] = Some(c + offsets[key % 12])
      }
    }
  }
  base
}

///|
pub fn Program::hz(self : Program) -> Array[Double?] {
  self.cents.map(v => v.map(c => 440.0 * @math.pow(2.0, (c - 6900.0) / 1200.0)))
}

///|
/// Restore a known program after a request. A banked response can optionally
/// use octave format if every key is known and fits the requested tolerance.
pub fn Receiver::reply(
  self : Receiver,
  request : Frame,
  source_device : Int32,
  precision : Precision?,
  tolerance_cents : Double,
) -> Frame? raise MtsError {
  check_data7(source_device, "source device")
  let _ = encode(request)
  guard request.command is Request(a) else {
    raise InvalidMts("a tuning dump request is required")
  }
  // An unfiltered listener may act for an explicitly chosen device. A
  // receiver bound to a device cannot reply on behalf of another one.
  if self.device is Some(d) && d != source_device {
    return None
  }
  if request.device != 127 && request.device != source_device {
    return None
  }
  guard self.program(a) is Some(p) else { return None }
  let hz = p.hz()
  match precision {
    None => Some(bulk_from_hz(source_device, a, p.name, hz))
    Some(depth) => {
      guard a.bank is Some(_) else {
        raise InvalidMts("octave dump reply requires banked request")
      }
      let octave = fit_octave(hz, depth, tolerance_cents)
      Some({
        device: source_device,
        realtime: false,
        command: OctaveDump(a, p.name, octave),
      })
    }
  }
}
