///|
/// | The outcome of the native AddressSanitizer run of one package.
pub struct PackageResult {
  path : String
  tests : Int32
  passed : Int32
  failed : Int32
  asan_reports : Int32
  leak_reports : Int32
  /// | One of `ok`, `no-tests`, `test-failures`, `asan-reports`,
  /// | `leak-reports`, `incomplete`.
  status : String
  detail : String
}

///|
/// | The outcome of a native AddressSanitizer run over a whole target.
pub struct NativeRun {
  target : String
  source : String
  /// | `native-asan` or `native-asan-leak-audit`.
  mode : String
  /// | The directory of the ASan runtime DLL, or "" when none was found.
  toolchain : String
  /// | The negative control verdict.
  control : String
  packages : Array[PackageResult]
  asan_reports : Int32
  leak_reports : Int32
  failed_tests : Int32
  /// | 0 clean, 1 findings or failed tests, 2 target is not a runnable
  /// | module, 3 incomplete (no report, but some package had no tests or did
  /// | not finish), 4 the run could not be established (no toolchain or the
  /// | negative control did not trigger).
  exit_code : Int32
  summary : String
}

///|
/// | Count the non-overlapping occurrences of `needle` in `text`.
pub fn count_occurrences(text : String, needle : String) -> Int32 {
  if needle == "" {
    return 0
  }
  let mut count = 0
  let mut start = 0
  let mut searching = true
  while searching && start <= text.length() {
    match text[start:].find(needle) {
      Some(index) => {
        count = count + 1
        start = start + index + needle.length()
      }
      None => searching = false
    }
  }
  count
}

///|
fn skip_spaces(text : String, start : Int32) -> Int32 {
  let mut index = start
  while index < text.length() && (text[index] == ' ' || text[index] == '\t') {
    index = index + 1
  }
  index
}

///|
fn read_number(text : String, start : Int32) -> (Int32, Int32)? {
  let mut index = skip_spaces(text, start)
  let mut value = 0
  let mut digits = 0
  while index < text.length() && text[index] >= '0' && text[index] <= '9' {
    value = value * 10 + (text[index].to_int() - '0'.to_int())
    index = index + 1
    digits = digits + 1
  }
  if digits == 0 {
    None
  } else {
    Some((value, index))
  }
}

///|
fn find_from(text : String, start : Int32, needle : String) -> Int32? {
  match text[start:].find(needle) {
    Some(index) => Some(start + index)
    None => None
  }
}

///|
/// | Read the `Total tests: N, passed: P, failed: F` line moon prints after a
/// | package's tests have finished.
///
/// | A package without that line did not finish -- moon prints the line only
/// | after every test of the package has run -- so `None` must be reported
/// | as an unfinished package and never counted as a pass.
///
/// | The last occurrence is used: moon prints its summary after the tests, so
/// | the same text printed by a test's own output comes before it.
pub fn parse_summary(output : String) -> (Int32, Int32, Int32)? {
  let prefix = "Total tests:"
  let mut last = -1
  let mut cursor = 0
  let mut searching = true
  while searching && cursor <= output.length() {
    match find_from(output, cursor, prefix) {
      Some(found) => {
        last = found
        cursor = found + prefix.length()
      }
      None => searching = false
    }
  }
  if last < 0 {
    return None
  }
  let index = last
  let rest = output[index + prefix.length():].to_owned()
  let (total, position) = match read_number(rest, 0) {
    Some(value) => value
    None => return None
  }
  let passed_at = match find_from(rest, position, "passed:") {
    Some(i) => i
    None => return None
  }
  let (passed, after_passed) = match read_number(rest, passed_at + 7) {
    Some(value) => value
    None => return None
  }
  let failed_at = match find_from(rest, after_passed, "failed:") {
    Some(i) => i
    None => return None
  }
  let (failed, _) = match read_number(rest, failed_at + 7) {
    Some(value) => value
    None => return None
  }
  Some((total, passed, failed))
}

