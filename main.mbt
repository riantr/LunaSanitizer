///|
/// The entry point of `riantr/moonbit_sanitizer`.
///
/// `moonx riantr/moonbit_sanitizer@latest <target>` lands here. The root
/// package is a thin forwarder to `src/driver`, which owns the argument
/// handling, the registry fetch and the scan itself.
///
/// The exit code is the verdict: 0 when the target is clean, 1 when the scan
/// found something, 2 when the target could not be located at all.
async fn main {
  let args = @env.args()
  let code = @driver.run(args)
  @env.exit(code)
}
