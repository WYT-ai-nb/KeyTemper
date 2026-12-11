///|
#external
pub type StemFiles

///|
extern "js" fn stem_result(
  report : String,
  data : FixedArray[Bytes],
) -> StemFiles =
  #| (report, data) => ({report: JSON.parse(report), data})

///|
extern "js" fn stem_failure(message : String) -> StemFiles =
  #| message => {throw new Error(message);}

///|
#export_name("stem_files")
pub fn stem_files(
  data : Bytes,
  scl : String,
  kbm : String,
  use_map : Bool,
  span : Int32,
  drums : String,
  simple : Bool,
  fixed : Bool,
  shift : Int32,
) -> StemFiles {
  try {
    let song = @smf.parse(data)
    let options = option(span, drums, simple, fixed, shift)
    let stems = @score.retune_stems(song, freqs(scl, kbm, use_map), options~)
    let files : Array[Bytes] = []
    let entries : Array[Json] = []
    let mut total = 0
    for stem in stems {
      let a = stem.arrangement
      let file = @smf.encode(a.song, running_status=true)
      total += file.length()
      guard total <= 64 * 1024 * 1024 else {
        raise @score.CannotArrange("stem files exceed 64 MiB output limit")
      }
      files.push(file)
      let ch = stem.source_channel + 1
      let prefix = if ch < 10 { "ch0" } else { "ch" }
      let suffix = if stem.part == 1 {
        ""
      } else if stem.part < 10 {
        "-0" + stem.part.to_string()
      } else {
        "-" + stem.part.to_string()
      }
      entries.push({
        "part": Json(stem.part),
        "source_channel": Json(ch),
        "file": Json(prefix + ch.to_string() + suffix + ".mid"),
        "summary": summary(a.summary),
      })
    }
    let report : Json = {
      "ppqn": Json(song.ppqn),
      "requires_independent_receivers": Json(true),
      "simplify": Json(simple),
      "stems": Json(entries),
    }
    stem_result(
      report.stringify(),
      FixedArray::makei(files.length(), i => files[i]),
    )
  } catch {
    e => stem_failure(problem(e))
  }
}