///|
/// | Classify one package from its counts.
fn classify(
  has_summary : Bool,
  tests : Int32,
  failed : Int32,
  asan_reports : Int32,
  leak_reports : Int32,
) -> String {
  if asan_reports > 0 {
    "asan-reports"
  } else if leak_reports > 0 {
    "leak-reports"
  } else if !has_summary {
    "incomplete"
  } else if failed > 0 {
    "test-failures"
  } else if tests == 0 {
    "no-tests"
  } else {
    "ok"
  }
}

///|
/// | The C body of the negative control: one byte past the end of a heap
/// | block.
///
/// | It declares `malloc`/`free` itself instead of including `<stdlib.h>`:
/// | the Visual Studio C++ tools install on the QA machine carries no UCRT
/// | headers, and the control has to compile there too.
const NEGATIVE_CONTROL_C : String = "void *malloc(unsigned long long);\nvoid free(void *);\nvoid luna_control_overflow(void) {\n  char *block = (char *)malloc(16);\n  if (block == 0) { return; }\n  block[16] = 'X';\n  free(block);\n}\n"

///|
/// | Write a file and report whether it worked.
fn try_write(path : String, content : String) -> Bool {
  match (Some(@fs.write_string_to_file(path, content)) catch { _ => None }) {
    Some(_) => true
    None => false
  }
}

///|
/// | Create a directory and report whether it worked.
fn try_makedir(path : String) -> Bool {
  match (Some(@fs.create_dir(path)) catch { _ => None }) {
    Some(_) => true
    None => false
  }
}

///|
/// | Build and run a throwaway MoonBit module whose test overflows a heap
/// | block.
///
/// | A clean suite run means something only if the instrumentation is really
/// | in the binaries. The control is built with the same `CL` setting and
/// | the same `moon test --target native` pipeline as the target's packages;
/// | if the AddressSanitizer does not report `heap-buffer-overflow` here, the
/// | run is refused instead of reporting zero reports.
async fn run_negative_control(
  scratch : String,
  env : Map[String, String],
) -> String {
  let directory = scratch + "/negative_control"
  if !try_makedir(directory) {
    return "setup failed: cannot create the negative control directory"
  }
  let module_file = "name = \"luna/control\"\nversion = \"0.1.0\"\n"
  let package_file = "options(\"native-stub\": [\"control.c\"])\n"
  let test_file = "extern \"C\" fn control_overflow() = \"luna_control_overflow\"\n\ntest \"negative control\" {\n  control_overflow()\n}\n"
  if !try_write(directory + "/moon.mod", module_file) ||
    !try_write(directory + "/moon.pkg", package_file) ||
    !try_write(directory + "/control.c", NEGATIVE_CONTROL_C) ||
    !try_write(directory + "/control_test.mbt", test_file) {
    return "setup failed: cannot write the negative control"
  }
  let args = [
    "test",
    "--target",
    "native",
    "--target-dir",
    directory + "/build",
  ]
  let (code, out_data, err_data) = @process.collect_output(
    "moon",
    args,
    extra_env=env,
    cwd=directory,
  )
  let out_text = out_data.text() catch { _ => "" }
  let err_text = err_data.text() catch { _ => "" }
  let output = out_text + "\n" + err_text
  if count_occurrences(output, "heap-buffer-overflow") > 0 {
    "heap-buffer-overflow reported as expected"
  } else {
    "failed: the negative control did not report heap-buffer-overflow (moon exited \{code})"
  }
}

///|
/// | The `moon test` arguments for one package.
///
/// | The root package is addressed by directory (`moon test ... .`): moon's
/// | `--package` lookup does not know `.` and prints "package `.` not found"
/// | together with "no test entry found", which would turn a root package
/// | that has tests into a false `no-tests`.
fn package_test_args(pkg : String, build_dir : String) -> Array[String] {
  if pkg == "." {
    ["test", "--target", "native", ".", "--target-dir", build_dir]
  } else {
    ["test", "--target", "native", "--package", pkg, "--target-dir", build_dir]
  }
}

