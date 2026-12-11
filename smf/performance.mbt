///|
pub struct Note {
  track : Int32
  channel : Int32
  key : Int32
  velocity : Int32
  program : Int32
  bank_msb : Int32
  bank_lsb : Int32
  start_tick : Int32
  release_tick : Int32
  end_tick : Int32
  start_seconds : Double
  end_seconds : Double
}

///|
pub struct Performance {
  tempo : TempoMap
  notes : Array[Note]
  duration_seconds : Double
  end_tick : Int32
  unmatched_offs : Int32
  closed_at_end : Int32
}

///|
priv struct Voice {
  track : Int32
  channel : Int32
  key : Int32
  velocity : Int32
  program : Int32
  bank_msb : Int32
  bank_lsb : Int32
  start : Int32
  mut release : Int32
  mut end : Int32
  mut next : Int32
}

///|
priv struct State {
  heads : Array[Int32]
  tails : Array[Int32]
  held : Array[Int32]
  mut pedal : Bool
  mut next_msb : Int32
  mut next_lsb : Int32
  mut bank_msb : Int32
  mut bank_lsb : Int32
  mut program : Int32
}

///|
fn new_state() -> State {
  {
    heads: Array::make(128, -1),
    tails: Array::make(128, -1),
    held: [],
    pedal: false,
    next_msb: 0,
    next_lsb: 0,
    bank_msb: 0,
    bank_lsb: 0,
    program: 0,
  }
}

///|
fn State::begin_note(
  self : State,
  voices : Array[Voice],
  m : Moment,
  ch : Int32,
  key : Int32,
  velocity : Int32,
) -> Unit {
  let ix = voices.length()
  voices.push({
    track: m.track,
    channel: ch,
    key,
    velocity,
    program: self.program,
    bank_msb: self.bank_msb,
    bank_lsb: self.bank_lsb,
    start: m.event.tick,
    release: -1,
    end: -1,
    next: -1,
  })
  let tail = self.tails[key]
  if tail < 0 {
    self.heads[key] = ix
  } else {
    voices[tail].next = ix
  }
  self.tails[key] = ix
}

///|
fn State::release_one(
  self : State,
  voices : Array[Voice],
  key : Int32,
  tick : Int32,
  sustained : Bool,
) -> Bool {
  let ix = self.heads[key]
  if ix < 0 {
    return false
  }
  let v = voices[ix]
  self.heads[key] = v.next
  if v.next < 0 {
    self.tails[key] = -1
  }
  v.release = tick
  if sustained {
    self.held.push(ix)
  } else {
    v.end = tick
  }
  true
}

///|
fn State::silence_held(
  self : State,
  voices : Array[Voice],
  tick : Int32,
) -> Unit {
  for ix in self.held {
    voices[ix].end = tick
  }
  self.held.clear()
}

///|
fn State::release_all(
  self : State,
  voices : Array[Voice],
  tick : Int32,
  sustained : Bool,
) -> Unit {
  for key in 0..<128 {
    while self.release_one(voices, key, tick, sustained) {
      ()
    }
  }
}

///|
fn State::control(
  self : State,
  voices : Array[Voice],
  cc : Int32,
  v : Int32,
  tick : Int32,
) -> Unit {
  match cc {
    0 => self.next_msb = v
    32 => self.next_lsb = v
    64 => {
      if v < 64 && self.pedal {
        self.silence_held(voices, tick)
      }
      self.pedal = v >= 64
    }
    120 => {
      self.release_all(voices, tick, false)
      self.silence_held(voices, tick)
    }
    121 => {
      self.pedal = false
      self.silence_held(voices, tick)
    }
    123 | 124 | 125 | 126 | 127 => self.release_all(voices, tick, self.pedal)
    _ => ()
  }
}

///|
/// One-port note-level performance view. Ties use track and event order;
/// repeated strikes on one key use FIFO. Release tick and sounding end tick
/// may differ under damper. Unmatched keys are closed at the last track end.
pub fn performance(song : Song) -> Performance raise MidiError {
  let events = merged_events(song)
  let clock = clock_from(song.ppqn, events)
  let states = Array::makei(16, fn(_) { new_state() })
  let voices : Array[Voice] = []
  let mut unmatched = 0
  for m in events {
    match m.event.message {
      Meta(0x21, b) =>
        if b[0].to_int() != 0 {
          raise InvalidMidi(
            -1, "additional MIDI ports unsupported by performance view",
          )
        }
      Channel(status, a, b) => {
        let ch = status & 15
        let st = states[ch]
        let t = m.event.tick
        match status >> 4 {
          8 => if !st.release_one(voices, a, t, st.pedal) { unmatched += 1 }
          9 =>
            if b > 0 {
              st.begin_note(voices, m, ch, a, b)
            } else if !st.release_one(voices, a, t, st.pedal) {
              unmatched += 1
            }
          11 => st.control(voices, a, b, t)
          12 => {
            st.program = a
            st.bank_msb = st.next_msb
            st.bank_lsb = st.next_lsb
          }
          _ => ()
        }
      }
      _ => ()
    }
  }
  let end_tick = events[events.length() - 1].event.tick
  let mut closed_at_end = 0
  let notes : Array[Note] = []
  for v in voices {
    let end = if v.end < 0 {
      closed_at_end += 1
      end_tick
    } else {
      v.end
    }
    let release = if v.release < 0 { end } else { v.release }
    notes.push({
      track: v.track,
      channel: v.channel,
      key: v.key,
      velocity: v.velocity,
      program: v.program,
      bank_msb: v.bank_msb,
      bank_lsb: v.bank_lsb,
      start_tick: v.start,
      release_tick: release,
      end_tick: end,
      start_seconds: clock.seconds_unchecked(v.start),
      end_seconds: clock.seconds_unchecked(end),
    })
  }
  {
    notes,
    tempo: clock,
    end_tick,
    duration_seconds: clock.seconds_unchecked(end_tick),
    unmatched_offs: unmatched,
    closed_at_end,
  }
}
