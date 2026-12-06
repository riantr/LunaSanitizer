///|
/// | A file the parser rejects is reported with the position of the problem.
///
/// | The position is what makes the report usable: the parser rejects every
/// | token it cannot make sense of, so one unsupported construct produces a
/// | whole cascade of messages. The first position is the one that names the
/// | real problem, and the rest sit after it.
test "a parse error carries the line and the column of the problem" {
  let project = @project.load("test/fixtures/unparsable")
  assert_eq(project.errors.length(), 1)
  let error = project.errors[0]
  // `test/fixtures/unparsable/app.mbt` has its broken `let` on line 5 and
  // the offending `=` sits at column 7. Only the position is asserted: the
  // wording of the message belongs to the parser and may change.
  assert_true(error.has_prefix("test/fixtures/unparsable/app.mbt:5:7: "))
}

///|
/// | A file the parser could not read in full is counted as not covered.
test "a file that fails to parse is not counted as covered" {
  let project = @project.load("test/fixtures/unparsable")
  assert_eq(project.total(), 1)
  assert_eq(project.parsed(), 0)
  assert_eq(project.incomplete(), 1)
  assert_eq(project.failed.length(), 1)
  // The parser recovers, so the part it understood is still analyzed.
  assert_eq(project.units.length(), 1)
}

///|
/// | A project whose files all parse is covered in full.
test "a project that parses in full is covered" {
  let project = @project.load("test/fixtures/vulnerable")
  assert_eq(project.errors.length(), 0)
  assert_eq(project.total(), 1)
  assert_eq(project.parsed(), 1)
  assert_eq(project.incomplete(), 0)
}

///|
/// | The root path is canonicalised, so the printed paths never mix the two
/// | separators.
test "the root path is normalised" {
  assert_eq(@project.normalize_root("a\\b\\c"), "a/b/c")
  assert_eq(@project.normalize_root("a/b/c"), "a/b/c")
  assert_eq(@project.normalize_root("a/b/c/"), "a/b/c")
  assert_eq(@project.normalize_root("C:\\work\\p"), "C:/work/p")
  assert_eq(@project.normalize_root("C:\\"), "C:/")
  assert_eq(@project.normalize_root("/"), "/")
}
