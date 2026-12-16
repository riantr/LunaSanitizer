///|
/// | Whether a string looks like a registry coordinate (`author/module`)
/// | rather than a filesystem path.
///
/// | Anything path-shaped -- a leading `.` or `/`, a drive colon, a
/// | backslash -- is a path; everything else that contains a `/` is a
/// | coordinate.
pub fn is_coordinate(text : String) -> Bool {
  @memcheck.is_coordinate(text)
}

///|
/// | Split `author/module[@version]` into its two parts.
///
/// | The version comes back as "" when it is absent OR when it is `latest`.
/// | The implementation lives in `src/memcheck`, so the driver and the
/// | runtime sanitizer executables resolve targets the same way.
pub fn split_coordinate(text : String) -> (String, String) {
  @memcheck.split_coordinate(text)
}

///|
/// | Materialise a registry coordinate into a directory holding its source.
///
/// | The fetch runs in a THROWAWAY directory, never in the caller's tree.
/// | Returns "" when the coordinate cannot be resolved.
pub async fn fetch(coordinate : String) -> String {
  @memcheck.fetch(coordinate)
}
