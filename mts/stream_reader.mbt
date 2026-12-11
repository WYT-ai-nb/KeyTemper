///|
/// Events emitted in order. A realtime byte may be delivered before the
/// enclosing SysEx frame completes, including a clock nested between data.
pub(all) enum WireEvent {
  TuningFrame(Int32, Frame)
  RealtimeByte(Int32, Int32)
}

///|
pub struct StreamReader {
  priv buf : Array[Byte]
  priv offsets : Array[Int32]
  priv mut consumed : Int32
  priv mut failed : Bool
  priv mut completed : Int32
  priv policy : ChecksumPolicy
}

///|
pub fn stream_reader(policy~ : ChecksumPolicy = Strict) -> StreamReader {
  { buf: [], offsets: [], consumed: 0, failed: false, completed: 0, policy, }
}

///|
pub fn StreamReader::position(self : StreamReader) -> Int32 {
  self.consumed
}

///|
pub fn StreamReader::frame_count(self : StreamReader) -> Int32 {
  self.completed
}

///|
pub fn StreamReader::reset(self : StreamReader) -> Unit {
  self.buf.clear()
  self.offsets.clear()
  self.consumed = 0
  self.failed = false
  self.completed = 0
}

///|
fn StreamReader::process(
  self : StreamReader,
  b : Byte,
  at : Int32,
  events : Array[WireEvent],
) -> Unit raise MtsError {
  match b.to_int() {
    248 | 250 | 251 | 252 | 254 | 255 =>
      events.push(RealtimeByte(at, b.to_int()))
    240 => {
      guard self.buf.is_empty() else { raise InvalidFrame(at, "nested F0") }
      self.buf.push(b)
      self.offsets.push(at)
    }
    247 => {
      guard !self.buf.is_empty() else {
        raise InvalidFrame(at, "F7 outside a frame")
      }
      self.buf.push(b)
      self.offsets.push(at)
      let frame = decode(Bytes::from_array(self.buf), policy=self.policy) catch {
        InvalidFrame(pos, reason) => {
          let source = match self.offsets.get(pos) {
            Some(i) => i
            None => at
          }
          raise InvalidFrame(source, reason)
        }
        e => raise e
      }
      events.push(TuningFrame(self.offsets[0], frame))
      self.completed += 1
      self.buf.clear()
      self.offsets.clear()
    }
    n if n < 128 => {
      guard !self.buf.is_empty() else {
        raise InvalidFrame(at, "stray data outside F0..F7")
      }
      guard self.buf.length() < 519 else {
        raise InvalidFrame(at, "frame exceeds supported maximum")
      }
      self.buf.push(b)
      self.offsets.push(at)
    }
    _ => raise InvalidFrame(at, "unexpected MIDI status on MTS transport")
  }
}

///|
/// Feed fragments from a MIDI transport. Bytes consumed before an error
/// invalidate the session; the caller must reset before reusing the object.
pub fn StreamReader::feed(
  self : StreamReader,
  bytes : Bytes,
) -> Array[WireEvent] raise MtsError {
  guard !self.failed else {
    raise InvalidMts("failed stream reader requires reset")
  }
  guard bytes.length() <= 65536 else {
    // Discarding a rejected chunk would join unrelated halves of a frame.
    self.failed = true
    raise InvalidMts("feed fragments of at most 64 KiB")
  }
  let events = []
  for b in bytes {
    if self.consumed >= 2147483646 {
      self.failed = true
      raise InvalidMts("stream position exhausted; reset between sessions")
    }
    let at = self.consumed
    self.consumed += 1
    self.failed = true
    self.process(b, at, events)
    self.failed = false
  }
  events
}

///|
pub fn StreamReader::finish(self : StreamReader) -> Unit raise MtsError {
  guard !self.failed else {
    raise InvalidMts("failed stream reader requires reset")
  }
  if !self.buf.is_empty() {
    self.failed = true
    raise InvalidFrame(self.offsets[0], "end of transport in a SysEx frame")
  }
}
