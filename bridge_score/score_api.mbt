///|
fn maybe_double(x : Double?) -> Json {
  match x {
    None => Json::null()
    Some(n) => Json(n)
  }
}

///|
fn maybe_int(x : Int32?) -> Json {
  match x {
    None => Json::null()
    Some(n) => Json(n)
  }
}

///|
extern "js" fn failure(s : String) -> String =
  #| s => {throw new Error(s);}

///|
extern "js" fn failure_bytes(s : String) -> Bytes =
  #| s => {throw new Error(s);}

///|
fn freqs(scl : String, kbm : String, use_map : Bool) -> Array[Double?] raise {
  let s = @kt.parse_scl(scl)
  @kt.tuning_table(
    s,
    if use_map {
      @kt.parse_kbm(kbm)
    } else {
      @kt.default_mapping()
    },
  )
}

///|
fn problem(e : Error) -> String {
  match e {
    @smf.InvalidMidi(at, why) =>
      if at >= 0 {
        "SMF byte " + at.to_string() + ": " + why
      } else {
        why
      }
    @score.CannotArrange(s) => s
    @kt.UnusableTuning(s) | @kt.BadExchange(s) => s
    @kt.Invalid(n, s) => "tuning line " + n.to_string() + ": " + s
    @bend.BadPitch(s) => s
    _ => e.to_string()
  }
}

///|
fn option(
  span : Int32,
  kind : String,
  simple : Bool,
  fixed : Bool,
  shift : Int32,
) -> @score.Options raise {
  let drum : @score.DrumMode = match kind {
    "keep" => Keep
    "omit" => Omit
    "tune" => Tune
    _ => raise @score.CannotArrange("drums must be keep/omit/tune")
  }
  {
    bend_span: span,
    drums: drum,
    simplify: simple,
    fixed_key: fixed,
    transpose: shift,
  }
}

///|
fn summary(s : @score.Summary) -> Json {
  {
    "input_notes": Json(s.input_notes),
    "sent_notes": Json(s.sent_notes),
    "drums": Json(s.drum_notes),
    "silent": Json(s.silent_notes),
    "zero_duration": Json(s.zero_duration_notes),
    "peak_voices": Json(s.peak_voices),
    "peak_channels": Json(s.peak_channels),
    "simplifications": Json(s.removed_messages),
    "worst_quantization_cents": Json(s.cents_error),
    "duration_seconds": Json(s.seconds),
  }
}

///|
#export_name("retuned_midi")
pub fn retuned_midi(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
  span : Int32,
  drums : String,
  simple : Bool,
  fixed : Bool,
  shift : Int32,
) -> Bytes {
  try {
    let song = @smf.parse(data)
    let result = @score.retune(
      song,
      freqs(scl, kbm, use_map),
      options=option(span, drums, simple, fixed, shift),
    )
    @smf.encode(result.song, running_status=true)
  } catch {
    e => failure_bytes(problem(e))
  }
}

///|
#export_name("retune_summary")
pub fn retune_summary(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
  span : Int32,
  drums : String,
  simple : Bool,
  fixed : Bool,
  shift : Int32,
) -> String {
  try {
    let a = @score.retune(
      @smf.parse(data),
      freqs(scl, kbm, use_map),
      options=option(span, drums, simple, fixed, shift),
    )
    summary(a.summary).stringify()
  } catch {
    e => failure(problem(e))
  }
}

