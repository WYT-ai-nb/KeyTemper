///|
/// MTS has a physical pitch range. An unmapped Scala key and a mapped key
/// below that range require different decisions during export.
pub(all) enum IssueKind {
  BelowRange
  AboveRange
  NonFiniteOrNonPositive
}

///|
pub struct RangeIssue {
  key : Int32
  kind : IssueKind
}

///|
pub struct Preflight {
  mapped : Int32
  source_holes : Int32
  encodable : Int32
  minimum_hz : Double
  maximum_hz : Double
  issues : Array[RangeIssue]
}

///|
pub fn preflight(hz : Array[Double?]) -> Preflight raise MtsError {
  guard hz.length() == 128 else { raise InvalidMts("expected 128 pitches") }
  let min = pitch_from_units(0).hz()
  let max = pitch_from_units(2097150).hz()
  let mut mapped = 0
  let issues = []
  for key in 0..<128 {
    if hz[key] is Some(f) {
      mapped += 1
      if !(f > 0) || f.is_inf() {
        issues.push({ key, kind: NonFiniteOrNonPositive, })
      } else {
        ignore(pitch_from_hz(f)) catch {
          InvalidMts(_) =>
            issues.push({
              key,
              kind: if f < min {
                BelowRange
              } else {
                AboveRange
              },
            })
          e => raise e
        }
      }
    }
  }
  {
    mapped,
    source_holes: 128 - mapped,
    encodable: mapped - issues.length(),
    minimum_hz: min,
    maximum_hz: max,
    issues,
  }
}

///|
pub struct Projection {
  hz : Array[Double?]
  preserved_holes : Int32
  skipped_keys : Array[Int32]
}

///|
/// Deliberate loss policy: preserve the receiving instrument's existing
/// pitches on out-of-range keys. Invalid numbers are always an error.
pub fn project_table(
  hz : Array[Double?],
  skip_out_of_range : Bool,
) -> Projection raise MtsError {
  let check = preflight(hz)
  let skipped = []
  let result = hz.copy()
  for issue in check.issues {
    if issue.kind is NonFiniteOrNonPositive {
      raise InvalidMts("invalid frequency at MIDI " + issue.key.to_string())
    }
    guard skip_out_of_range else {
      raise InvalidMts(
        "unrepresentable MIDI key " +
        issue.key.to_string() +
        "; explicit skip required",
      )
    }
    result[issue.key] = None
    skipped.push(issue.key)
  }
  { hz: result, skipped_keys: skipped, preserved_holes: check.source_holes, }
}
