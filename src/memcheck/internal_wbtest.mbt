///|
test "trim_dir removes trailing separators but keeps the drive root" {
  assert_eq(trim_dir("C:/tools/msvc/"), "C:/tools/msvc")
  assert_eq(trim_dir("C:/tools/msvc\\\\"), "C:/tools/msvc")
  assert_eq(trim_dir("C:/"), "C:/")
  assert_eq(trim_dir("C:/tools"), "C:/tools")
}

///|
test "base_name reads the last path segment on either separator" {
  assert_eq(base_name("C:/tools/MSVC/14.52.37025"), "14.52.37025")
  assert_eq(base_name("C:\\tools\\MSVC\\14.52.37025\\"), "14.52.37025")
  assert_eq(base_name("/usr/bin/"), "bin")
}

///|
test "join_env_value drops empty leading entries and appends the inherited value" {
  assert_eq(join_env_value(["a", "", "b"], Some("c")), "a;b;c")
  assert_eq(join_env_value(["a"], None), "a")
  assert_eq(join_env_value([], Some("c")), "c")
  assert_eq(join_env_value([], None), "")
}

///|
test "version_parts parses dotted numbers and stops at anything else" {
  assert_eq(version_parts("14.52.37025"), [14, 52, 37025])
  assert_eq(version_parts("14.44.35207"), [14, 44, 35207])
  assert_eq(version_parts("14.52"), [14, 52])
  assert_eq(version_parts("preview"), [])
}

///|
test "compare_versions compares numerically, not as text" {
  assert_true(compare_versions("14.52.37025", "14.44.35207") > 0)
  assert_true(compare_versions("14.44.35207", "14.52.37025") < 0)
  assert_true(compare_versions("14.9", "14.10") < 0)
  assert_true(compare_versions("14.52", "14.52.1") < 0)
  assert_eq(compare_versions("14.52.37025", "14.52.37025"), 0)
  assert_true(compare_versions("14.52", "preview") > 0)
}

///|
test "build_env sets the ASan compile flag, runtime path and tool directories" {
  let toolchain : Toolchain = {
    root: "C:/tc",
    bin: "C:/tc/bin/Hostx64/x64",
    include_dir: "C:/tc/include",
    lib: "C:/tc/lib/x64",
    sdk_include: "",
    sdk_lib: "",
    version: "14.0.0",
  }
  let env = build_env(toolchain)
  assert_eq(env.get("CL"), Some("/fsanitize=address"))
  assert_eq(env.get("ASAN_OPTIONS"), Some("detect_stack_use_after_return=0"))
  let path = match env.get("PATH") {
    Some(value) => value
    None => ""
  }
  assert_true(path.has_prefix("C:/tc/bin/Hostx64/x64"))
  let include_path = match env.get("INCLUDE") {
    Some(value) => value
    None => ""
  }
  assert_true(include_path.has_prefix("C:/tc/include"))
  let lib_path = match env.get("LIB") {
    Some(value) => value
    None => ""
  }
  assert_true(lib_path.has_prefix("C:/tc/lib/x64"))
}

///|
test "build_env never asks the Windows ASan runtime for a leak check and adds the optional Windows SDK directories" {
  let toolchain : Toolchain = {
    root: "C:/tc",
    bin: "C:/tc/bin/Hostx64/x64",
    include_dir: "C:/tc/include",
    lib: "C:/tc/lib/x64",
    sdk_include: "C:/sdk/Include/10.0",
    sdk_lib: "C:/sdk/Lib/10.0",
    version: "14.0.0",
  }
  let env = build_env(toolchain)
  assert_eq(env.get("ASAN_OPTIONS"), Some("detect_stack_use_after_return=0"))
  match env.get("ASAN_OPTIONS") {
    Some(value) => assert_false(value.contains("detect_leaks"))
    None => assert_true(false)
  }
  let include_path = match env.get("INCLUDE") {
    Some(value) => value
    None => ""
  }
  assert_true(include_path.contains("C:/sdk/Include/10.0/ucrt"))
  let lib_path = match env.get("LIB") {
    Some(value) => value
    None => ""
  }
  assert_true(lib_path.contains("C:/sdk/Lib/10.0/ucrt/x64"))
}

///|
test "package_test_args addresses the root package by directory and others by name" {
  let root_args = package_test_args(".", "C:/tmp/b")
  assert_eq(root_args.length(), 6)
  assert_eq(root_args[3], ".")
  assert_eq(root_args[4], "--target-dir")
  assert_eq(root_args[5], "C:/tmp/b")
  let sub_args = package_test_args("src/util", "C:/tmp/b")
  assert_eq(sub_args.length(), 7)
  assert_eq(sub_args[3], "--package")
  assert_eq(sub_args[4], "src/util")
  assert_eq(sub_args[6], "C:/tmp/b")
}

///|
test "classify separates findings, failures, missing tests and incomplete runs" {
  assert_eq(classify(true, 4, 0, 0, 0), "ok")
  assert_eq(classify(true, 0, 0, 0, 0), "no-tests")
  assert_eq(classify(true, 4, 1, 0, 0), "test-failures")
  assert_eq(classify(true, 4, 0, 1, 0), "asan-reports")
  assert_eq(classify(true, 4, 0, 0, 1), "leak-reports")
  assert_eq(classify(false, 0, 0, 0, 0), "incomplete")
}

///|
test "find_toolchain returns a usable toolchain when one is installed" {
  match find_toolchain() {
    Some(toolchain) => {
      assert_true(toolchain.bin.has_suffix("bin/Hostx64/x64"))
      assert_true(toolchain.version != "")
    }
    None => ()
  }
}

///|
test "the reported tool version matches moon.mod" {
  let manifest = match
    (Some(@fs.read_file_to_string("moon.mod")) catch { _ => None }) {
    Some(text) => text
    None => ""
  }
  assert_true(manifest.length() > 0)
  let needle = "version = \""
  let start = match manifest.find(needle) {
    Some(index) => index + needle.length()
    None => -1
  }
  assert_true(start >= 0)
  let rest = manifest[start:].to_owned()
  let end = match rest.find("\"") {
    Some(index) => index
    None => -1
  }
  assert_true(end > 0)
  assert_eq(rest[:end].to_owned(), TOOL_VERSION)
}

///|
test "result_parent_dir reads the parent on either separator" {
  assert_eq(result_parent_dir("C:/out/luna"), "C:/out")
  assert_eq(result_parent_dir("C:\\out\\luna"), "C:\\out")
  assert_eq(result_parent_dir("C:/out"), "C:/")
  assert_eq(result_parent_dir("/out"), "/")
  assert_eq(result_parent_dir("out"), "")
  assert_eq(result_parent_dir("a/b/"), "a")
}

///|
test "native_run_text starts with the tool line" {
  let run : NativeRun = {
    target: "riantr/proj",
    source: "D:/proj",
    mode: "native-asan",
    toolchain: "C:/tc/bin",
    control: "heap-buffer-overflow reported as expected",
    packages: [],
    asan_reports: 0,
    leak_reports: 0,
    failed_tests: 0,
    exit_code: 0,
    summary: "clean",
  }
  let text = native_run_text(run, ["EXTRA\t1"])
  assert_true(text.has_prefix(tool_banner() + "\nTARGET\triantr/proj\n"))
  assert_true(text.contains("\nMODE\tnative-asan\n"))
  assert_true(text.contains("\nEXTRA\t1\n"))
  assert_true(text.has_suffix("\nSUMMARY\tclean"))
}
