///|
fn int_or_null(v : Int32?) -> Json {
  match v {
    Some(x) => Json(x)
    None => Json::null()
  }
}

///|
fn hz_or_null(v : Double?) -> Json {
  match v {
    Some(x) => Json(x)
    None => Json::null()
  }
}

///|
extern "js" fn inspect_failure(message : String) -> String =
  #| message => { throw new Error(message); }

///|
#export_name("wav_info")
pub fn wav_info(bytes : Bytes, first : Int32, count : Int32) -> String {
  try {
    let w = @audio.open_pcm(bytes)
    let chunks : Array[Json] = []
    for c in 0..<w.channels {
      let m = w.levels(first, count, c)
      chunks.push({
        "channel": Json(c),
        "count": Json(m.count),
        "minimum": int_or_null(m.minimum),
        "maximum": int_or_null(m.maximum),
        "peak_frame": int_or_null(m.peak_frame),
        "mean": Json(m.mean),
        "rms": Json(m.rms),
        "peak": Json(m.peak),
        "dc_removed_rms": Json(m.dc_removed_rms),
        "rail_hits": Json(m.rail_hits),
      })
    }
    (
      {
        "frames": Json(w.frames),
        "sample_rate": Json(w.sample_rate),
        "channels": Json(w.channels),
        "extensible": Json(w.extensible),
        "ancillary_chunks": Json(w.ancillary_chunks),
        "first": Json(first),
        "levels": Json(chunks),
      } : Json).stringify()
  } catch {
    @audio.BadRender(s) => inspect_failure(s)
  }
}

///|
#export_name("wav_tone")
pub fn wav_tone(
  bytes : Bytes,
  first : Int32,
  count : Int32,
  channel : Int32,
  lo : Double,
  hi : Double,
) -> String {
  try {
    let w = @audio.open_pcm(bytes)
    let m = w.tone(first, count, channel, lo, hi)
    (
      {
        "status": Json(m.status),
        "hz": hz_or_null(m.hz),
        "periodicity": Json(m.periodicity),
        "first_used": Json(m.first_used),
        "frames_used": Json(m.frames_used),
        "rms_ac": Json(m.rms_ac),
      } : Json).stringify()
  } catch {
    @audio.BadRender(s) => inspect_failure(s)
  }
}
