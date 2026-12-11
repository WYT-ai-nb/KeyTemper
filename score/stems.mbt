///|
/// One independently routed Standard MIDI File for an input channel.
pub struct Stem {
  source_channel : Int32
  part : Int32
  arrangement : Arrangement
}

///|
/// Reuse the same timing events and original end tick for each used input
/// channel. Each output needs its own receiving instrument or MIDI port.
pub fn retune_stems(
  input : @smf.Song,
  table : Array[Double?],
  options~ : Options = defaults(),
) -> Array[Stem] raise ScoreError {
  let moments = @smf.merged_events(input) catch {
    e => raise CannotArrange(e.describe())
  }
  let channels : Array[Array[@smf.Event]] = Array::makei(16, _ => [])
  let attacks = Array::make(16, false)
  let global : Array[@smf.Event] = []
  let mut end_tick = 0
  for m in moments {
    let e = m.event
    end_tick = end_tick.max(e.tick)
    match e.message {
      Channel(status, _, velocity) => {
        let ch = status % 16
        channels[ch].push(e)
        if status / 16 == 9 && velocity > 0 {
          attacks[ch] = true
        }
      }
      Meta(0x2f, _) => ()
      _ => global.push(e)
    }
  }
  let end : @smf.Event = { tick: end_tick, message: Meta(0x2f, b""), }
  global.push(end)
  let output : Array[Stem] = []
  for ch in 0..<16 {
    if !attacks[ch] || (ch == 9 && options.drums is Omit) {
      continue
    }
    channels[ch].push(end)
    let plan = arrange_plan(
      { format: 1, ppqn: input.ppqn, tracks: [global, channels[ch]], },
      table,
      options,
    ) catch {
      CannotArrange(reason) =>
        raise CannotArrange(
          "input channel " + (ch + 1).to_string() + ": " + reason,
        )
    }
    let first = Some(allocate_voices(plan.voices, table, options)) catch {
      @bend.Capacity(_, _) => None
      e => raise CannotArrange(e.describe())
    }
    if first is Some(bins) {
      output.push({
        source_channel: ch,
        part: 1,
        arrangement: make_arrangement(plan, bins, plan.voices.length(), true),
      })
    } else {
      let layers = split_voices(plan.voices)
      for i, voices in layers {
        let bins = allocate_voices(voices, table, options) catch {
          e => raise CannotArrange(e.describe())
        }
        output.push({
          source_channel: ch,
          part: i + 1,
          arrangement: make_arrangement(plan, bins, voices.length(), i == 0),
        })
      }
    }
    guard output.length() <= 64 else {
      raise CannotArrange("retuning needs more than 64 independent receivers")
    }
  }
  guard output.length() > 0 else {
    raise CannotArrange("no input channels with selected note attacks")
  }
  output
}

///|
/// On capacity failure, reserve up to fifteen overlapping sounding note
/// intervals per layer. One channel per interval is always sufficient, even
/// without sharing. A release at the same tick leaves the slot free.
fn split_voices(
  voices : Array[@bend.Voice],
) -> Array[Array[@bend.Voice]] raise ScoreError {
  let groups : Array[Array[@bend.Voice]] = []
  let slots : Array[Array[Int32]] = []
  for note in voices {
    let mut placed = false
    for i in 0..<groups.length() {
      for j in 0..<15 {
        if slots[i][j] <= note.start_tick {
          slots[i][j] = note.end_tick
          groups[i].push(note)
          placed = true
          break
        }
      }
      if placed {
        break
      }
    }
    if !placed {
      guard groups.length() < 64 else {
        raise CannotArrange("retuning needs more than 64 independent receivers")
      }
      let ends = Array::make(15, 0)
      ends[0] = note.end_tick
      slots.push(ends)
      groups.push([note])
    }
  }
  groups
}
