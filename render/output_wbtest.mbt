///|
test "scheduled triggers differ from rendered signal" {
  let notes = [event(69, 0.0, 0.1), event(69, 0.0, 0.1)]
  let config = { ..defaults(), polyphony: 1, }
  let (bytes, stat) = wav_with_stats(tune(), notes, config)
  assert_eq(stat.sounding_notes, 2)
  assert_eq(stat.stolen_voices, 1)
  assert_eq(stat.contributing_notes, 1)
  let pcm = open_pcm(bytes)
  let mut seen = 0
  for c in 0..<pcm.channels {
    for i in 0..<pcm.frames {
      if pcm.sample(i, c) != 0 {
        seen += 1
      }
    }
  }
  assert_true(seen > 0)
  assert_eq(stat.nonzero_samples, seen)
  let (_, mute) = wav_with_stats(tune(), notes, { ..config, gain: 0.0, })
  assert_eq(mute.contributing_notes, 0)
  assert_eq(mute.nonzero_samples, 0)
  let (_, high) = wav_with_stats(Array::make(128, Some(4000.0)), notes, {
    ..config,
    sample_rate: 8000,
  })
  assert_eq(high.out_of_band_notes, 2)
  assert_eq(high.contributing_notes, 0)
}
