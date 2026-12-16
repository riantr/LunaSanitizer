///|
/// | The C toolchain that provides the native AddressSanitizer runtime.
///
/// | MoonBit's native backend generates C and compiles it with the C compiler
/// | the platform provides. On Windows that compiler is MSVC, whose
/// | AddressSanitizer is enabled by putting `/fsanitize=address` into the
/// | `CL` environment variable; the runtime itself is a DLL that has to be
/// | on `PATH` when the test binaries run, and its import libraries live in
/// | the MSVC library directory, which has to be on `LIB`.
pub struct Toolchain {
  root : String
  bin : String
  include_dir : String
  lib : String
  sdk_include : String
  sdk_lib : String
  version : String
}

///|
/// | Look one of several spellings of an environment variable up.
///
/// | Windows environment names are case-insensitive, but a map read does not
/// | have to be, and the wasm host may hand the block over with the original
/// | casing (`Path`, `ProgramFiles(x86)`). Trying the spellings keeps the
/// | lookup working on both.
fn get_env_any(names : Array[String]) -> String? {
  for name in names {
    match @env.get_env_var(name) {
      Some(value) => return Some(value)
      None => ()
    }
  }
  None
}

///|
/// | Strip trailing directory separators from a path.
fn trim_dir(path : String) -> String {
  let mut result = path
  while result.length() > 1 &&
        (result.has_suffix("/") || result.has_suffix("\\")) {
    // A drive root ("C:/") keeps its separator.
    if result.length() == 3 && result[1] == ':' {
      break
    }
    result = result[:result.length() - 1].to_owned()
  }
  result
}

///|
/// | The last segment of a path that may use either separator.
fn base_name(path : String) -> String {
  let slashed = path.replace_all(old="\\", new="/")
  let trimmed = trim_dir(slashed)
  match trimmed.rev_find("/") {
    Some(index) => trimmed[index + 1:].to_owned()
    None => trimmed
  }
}

///|
/// | The names of the subdirectories of `path`, or an empty array when the
/// | directory does not exist or cannot be read.
fn list_subdirs(path : String) -> Array[String] {
  let result : Array[String] = []
  if !@fs.path_exists(path) {
    return result
  }
  let entries = match (Some(@fs.read_dir(path)) catch { _ => None }) {
    Some(list) => list
    None => return result
  }
  for name in entries {
    let child = path + "/" + name
    let is_directory = match (Some(@fs.is_dir(child)) catch { _ => None }) {
      Some(value) => value
      None => false
    }
    if is_directory {
      result.push(name)
    }
  }
  result
}

///|
/// | Whether a directory is an MSVC tools directory that carries the x64
/// | AddressSanitizer runtime.
fn is_asan_toolchain(directory : String) -> Bool {
  let bin = directory + "/bin/Hostx64/x64"
  @fs.path_exists(bin + "/cl.exe") &&
  @fs.path_exists(bin + "/clang_rt.asan_dynamic-x86_64.dll") &&
  @fs.path_exists(
    directory + "/lib/x64/clang_rt.asan_static_runtime_thunk-x86_64.lib",
  )
}

///|
fn add_msvc_versions(tools_root : String, out : Array[String]) -> Unit {
  for version in list_subdirs(tools_root) {
    out.push(tools_root + "/" + version)
  }
}

///|
fn collect_toolchain_candidates(out : Array[String]) -> Unit {
  match get_env_any(["VCToolsInstallDir", "VCTOOLSINSTALLDIR"]) {
    Some(directory) => out.push(trim_dir(directory))
    None => ()
  }
  match get_env_any(["VSINSTALLDIR", "VsInstallDir"]) {
    Some(directory) =>
      add_msvc_versions(trim_dir(directory) + "/VC/Tools/MSVC", out)
    None => ()
  }
  let program_files = [
    ["ProgramFiles"],
    ["PROGRAMFILES"],
    ["ProgramFiles(x86)"],
    ["PROGRAMFILES(X86)"],
  ]
  for names in program_files {
    match get_env_any(names) {
      Some(root) => {
        let vs = trim_dir(root) + "/Microsoft Visual Studio"
        for year in list_subdirs(vs) {
          for edition in list_subdirs(vs + "/" + year) {
            add_msvc_versions(
              vs + "/" + year + "/" + edition + "/VC/Tools/MSVC",
              out,
            )
          }
        }
      }
      None => ()
    }
  }
}

///|
/// | Parse a dotted version ("14.52.37025") into its numeric parts.
fn version_parts(text : String) -> Array[Int32] {
  let parts : Array[Int32] = []
  let mut current = 0
  let mut digits = 0
  for c in text {
    if c >= '0' && c <= '9' {
      current = current * 10 + (c.to_int() - '0'.to_int())
      digits = digits + 1
    } else if c == '.' {
      parts.push(current)
      current = 0
      digits = 0
    } else {
      break
    }
  }
  if digits > 0 {
    parts.push(current)
  }
  parts
}

