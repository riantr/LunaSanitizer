///|
test "glob_match handles wildcards" {
  assert_true(@taint.glob_match("exec", "exec"))
  assert_false(@taint.glob_match("exec", "execute"))
  assert_true(@taint.glob_match("read_*", "read_file"))
  assert_false(@taint.glob_match("read_*", "write_file"))
  assert_true(@taint.glob_match("*file", "read_file"))
  assert_true(@taint.glob_match("?ile", "file"))
  assert_false(@taint.glob_match("?ile", "ile"))
  assert_true(@taint.glob_match("*", "anything"))
  assert_true(@taint.glob_match("", ""))
  assert_false(@taint.glob_match("", "a"))
}

///|
test "split_path splits on dots and double colons" {
  assert_eq(@taint.split_path("a.b.c"), ["a", "b", "c"])
  assert_eq(@taint.split_path("Type::method"), ["Type", "method"])
  assert_eq(@taint.split_path("pkg.Type::method"), ["pkg", "Type", "method"])
  assert_eq(@taint.split_path("plain"), ["plain"])
}

///|
test "match_name matches the least specific candidate" {
  let candidates = [
    ["moonbitlang/x/fs", "read_file"],
    ["fs", "read_file"],
    ["read_file"],
  ]
  assert_true(@taint.match_name("read_file", candidates))
  assert_true(@taint.match_name("fs.read_file", candidates))
  assert_false(@taint.match_name("x.fs.read_file", candidates))
  assert_true(@taint.match_name("*.read_file", candidates))
}

///|
test "default policy recognises sources, sinks and sanitizers" {
  let policy = @taint.Policy::default_policy()
  assert_eq(policy.source_for([["read_line"]]), Some("stdin"))
  assert_eq(policy.source_for([["unrelated"]]), None)
  assert_eq(policy.sink_for([["exec"]]).map(fn(s) { s.label }), Some("command"))
  assert_eq(
    policy.sink_for([["db", "query"]]).map(fn(s) { s.label }),
    Some("sql"),
  )
  assert_eq(
    policy.sink_for([["println"]]).map(fn(s) { s.label }),
    Some("output"),
  )
  assert_eq(policy.sink_for([["safe_function"]]), None)
  assert_eq(
    policy.sanitizer_for([["escape_html"]]).map(fn(s) { s.clears }),
    Some([]),
  )
}

///|
test "default policy recognises the real core/env sources" {
  let policy = @taint.Policy::default_policy()
  // `moonbitlang/core/env` exposes the command line as `args()` and the
  // environment as `get_env_var()` / `get_env_vars()`; the rule names must
  // match those, otherwise command line taint is never reported.
  assert_eq(policy.source_for([["env", "args"], ["args"]]), Some("cli"))
  assert_eq(policy.source_for([["args"]]), Some("cli"))
  assert_eq(
    policy.source_for([["env", "get_env_vars"], ["get_env_vars"]]),
    Some("env"),
  )
  assert_eq(
    policy.source_for([["env", "get_env_var"], ["get_env_var"]]),
    Some("env"),
  )
  // The wrapper names that never existed in the standard library are kept
  // for user written helpers around the real ones.
  assert_eq(policy.source_for([["get_cli_args"]]), Some("cli"))
  assert_eq(policy.source_for([["get_args"]]), Some("cli"))
  assert_eq(policy.source_for([["getenv"]]), Some("env"))
}

