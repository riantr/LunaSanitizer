import { "moonbitlang/core/env", "moonbitlang/core/fs" }

///|
/// | The command line is untrusted input: a program that turns an argument
/// | into a file path lets whoever calls it pick the file.
fn main {
  let argv = @env.args()
  let target = argv[0]
  @fs.read_file(target)
}
