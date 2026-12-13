///|
/// | A source of untrusted data: a call matching `pattern` produces values
/// carrying the taint `label`.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct SourceSpec {
  pattern : String
  label : String
}

///|
/// | A dangerous sink: a call matching `pattern` is reported when one of the
/// selected arguments carries taint.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct SinkSpec {
  pattern : String
  label : String
  severity : Severity
  args : Array[Int32]
}

///|
/// | A sanitizer: a call matching `pattern` removes taint from its result.
/// `clears` lists the labels that are removed; an empty list removes all of
/// them.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct SanitizerSpec {
  pattern : String
  clears : Array[String]
}

///|
/// | The set of rules driving the analysis.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct Policy {
  sources : Array[SourceSpec]
  sinks : Array[SinkSpec]
  sanitizers : Array[SanitizerSpec]
  propagate_args_to_result : Bool
  /// | The methods that store a value in their receiver. A tainted argument of
  /// | such a method taints the receiver, because the value is still inside it
  /// | when the receiver is read again.
  mutators : Array[String]
}

///|
/// | Splits a dotted path such as `pkg.Type::method` into its segments.
pub fn split_path(path : String) -> Array[String] {
  let segments : Array[String] = []
  let current = StringBuilder()
  let mut pending_colon = false
  for c in path.iter() {
    if pending_colon {
      pending_colon = false
      if c == ':' {
        segments.push(current.to_string())
        current.reset()
        continue
      }
    }
    if c == ':' {
      pending_colon = true
      continue
    }
    if c == '.' {
      segments.push(current.to_string())
      current.reset()
      continue
    }
    current.write_char(c)
  }
  if pending_colon {
    current.write_char(':')
  }
  segments.push(current.to_string())
  segments
}

///|
/// | Glob matching inside a single path segment: `*` matches any sequence of
/// characters, `?` matches exactly one character.
pub fn glob_match(pattern : String, text : String) -> Bool {
  let p = pattern.to_array()
  let t = text.to_array()
  let np = p.length()
  let nt = t.length()
  // table[j] tells whether the pattern processed so far matches the first j
  // characters of the text.
  let table = Array::make(nt + 1, false)
  table[0] = true
  for i in 0..<np {
    if p[i] == '*' {
      // The star matches the empty string or one more character.
      let mut j = 1
      while j <= nt {
        table[j] = table[j] || table[j - 1]
        j = j + 1
      }
    } else {
      let mut j = nt
      while j >= 1 {
        table[j] = table[j - 1] && (p[i] == '?' || p[i] == t[j - 1])
        j = j - 1
      }
      // A single character never matches the empty text.
      table[0] = false
    }
  }
  table[nt]
}

///|
/// | Matches a segmented pattern against a segmented name, starting at the
/// given offsets. `**` matches any number of segments, other segments are
/// matched with `glob_match`.
pub fn match_segments_from(
  pattern : Array[String],
  pi : Int32,
  name : Array[String],
  ni : Int32,
) -> Bool {
  if pi >= pattern.length() {
    return ni >= name.length()
  }
  if pattern[pi] == "**" {
    if match_segments_from(pattern, pi + 1, name, ni) {
      return true
    }
    let mut i = ni
    while i <= name.length() {
      if match_segments_from(pattern, pi + 1, name, i) {
        return true
      }
      i = i + 1
    }
    return false
  }
  if ni >= name.length() {
    return false
  }
  if !glob_match(pattern[pi], name[ni]) {
    return false
  }
  match_segments_from(pattern, pi + 1, name, ni + 1)
}

///|
/// | Matches a segmented pattern against a segmented name.
pub fn match_segments(pattern : Array[String], name : Array[String]) -> Bool {
  match_segments_from(pattern, 0, name, 0)
}

///|
/// | Matches a dotted pattern against any of the candidate names of a call
/// site. Candidates are ordered from the most specific to the least specific,
/// so `fs.read_file` matches `fs.read_file` while `read_file` matches
/// anything ending with `read_file`.
pub fn match_name(pattern : String, candidates : Array[Array[String]]) -> Bool {
  let pat = split_path(pattern)
  for cand in candidates {
    if match_segments(pat, cand) {
      return true
    }
    // A pattern also matches the tail of a candidate, so that `query` matches
    // the candidate `db.query`.
    let mut start = 1
    while start < cand.length() {
      if match_segments(pat, cand[start:].to_owned()) {
        return true
      }
      start = start + 1
    }
  }
  false
}

///|
/// | The taint label produced by the first source rule matching the call site.
pub fn Policy::source_for(
  self : Policy,
  candidates : Array[Array[String]],
) -> String? {
  for spec in self.sources {
    if match_name(spec.pattern, candidates) {
      return Some(spec.label)
    }
  }
  None
}