///|
test "the default policy knows the real fs and process functions" {
  let policy = @taint.Policy::default_policy()
  // `moonbitlang/async/process` runs a program with `run`.
  assert_eq(
    policy.sink_for([["process", "run"], ["run"]]).map(fn(s) { s.label }),
    Some("command"),
  )
  assert_eq(
    policy.sink_for([["process", "run"], ["run"]]).map(fn(s) { s.severity }),
    Some(@taint.Critical),
  )
  // `moonbitlang/async/fs` removes a file with `remove`. A bare `remove`
  // is a method of every collection, so the rule carries the package.
  assert_eq(
    policy.sink_for([["fs", "remove"], ["remove"]]).map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(policy.sink_for([["remove"]]), None)
  // The two generations of the `fs` package name their readers differently:
  // `moonbitlang/async/fs` says `read_file`, `moonbitlang/core/async/fs`
  // says `read_text`.
  assert_eq(policy.source_for([["read_text"]]), Some("file"))
  assert_eq(policy.source_for([["read_binary"]]), Some("file"))
  assert_eq(
    policy.sink_for([["read_text"]]).map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(
    policy.sink_for([["write_text"]]).map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(
    policy.sink_for([["fs", "mkdir"], ["mkdir"]]).map(fn(s) { s.label }),
    Some("path"),
  )
}

///|
/// | The current generation of the `fs` package names its directory
/// | operations `create_dir`, `remove_dir` and `read_dir`, where the older
/// | `moonbitlang/async/fs` says `mkdir`, `rmdir` and `readdir`. The rules
/// | name the older generation, so the directory operations of the current
/// | one were invisible to the analyser.
test "the default policy knows the directory operations of the current fs" {
  let policy = @taint.Policy::default_policy()
  assert_eq(
    policy
    .sink_for([["fs", "create_dir"], ["create_dir"]])
    .map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(
    policy
    .sink_for([["fs", "remove_dir"], ["remove_dir"]])
    .map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(
    policy.sink_for([["fs", "read_dir"], ["read_dir"]]).map(fn(s) { s.label }),
    Some("path"),
  )
  assert_eq(
    policy
    .sink_for([["fs", "create_dir"], ["create_dir"]])
    .map(fn(s) { s.severity }),
    Some(@taint.High),
  )
  // The older generation keeps its own rules.
  assert_eq(
    policy.sink_for([["fs", "rmdir"], ["rmdir"]]).map(fn(s) { s.label }),
    Some("path"),
  )
}

///|
/// | The current generation of the `fs` package reads a file into a string
/// | or into bytes, and it reads the whole file into bytes; the content of
/// | that file is as untrusted as the file it came from.
test "the default policy knows the readers of the current fs" {
  let policy = @taint.Policy::default_policy()
  assert_eq(
    policy.source_for([["fs", "read_file_to_string"], ["read_file_to_string"]]),
    Some("file"),
  )
  assert_eq(
    policy.source_for([["fs", "read_file_to_bytes"], ["read_file_to_bytes"]]),
    Some("file"),
  )
  assert_eq(
    policy.source_for([["fs", "read_file"], ["read_file"]]),
    Some("file"),
  )
  // A glob matches a whole segment of the name, so the rule of `read_file`
  // does not reach the readers whose name says more than that.
  assert_eq(policy.source_for([["fs", "read_file_at"]]), None)
}

///|
test "the default policy knows the http requests" {
  let policy = @taint.Policy::default_policy()
  // The two generations of the package name their requests differently, so
  // the rule covers every one of them.
  assert_eq(policy.source_for([["http", "get"], ["get"]]), Some("http"))
  assert_eq(
    policy.source_for([["http", "post_json"], ["post_json"]]),
    Some("http"),
  )
  assert_eq(
    policy.source_for([["http", "request_text"], ["request_text"]]),
    Some("http"),
  )
  assert_eq(policy.source_for([["http", "get_stream"]]), Some("http"))
  // `get` is a method of every collection, so the rule carries the package.
  assert_eq(policy.source_for([["get"]]), None)
}

///|
/// | The methods that store a value in their receiver are the ones the
/// | standard library uses: `Array::push`, `Map::set`, `StringBuilder::write_*`.
test "the default policy knows the methods that store a value" {
  let policy = @taint.Policy::default_policy()
  assert_true(policy.is_mutator("push"))
  assert_true(policy.is_mutator("append"))
  assert_true(policy.is_mutator("insert"))
  assert_true(policy.is_mutator("set"))
  assert_true(policy.is_mutator("write_string"))
  assert_true(policy.is_mutator("write_char"))
  // Reading a container is not a way of storing a value in it.
  assert_false(policy.is_mutator("to_string"))
  assert_false(policy.is_mutator("length"))
  assert_false(policy.is_mutator("get"))
}

///|
/// | The mutators of a policy can be read from a configuration file. The list
/// | of a configuration file replaces the default one, so that the rule can be
/// | turned off.
test "a configuration file can name the methods that store a value" {
  let policy = @taint.Policy::from_json(
    "{\"extend_default\": true, \"mutators\": [\"keep\"]}",
  )
  assert_true(policy.is_mutator("keep"))
  // The default list is replaced, not extended.
  assert_false(policy.is_mutator("push"))
}

///|
/// | A configuration file that does not mention the mutators keeps the
/// | default ones.
test "a configuration file without mutators keeps the default ones" {
  let policy = @taint.Policy::from_json("{\"extend_default\": true}")
  assert_true(policy.is_mutator("push"))
}

///|
/// | An empty list of mutators turns the rule off.
test "an empty list of mutators turns the rule off" {
  let policy = @taint.Policy::from_json(
    "{\"extend_default\": true, \"mutators\": []}",
  )
  assert_false(policy.is_mutator("push"))
  assert_false(policy.is_mutator("write_string"))
}

///|
/// | The standard library prints to the standard output with `println` and to
/// | the standard error channel with `eprintln`. A glob matches from the start
/// | of a name, so the rule of the first channel does not match the second
/// | one, and the second channel has to be named on its own.
test "the default policy knows the standard error channel" {
  let policy = @taint.Policy::default_policy()
  assert_eq(
    policy.sink_for([["eprintln"]]).map(fn(s) { s.label }),
    Some("output"),
  )
  assert_eq(
    policy.sink_for([["eprintln"]]).map(fn(s) { s.severity }),
    Some(@taint.Low),
  )
  assert_eq(
    policy.sink_for([["println"]]).map(fn(s) { s.label }),
    Some("output"),
  )
}

///|
test "taint info unions and filters labels" {
  let position : @basic.Position = {
    fname: "test.mbt",
    lnum: 1,
    bol: 0,
    cnum: 0,
  }
  let location : @basic.Location = { start: position, end: position, }
  let first = @taint.TaintInfo::single("http", location)
  let second = @taint.TaintInfo::single("cli", location)
  let merged = @taint.TaintInfo::union(first, second)
  assert_eq(merged.labels().length(), 2)
  assert_eq(merged.without_labels(["http"]).labels(), ["cli"])
  assert_true(@taint.TaintInfo::empty().is_empty())
  assert_true(merged.has_label("http"))
  assert_false(merged.has_label("sql"))
}

///|
/// | The `stdio` package reads the standard input with `read_line`,
/// | `read_all` and `read_until`, and it writes to the standard output and
/// | to the standard error with `write` in one generation of the package and
/// | with `write_string` on the text view of the channel in the current one.
test "the default policy knows the standard input and the standard output" {
  let policy = @taint.Policy::default_policy()
  assert_eq(policy.source_for([["read_until"]]), Some("stdin"))
  assert_eq(
    policy
    .sink_for([["stdio", "stdout", "write"], ["write"]])
    .map(fn(s) { s.label }),
    Some("output"),
  )
  assert_eq(
    policy
    .sink_for([["stdio", "stderr", "write"], ["write"]])
    .map(fn(s) { s.label }),
    Some("output"),
  )
  assert_eq(
    policy
    .sink_for([["stdio", "stdout", "text", "write_string"], ["write_string"]])
    .map(fn(s) { s.label }),
    Some("output"),
  )
  assert_eq(
    policy
    .sink_for([["stdio", "stderr", "text", "write_string"], ["write_string"]])
    .map(fn(s) { s.label }),
    Some("output"),
  )
  // The builder of a string is not a writer of the standard output.
  assert_eq(policy.sink_for([["write_string"]]), None)
}
