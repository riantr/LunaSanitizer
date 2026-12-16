///|
/// | Whether a string looks like a registry coordinate (`author/module`)
/// | rather than a filesystem path.
///
/// | Anything path-shaped -- a leading `.` or `/`, a drive colon, a
/// | backslash -- is a path; everything else that contains a `/` is a
/// | coordinate.
pub fn is_coordinate(text : String) -> Bool {
  if text.has_prefix(".") ||
    text.has_prefix("/") ||
    text.contains(":") ||
    text.contains("\\") {
    false
  } else {
    text.contains("/")
  }
}

///|
/// | Split `author/module[@version]` into its two parts.
///
/// | The version comes back as "" when it is absent OR when it is `latest`,
/// | because `moon fetch` resolves a bare module to the newest one itself
/// | and REJECTS an explicit `@latest` ("unexpected character 'l' while
/// | parsing major version number").
///
/// | The split matters more than it looks: the fetch target and the `.repos`
/// | path are built from DIFFERENT strings. Fetching `author/module` lands
/// | in `.repos/author/module/<version>/`, so the version must not become
/// | part of the directory name -- a path like `.repos/author/module@0.1.0`
/// | never exists, and a pinned target would silently find nothing.
pub fn split_coordinate(text : String) -> (String, String) {
  let mut mod_name = ""
  let mut version = ""
  let mut seen_at = false
  for c in text {
    if c == '@' {
      seen_at = true
      continue
    }
    if seen_at {
      version = version + c.to_string()
    } else {
      mod_name = mod_name + c.to_string()
    }
  }
  if version == "latest" {
    version = ""
  }
  (mod_name, version)
}

///|
/// | Materialise a registry coordinate into a directory holding its source.
///
/// | The fetch runs in a THROWAWAY directory, never in the caller's tree:
/// | `moon fetch` writes into `.repos/` under the directory it is run from,
/// | so fetching inside the caller's project would drop the target's whole
/// | source tree into that project -- the exact failure a `moonx` peer check
/// | hit when the fetch landed in the repository's own `.repos/` while the
/// | analyser looked in the scratch directory's.
///
/// | Returns "" when the coordinate cannot be resolved.
pub async fn fetch(coordinate : String) -> String {
  let (mod_name, version) = split_coordinate(coordinate)
  if mod_name == "" {
    return ""
  }
  let scratch = @afs.tmpdir(prefix="luna_sanitizer")
  let spec = if version == "" { mod_name } else { mod_name + "@" + version }
  let _ = @process.run("moon", ["fetch", spec], cwd=scratch)
  let base = scratch + "/.repos/" + mod_name
  if version != "" {
    // Pinned: that exact directory, not "whatever is newest on disk".
    let pinned = base + "/" + version
    if @afs.exists(pinned) {
      return pinned
    }
    return ""
  }
  let versions = @afs.readdir(base, sort=true)
  if versions.is_empty() {
    return ""
  }
  base + "/" + versions[versions.length() - 1]
}

///|
/// | Resolve a QA target (a registry coordinate or a local path) into the
/// | directory that holds its source. Returns `None` when it cannot be
/// | located.
pub async fn resolve(target : String) -> String? {
  if is_coordinate(target) {
    let fetched = fetch(target)
    if fetched == "" {
      None
    } else {
      Some(fetched)
    }
  } else if @fs.path_exists(target) {
    Some(target)
  } else {
    None
  }
}
