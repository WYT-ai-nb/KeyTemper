///|
/// One snapshot of the interpreted per-channel continuous controls. Channel
/// fine/coarse tuning is separate from the pitch wheel (RPN 1 and RPN 2).
pub struct Expression {
  tick : Int32
  wheel : Int32
  bend_semitones : Int32
  bend_cents : Int32
  fine_tuning : Int32
  coarse_tuning : Int32
  volume : Int32
  pan : Int32
  expression : Int32
  pressure : Int32
}

///|
pub struct Automation {
  channels : ReadOnlyArray[ReadOnlyArray[Expression]]
  unhandled_data_changes : Int32
}

///|
/// Pitch wheel and fine tuning are asymmetric signed 14-bit MIDI values.
/// A unit is 1/8192 of the chosen range; +8191 is just below its positive edge.
pub fn Expression::offset_semitones(self : Expression) -> Double {
  let range = self.bend_semitones.to_double() +
    self.bend_cents.to_double() / 100.0
  (self.wheel - 8192).to_double() * range / 8192.0 +
  (self.fine_tuning - 8192).to_double() / 8192.0 +
  (self.coarse_tuning - 64).to_double()
}

///|
fn initial_expression() -> Expression {
  {
    tick: 0,
    wheel: 8192,
    bend_semitones: 2,
    bend_cents: 0,
    fine_tuning: 8192,
    coarse_tuning: 64,
    volume: 100,
    pan: 64,
    expression: 127,
    pressure: 0,
  }
}

///|
priv struct Parameter {
  mut rpn : Bool
  mut hi : Int32
  mut lo : Int32
}

///|
fn replace_point(points : Array[Expression], value : Expression) -> Unit {
  if points[points.length() - 1].tick == value.tick {
    points[points.length() - 1] = value
  } else {
    points.push(value)
  }
}

///|
/// Built for pitch-aware offline playback. SysEx messages (including device
/// resets and MTS updates) remain available in the original event stream;
/// this interprets only the channel voice controllers listed in the API.
pub fn automation(song : Song) -> Automation raise MidiError {
  let channels = Array::makei(16, fn(_) { [initial_expression()] })
  let params : Array[Parameter] = Array::makei(16, fn(_) {
    { rpn: true, hi: 127, lo: 127, }
  })
  let mut ignored = 0
  for m in merged_events(song) {
    if m.event.message is Meta(0x21, payload) && payload[0].to_int() != 0 {
      raise InvalidMidi(
        -1, "additional MIDI ports unsupported by automation view",
      )
    }
    if m.event.message is Channel(status, a, b) {
      let idx = status & 15
      let points = channels[idx]
      let old = points[points.length() - 1]
      let p = params[idx]
      let t = m.event.tick
      match status >> 4 {
        14 => replace_point(points, { ..old, tick: t, wheel: a | (b << 7), })
        13 => replace_point(points, { ..old, tick: t, pressure: a, })
        11 =>
          match a {
            7 => replace_point(points, { ..old, tick: t, volume: b, })
            10 => replace_point(points, { ..old, tick: t, pan: b, })
            11 => replace_point(points, { ..old, tick: t, expression: b, })
            101 => {
              if !p.rpn {
                p.lo = 127
              }
              p.rpn = true
              p.hi = b
            }
            100 => {
              if !p.rpn {
                p.hi = 127
              }
              p.rpn = true
              p.lo = b
            }
            99 | 98 => {
              p.rpn = false
              p.hi = 127
              p.lo = 127
            }
            121 => {
              p.rpn = true
              p.hi = 127
              p.lo = 127
              replace_point(points, {
                ..old,
                tick: t,
                expression: 127,
                pressure: 0,
                wheel: 8192,
              })
            }
            6 | 38 =>
              if p.rpn && p.hi == 0 {
                match p.lo {
                  0 =>
                    if a == 6 {
                      replace_point(points, {
                        ..old,
                        tick: t,
                        bend_semitones: b,
                      })
                    } else {
                      replace_point(points, { ..old, tick: t, bend_cents: b, })
                    }
                  1 => {
                    let fine = if a == 6 {
                      (old.fine_tuning & 127) | (b << 7)
                    } else {
                      (old.fine_tuning & 16256) | b
                    }
                    replace_point(points, { ..old, tick: t, fine_tuning: fine, })
                  }
                  2 =>
                    if a == 6 {
                      replace_point(points, {
                        ..old,
                        tick: t,
                        coarse_tuning: b,
                      })
                    }
                  _ => ignored += 1
                }
              } else {
                ignored += 1
              }
            96 | 97 => ignored += 1
            _ => ()
          }
        _ => ()
      }
    }
  }
  {
    channels: ReadOnlyArray::makei(16, i => {
      ReadOnlyArray::from_array(channels[i])
    }),
    unhandled_data_changes: ignored,
  }
}

///|
/// State after all messages at this tick. To preserve within-tick ordering
/// around note attacks, inspect merged_events instead of sampling by tick.
pub fn Automation::at(
  self : Automation,
  channel : Int32,
  tick : Int32,
) -> Expression raise MidiError {
  guard channel >= 0 && channel < 16 && tick >= 0 else {
    raise InvalidMidi(-1, "invalid channel or tick")
  }
  let row = self.channels[channel]
  let mut lo = 0
  let mut hi = row.length()
  while lo + 1 < hi {
    let m = lo + (hi - lo) / 2
    if row[m].tick <= tick {
      lo = m
    } else {
      hi = m
    }
  }
  row[lo]
}

///|
pub struct ExpressionSpan {
  start_tick : Int32
  stop_tick : Int32
  state : Expression
}

///|
/// Half-open partitions where control values stay constant. The first span
/// contains the effective state even if the last change preceded the window.
pub fn Automation::spans(
  self : Automation,
  channel : Int32,
  from_tick : Int32,
  to_tick : Int32,
) -> Array[ExpressionSpan] raise MidiError {
  guard to_tick >= from_tick else {
    raise InvalidMidi(-1, "backwards automation window")
  }
  let mut state = self.at(channel, from_tick)
  let mut cursor = from_tick
  let row = self.channels[channel]
  let spans : Array[ExpressionSpan] = []
  let mut lo = 0
  let mut hi = row.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if row[mid].tick <= from_tick {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  for i in lo..<row.length() {
    let point = row[i]
    if point.tick >= to_tick {
      break
    }
    spans.push({ start_tick: cursor, stop_tick: point.tick, state, })
    cursor = point.tick
    state = point
  }
  if cursor < to_tick {
    spans.push({ start_tick: cursor, stop_tick: to_tick, state, })
  }
  spans
}
