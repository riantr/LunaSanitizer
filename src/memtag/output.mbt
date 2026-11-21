// The output sink of the sanitizer.
//
// compiler-rt writes its reports to the file named by `log_path`, to the
// standard error stream, or to the standard output stream. The file sink is
// implemented here on top of the native bridge, because a report is a MoonBit
// string and the bridge works on raw addresses.

///|
/// Append `text` to the file named `path`.
///
/// The text is copied into a native buffer first, because the bridge writes
/// raw bytes.
pub fn append_to_file(path : String, text : String) -> Unit {
  if !@nativemem.available() {
    return
  }
  let payload = @utf8.encode(text)
  let n = payload.length().to_int64()
  let buf = @nativemem.malloc(n + 1L)
  if buf == 0L {
    return
  }
  let mut i = 0
  while i < payload.length() {
    match payload.get(i) {
      Some(b) => @nativemem.write(buf + i.to_int64(), 1, b.to_int().to_int64())
      None => ()
    }
    i = i + 1
  }
  let name = @utf8.encode(path)
  let name_buf = @nativemem.malloc(name.length().to_int64() + 1L)
  if name_buf == 0L {
    @nativemem.free(buf)
    return
  }
  let mut j = 0
  while j < name.length() {
    match name.get(j) {
      Some(b) =>
        @nativemem.write(name_buf + j.to_int64(), 1, b.to_int().to_int64())
      None => ()
    }
    j = j + 1
  }
  ignore(@nativemem.file_append(name_buf, name.length().to_int64(), buf, n))
  @nativemem.free(name_buf)
  @nativemem.free(buf)
}

///|
/// Deliver rendered text to the configured sink.
pub fn Runtime::emit(self : Runtime, text : String) -> Unit {
  self.output.push(text)
  let path = self.options.log_path
  if path == "stderr" || path == "" {
    eprintln(text)
  } else if path == "stdout" {
    println(text)
  } else if path == "none" {
    ()
  } else {
    append_to_file(path, text)
  }
}
