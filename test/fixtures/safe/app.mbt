// A benign MoonBit program used by the tests of DataFlowSanitizer. The
// analyser must not report anything on it.

/// | Builds a greeting out of a name.
fn greet(name : String) -> String {
  "hello, " + name
}

/// | Counts the words of a text.
fn count_words(text : String) -> Int {
  let words = text.split(" ")
  words.count()
}

/// | A command built out of constants only.
fn list_files() -> Unit {
  exec("ls -l /tmp")
}

/// | A value that is read from the standard input but never reaches a sink.
fn echo_input() -> String {
  let input = read_line()
  input
}

fn main {
  let greeting = greet("world")
  println(greeting)
  ignore(count_words("a b c"))
  list_files()
  ignore(echo_input())
}