///|
#export_name("score_json")
pub fn score_json(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
) -> String {
  try {
    let t = freqs(scl, kbm, use_map)
    let song = @smf.parse(data)
    let p = @score.profile(song, t)
    let bm = @smf.bar_map(song)
    let tm = @smf.tempo_map(song)
    let clock : Array[Json] = []
    for x in tm.points {
      clock.push({
        "tick": Json(x.tick),
        "us_quarter": Json(x.micros_per_quarter),
        "seconds": Json(tm.seconds_at_tick(x.tick)),
      })
    }
    let bars : Array[Json] = []
    for x in bm.points {
      bars.push({
        "tick": Json(x.tick),
        "bar": Json(x.first_bar.to_string()),
        "beats": Json(x.numerator),
        "denominator": Json(x.denominator),
      })
    }
    let pitches : Array[Json] = []
    for x in p.keys {
      pitches.push({
        "midi": Json(x.key),
        "attacks": Json(x.attacks),
        "sounding_seconds": Json(x.sounding_seconds),
        "key_down_ticks": Json(x.depressed_ticks.to_string()),
        "velocity_min": Json(x.min_velocity),
        "velocity_max": Json(x.max_velocity),
        "hz": maybe_double(x.target_hz),
      })
    }
    let parts : Array[Json] = []
    for x in p.channels {
      parts.push({
        "channel": Json(x.channel + 1),
        "attacks": Json(x.attacks),
        "silent": Json(x.silent),
        "low": maybe_int(x.low_key),
        "high": maybe_int(x.high_key),
        "sounding_seconds": Json(x.total_sounding_seconds),
      })
    }
    (
      {
        "duration_seconds": Json(p.duration),
        "ppqn": Json(song.ppqn),
        "format": Json(song.format),
        "tracks": Json(song.tracks.length()),
        "peak_mapped_notes": Json(p.max_polyphony),
        "unmatched_releases": Json(p.unmatched_releases),
        "closed_at_end": Json(p.unterminated_notes),
        "tempos": Json(clock),
        "meters": Json(bars),
        "keys": Json(pitches),
        "parts": Json(parts),
      } : Json).stringify()
  } catch {
    e => failure(problem(e))
  }
}

///|
#export_name("excerpt_json")
pub fn excerpt_json(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
  left : Double,
  right : Double,
  ch : Int32,
  drums : String,
  simple : Bool,
  shift : Int32,
) -> String {
  try {
    let song = @smf.parse(data)
    let opts = option(2, drums, simple, false, shift)
    let p = @score.excerpt(song, freqs(scl, kbm, use_map), {
      from_seconds: left,
      until_seconds: right,
      channel: if ch == 0 {
        None
      } else {
        Some(ch - 1)
      },
      drums: opts.drums,
      simplify: simple,
      semitones: shift,
    })
    let rows : Array[Json] = []
    for r in p.notes {
      rows.push({
        "key": Json(r.key),
        "start_seconds": Json(r.start_seconds),
        "end_seconds": Json(r.end_seconds),
        "pan": Json(r.pan),
        "velocity": Json(r.velocity),
        "track": Json(r.original_track),
        "source_channel": Json(r.original_channel + 1),
        "source_key": Json(r.original_key),
      })
    }
    (
      {
        "notes": Json(rows),
        "duration_seconds": Json(p.duration),
        "silent": Json(p.silent),
        "omitted_drums": Json(p.omitted_drums),
        "clipped_before": Json(p.clipped_before),
        "clipped_after": Json(p.clipped_after),
        "simplifications": Json(p.simplified_messages),
      } : Json).stringify()
  } catch {
    e => failure(problem(e))
  }
}

///|
#export_name("keyboard_bends")
pub fn keyboard_bends(
  scl : String,
  kbm : String,
  use_map : Bool,
  span : Int32,
  fixed : Bool,
) -> String {
  try {
    let t = freqs(scl, kbm, use_map)
    let report = @bend.capabilities(t, span, fixed_keys=fixed)
    let rows : Array[Json] = []
    for i in 0..<128 {
      match t[i] {
        None => rows.push({ "midi": Json(i), "status": "silent" })
        Some(hz) =>
          if report.outside.contains(i) {
            rows.push({ "midi": Json(i), "status": "outside", "hz": Json(hz) })
          } else {
            let p = if fixed {
              @bend.quantize(hz, span, fixed_base=i)
            } else {
              @bend.quantize(hz, span)
            }
            rows.push({
              "midi": Json(i),
              "status": "playable",
              "hz": Json(hz),
              "base": Json(p.base),
              "wheel": Json(p.wheel),
              "actual_hz": Json(p.realized_hz),
              "error_cents": Json(p.error_cents),
            })
          }
      }
    }
    (
      {
        "mapped": Json(report.mapped),
        "outside": Json(report.outside),
        "center": Json(report.center),
        "worst_cents": Json(report.worst_cents),
        "keys": Json(rows),
      } : Json).stringify()
  } catch {
    e => failure(problem(e))
  }
}