///|
/// | Run the target's own tests, package by package, under the native
/// | AddressSanitizer.
///
/// | The run is serial on purpose: two MoonBit runs against the same build
/// | tree collide (LNK1104) and MoonBit serialises its own tests anyway. The
/// | build output goes to a temporary directory (`--target-dir`), so the
/// | target's `_build` is neither read nor modified. Every package gets its
/// | own invocation: moon prints one summary per invocation, so a package
/// | that dies takes only its own line with it.
///
/// | `leak_detection` selects the leak-audit presentation: the mode name and
/// | the evidence lines state that the MSVC AddressSanitizer on Windows has
/// | no leak check (it rejects `detect_leaks=1` at startup), so the dynamic
/// | result is the AddressSanitizer run and the leak surface is the static
/// | allocation/release count of the target, plus any `ERROR: LeakSanitizer`
/// | report the leaksanitizer engine prints from a target test binary. `only`
/// | restricts the run to packages equal to or ending in that string; pass
/// | "" to run every package.
pub async fn run_native_asan(
  target : String,
  source : String,
  leak_detection : Bool,
  only : String,
) -> NativeRun {
  let base = @project.normalize_root(source)
  let mode = if leak_detection {
    "native-asan-leak-audit"
  } else {
    "native-asan"
  }
  let make = fn(
    toolchain : String,
    control : String,
    packages : Array[PackageResult],
    exit_code : Int32,
    summary : String,
  ) -> NativeRun {
    let mut asan_total = 0
    let mut leak_total = 0
    let mut failed_total = 0
    for item in packages {
      asan_total = asan_total + item.asan_reports
      leak_total = leak_total + item.leak_reports
      failed_total = failed_total + item.failed
    }
    {
      target,
      source: base,
      mode,
      toolchain,
      control,
      packages,
      asan_reports: asan_total,
      leak_reports: leak_total,
      failed_tests: failed_total,
      exit_code,
      summary,
    }
  }
  if !has_module(base) {
    return make("", "", [], 2, "not a MoonBit module: no moon.mod in \{base}")
  }
  let packages = find_packages(base)
  if packages.is_empty() {
    return make("", "", [], 2, "no MoonBit package (moon.pkg) found in \{base}")
  }
  let toolchain = match find_toolchain() {
    Some(found) => found
    None =>
      return make(
        "",
        "",
        [],
        4,
        "unsupported: no MSVC toolchain with the AddressSanitizer runtime was found on this machine (the native ASan run needs Windows and MSVC)",
      )
  }
  let scratch = @afs.tmpdir(prefix="luna_memcheck")
  let build_dir = scratch + "/build"
  let env = build_env(toolchain)
  let control = run_negative_control(scratch, env)
  if !control.has_prefix("heap-buffer-overflow") {
    return make(
      toolchain.bin,
      control,
      [],
      4,
      "the run could not be established: \{control}",
    )
  }
  let results : Array[PackageResult] = []
  let mut ok_packages = 0
  let mut no_test_packages = 0
  let mut incomplete_packages = 0
  let mut failing_packages = 0
  let mut total_passed = 0
  for pkg in packages {
    if only != "" && pkg != only && !pkg.has_suffix(only) {
      continue
    }
    let args = package_test_args(pkg, build_dir)
    let (code, out_data, err_data) = @process.collect_output(
      "moon",
      args,
      extra_env=env,
      cwd=base,
    )
    let out_text = out_data.text() catch { _ => "" }
    let err_text = err_data.text() catch { _ => "" }
    let output = out_text + "\n" + err_text
    let asan_reports = count_occurrences(output, "ERROR: AddressSanitizer")
    let leak_reports = count_occurrences(output, "ERROR: LeakSanitizer")
    let summary = parse_summary(output)
    let has_summary = summary is Some(_)
    let (tests, passed, failed, detail) = match summary {
      Some(counts) => {
        let (tests, passed, failed) = counts
        (tests, passed, failed, "")
      }
      None => (0, 0, 0, "moon exited \{code} without a summary")
    }
    let status = classify(
      has_summary, tests, failed, asan_reports, leak_reports,
    )
    if status == "ok" {
      ok_packages = ok_packages + 1
    } else if status == "no-tests" {
      no_test_packages = no_test_packages + 1
    } else if status == "incomplete" {
      incomplete_packages = incomplete_packages + 1
    } else {
      failing_packages = failing_packages + 1
    }
    total_passed = total_passed + passed
    results.push({
      path: pkg,
      tests,
      passed,
      failed,
      asan_reports,
      leak_reports,
      status,
      detail,
    })
  }
  if results.is_empty() {
    return make(
      toolchain.bin,
      control,
      [],
      2,
      "no package matched --only \{only}",
    )
  }
  let mut asan_total = 0
  let mut leak_total = 0
  let mut failed_total = 0
  for item in results {
    asan_total = asan_total + item.asan_reports
    leak_total = leak_total + item.leak_reports
    failed_total = failed_total + item.failed
  }
  if failing_packages > 0 {
    let summary = "\{failing_packages} package(s) with reports or failed tests: \{asan_total} AddressSanitizer report(s), \{leak_total} LeakSanitizer report(s), \{failed_total} failed test(s)"
    make(toolchain.bin, control, results, 1, summary)
  } else if incomplete_packages > 0 || no_test_packages > 0 {
    let summary = "incomplete: no report or failed test in \{ok_packages} package(s) (\{total_passed} test(s) passed); \{no_test_packages} package(s) had no tests; \{incomplete_packages} package(s) did not finish"
    make(toolchain.bin, control, results, 3, summary)
  } else {
    let summary = if leak_detection {
      "clean: \{ok_packages} package(s), \{total_passed} test(s) passed under AddressSanitizer with 0 reports; no dynamic leak check on Windows (see the EVIDENCE line)"
    } else {
      "clean: \{ok_packages} package(s), \{total_passed} test(s) passed under AddressSanitizer with 0 reports"
    }
    make(toolchain.bin, control, results, 0, summary)
  }
}

