///|
fn block(inst : @adapter.Instrument, out : Buffer, count : Int32) -> Unit raise {
  let mut left = count
  while left > 0 {
    let n = left.min(256)
    let (l, r) = inst.render(n)
    for i = 0; i < n; i = i + 1 {
      out.write_uint16_le(
        (l[i].clamp(min=-1.0, max=1.0) * 32767.0).to_int().to_uint16(),
      )
      out.write_uint16_le(
        (r[i].clamp(min=-1.0, max=1.0) * 32767.0).to_int().to_uint16(),
      )
    }
    left -= n
  }
}

///|
/// Four isolated notes followed by a chord. No upstream synth source changes.
#export_name("render_moonsynth")
pub fn render_moonsynth(scl : String, kbm : String, use_map : Bool) -> Bytes {
  try {
    let scale = @kt.parse_scl(scl)
    let map = if use_map { @kt.parse_kbm(kbm) } else { @kt.default_mapping() }
    let inst = @adapter.instrument(@kt.tuning_table(scale, map), 24000, 3)
    let wav = Buffer()
    wav.write_bytesview(@audio.pcm_header(5 * 18000, 2, 24000))
    for key in [69, 70, 71, 69] {
      ignore(inst.note_on(key, 100))
      block(inst, wav, 14400)
      inst.note_off(key)
      block(inst, wav, 3600)
    }
    for key in [69, 70, 71] {
      ignore(inst.note_on(key, 85))
    }
    block(inst, wav, 14400)
    for key in [69, 70, 71] {
      inst.note_off(key)
    }
    block(inst, wav, 3600)
    wav.to_bytes()
  } catch {
    _ => b""
  }
}