///|
/// | The sink rule matching the call site, if any.
pub fn Policy::sink_for(
  self : Policy,
  candidates : Array[Array[String]],
) -> SinkSpec? {
  for spec in self.sinks {
    if match_name(spec.pattern, candidates) {
      return Some(spec)
    }
  }
  None
}

///|
/// | The sanitizer rule matching the call site, if any.
pub fn Policy::sanitizer_for(
  self : Policy,
  candidates : Array[Array[String]],
) -> SanitizerSpec? {
  for spec in self.sanitizers {
    if match_name(spec.pattern, candidates) {
      return Some(spec)
    }
  }
  None
}

///|
/// | Whether the method with the given name stores a value in its receiver.
/// | The name is matched against the patterns of the policy, so a policy can
/// | name a method of its own.
pub fn Policy::is_mutator(self : Policy, name : String) -> Bool {
  for pattern in self.mutators {
    if match_name(pattern, [[name]]) {
      return true
    }
  }
  false
}

///|
/// | The default rules used when no configuration is supplied. They cover the
/// usual MoonBit entry points for untrusted data and the usual dangerous
/// operations.
pub fn Policy::default_policy() -> Policy {
  {
    sources: [
      { pattern: "read_line", label: "stdin", },
      { pattern: "read_all", label: "stdin", },
      // The `stdio` package reads the standard input line by line, all at
      // once, or until a delimiter. The rules above name the first two; the
      // third was not a source, so the data it read was not untrusted.
      { pattern: "read_until", label: "stdin", },
      // The content of a file is as untrusted as the file it came from. The
      // rule used to be named `read_to_string`, a function no standard
      // library has, so it never matched anything; these are the readers
      // that really return file content.
      { pattern: "read_text", label: "file", },
      { pattern: "read_binary", label: "file", },
      { pattern: "read_lines", label: "file", },
      { pattern: "read_to_string", label: "file", },
      // The current generation of the `fs` package reads a file into a
      // string or into bytes with `read_file_to_string` and
      // `read_file_to_bytes`, and it reads the whole file into bytes with
      // `read_file`. The rules above name the readers of the older
      // generations, so the content of a file that a project reads with the
      // current one was not a source at all: a file read with a fixed path
      // carried no taint, and a file read with a tainted path carried the
      // taint of the path instead of the taint of the content.
      { pattern: "read_file_to_string", label: "file", },
      { pattern: "read_file_to_bytes", label: "file", },
      { pattern: "read_file", label: "file", },
      // `moonbitlang/core/env` exposes the command line as `args()`; the
      // `get_cli_args` / `get_args` names are kept so that user written
      // wrappers around it are recognised as well.
      { pattern: "args", label: "cli", },
      { pattern: "get_cli_args", label: "cli", },
      { pattern: "get_args", label: "cli", },
      { pattern: "get_env_var", label: "env", },
      { pattern: "get_env_vars", label: "env", },
      { pattern: "getenv", label: "env", },
      // The other side of an HTTP connection chooses the response, so the
      // response body is as untrusted as the command line. The two
      // generations of the package name their requests differently
      // (`get` / `post_json` / `request_text`), and the names are ordinary
      // words, so they carry their package.
      { pattern: "http.get*", label: "http", },
      { pattern: "http.post*", label: "http", },
      { pattern: "http.put*", label: "http", },
      { pattern: "http.request*", label: "http", },
    ],
    sinks: [
      // Command execution. `moonbitlang/async/process` calls the program
      // `run` and `spawn_orphan`; a bare `run` would also match every
      // unrelated function of that name, so the package is named.
      {
        pattern: "process.run",
        label: "command",
        severity: Critical,
        args: [],
      },
      {
        pattern: "process.spawn_orphan",
        label: "command",
        severity: Critical,
        args: [],
      },
      { pattern: "exec", label: "command", severity: Critical, args: [], },
      { pattern: "system", label: "command", severity: Critical, args: [], },
      { pattern: "spawn", label: "command", severity: Critical, args: [], },
      {
        pattern: "run_command",
        label: "command",
        severity: Critical,
        args: [],
      },
      { pattern: "shell_exec", label: "command", severity: Critical, args: [], },
      { pattern: "query", label: "sql", severity: Critical, args: [], },
      { pattern: "exec_sql", label: "sql", severity: Critical, args: [], },
      { pattern: "prepare", label: "sql", severity: Critical, args: [], },
      { pattern: "eval", label: "code", severity: Critical, args: [], },
      // File system paths. The two generations of the `fs` package name
      // their functions differently -- `moonbitlang/async/fs` says
      // `read_file` and `write_file`, `moonbitlang/core/async/fs` says
      // `read_text` and `write_text` -- and both are in use. The names that
      // are also ordinary words (`remove`, `create`, `rename`) are qualified
      // with the package, because a bare name would match `list.remove` and
      // every other method of that name.
      { pattern: "open", label: "path", severity: High, args: [], },
      { pattern: "read_file*", label: "path", severity: High, args: [], },
      { pattern: "read_text", label: "path", severity: High, args: [], },
      { pattern: "read_binary", label: "path", severity: High, args: [], },
      { pattern: "read_lines", label: "path", severity: High, args: [], },
      { pattern: "write_*file*", label: "path", severity: High, args: [], },
      { pattern: "write_text", label: "path", severity: High, args: [], },
      { pattern: "write_binary", label: "path", severity: High, args: [], },
      { pattern: "remove_file*", label: "path", severity: High, args: [], },
      { pattern: "fs.remove", label: "path", severity: High, args: [], },
      { pattern: "fs.rename", label: "path", severity: High, args: [], },
      { pattern: "fs.mkdir", label: "path", severity: High, args: [], },
      { pattern: "fs.rmdir", label: "path", severity: High, args: [], },
      { pattern: "fs.chmod", label: "path", severity: High, args: [], },
      { pattern: "fs.symlink", label: "path", severity: High, args: [], },
      { pattern: "fs.create", label: "path", severity: High, args: [], },
      { pattern: "fs.opendir", label: "path", severity: High, args: [], },
      { pattern: "fs.readdir", label: "path", severity: High, args: [], },
      // The current generation of the package names its directory operations
      // differently: `moonbitlang/x/fs` says `create_dir`, `remove_dir`
      // and `read_dir` where `moonbitlang/async/fs` says `mkdir`, `rmdir`
      // and `readdir`. The rules above name the older generation, so the
      // directory that a project creates, removes or reads with the current
      // one was invisible to the analyser.
      { pattern: "fs.create_dir", label: "path", severity: High, args: [], },
      { pattern: "fs.remove_dir", label: "path", severity: High, args: [], },
      { pattern: "fs.read_dir", label: "path", severity: High, args: [], },
      { pattern: "fs.walk", label: "path", severity: High, args: [], },
      { pattern: "fs.tmpdir", label: "path", severity: High, args: [], },
      {
        pattern: "process.redirect_to_file",
        label: "path",
        severity: High,
        args: [],
      },
      {
        pattern: "process.redirect_from_file",
        label: "path",
        severity: High,
        args: [],
      },
      { pattern: "render*", label: "template", severity: Medium, args: [], },
      { pattern: "print*", label: "output", severity: Low, args: [], },
      // The standard library prints to the standard error channel with
      // `eprintln`, and the rule above does not match it: a glob matches from
      // the start of a name, and `eprintln` does not start with `print`. The
      // two channels carry the same kind of untrusted data, so the second one
      // is named on its own.
      { pattern: "eprintln", label: "output", severity: Low, args: [], },
      // The standard library writes to the standard output and to the
      // standard error through its `stdio` package, and not only through the
      // builtins that the rules above name. One generation of the package
      // writes to the channel itself (`@stdio.stdout.write`), and the
      // current one writes to its text view
      // (`@stdio.stdout.text.write_string`). A tainted value that a program
      // prints was not reported at all.
      {
        pattern: "stdio.stdout.write",
        label: "output",
        severity: Low,
        args: [],
      },
      {
        pattern: "stdio.stderr.write",
        label: "output",
        severity: Low,
        args: [],
      },
      {
        pattern: "stdio.stdout.text.write_string",
        label: "output",
        severity: Low,
        args: [],
      },
      {
        pattern: "stdio.stderr.text.write_string",
        label: "output",
        severity: Low,
        args: [],
      },
    ],
    sanitizers: [
      { pattern: "escape*", clears: [], },
      { pattern: "sanitize*", clears: [], },
      { pattern: "html_escape", clears: [], },
      { pattern: "quote", clears: [], },
      { pattern: "validate*", clears: [], },
      { pattern: "parse_int", clears: [], },
      { pattern: "parse_double", clears: [], },
    ],
    propagate_args_to_result: true,
    // The methods that store a value in their receiver. A value that is put
    // into a container is still in it when the container is read again, so the
    // receiver carries the taint of the value. The names are the ones the
    // standard library uses: `Array::push`, `Array::append`, `Array::insert`,
    // `Array::set`, `Map::set`, `Set::insert` and the `StringBuilder::write_*`
    // family.
    mutators: [
      "push", "push_back", "push_iter", "append", "insert", "set", "write", "write_string",
      "write_char", "write_stringview", "write_view", "write_object", "write_iter",
      "write_bytes",
    ],
  }
}

///|
/// | An empty policy: no source, no sink, no sanitizer.
pub fn Policy::empty() -> Policy {
  {
    sources: [],
    sinks: [],
    sanitizers: [],
    propagate_args_to_result: true,
    mutators: [],
  }
}
