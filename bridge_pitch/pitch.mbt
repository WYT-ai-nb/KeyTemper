///|
/// Empty scale text selects 12-TET A4=440 when no mapping is requested.
#export_name("pitch_segments")
pub fn pitch_segments(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
  include_drums : Bool,
) -> String {
  try {
    let song = @smf.parse(data)
    let hz = if scl.is_empty() && !use_map {
      @smf.equal_tempered_hz()
    } else {
      let scale = @kt.parse_scl(scl)
      let map = if use_map { @kt.parse_kbm(kbm) } else { @kt.default_mapping() }
      @kt.tuning_table(scale, map)
    }
    let track = @smf.pitch_track(song, hz, include_drums~)
    let rows : Array[Json] = []
    for s in track.segments {
      rows.push({
        "noteIndex": Json(s.note_index),
        "track": Json(s.track),
        "channel": Json(s.channel),
        "key": Json(s.key),
        "velocity": Json(s.velocity),
        "program": Json(s.program),
        "startTick": Json(s.start_tick),
        "stopTick": Json(s.stop_tick),
        "startSeconds": Json(s.start_seconds),
        "stopSeconds": Json(s.stop_seconds),
        "baseHz": Json(s.base_hz),
        "offsetSemitones": Json(s.offset_semitones),
        "hz": Json(s.hz),
      })
    }
    (
      {
        "segments": Json(rows),
        "skippedUnmapped": Json(track.skipped_unmapped),
        "skippedPercussion": Json(track.skipped_percussion),
        "zeroDurationNotes": Json(track.zero_duration_notes),
        "sysexEvents": Json(track.sysex_events),
        "unhandledDataChanges": Json(track.unhandled_data_changes),
        "durationSeconds": Json(track.duration_seconds),
      } : Json).stringify()
  } catch {
    @smf.InvalidMidi(at, message) =>
      ({ "error": Json(message), "byteOffset": Json(at) } : Json).stringify()
    @kt.Invalid(line, message) =>
      ({ "error": Json(message), "line": Json(line) } : Json).stringify()
    @kt.UnusableTuning(message) =>
      ({ "error": Json(message) } : Json).stringify()
    _ => ({ "error": "pitch projection failed" } : Json).stringify()
  }
}
