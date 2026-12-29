///|
extern "js" fn render_failure(message : String) -> Rendered =
  #| message => { throw new Error(message); }

///|
fn bad_field(field : String) -> @audio.RenderError {
  @audio.BadRender("invalid score field " + field)
}

///|
fn number(
  m : Map[String, Json],
  name : String,
  fallback : Double?,
) -> Double raise @audio.RenderError {
  match m.get(name) {
    Some(Number(x, ..)) => x
    None =>
      match fallback {
        Some(x) => x
        None => raise bad_field(name)
      }
    _ => raise bad_field(name)
  }
}

///|
fn integer(
  m : Map[String, Json],
  name : String,
  fallback : Double?,
) -> Int32 raise @audio.RenderError {
  let f = number(m, name, fallback)
  guard !f.is_inf() &&
    !f.is_nan() &&
    f >= -2147483648.0 &&
    f <= 2147483647.0 &&
    f.to_int().to_double() == f else {
    raise bad_field(name)
  }
  f.to_int()
}

///|
/// RC3 switches to an iterative parser at its depth threshold. Keep the
/// original 12-container input limit before allocating the parsed score.
/// The JSON parser still validates syntax, escapes and duplicate keys.
fn check_score_depth(text : String) -> Unit raise @audio.RenderError {
  let mut depth = 0
  let mut quoted = false
  let mut escaped = false
  for ch in text {
    if escaped {
      escaped = false
    } else if quoted && ch == '\\' {
      escaped = true
    } else if ch == '"' {
      quoted = !quoted
    } else if !quoted {
      match ch {
        '[' | '{' => {
          depth += 1
          if depth > 12 {
            raise @audio.BadRender("malformed or duplicate-key score JSON")
          }
        }
        ']' | '}' => depth -= 1
        _ => ()
      }
    }
  }
}

///|
fn read_score(
  text : String,
) -> (Array[@audio.Note], @audio.Config, Double) raise {
  guard text.length() <= 8 * 1024 * 1024 else {
    raise @audio.BadRender("score JSON exceeds 8 MiB text limit")
  }
  check_score_depth(text)
  guard @json.parse(text, reject_duplicate_keys=true) is Object(o) else {
    raise @audio.BadRender("score must be an object")
  }
  guard o.get("notes") is Some(Array(a)) else { raise bad_field("notes") }
  guard a.length() <= 200000 else {
    raise @audio.BadRender("score exceeds note limit")
  }
  let notes : Array[@audio.Note] = []
  for row in a {
    guard row is Object(fields) else { raise bad_field("note") }
    notes.push({
      key: integer(fields, "key", None),
      velocity: integer(fields, "velocity", None),
      start_seconds: number(fields, "start_seconds", None),
      end_seconds: number(fields, "end_seconds", None),
      pan: number(fields, "pan", Some(0.0)),
    })
  }
  let d = @audio.defaults()
  let wave : @audio.Wave = match o.get("wave") {
    None | Some(String("sine")) => Sine
    Some(String("triangle")) => Triangle
    Some(String("square")) => Square
    Some(String("saw")) => Saw
    _ => raise bad_field("wave")
  }
  let config : @audio.Config = {
    sample_rate: integer(o, "sample_rate", Some(d.sample_rate.to_double())),
    channels: integer(o, "channels", Some(d.channels.to_double())),
    polyphony: integer(o, "polyphony", Some(d.polyphony.to_double())),
    gain: number(o, "gain", Some(d.gain)),
    wave,
    envelope: {
      attack: number(o, "attack", Some(d.envelope.attack)),
      decay: number(o, "decay", Some(d.envelope.decay)),
      sustain: number(o, "sustain", Some(d.envelope.sustain)),
      release: number(o, "release", Some(d.envelope.release)),
    },
  }
  (notes, config, number(o, "duration_seconds", Some(0.0)))
}

///|
#external
pub type Rendered

///|
extern "js" fn packed(data : Bytes, report : String) -> Rendered =
  #| (bytes, report) => ({bytes, stats: JSON.parse(report)})

///|
extern "js" fn unpack_data(result : Rendered) -> Bytes =
  #| result => result.bytes

///|
#export_name("render_wav")
pub fn render_wav(
  scl : String,
  kbm : String,
  use_map : Bool,
  score_json : String,
) -> Bytes {
  unpack_data(render_detailed(scl, kbm, use_map, score_json))
}

///|
#export_name("render_detailed")
pub fn render_detailed(
  scl : String,
  kbm : String,
  use_map : Bool,
  score_json : String,
) -> Rendered {
  try {
    let scale = @kt.parse_scl(scl)
    let map = if use_map { @kt.parse_kbm(kbm) } else { @kt.default_mapping() }
    let table = @kt.tuning_table(scale, map)
    let (notes, config, duration_seconds) = read_score(score_json)
    let (audio, st) = @audio.wav_with_stats(
      table,
      notes,
      config,
      duration_seconds~,
    )
    let report : Json = {
      "scheduled_notes": Json(st.sounding_notes),
      "contributing_notes": Json(st.contributing_notes),
      "nonzero_samples": Json(st.nonzero_samples),
      "out_of_band_notes": Json(st.out_of_band_notes),
      "zero_length_notes": Json(st.zero_length_notes),
      "stolen_voices": Json(st.stolen_voices),
      "peak_voices": Json(st.peak_voices),
      "clipped_samples": Json(st.clipped_samples),
      "peak": Json(st.peak),
      "frames": Json(st.frames),
      "sample_rate": Json(config.sample_rate),
      "channels": Json(config.channels),
    }
    packed(audio, report.stringify())
  } catch {
    @kt.Invalid(line, s) =>
      render_failure("Tuning line " + line.to_string() + ": " + s)
    @kt.UnusableTuning(s) => render_failure(s)
    @audio.BadRender(s) => render_failure(s)
    _ => render_failure("malformed or duplicate-key score JSON")
  }
}
