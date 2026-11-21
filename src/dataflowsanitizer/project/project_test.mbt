///|
test "source files are recognised" {
  assert_true(@project.is_source_file("app.mbt"))
  assert_true(@project.is_source_file("a/b/app.mbt"))
  assert_false(@project.is_source_file("app_test.mbt"))
  assert_false(@project.is_source_file("app.txt"))
  assert_true(@project.is_test_file("app_test.mbt"))
  assert_false(@project.is_test_file("app.mbt"))
}

///|
test "the package of a file is the name of its directory" {
  assert_eq(@project.package_of("root", "root/app/app.mbt"), "app")
  assert_eq(@project.package_of("root", "root/app/sub/app.mbt"), "app.sub")
  assert_eq(@project.package_of("root", "root/app.mbt"), "root")
}

///|
test "the base name of a path is its last segment" {
  assert_eq(@project.base_name("a/b/c.mbt"), "c.mbt")
  assert_eq(@project.base_name("c.mbt"), "c.mbt")
  assert_eq(@project.base_name("a/b/"), "b")
}

///|
test "the parent of a path is its directory" {
  assert_eq(@project.parent_of("a/b/c.mbt"), "a/b")
  assert_eq(@project.parent_of("c.mbt"), "")
}

///|
test "a project is loaded from a directory" {
  let project = @project.load("test/fixtures/vulnerable")
  assert_eq(project.errors.length(), 0)
  assert_eq(project.units.length(), 1)
  assert_eq(project.units[0].pkg, "vulnerable")
  assert_true(project.units[0].file.has_suffix("app.mbt"))
}
