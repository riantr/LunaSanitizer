///|
/// | The types used by the project loader.
using @analysis {type CodeUnit}

///|
/// | A parsed project: the code units it is made of and the problems found
/// while parsing it.
pub(all) struct Project {
  units : Array[CodeUnit]
  errors : Array[String]
}

///|
/// | Directories that are never part of a source tree.
pub fn skipped_directories() -> Array[String] {
  ["_build", ".mooncakes", ".git", "target", "node_modules"]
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
/// | Loads every source file of a directory tree and parses it.
pub fn load(root : String) -> Project {
  let units : Array[CodeUnit] = []
  let errors : Array[String] = []
  let files = collect_files(root)
  for file in files {
    let content = match
      (Some(@fs.read_file_to_string(file)) catch { _ => None }) {
      Some(c) => c
      None => {
        errors.push("cannot read \{file}")
        continue
      }
    }
    let (impls, reports) = @parser.parse_string(content, name=file)
    for report in reports {
      errors.push("\{report.loc.start.fname}: \{report.msg}")
    }
    units.push({ pkg: package_of(root, file), file, impls, })
  }
  { units, errors, }
}

///|
/// | The name of the package a file belongs to: the name of the directory
/// holding it, relative to the root of the project.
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
    let path = "\{directory}/\{entry}"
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
