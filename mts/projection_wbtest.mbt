///|
test "explicit range policy retains holes and never clips or silently accepts invalid data" {
  let input = standard_hz()
  input[90] = Some(2.0)
  input[101] = Some(50000.0)
  input[65] = None
  let report = preflight(input)
  assert_eq(report.source_holes, 1)
  assert_eq(report.encodable, 125)
  assert_eq(report.issues.length(), 2)
  assert_true(report.issues[0].kind is BelowRange)
  assert_true(report.issues[1].kind is AboveRange)
  assert_true(expect_error(() => ignore(project_table(input, false))))
  let resolved = project_table(input, true)
  assert_eq(resolved.skipped_keys, [90, 101])
  assert_eq(resolved.preserved_holes, 1)
  assert_eq(resolved.hz[90], None)
  assert_eq(input[90], Some(2.0))
  input[101] = Some(-1.0)
  assert_true(preflight(input).issues[1].kind is NonFiniteOrNonPositive)
  assert_true(expect_error(() => ignore(project_table(input, true))))
}
