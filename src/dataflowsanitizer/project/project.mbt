///|
/// | The types used by the project loader.
using @analysis {type CodeUnit}

///|
/// | A parsed project: the code units it is made of and the problems found
/// | while parsing it.
///
/// | The loader keeps three things apart on purpose:
/// |
/// | - `units` holds every file that could be read. A file the parser
/// |   rejected is still in there, because the parser recovers and returns
/// |   the part it understood; throwing that away would lose real coverage.
/// | - `failed` holds the files the parser could not read completely. They
/// |   are the reason a scan may not call itself clean.
/// | - `unreadable` holds the files that could not be read at all.
pub(all) struct Project {
  units : Array[CodeUnit]
  errors : Array[String]
  failed : Array[String]
  unreadable : Array[String]
}

///|
/// | The number of files the loader found in the tree.
pub fn Project::total(self : Project) -> Int32 {
  self.units.length() + self.unreadable.length()
}

///|
/// | The number of files that were parsed without a single error. These are
/// | the files the scan covered in full.
pub fn Project::parsed(self : Project) -> Int32 {
  self.units.length() - self.failed.length()
}

///|
/// | The number of files that were not covered in full: the ones the parser
/// | rejected and the ones that could not be read.
///
/// | A scan that did not cover every file must not report itself as clean,
/// | so this is the number that decides between "clean" and "incomplete".
pub fn Project::incomplete(self : Project) -> Int32 {
  self.total() - self.parsed()
}

///|
/// | Directories that are never part of a source tree.
///
/// `target` is deliberately not in this list: it is the build directory of
/// Cargo, not of MoonBit, whose output is `_build` and whose dependencies
/// are `.mooncakes`. A MoonBit package may be *named* `target` -- a
/// debugger names its debug target that way -- and skipping it hides real
/// code: `moonbit_pydbg/src/target` is a package with a `moon.pkg`, a
/// generated interface and a whitebox test.
pub fn skipped_directories() -> Array[String] {
  ["_build", ".mooncakes", ".git", "node_modules"]
}

///|
/// | Whether the file is a MoonBit source file.
pub fn is_source_file(path : String) -> Bool {
  path.has_suffix(".mbt") && !path.has_suffix("_test.mbt")
}

///|
/// | Whether the file is a MoonBit test file.
pub fn is_test_file(path : String) -> Bool {
  path.has_suffix("_test.mbt")
}

///|
/// | The root path in the canonical form the report prints it in: forward
/// | slashes and no trailing separator.
///
/// | The paths the walker builds are joined with `/`, so a root that still
/// | carried a `\` would make every printed path mix both separators. The
/// | canonical form also makes the report independent of how the caller
/// | spelled the path.
pub fn normalize_root(root : String) -> String {
  let slashed = root.replace_all(old="\\", new="/")
  if slashed.length() > 1 &&
    slashed.has_suffix("/") &&
    !slashed.has_suffix(":/") {
    trim_suffix(slashed, "/")
  } else {
    slashed
  }
}

///|
/// | Loads every source file of a directory tree and parses it.
pub fn load(root : String) -> Project {
  let units : Array[CodeUnit] = []
  let errors : Array[String] = []
  let failed : Array[String] = []
  let unreadable : Array[String] = []
  let base = normalize_root(root)
  let files = collect_files(base)
  for file in files {
    let content = match
      (Some(@fs.read_file_to_string(file)) catch { _ => None }) {
      Some(c) => c
      None => {
        errors.push("\{file}: cannot read the file")
        unreadable.push(file)
        continue
      }
    }
    let (impls, reports) = @parser.parse_string(content, name=file)
    if reports.is_empty() {
      units.push({ pkg: package_of(base, file), file, impls, })
    } else {
      for report in reports {
        errors.push(format_parse_error(report))
      }
      failed.push(file)
      // The parser recovers: it returns the part of the file it understood.
      // Keeping it is better than dropping the file, but the scan is no
      // longer covering the whole tree, and `failed` says so.
      units.push({ pkg: package_of(base, file), file, impls, })
    }
  }
  { units, errors, failed, unreadable, }
}

///|
/// | A parse error the way a compiler prints it: `file:line:column: message`.
///
/// | The line and the column are what makes the report actionable: a parser
/// | that rejects one construct tends to reject every token after it too,
/// | so the first position is the one that names the real problem.
fn format_parse_error(report : @basic.Report) -> String {
  let start = report.loc.start
  "\{start.fname}:\{start.lnum.to_int()}:\{start.column().to_int()}: \{report.msg}"
}

///|
/// | The name of the package a file belongs to: the name of the directory
/// | holding it, relative to the root of the project.
pub fn package_of(root : String, file : String) -> String {
  let directory = parent_of(file)
  if directory == root || directory == "" {
    base_name(root)
  } else {
    let relative = trim_prefix(directory, root)
    let trimmed = trim_prefix(relative, "/")
    if trimmed == "" {
      base_name(root)
    } else {
      trimmed.replace_all(old="/", new=".")
    }
  }
}

///|
/// | The name of the last segment of a path.
pub fn base_name(path : String) -> String {
  let trimmed = trim_suffix(path, "/")
  match trimmed.rev_find("/") {
    Some(index) => trimmed[index + 1:].to_owned()
    None => trimmed
  }
}

///|
/// | The directory holding a file.
pub fn parent_of(path : String) -> String {
  match path.rev_find("/") {
    Some(index) => path[:index].to_owned()
    None => ""
  }
}

///|
fn trim_prefix(text : String, prefix : String) -> String {
  if text.has_prefix(prefix) {
    text[prefix.length():].to_owned()
  } else {
    text
  }
}

///|
fn trim_suffix(text : String, suffix : String) -> String {
  if text.has_suffix(suffix) {
    text[:text.length() - suffix.length()].to_owned()
  } else {
    text
  }
}

///|
/// | Collects every MoonBit file of a directory tree.
pub fn collect_files(root : String) -> Array[String] {
  let files : Array[String] = []
  walk(root, files)
  files
}

///|
fn walk(directory : String, files : Array[String]) -> Unit {
  let entries = match (Some(@fs.read_dir(directory)) catch { _ => None }) {
    Some(list) => list
    None => return
  }
  for entry in entries {
    if skipped_directories().contains(entry) {
      continue
    }
    let path = if directory.has_suffix("/") {
      "\{directory}\{entry}"
    } else {
      "\{directory}/\{entry}"
    }
    let is_directory = match (Some(@fs.is_dir(path)) catch { _ => None }) {
      Some(value) => value
      None => false
    }
    if is_directory {
      walk(path, files)
    } else if is_source_file(path) || is_test_file(path) {
      files.push(path)
    }
  }
}
