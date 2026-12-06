// A deliberately vulnerable MoonBit program used by the tests of
// DataFlowSanitizer. It must not be compiled as part of the tool.
//
// It names the functions the real `moonbitlang/async/fs` and
// `moonbitlang/async/process` packages have, so that the default policy is
// exercised against the API the standard library actually offers rather
// than against names it does not have.

/// | Reads the command line.
fn read_arguments() -> Array[String] {
  args()
}

/// | Writes a file whose path comes from the command line.
fn write_to_user_path(path : String) -> Unit {
  write_text(path, "payload")
}

/// | Removes a file whose path comes from the command line.
fn remove_user_path(path : String) -> Unit {
  fs.remove(path)
}

/// | Runs a program whose name comes from the command line.
fn run_user_program(command : String) -> Unit {
  process.run(command, [])
}

fn main {
  let argv = read_arguments()
  let path = argv[0]
  write_to_user_path(path)
  remove_user_path(path)
  run_user_program(path)
}