///|
/// | Compare two dotted versions numerically. A version that is not numeric
/// | (or has fewer parts) sorts below a longer numeric one.
fn compare_versions(a : String, b : String) -> Int32 {
  let pa = version_parts(a)
  let pb = version_parts(b)
  let n = if pa.length() > pb.length() { pa.length() } else { pb.length() }
  let mut i = 0
  while i < n {
    let x = if i < pa.length() { pa[i] } else { 0 }
    let y = if i < pb.length() { pb[i] } else { 0 }
    if x != y {
      return x - y
    }
    i = i + 1
  }
  if pa.length() != pb.length() {
    return pa.length() - pb.length()
  }
  0
}

///|
/// | Find the Windows SDK include and lib roots, if one is installed.
///
/// | Returns `(include_root, lib_root, version)`. The SDK is optional: the
/// | MoonBit native build on the machine this was written for links without
/// | it, so its absence is not a reason to refuse the run.
fn find_windows_sdk() -> (String, String, String)? {
  let roots : Array[String] = []
  for names in [["ProgramFiles(x86)"], ["ProgramFiles"]] {
    match get_env_any(names) {
      Some(root) => roots.push(trim_dir(root) + "/Windows Kits/10")
      None => ()
    }
  }
  match get_env_any(["WindowsSdkDir", "WindowsSdkDir_10"]) {
    Some(root) => roots.push(trim_dir(root))
    None => ()
  }
  let mut best : (String, String, String)? = None
  for root in roots {
    for version in list_subdirs(root + "/Include") {
      let lib = root + "/Lib/" + version
      if @fs.path_exists(lib + "/ucrt/x64") {
        let current = (root + "/Include/" + version, lib, version)
        match best {
          None => best = Some(current)
          Some(existing) => {
            let (_, _, existing_version) = existing
            if compare_versions(version, existing_version) > 0 {
              best = Some(current)
            }
          }
        }
      }
    }
  }
  best
}

///|
/// | Locate the MSVC toolchain that provides the native AddressSanitizer
/// | runtime, preferring the newest installed version.
pub fn find_toolchain() -> Toolchain? {
  let candidates : Array[String] = []
  collect_toolchain_candidates(candidates)
  let sdk = find_windows_sdk()
  let (sdk_include, sdk_lib) = match sdk {
    Some(found) => {
      let (sdk_include_root, sdk_lib_root, _) = found
      (sdk_include_root, sdk_lib_root)
    }
    None => ("", "")
  }
  let mut best : Toolchain? = None
  for directory in candidates {
    if !is_asan_toolchain(directory) {
      continue
    }
    let version = base_name(directory)
    let toolchain = {
      root: directory,
      bin: directory + "/bin/Hostx64/x64",
      include_dir: directory + "/include",
      lib: directory + "/lib/x64",
      sdk_include,
      sdk_lib,
      version,
    }
    match best {
      None => best = Some(toolchain)
      Some(current) =>
        if compare_versions(version, current.version) > 0 {
          best = Some(toolchain)
        }
    }
  }
  best
}

///|
/// | Join a list of directories with `;` and append an inherited value.
fn join_env_value(leading : Array[String], inherited : String?) -> String {
  let builder = StringBuilder()
  let mut first = true
  for item in leading {
    if item == "" {
      continue
    }
    if !first {
      builder.write_string(";")
    }
    first = false
    builder.write_string(item)
  }
  match inherited {
    Some(value) =>
      if value != "" {
        if !first {
          builder.write_string(";")
        }
        builder.write_string(value)
      }
    None => ()
  }
  builder.to_string()
}

///|
/// | The environment a native AddressSanitizer run needs.
///
/// | `CL=/fsanitize=address` makes cl.exe instrument the generated C at both
/// | the compile and the link step. `ASAN_OPTIONS` turns off the 8 MB fake
/// | stack per thread: the machine can run out of commit charge while the
/// | check allocates it (QA hit error 1455), and the heap errors this run is
/// | about do not need it. `detect_leaks` is never set: the MSVC
/// | AddressSanitizer runtime on Windows has no LeakSanitizer and rejects
/// | `detect_leaks=1` at startup ("detect_leaks is not supported on this
/// | platform"), aborting every test binary before it runs. `PATH` carries
/// | the directory of the ASan runtime DLL; `INCLUDE`
/// | and `LIB` carry the MSVC (and, when installed, Windows SDK) directories.
pub fn build_env(toolchain : Toolchain) -> Map[String, String] {
  let env : Map[String, String] = Map([])
  env.set("CL", "/fsanitize=address")
  env.set("ASAN_OPTIONS", "detect_stack_use_after_return=0")
  env.set(
    "PATH",
    join_env_value([toolchain.bin], get_env_any(["PATH", "Path"])),
  )
  let include_dirs = [toolchain.include_dir]
  if toolchain.sdk_include != "" {
    include_dirs.push(toolchain.sdk_include + "/ucrt")
    include_dirs.push(toolchain.sdk_include + "/shared")
    include_dirs.push(toolchain.sdk_include + "/um")
  }
  env.set(
    "INCLUDE",
    join_env_value(include_dirs, get_env_any(["INCLUDE", "Include"])),
  )
  let lib = [toolchain.lib]
  if toolchain.sdk_lib != "" {
    lib.push(toolchain.sdk_lib + "/ucrt/x64")
    lib.push(toolchain.sdk_lib + "/um/x64")
  }
  env.set("LIB", join_env_value(lib, get_env_any(["LIB", "Lib"])))
  env
}
