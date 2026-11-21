///|
#callsite(autofill(loc))
fn here(loc~ : SourceLoc) -> Loc {
  Loc::from_source(loc)
}

///|
fn stripped(file : String, n : Int32) -> String {
  Loc::make(file, 7, 3).strip_path_components(n).to_string()
}

///|
fn repr_is_invalid(repr : String) -> Bool {
  match Loc::parse_repr(repr) {
    None => true
    Some(_) => false
  }
}

///|
fn text_is_invalid(text : String) -> Bool {
  match Loc::parse(text) {
    None => true
    Some(_) => false
  }
}

///|
test "Loc renders as file:line:column" {
  assert_eq(Loc::make("src/demo.c", 10, 5).to_string(), "src/demo.c:10:5")
  assert_eq(Loc::unknown().to_string(), "<unknown>:0:0")
  assert_eq(Loc::make("a.c", 1, 2).module_name, "")
}

///|
test "parse_repr reads MoonBit's file:sl:sc-el:ec@module form" {
  let loc = match Loc::parse_repr("src/demo.mbt:10:5-10:9@ubsan/ubsan") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(loc.file, "src/demo.mbt")
  assert_eq(loc.line, 10)
  assert_eq(loc.column, 5)
  assert_eq(loc.module_name, "ubsan/ubsan")
  let nested = match Loc::parse_repr("demo.mbt:1:2-3:4@mod:extra") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(nested.to_string(), "demo.mbt:1:2")
  assert_eq(nested.module_name, "mod:extra")
}

///|
test "parse_repr works without a module suffix" {
  let loc = match Loc::parse_repr("demo.mbt:3:1-4:2") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(loc.to_string(), "demo.mbt:3:1")
  assert_eq(loc.module_name, "")
}

///|
test "parse_repr keeps Windows drive letters and hyphenated directories" {
  let loc = match
    Loc::parse_repr("D:/src/my-proj/demo.mbt:10:5-10:9@ubsan/ubsan") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(loc.file, "D:/src/my-proj/demo.mbt")
  assert_eq(loc.line, 10)
  assert_eq(loc.column, 5)
}

///|
test "parse_repr rejects malformed representations" {
  for
    repr in [
      "", "demo.mbt", "demo.mbt:1:2", "demo.mbt:1:2-3", "demo.mbt:1:2-3:x", "demo.mbt:a:b-c:d",
      "demo.mbt:1:2-3:4:5", "demo.mbt:-1:2-3:4",
    ] {
    assert_eq(repr_is_invalid(repr), true)
  }
}

///|
test "parse reads a plain file:line:column" {
  let loc = match Loc::parse("src/demo.c:10:5") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(loc.to_string(), "src/demo.c:10:5")
  assert_eq(loc.module_name, "")
  let win = match Loc::parse("D:/a/b.c:10:5") {
    Some(l) => l
    None => Loc::unknown()
  }
  assert_eq(win.file, "D:/a/b.c")
  assert_eq(win.line, 10)
  assert_eq(win.column, 5)
}

///|
test "parse rejects malformed locations" {
  for text in ["", "demo.c", "demo.c:1", "demo.c:a:b", "demo.c:1:"] {
    assert_eq(text_is_invalid(text), true)
  }
}

///|
test "positive strip_path_components drops leading components" {
  assert_eq(stripped("src/foo/bar.c", 0), "src/foo/bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", 1), "foo/bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", 2), "bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", 3), ":7:3")
  assert_eq(stripped("src/foo/bar.c", 99), ":7:3")
}

///|
test "negative strip_path_components keeps trailing components" {
  assert_eq(stripped("src/foo/bar.c", -1), "bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", -2), "foo/bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", -3), "src/foo/bar.c:7:3")
  assert_eq(stripped("src/foo/bar.c", -99), "src/foo/bar.c:7:3")
}

///|
test "strip_path_components understands backslashes" {
  assert_eq(stripped("D:\\src\\demo.c", 1), "src/demo.c:7:3")
  assert_eq(stripped("D:\\src\\demo.c", -1), "demo.c:7:3")
  assert_eq(stripped("src\\foo/bar.c", 1), "foo/bar.c:7:3")
}

///|
test "strip_path_components preserves line, column and module" {
  let loc = Loc::{
    file: "src/foo/bar.c",
    line: 12,
    column: 34,
    module_name: "ubsan/ubsan",
  }
  let out = loc.strip_path_components(1)
  assert_eq(out.file, "foo/bar.c")
  assert_eq(out.line, 12)
  assert_eq(out.column, 34)
  assert_eq(out.module_name, "ubsan/ubsan")
}

///|
test "from_source captures the real call site" {
  let a = here()
  assert_eq(a.file.has_suffix("loc_wbtest.mbt"), true)
  assert_eq(a.line > 0, true)
  assert_eq(a.column > 0, true)
  let b = here()
  assert_eq(b.line > a.line, true)
  assert_eq(b.file, a.file)
}
