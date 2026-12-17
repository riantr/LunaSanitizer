///|
/// | The QA tool name and version stamped into every result file.
///
/// | MoonBit exposes no way to read the module manifest at run time (and the
/// | `moonx` runner has no `moon.mod` next to the wasm asset), so the version
/// | is a source constant. A white-box test keeps it equal to `moon.mod`.
pub const TOOL_NAME : String = "LunaSanitizer"

///|
/// | The registry coordinate of the tool, without the version.
pub const TOOL_COORDINATE : String = "riantr/LunaSanitizer"

///|
/// | The version of this module; must equal the `version` field of `moon.mod`.
pub const TOOL_VERSION : String = "0.1.15"

///|
/// | The first line of every report, so a result file still names its tool
/// | and version if the file itself was renamed.
pub fn tool_banner() -> String {
  "TOOL\t" + TOOL_COORDINATE + "@" + TOOL_VERSION
}

///|
/// | A file-name-safe component: `[A-Za-z0-9._-]` are kept, any other run of
/// | characters becomes a single `_`, and leading/trailing `_` and `.` are
/// | dropped. `fallback` is used when nothing is left.
pub fn file_component(text : String, fallback : String) -> String {
  let builder = StringBuilder()
  let mut separator = false
  for ch in text {
    let keep = (ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '.' ||
      ch == '-' ||
      ch == '_'
    if keep {
      if ch == '_' && separator {
        continue
      }
      builder.write_char(ch)
      separator = ch == '_'
    } else if !separator {
      builder.write_char('_')
      separator = true
    }
  }
  let raw = builder.to_string()
  let mut start = 0
  while start < raw.length() && (raw[start] == '_' || raw[start] == '.') {
    start = start + 1
  }
  let tail = raw[start:].to_owned()
  let mut end = tail.length()
  while end > 0 && (tail[end - 1] == '_' || tail[end - 1] == '.') {
    end = end - 1
  }
  if end == 0 {
    fallback
  } else {
    tail[:end].to_owned()
  }
}

///|
/// | The mode label used in a result file name. A `--only` filter is part of
/// | the mode so two runs over the same target do not overwrite each other.
pub fn result_mode(mode : String, only : String) -> String {
  if only == "" {
    mode
  } else {
    mode + "-only-" + file_component(only, "only")
  }
}

///|
/// | The result file name: `LunaSanitizer-<version>_<mode>_<target>.txt`.
pub fn result_file_name(mode : String, target : String) -> String {
  TOOL_NAME +
  "-" +
  TOOL_VERSION +
  "_" +
  file_component(mode, "result") +
  "_" +
  file_component(target, "target") +
  ".txt"
}

///|
/// | The full path of a result file under `out_dir`.
pub fn result_path(out_dir : String, mode : String, target : String) -> String {
  let name = result_file_name(mode, target)
  let dir = trim_dir(out_dir)
  if dir == "" {
    name
  } else if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir + name
  } else {
    dir + "/" + name
  }
}

///|
/// | The parent directory of `path`, or "" when it has no separator. Both
/// | `/` and `\` are accepted; a drive root keeps its separator.
fn result_parent_dir(path : String) -> String {
  let trimmed = trim_dir(path)
  let mut last = -1
  let mut index = 0
  while index < trimmed.length() {
    let ch = trimmed[index]
    if ch == '/' || ch == '\\' {
      last = index
    }
    index = index + 1
  }
  if last < 0 {
    ""
  } else if last == 0 {
    trimmed[:1].to_owned()
  } else if last == 2 && trimmed[1] == ':' {
    trimmed[:3].to_owned()
  } else {
    trimmed[:last].to_owned()
  }
}

///|
/// | Whether `directory` is an existing directory.
fn is_existing_dir(directory : String) -> Bool {
  if !@fs.path_exists(directory) {
    return false
  }
  match (Some(@fs.is_dir(directory)) catch { _ => None }) {
    Some(value) => value
    None => false
  }
}

///|
/// | Create `directory` and any missing parent, and report whether it is a
/// | directory afterwards. An existing non-directory is a failure, never a
/// | silent skip.
fn ensure_result_dir(directory : String) -> Bool {
  if directory == "" {
    return true
  }
  if is_existing_dir(directory) {
    return true
  }
  if @fs.path_exists(directory) {
    return false
  }
  let parent = result_parent_dir(directory)
  if parent != "" && parent != directory {
    if !ensure_result_dir(parent) {
      return false
    }
  }
  if try_makedir(directory) {
    return true
  }
  is_existing_dir(directory)
}

///|
/// | Write `text` to `out_dir/<result_file_name(mode, target)>` (plus a final
/// | newline) and return the path, or `None` when the directory or the file
/// | could not be written.
pub fn write_result(
  text : String,
  out_dir : String,
  mode : String,
  target : String,
) -> String? {
  if !ensure_result_dir(trim_dir(out_dir)) {
    return None
  }
  let path = result_path(out_dir, mode, target)
  if !try_write(path, text + "\n") {
    return None
  }
  Some(path)
}

///|
/// | Print a report and, when `out_dir` is not empty, also write it to
/// | `out_dir/<result_file_name(mode, target)>`.
///
/// | Returns 0 when the report was printed (and the file written, if asked
/// | for) and 5 when `out_dir` was requested but the result file could not be
/// | written.
pub fn emit_result(
  text : String,
  out_dir : String,
  mode : String,
  target : String,
) -> Int32 {
  println(text)
  if out_dir == "" {
    return 0
  }
  match write_result(text, out_dir, mode, target) {
    Some(path) => {
      println("RESULT_FILE\t" + path)
      0
    }
    None => {
      println("ERROR\tcannot write the result file under " + out_dir)
      5
    }
  }
}
