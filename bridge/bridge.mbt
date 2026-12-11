///|
#export_name("tune_json")
pub fn tune_json(scl : String, kbm : String, use_map : Bool) -> String {
  try {
    let scale = @kt.parse_scl(scl)
    let mapping = if use_map {
      @kt.parse_kbm(kbm)
    } else {
      @kt.default_mapping()
    }
    let notes = @kt.tuning_table(scale, mapping)
    let rows : Array[Json] = []
    for i in 0..<notes.length() {
      match notes[i] {
        Some(f) => rows.push(Json(f))
        None => rows.push(Json::null())
      }
    }
    (
      {
        "description": Json(scale.description),
        "steps": Json(scale.cents.length()),
        "referenceMidi": Json(mapping.reference_midi),
        "referenceHz": Json(mapping.reference_hz),
        "firstMidi": Json(mapping.first_midi),
        "lastMidi": Json(mapping.last_midi),
        "periodCents": Json(scale.cents[scale.cents.length() - 1]),
        "hz": Json(rows),
      } : Json).stringify()
  } catch {
    @kt.Invalid(line, message) =>
      ({ "error": Json(message), "line": Json(line) } : Json).stringify()
    @kt.UnusableTuning(message) =>
      ({ "error": Json(message) } : Json).stringify()
    _ => ({ "error": "unable to calculate tuning" } : Json).stringify()
  }
}
