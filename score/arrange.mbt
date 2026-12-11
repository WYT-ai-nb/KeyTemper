///|
pub(all) suberror ScoreError {
  CannotArrange(String)
}

///|
pub fn ScoreError::describe(self : ScoreError) -> String {
  let CannotArrange(s) = self
  s
}

///|
pub(all) enum DrumMode {
  Keep
  Omit
  Tune
}

///|
pub(all) struct Options {
  bend_span : Int32
  fixed_key : Bool
  drums : DrumMode
  simplify : Bool
  transpose : Int32
}

///|
pub fn defaults() -> Options {
  {
    bend_span: 2,
    fixed_key: false,
    drums: Keep,
    simplify: false,
    transpose: 0,
  }
}

///|
pub(all) struct Summary {
  input_notes : Int32
  sent_notes : Int32
  drum_notes : Int32
  silent_notes : Int32
  zero_duration_notes : Int32
  peak_voices : Int32
  peak_channels : Int32
  removed_messages : Int32
  cents_error : Double
  seconds : Double
}

///|
pub(all) struct Arrangement {
  song : @smf.Song
  summary : Summary
}

///|
priv struct Mix {
  mut pan : Int32
  mut volume : Int32
  mut expression : Int32
}

///|
priv struct Snapshot {
  pan : Int32
  volume : Int32
  expression : Int32
}

///|
fn check_table(table : Array[Double?]) -> Unit raise ScoreError {
  guard table.length() == 128 else {
    raise CannotArrange("frequency table must have 128 entries")
  }
  for k in 0..<128 {
    if table[k] is Some(f) && (f <= 0.0 || f.is_nan() || f.is_inf()) {
      raise CannotArrange("invalid pitch at key " + k.to_string())
    }
  }
}

///|
fn adjusted_key(k : Int32, steps : Int32) -> Int32 raise ScoreError {
  let key = k + steps
  guard key >= 0 && key <= 127 else {
    raise CannotArrange(
      "transposition goes outside MIDI 0..127 at key " + k.to_string(),
    )
  }
  key
}

///|
fn reject_or_count(
  options : Options,
  t : Int32,
  why : String,
) -> Int32 raise ScoreError {
  if !options.simplify {
    raise CannotArrange(
      "tick " +
      t.to_string() +
      ": " +
      why +
      "; enable simplify to explicitly reduce to note-level playback",
    )
  }
  1
}

///|
fn snapshots(
  moments : Array[@smf.Moment],
  opt : Options,
  perf : @smf.Performance,
  conductor : Array[@smf.Event],
  drums : Array[@smf.Event],
  selected~ : Int32? = None,
  stop_tick~ : Int32? = None,
) -> (Array[Snapshot], Int32) raise ScoreError {
  let cc : Array[Mix] = Array::makei(16, _ => {
    pan: 64,
    volume: 100,
    expression: 127,
  })
  let sound_until = Array::make(16, 0)
  let snapshots : Array[Snapshot] = []
  let mut removed = 0
  for m in moments {
    let ev = m.event
    let tick = ev.tick
    if stop_tick is Some(stop) && tick >= stop {
      break
    }
    match ev.message {
      Meta(kind, _) =>
        match kind {
          0x51 | 0x58 | 0x59 | 0x54 | 0x06 | 0x07 | 0x05 | 0x01 | 0x02 =>
            conductor.push(ev)
          0x2f | 0x21 | 0x20 | 3 | 4 => () // Destination has new track names and routing.
          _ =>
            removed += reject_or_count(
              opt,
              tick,
              "unsupported meta-event " + kind.to_string(),
            )
        }
      SysEx(_, _) =>
        removed += reject_or_count(
          opt, tick, "embedded SysEx can change device/tuning state",
        )
      Channel(s, a, b) => {
        let ch = s % 16
        let st = cc[ch]
        if s / 16 == 9 && b > 0 {
          guard snapshots.length() < perf.notes.length() else {
            raise CannotArrange("performance note mismatch")
          }
          let note = perf.notes[snapshots.length()]
          guard note.start_tick == tick && note.key == a && note.channel == ch else {
            raise CannotArrange("inconsistent event order")
          }
          if note.end_tick > sound_until[ch] {
            sound_until[ch] = note.end_tick
          }
          snapshots.push({
            pan: st.pan,
            volume: st.volume,
            expression: st.expression,
          })
        }
        // Preserve the one-snapshot-per-note index even for excluded channels.
        // Global metadata and device messages still apply to a solo preview.
        if selected is Some(c) && ch != c {
          continue
        }
        if ch == 9 && !(opt.drums is Tune) {
          if opt.drums is Keep {
            drums.push(ev)
          }
          continue
        }
        match s / 16 {
          8 | 9 | 12 => ()
          11 =>
            match a {
              7 | 10 | 11 => {
                let prior = if a == 7 {
                  st.volume
                } else if a == 10 {
                  st.pan
                } else {
                  st.expression
                }
                if b != prior && sound_until[ch] > tick {
                  removed += reject_or_count(
                    opt, tick, "mid-note mix automation",
                  )
                }
                if a == 7 {
                  st.volume = b
                } else if a == 10 {
                  st.pan = b
                } else {
                  st.expression = b
                }
              }
              0 | 32 | 64 | 120 | 123 => ()
              121 => {
                // CC121 resets expression but preserves pan and channel volume.
                if st.expression != 127 && sound_until[ch] > tick {
                  removed += reject_or_count(
                    opt, tick, "mid-note reset of controllers",
                  )
                }
                st.expression = 127
              }
              _ =>
                removed += reject_or_count(
                  opt,
                  tick,
                  "unsupported controller " + a.to_string(),
                )
            }
          14 =>
            if a != 0 || b != 64 {
              removed += reject_or_count(
                opt, tick, "source already contains a noncenter pitch bend",
              )
            }
          _ =>
            removed += reject_or_count(
              opt, tick, "aftertouch or unsupported expression",
            )
        }
      }
    }
  }
  (snapshots, removed)
}

