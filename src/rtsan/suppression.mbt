///|
/// The kind of a suppression rule.
#derive(Eq, Debug)
pub(all) enum SuppressionKind {
  /// Suppresses an intercepted call whose name matches the pattern.
  FunctionName
  /// Suppresses every error whose stack contains the pattern.
  CallStack
}

///|
/// One rule of a suppression file.
///
/// Upstream compiler-rt calls the patterns of a suppression file
/// "regex-light": they are patterns with the special characters `^`, `$` and
/// `*`, not full regular expressions.
pub(all) struct Suppression {
  kind : SuppressionKind
  pattern : String
}

///|
/// The rules of a suppression file.
pub(all) struct Suppressions {
  rules : Array[Suppression]
}

///|
/// A suppression file without any rule.
pub fn Suppressions::empty() -> Suppressions {
  { rules: [], }
}

///|
/// The number of rules the file holds.
pub fn Suppressions::size(self : Suppressions) -> Int32 {
  self.rules.length().to_int()
}

///|
/// Parse the content of a suppression file.
///
/// Every line holds one rule; empty lines and lines that start with `#` are
/// ignored. A line without a known prefix is ignored as well, exactly like
/// upstream does.
pub fn parse_suppressions(text : String) -> Suppressions {
  let rules = []
  for line in split_lines(text) {
    let trimmed = trim_space(line)
    if trimmed.is_empty() {
      continue
    }
    if trimmed[0] == '#' {
      continue
    }
    match split_at_colon(trimmed) {
      Some((kind, pattern)) => {
        let value = trim_space(pattern)
        if value.is_empty() {
          continue
        }
        if kind == "function-name-matches" {
          rules.push({ kind: FunctionName, pattern: value, })
        } else if kind == "call-stack-contains" {
          rules.push({ kind: CallStack, pattern: value, })
        }
      }
      None => ()
    }
  }
  { rules, }
}

///|
/// Split a text into its lines.
///
/// MoonBit cannot turn a `StringView` back into a `String`, so the lines are
/// built by hand.
fn split_lines(text : String) -> Array[String] {
  let lines = []
  let mut current = []
  for ch in text.iter() {
    if ch == '\n' {
      lines.push(String::from_array(current[:]))
      current = []
    } else {
      current.push(ch)
    }
  }
  lines.push(String::from_array(current[:]))
  lines
}

///|
/// Split a string at its first colon.
fn split_at_colon(text : String) -> (String, String)? {
  let chars = []
  for ch in text.iter() {
    chars.push(ch)
  }
  let mut i = 0
  while i < chars.length() {
    if chars[i] == ':' {
      return Some(
        (String::from_array(chars[:i]), String::from_array(chars[i + 1:])),
      )
    }
    i = i + 1
  }
  None
}

///|
/// True when a rule suppresses the intercepted call `name`.
pub fn Suppressions::matches_function(
  self : Suppressions,
  name : String,
) -> Bool {
  for rule in self.rules {
    if rule.kind == FunctionName && glob_match(rule.pattern, name) {
      return true
    }
  }
  false
}

///|
/// True when a rule suppresses an error whose stack contains the pattern.
pub fn Suppressions::matches_stack(
  self : Suppressions,
  frames : FixedArray[StackFrame],
  len : Int32,
) -> Bool {
  for rule in self.rules {
    if rule.kind != CallStack {
      continue
    }
    let mut i = 0
    while i < len {
      if glob_contains(rule.pattern, frames[i].loc) {
        return true
      }
      i = i + 1
    }
  }
  false
}

///|
/// Remove the white space around a string.
fn trim_space(s : String) -> String {
  let chars = []
  for ch in s.iter() {
    chars.push(ch)
  }
  let mut i = 0
  while i < chars.length() && chars[i].is_whitespace() {
    i = i + 1
  }
  let mut j = chars.length() - 1
  while j >= i && chars[j].is_whitespace() {
    j = j - 1
  }
  let out = []
  while i <= j {
    out.push(chars[i])
    i = i + 1
  }
  String::from_array(out[:])
}

///|
/// True when the whole `text` matches the pattern.
///
/// The pattern understands the wildcards `*` and `?`; a leading `^` and a
/// trailing `$` only matter for the containment check.
pub fn glob_match(pattern : String, text : String) -> Bool {
  let p = to_chars(pattern)
  let t = to_chars(text)
  let start = if p.length() > 0 && p[0] == '^' { 1 } else { 0 }
  let mut end = p.length()
  if end > start && p[end - 1] == '$' {
    end = end - 1
  }
  glob_at(p, t, start, end, 0, 0, false)
}

///|
/// True when some part of `text` matches the pattern.
pub fn glob_contains(pattern : String, text : String) -> Bool {
  let p = to_chars(pattern)
  let t = to_chars(text)
  let start = if p.length() > 0 && p[0] == '^' { 1 } else { 0 }
  let mut end = p.length()
  if end > start && p[end - 1] == '$' {
    end = end - 1
  }
  let mut i = 0
  while i <= t.length() {
    if glob_at(p, t, start, end, 0, i, true) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Match the pattern `p[start..end)` against the text `t[ti..]`.
///
/// When `partial` is true the pattern may match only the beginning of the
/// text; otherwise the whole text has to be matched.
fn glob_at(
  p : Array[Char],
  t : Array[Char],
  start : Int32,
  end : Int32,
  pi : Int32,
  ti : Int32,
  partial : Bool,
) -> Bool {
  if pi >= end {
    return partial || ti >= t.length()
  }
  if p[pi] == '*' {
    let mut k = ti
    while k <= t.length() {
      if glob_at(p, t, start, end, pi + 1, k, partial) {
        return true
      }
      k = k + 1
    }
    return false
  }
  if ti >= t.length() {
    return false
  }
  if p[pi] == '?' || p[pi] == t[ti] {
    return glob_at(p, t, start, end, pi + 1, ti + 1, partial)
  }
  false
}

///|
/// The characters of a string.
fn to_chars(s : String) -> Array[Char] {
  let out = []
  for ch in s.iter() {
    out.push(ch)
  }
  out
}
