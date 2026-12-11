///|
#export_name("csv_pair")
pub fn csv_pair(csv : String, title : String, anchor : Int32) -> String {
  try {
    let d = @kt.table_to_scala(
      @kt.read_table_csv(csv),
      title,
      preferred_anchor=anchor,
    )
    (
      {
        "scl": Json(d.scl),
        "kbm": Json(d.kbm),
        "anchor": Json(d.anchor),
        "max_error_cents": Json(d.max_error_cents),
      } : Json).stringify()
  } catch {
    e => failure(problem(e))
  }
}

///|
#export_name("division")
pub fn division(n : Int32, ratio : Double, title : String) -> String {
  @kt.write_scl(@kt.divide_period(n, ratio, title)) catch {
    e => failure(problem(e))
  }
}

///|
#export_name("rotate")
pub fn rotate(s : String, degree : Int32, title : String) -> String {
  @kt.write_scl(@kt.rotate_mode(@kt.parse_scl(s), degree, title)) catch {
    e => failure(problem(e))
  }
}

///|
#export_name("degree_subset")
pub fn degree_subset(s : String, degrees : String, title : String) -> String {
  try {
    let list : Array[Int32] = []
    for field in degrees.split(",") {
      if field.trim().length() > 0 {
        list.push(@string.parse_int(field.trim()))
      }
    }
    @kt.write_scl(@kt.select_degrees(@kt.parse_scl(s), list, title))
  } catch {
    e => failure(problem(e))
  }
}

///|
#export_name("anchor_kbm")
pub fn anchor_kbm(k : String, custom : Bool, n : Int32, hz : Double) -> String {
  @kt.write_kbm(
    @kt.anchor_map(
      if custom {
        @kt.parse_kbm(k)
      } else {
        @kt.default_mapping()
      },
      n,
      hz,
    ),
  ) catch {
    e => failure(problem(e))
  }
}

///|
#export_name("compare_csv")
pub fn compare_csv(a : String, b : String, tolerance : Double) -> String {
  try {
    let d = @kt.compare_tables(
      @kt.read_table_csv(a),
      @kt.read_table_csv(b),
      tolerance~,
    )
    let rows : Array[Json] = []
    for x in d.notes {
      rows.push({
        "key": Json(x.key),
        "before": maybe_double(x.before),
        "after": maybe_double(x.after),
        "cents": maybe_double(x.cents),
      })
    }
    (
      {
        "both_mapped": Json(d.common),
        "unchanged_within_tolerance": Json(d.same),
        "gained": Json(d.newly_mapped),
        "lost": Json(d.newly_silent),
        "rms_cents": maybe_double(d.rms_cents),
        "worst_key": maybe_int(d.largest_key),
        "notes": Json(rows),
      } : Json).stringify()
  } catch {
    e => failure(problem(e))
  }
}
