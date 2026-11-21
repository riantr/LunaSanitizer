///|
/// Print a report.
///
/// When `log_path` is empty the report goes to standard output, otherwise it
/// is appended to that file.
pub fn print_report(text : String, log_path : String) -> Unit {
  if log_path == "" {
    println(text)
    return
  }
  append_to_file(log_path, text + "\n")
}

///|
/// Append UTF-8 encoded text to a file.
///
/// MoonBit strings are not C strings, so the text is encoded and copied into a
/// native buffer before it is handed to the platform.
pub fn append_to_file(path : String, text : String) -> Unit {
  let path_bytes = @utf8.encode(path)
  let text_bytes = @utf8.encode(text)
  let path_len = path_bytes.length()
  let text_len = text_bytes.length()
  let path_buf = @nativemem.malloc(path_len.to_int64() + 1L)
  let text_buf = @nativemem.malloc(text_len.to_int64() + 1L)
  let mut i = 0
  while i < path_len {
    @nativemem.write(path_buf + i.to_int64(), 1, path_bytes[i].to_int64())
    i = i + 1
  }
  i = 0
  while i < text_len {
    @nativemem.write(text_buf + i.to_int64(), 1, text_bytes[i].to_int64())
    i = i + 1
  }
  let _ = @nativemem.file_append(
    path_buf,
    path_len.to_int64(),
    text_buf,
    text_len.to_int64(),
  )
  @nativemem.free(path_buf)
  @nativemem.free(text_buf)
}
