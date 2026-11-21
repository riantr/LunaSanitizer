///|
/// Print a report.
///
/// When `log_path` is empty the report goes to standard output, otherwise it
/// is appended to that file.
pub fn print_report(text : String, log_path : String, to_syslog : Bool) -> Unit {
  if to_syslog {
    let message = text + "\n"
    let bytes = @utf8.encode(message)
    let length = bytes.length()
    let buffer = @nativemem.malloc(length.to_int64() + 1L)
    if buffer != 0L {
      let mut i = 0
      while i < length {
        @nativemem.write(buffer + i.to_int64(), 1, bytes[i].to_int64())
        i = i + 1
      }
      @nativemem.syslog_raw(buffer, length.to_int64())
      @nativemem.free(buffer)
    }
    return
  }
  if log_path == "" {
    println(text)
    return
  }
  append_to_file(log_path, text + "\n")
}

///|
/// Append UTF-8 encoded text to a file.
///
/// MoonBit strings are not C strings, so the text is encoded and copied into
/// a native buffer before it is handed to the platform.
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

///|
/// Read the content of a file.
///
/// The file is read as UTF-8; the result is empty when the file cannot be
/// read.
pub fn read_file(path : String, max : Int64) -> String {
  if max <= 0L {
    return ""
  }
  let path_bytes = @utf8.encode(path)
  let path_len = path_bytes.length()
  let path_buf = @nativemem.malloc(path_len.to_int64() + 1L)
  let mut i = 0
  while i < path_len {
    @nativemem.write(path_buf + i.to_int64(), 1, path_bytes[i].to_int64())
    i = i + 1
  }
  let data_buf = @nativemem.malloc(max)
  let read = @nativemem.file_read(path_buf, path_len.to_int64(), data_buf, max)
  @nativemem.free(path_buf)
  if read <= 0L {
    @nativemem.free(data_buf)
    return ""
  }
  let text = decode_utf8(data_buf, read)
  @nativemem.free(data_buf)
  text
}

///|
/// Decode the UTF-8 bytes of a native buffer.
fn decode_utf8(buffer : Int64, len : Int64) -> String {
  let sb = StringBuilder()
  let mut i = 0L
  while i < len {
    let first = @nativemem.read(buffer + i, 1)
    if first < 0x80L {
      sb.write_char(first.to_byte().to_char())
      i = i + 1L
    } else if first < 0xE0L {
      if i + 1L >= len {
        break
      }
      let second = @nativemem.read(buffer + i + 1L, 1)
      let code = ((first - 0xC0L) << 6) | (second & 0x3FL)
      match code.to_int().to_char() {
        Some(c) => sb.write_char(c)
        None => ()
      }
      i = i + 2L
    } else if first < 0xF0L {
      if i + 2L >= len {
        break
      }
      let second = @nativemem.read(buffer + i + 1L, 1)
      let third = @nativemem.read(buffer + i + 2L, 1)
      let code = ((first - 0xE0L) << 12) |
        ((second & 0x3FL) << 6) |
        (third & 0x3FL)
      match code.to_int().to_char() {
        Some(c) => sb.write_char(c)
        None => ()
      }
      i = i + 3L
    } else {
      if i + 3L >= len {
        break
      }
      let second = @nativemem.read(buffer + i + 1L, 1)
      let third = @nativemem.read(buffer + i + 2L, 1)
      let fourth = @nativemem.read(buffer + i + 3L, 1)
      let code = ((first - 0xF0L) << 18) |
        ((second & 0x3FL) << 12) |
        ((third & 0x3FL) << 6) |
        (fourth & 0x3FL)
      match code.to_int().to_char() {
        Some(c) => sb.write_char(c)
        None => ()
      }
      i = i + 4L
    }
  }
  sb.to_string()
}
