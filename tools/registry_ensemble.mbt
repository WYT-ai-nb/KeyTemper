///|
/// Encode note names with maya0513/music before KeyTemper sees the score.
fn phrase(bent~ : Bool = false) -> Bytes raise {
  let events : Array[@midi.MidiEvent] = []
  if bent {
    events.push(PitchBend(tick=0, channel=0, value=512))
  }
  for i, name in ["A4", "Bb4", "G#5", "A5"] {
    let note = @pitch.Pitch::parse(name).midi_number()
    events.push(NoteOn(tick=i * 96, channel=0, note~, velocity=90))
    events.push(NoteOff(tick=i * 96 + 96, channel=0, note~, velocity=0))
  }
  @midi.encode(events, ppq=96)
}

///|
/// Use only the independently decoded samples. The middle of each note is
/// separated from the previous release tail and the new note's attack.
fn measure(buffer : @pcm.AudioBuffer, index : Int32) -> Double raise {
  let start = index * 12000 + 3000
  let xs = buffer.samples[start:start + 7200].to_owned()
  let rising : Array[Double] = []
  for j in 1..<xs.length() {
    if xs[j - 1] <= 0.0 && xs[j] > 0.0 {
      rising.push(j.to_double() - xs[j] / (xs[j] - xs[j - 1]))
    }
  }
  assert_true(rising.length() > 6)
  let cycles = rising.length() - 1
  let measured = cycles.to_double() * 24000.0 / (rising[cycles] - rising[0])
  let coarse = @analysis.zero_crossing_rate(xs) * 12000.0
  assert_true((measured - coarse).abs() < 2.0)
  measured
}

///|
fn audition(
  song : @smf.Song,
  table : Array[Double?],
  label : String,
  steps : Array[Int32],
) -> Unit raise {
  let arrangement = @score.retune(song, table)
  let exported = @smf.encode(arrangement.song)
  let roundtrip = @smf.pitch_track(
    @smf.parse(exported),
    @smf.equal_tempered_hz(),
  )
  assert_eq(roundtrip.segments.length(), 4)
  let excerpt = @score.excerpt(song, table, {
    from_seconds: 0.0,
    until_seconds: 2.0,
    channel: None,
    semitones: 0,
    drums: Omit,
    simplify: false,
  })
  let notes : Array[@render.Note] = []
  for note in excerpt.notes {
    notes.push({
      key: note.key,
      velocity: note.velocity,
      pan: note.pan,
      start_seconds: note.start_seconds,
      end_seconds: note.end_seconds,
    })
  }
  let bytes = @render.wav(table, notes, {
    ..@render.defaults(),
    sample_rate: 24000,
    channels: 1,
  })
  let pcm = @wav.decode(bytes)
  assert_eq(pcm.channels, 1)
  assert_eq(pcm.sample_rate, 24000)
  assert_true(pcm.peak() < 1.0)
  for i, degree in steps {
    let segment = roundtrip.segments[i]
    assert_eq(segment.start_tick, i * 96)
    assert_eq(segment.stop_tick, (i + 1) * 96)
    assert_eq(segment.velocity, 90)
    let key = notes[i].key
    // The two KBMs disagree on the last key before the next period.
    let want = @pitch.midi_to_frequency_edo(69 + degree, divisions=31)
    let direct = @pitch.midi_to_frequency_edo(key, divisions=31)
    let heard = measure(pcm, i)
    let target = table[key].unwrap()
    let bend_error = @pitch.ratio_to_cents(segment.hz / want).abs()
    assert_true((target - want).abs() < 0.00001)
    assert_true((heard - want).abs() < 0.02)
    assert_true(bend_error < 0.013)
    println(
      "NOTE \{label} \{key} \{degree} \{direct} \{target} \{segment.hz} \{heard}",
    )
  }
}

///|
test "use the same scale with different assignments of the G-sharp key" {
  let song = @smf.parse(phrase())
  assert_eq(song.format, 0)
  assert_eq(song.ppqn, 96)
  let scale = @kt.parse_scl(surge_scale)
  let surge = @kt.tuning_table(scale, @kt.parse_kbm(surge_map))
  let studio = @kt.tuning_table(scale, @kt.parse_kbm(studio_map))
  audition(song, surge, "surge", [0, 3, 29, 31])
  audition(song, studio, "studio", [0, 3, 28, 31])
  let bent = @smf.parse(phrase(bent=true))
  let refusal = try {
    ignore(@score.retune(bent, surge))
    ""
  } catch {
    e => e.describe()
  }
  assert_true(refusal.contains("noncenter pitch bend"))
  let relaxed = @score.retune(bent, surge, options={
    ..@score.defaults(),
    simplify: true,
  })
  assert_eq(relaxed.summary.removed_messages, 1)
  assert_eq(relaxed.summary.sent_notes, 4)
}