///|
/// | The stable, greppable report of a native AddressSanitizer run, one line
/// | per element joined by newlines with no trailing newline.
///
/// | The first line is `TOOL` (the tool coordinate and version), followed by
/// | `TARGET`, `SOURCE`, `MODE`, `TOOLCHAIN`, `CONTROL`, one `PACKAGE` line
/// | per package, `PACKAGES`, `extra`, `ASAN_REPORTS`, `LEAK_REPORTS` and
/// | `SUMMARY`. `extra` lines are placed after the per-package lines and
/// | before the totals, so a caller can add the static surface of its
/// | sanitizer without breaking the line grammar.
pub fn native_run_text(run : NativeRun, extra : Array[String]) -> String {
  let lines : Array[String] = [
    tool_banner(),
    "TARGET\t\{run.target}",
    "SOURCE\t\{run.source}",
    "MODE\t\{run.mode}",
    "TOOLCHAIN\t\{run.toolchain}",
    "CONTROL\t\{run.control}",
  ]
  let mut ok_packages = 0
  let mut no_test_packages = 0
  let mut incomplete_packages = 0
  let mut failing_packages = 0
  for item in run.packages {
    let line = "PACKAGE\t\{item.path}\ttests=\{item.tests}\tpassed=\{item.passed}\tfailed=\{item.failed}\tasan_reports=\{item.asan_reports}\tleak_reports=\{item.leak_reports}\tstatus=\{item.status}"
    if item.detail == "" {
      lines.push(line)
    } else {
      lines.push(line + "\tdetail=\{item.detail}")
    }
    if item.status == "ok" {
      ok_packages = ok_packages + 1
    } else if item.status == "no-tests" {
      no_test_packages = no_test_packages + 1
    } else if item.status == "incomplete" {
      incomplete_packages = incomplete_packages + 1
    } else {
      failing_packages = failing_packages + 1
    }
  }
  lines.push(
    "PACKAGES\t\{run.packages.length()} (ok=\{ok_packages}, no-tests=\{no_test_packages}, incomplete=\{incomplete_packages}, findings=\{failing_packages})",
  )
  for line in extra {
    lines.push(line)
  }
  lines.push("ASAN_REPORTS\t\{run.asan_reports}")
  lines.push("LEAK_REPORTS\t\{run.leak_reports}")
  lines.push("SUMMARY\t\{run.summary}")
  lines.join("\n")
}

///|
/// | Print the stable, greppable report of a native AddressSanitizer run.
pub fn print_native_run(run : NativeRun, extra : Array[String]) -> Unit {
  println(native_run_text(run, extra))
}