///|
priv struct ArrangementPlan {
  conductor : Array[@smf.Event]
  drums : Array[@smf.Event]
  voices : Array[@bend.Voice]
  drum_count : Int32
  zero_count : Int32
  removed : Int32
  end_tick : Int32
  ppqn : Int32
  seconds : Double
}

///|
fn arrange_plan(
  input : @smf.Song,
  table : Array[Double?],
  options : Options,
) -> ArrangementPlan raise ScoreError {
  check_table(table)
  guard options.transpose >= -127 && options.transpose <= 127 else {
    raise CannotArrange("invalid transposition")
  }
  let perf = @smf.performance(input) catch {
    e => raise CannotArrange(e.describe())
  }
  let moments = @smf.merged_events(input) catch {
    e => raise CannotArrange(e.describe())
  }
  let conductor : Array[@smf.Event] = []
  let drums : Array[@smf.Event] = []
  let (states, removed) = snapshots(moments, options, perf, conductor, drums)
  let voices : Array[@bend.Voice] = []
  let mut drum_count = 0
  let mut zero = 0
  for i in 0..<perf.notes.length() {
    let n = perf.notes[i]
    if n.channel == 9 && !(options.drums is Tune) {
      drum_count += 1
      continue
    }
    if n.end_tick == n.start_tick {
      zero += 1
      continue
    }
    let mix = states[i]
    voices.push({
      start_tick: n.start_tick,
      end_tick: n.end_tick,
      input_key: adjusted_key(n.key, options.transpose),
      velocity: n.velocity,
      program: n.program,
      bank_msb: n.bank_msb,
      bank_lsb: n.bank_lsb,
      pan: mix.pan,
      volume: mix.volume,
      expression: mix.expression,
    })
  }
  {
    conductor,
    drums,
    voices,
    drum_count,
    zero_count: zero,
    removed,
    end_tick: perf.end_tick,
    ppqn: input.ppqn,
    seconds: perf.duration_seconds,
  }
}

///|
fn make_arrangement(
  plan : ArrangementPlan,
  bins : @bend.Allocation,
  note_count : Int32,
  describe_source : Bool,
) -> Arrangement raise ScoreError {
  let music : Array[@smf.Event] = []
  for p in bins.packets {
    music.push({ tick: p.tick, message: Channel(p.status, p.data1, p.data2), })
  }
  let end : @smf.Event = { tick: plan.end_tick, message: Meta(0x2f, b""), }
  let conductor = plan.conductor.copy()
  conductor.push(end)
  music.push(end)
  let tracks = [conductor, music]
  if describe_source && plan.drums.length() > 0 {
    let drums = plan.drums.copy()
    drums.push(end)
    tracks.push(drums)
  }
  let song : @smf.Song = { format: 1, ppqn: plan.ppqn, tracks, }
  @smf.validate(song) catch {
    e => raise CannotArrange(e.describe())
  }
  {
    song,
    summary: {
      input_notes: note_count +
      (if describe_source { plan.drum_count + plan.zero_count } else { 0 }),
      sent_notes: bins.assignments.length(),
      drum_notes: if describe_source {
        plan.drum_count
      } else {
        0
      },
      silent_notes: bins.silent.length(),
      zero_duration_notes: if describe_source {
        plan.zero_count
      } else {
        0
      },
      peak_voices: bins.peak_voices,
      peak_channels: bins.peak_channels,
      removed_messages: if describe_source {
        plan.removed
      } else {
        0
      },
      cents_error: bins.worst_cents,
      seconds: plan.seconds,
    },
  }
}

///|
fn allocate_voices(
  voices : Array[@bend.Voice],
  table : Array[Double?],
  options : Options,
) -> @bend.Allocation raise @bend.BendError {
  @bend.allocate(voices, table, options.bend_span, fixed_keys=options.fixed_key)
}

///|
pub fn retune(
  input : @smf.Song,
  table : Array[Double?],
  options~ : Options = defaults(),
) -> Arrangement raise ScoreError {
  let plan = arrange_plan(input, table, options)
  let bins = allocate_voices(plan.voices, table, options) catch {
    e => raise CannotArrange(e.describe())
  }
  make_arrangement(plan, bins, plan.voices.length(), true)
}
