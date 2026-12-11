///|
test "stems split repeated unisons while preserving the original end tick" {
  let track : Array[@smf.Event] = [
    { tick: 0, message: Meta(0x51, b"\x07\xa1\x20"), },
  ]
  for _ in 0..<16 {
    track.push({ tick: 1, message: Channel(0x90, 69, 90), })
  }
  for _ in 0..<16 {
    track.push({ tick: 48, message: Channel(0x80, 69, 0), })
  }
  track.push({ tick: 96, message: Meta(0x2f, b""), })
  let song : @smf.Song = { format: 0, ppqn: 96, tracks: [track], }
  let stems = retune_stems(song, Array::make(128, Some(440.0)))
  assert_eq(stems.length(), 2)
  assert_eq(stems[0].part, 1)
  assert_eq(stems[1].part, 2)
  assert_eq(stems[0].arrangement.summary.sent_notes, 15)
  assert_eq(stems[1].arrangement.summary.sent_notes, 1)
  for stem in stems {
    let perf = @smf.performance(stem.arrangement.song)
    assert_eq(perf.end_tick, 96)
    for note in perf.notes {
      assert_eq(note.start_tick, 1)
      assert_eq(note.end_tick, 48)
    }
  }
}
