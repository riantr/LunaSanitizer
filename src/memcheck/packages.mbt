///|
/// | Whether a directory entry is never part of the target module's packages.
///
/// | `_build` holds build output, `.mooncakes` and `.repos` hold fetched
/// | dependencies, `.git` and `node_modules` are not MoonBit source. Any
/// | other hidden directory (a leading `.`) is tool state as well.
pub fn skipped_directory(name : String) -> Bool {
  name.has_prefix(".") ||
  name == "_build" ||
  name == "node_modules" ||
  name == ".git"
}

///|
/// | Whether a directory is the root of a module or workspace of its own.
///
/// | A nested `moon.mod` or `moon.work` starts another module: it is not a
/// | package of the target module and `moon test --package` from the target
/// | root cannot name it. The QA workspace (`qa/moon.work` plus
/// | `qa/memsafety/moon.mod`) is excluded by this rule, and so is any
/// | vendored module.
fn is_nested_module(directory : String) -> Bool {
  @fs.path_exists(directory + "/moon.mod") ||
  @fs.path_exists(directory + "/moon.work")
}

///|
/// | Every package directory of the module at `root`.
///
/// | A package is a directory that holds a `moon.pkg`. The root package is
/// | named `"."` and comes first; every other package is a path relative to
/// | the root with `/` separators, sorted. Build output, dependency caches,
/// | hidden directories and nested modules are skipped.
pub fn find_packages(root : String) -> Array[String] {
  let base = @project.normalize_root(root)
  let found : Array[String] = []
  if @fs.path_exists(base + "/moon.pkg") {
    found.push(".")
  }
  walk_packages(base, "", found)
  sort_strings(found)
  found
}

///|
fn walk_packages(
  base : String,
  relative : String,
  found : Array[String],
) -> Unit {
  let directory = if relative == "" { base } else { base + "/" + relative }
  if !@fs.path_exists(directory) {
    return
  }
  let entries = match (Some(@fs.read_dir(directory)) catch { _ => None }) {
    Some(list) => list
    None => return
  }
  for name in entries {
    if skipped_directory(name) {
      continue
    }
    let child_relative = if relative == "" {
      name
    } else {
      relative + "/" + name
    }
    let child = base + "/" + child_relative
    let is_directory = match (Some(@fs.is_dir(child)) catch { _ => None }) {
      Some(value) => value
      None => false
    }
    if !is_directory {
      continue
    }
    if is_nested_module(child) {
      continue
    }
    if @fs.path_exists(child + "/moon.pkg") {
      found.push(child_relative)
    }
    walk_packages(base, child_relative, found)
  }
}

///|
/// | In-place sort of strings, so the package order does not depend on the
/// | order the file system lists a directory in.
fn sort_strings(items : Array[String]) -> Unit {
  let n = items.length()
  let mut i = 1
  while i < n {
    let current = items[i]
    let mut j = i - 1
    while j >= 0 && compare_strings(items[j], current) > 0 {
      items[j + 1] = items[j]
      j = j - 1
    }
    items[j + 1] = current
    i = i + 1
  }
}

///|
fn compare_strings(a : String, b : String) -> Int32 {
  let limit = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < limit {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca != cb {
      return ca - cb
    }
    i = i + 1
  }
  a.length() - b.length()
}

///|
/// | The root path in the canonical form the reports print it in: forward
/// | slashes and no trailing separator.
pub fn normalize_root(root : String) -> String {
  @project.normalize_root(root)
}

///|
/// | Whether the directory is the root of a MoonBit module.
pub fn has_module(root : String) -> Bool {
  @fs.path_exists(@project.normalize_root(root) + "/moon.mod")
}
