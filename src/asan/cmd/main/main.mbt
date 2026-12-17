///|
/// Allocate without keeping a reference, so a leak check run after this frame
/// has returned sees an unreachable chunk.
fn leak_64_bytes(rt : @asan.Runtime) -> Unit {
  ignore(rt.allocate(64L, @asan.Malloc) catch { _ => 0L })
}

///|
/// A self-contained tour of the sanitizer: allocation, an in-bounds access, a
/// heap-buffer-overflow, a use-after-free and a leak check.
///
/// Run with `moon run cmd/main --target native` to see genuine process
/// addresses through the C interop bridge; on wasm, wasm-gc and js the same
/// code runs over the portable simulated address space.
fn run_demo() -> Unit {
  let mode = if @asan.native_memory_available() {
    @asan.Native
  } else {
    @asan.Portable
  }
  let rt = @asan.Runtime::new(mode)
  rt.init_with("halt_on_error=0:detect_leaks=1:print_legend=1") catch {
    _ => ()
  }
  println("AddressSanitizer demo (mode=\{rt.memory().mode()})\n")

  let p = rt.allocate(32L, @asan.Malloc) catch { _ => 0L }
  if p == 0L {
    println("allocation failed")
    return
  }
  println("malloc(32) = \{@asan.hex(p)}")
  println("describe: \{rt.describe_address(p)}")
  rt.store4(p, 0x11223344) catch {
    _ => ()
  }
  let back = rt.load4(p) catch { _ => 0 }
  println("stored and loaded back: 0x\{back.to_string(radix=16)}")

  println("\n--- write 4 bytes one past the end ---")
  rt.store4(p + 32L, 1) catch {
    _ => ()
  }

  println("\n--- write to freed memory ---")
  rt.free(p) catch {
    _ => ()
  }
  rt.store1(p, 1) catch {
    _ => ()
  }

  println("\n--- leak check ---")
  leak_64_bytes(rt)
  println("allocated 64 bytes and dropped the only reference")
  let report = rt.do_leak_check() catch { _ => panic() }
  println(
    "leak check: \{report.leaks.length()} leak(s), \{report.total_bytes} byte(s)",
  )

  println("\ntotal error reports: \{rt.reports().length()}")
}

///|
fn usage() -> Unit {
  let lines = [
    "asan - AddressSanitizer runtime and native project runner", "", "Usage:", "  moon run src/asan/cmd/main --target native -- [<target>] [options]",
    "", "  <target>  a registry coordinate (author/module[@version]) or a path",
    "            to a MoonBit module. Without a target the built-in demo runs.",
    "", "Options:", "  --only <substr>  with a target: run only packages equal to or ending in",
    "                   <substr>", "  --out <dir>      also write the report to <dir> as",
    "                   LunaSanitizer-<version>_<mode>_<target>.txt", "  -h, --help       show this message",
    "", "With a target, every package of the target module is run under a real",
    "native AddressSanitizer (MSVC CL=/fsanitize=address), package by package,",
    "with a negative control that must report heap-buffer-overflow before any", "package is run. A package without tests is reported as no-tests and makes",
    "the run incomplete, never clean.", "", "Exit codes: 0 clean, 1 findings", "or failed tests, 2 target is not a runnable module, 3 incomplete (no tests",
    "or a package did not finish), 4 the run could not be established,", "5 the result file could not be written.",
  ]
  for line in lines {
    println(line)
  }
}

///|
fn has_flag(args : Array[String], name : String) -> Bool {
  for arg in args {
    if arg == name {
      return true
    }
  }
  false
}

///|
/// The value of `--name <value>` or `--name=<value>`, skipping argv[0].
fn flag_value(args : Array[String], name : String) -> String? {
  let prefix = name + "="
  let mut index = 1
  while index < args.length() {
    let arg = args[index]
    if arg == name && index + 1 < args.length() {
      return Some(args[index + 1])
    }
    if arg.has_prefix(prefix) {
      return Some(arg[prefix.length():].to_owned())
    }
    index = index + 1
  }
  None
}

///|
/// The first argument that is neither a flag nor the value of `--only` or
/// `--out`.
fn target_argument(args : Array[String]) -> String {
  let mut index = 1
  while index < args.length() {
    let argument = args[index]
    if argument == "--only" || argument == "--out" {
      index = index + 2
      continue
    }
    if !argument.has_prefix("-") {
      return argument
    }
    index = index + 1
  }
  ""
}

///|
/// The `--out` directory, or "" when the option was not given. A bare
/// `--out` with no value is a hard error, not a silent print-only run.
fn out_argument(args : Array[String]) -> String {
  match flag_value(args, "--out") {
    Some(value) =>
      if value == "" || value.has_prefix("--") {
        println("ERROR\t--out requires a directory")
        @env.exit(2)
        ""
      } else {
        value
      }
    None =>
      if has_flag(args, "--out") {
        println("ERROR\t--out requires a directory")
        @env.exit(2)
        ""
      } else {
        ""
      }
  }
}

///|
async fn run_native_target(
  target : String,
  only : String,
  out : String,
) -> Int32 {
  let source = match @memcheck.resolve(target) {
    Some(directory) => directory
    None => {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
  }
  let run = @memcheck.run_native_asan(target, source, false, only)
  let evidence = @memcheck.native_evidence_lines(run.source, false)
  let text = @memcheck.native_run_text(run, evidence)
  let mode = @memcheck.result_mode(run.mode, only)
  let result_code = @memcheck.emit_result(text, out, mode, target)
  if result_code != 0 {
    return result_code
  }
  run.exit_code
}

///|
async fn main {
  let args = @env.args()
  if has_flag(args, "--help") || has_flag(args, "-h") {
    usage()
    return
  }
  let target = target_argument(args)
  let out = out_argument(args)
  if target == "" {
    if out != "" {
      println("ERROR\t--out requires a target")
      @env.exit(2)
    }
    run_demo()
    return
  }
  let only = match flag_value(args, "--only") {
    Some(value) => value
    None => ""
  }
  @env.exit(run_native_target(target, only, out))
}
