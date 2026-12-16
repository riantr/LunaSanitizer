///|
/// | The static audit of a target's source: the constructs a memory or
/// | undefined-behaviour sanitizer can reason about.
///
/// | MoonBit has no compiler instrumentation pass for a sanitizer to hook
/// | into, so a sanitizer can only observe what reaches its own API (or what
/// | the generated C does when the native backend is compiled with a C
/// | sanitizer). The audit names those places in the target's own packages:
/// | raw memory calls the AddressSanitizer run can interpose, and arithmetic
/// | constructs a C-style undefined-behaviour check would inspect. It is a
/// | surface count, not a verdict of correctness: a call site it lists is
/// | checked at run time by the tests that reach it, and a candidate it lists
/// | is only a construct where a check could fire.
using @syntax {trait IterVisitor, type LongIdent}

///|
/// | One construct of the target's source that a runtime sanitizer can reason
/// | about.
pub(all) struct Candidate {
  /// | The file, relative to the target root, with `/` separators.
  file : String
  line : Int32
  column : Int32
  /// | One of `division`, `modulo`, `shift`, `allocation`, `release`,
  /// | `raw-memory`.
  kind : String
  /// | The operator or callee name the construct was matched on.
  detail : String
}

///|
/// | The static audit of a target module.
pub(all) struct AuditReport {
  source : String
  /// | `.mbt` files of the target's packages (test files included).
  files : Int32
  /// | Files that were read and parsed without a single error.
  parsed : Int32
  /// | Files the parser rejected (they are still audited: the parser
  /// | recovers and returns the part it understood).
  parse_errors : Int32
  /// | Files that could not be read at all.
  unreadable : Int32
  candidates : Array[Candidate]
}

///|
/// | The files the audit did not cover in full. An audit that did not cover
/// | every file must not report itself as clean.
pub fn AuditReport::incomplete(self : AuditReport) -> Int32 {
  self.files - self.parsed
}

///|
/// | The memory-surface kinds a native AddressSanitizer run can interpose.
pub fn memory_kinds() -> Array[String] {
  ["allocation", "release", "raw-memory"]
}

///|
/// | The arithmetic kinds a undefined-behaviour audit inspects.
pub fn check_kinds() -> Array[String] {
  ["division", "modulo", "shift"]
}

///|
/// | The name a long identifier refers to, with its package qualifier
/// | dropped.
fn ident_name(long : LongIdent) -> String {
  match long {
    Ident(name~) => name
    Dot(pkg=_, id~) => id
  }
}

///|
/// | The kind of a raw memory API name, if it is one.
fn memory_api_kind(name : String) -> String? {
  match name {
    "malloc" | "calloc" | "realloc" | "strdup" => Some("allocation")
    "free" => Some("release")
    "memcpy" | "memmove" | "memset" | "memcmp" => Some("raw-memory")
    _ => None
  }
}

///|
/// | The kind of an infix operator, if a sanitizer would inspect it.
fn operator_kind(name : String) -> String? {
  match name {
    "/" => Some("division")
    "%" => Some("modulo")
    "<<" | ">>" => Some("shift")
    _ => None
  }
}

///|
priv struct AuditVisitor {
  file : String
  candidates : Array[Candidate]
}

///|
fn AuditVisitor::record(
  self : AuditVisitor,
  kind : String,
  detail : String,
  loc : @basic.Location,
) -> Unit {
  self.candidates.push({
    file: self.file,
    line: loc.start.lnum,
    column: loc.start.column(),
    kind,
    detail,
  })
}

///|
fn AuditVisitor::record_named(
  self : AuditVisitor,
  name : String,
  loc : @basic.Location,
) -> Unit {
  match memory_api_kind(name) {
    Some(kind) => self.record(kind, name, loc)
    None => ()
  }
}

///|
impl IterVisitor for AuditVisitor with fn visit_Expr_Infix(
  env,
  op~,
  lhs~,
  rhs~,
  loc~,
) {
  let name = ident_name(op.name)
  match operator_kind(name) {
    Some(kind) => env.record(kind, name, loc)
    None => ()
  }
  IterVisitor::visit_Expr_Infix(IterVisitor::base(env), op~, lhs~, rhs~, loc~)
}

///|
impl IterVisitor for AuditVisitor with fn visit_Expr_Apply(
  env,
  func~,
  args~,
  loc~,
) {
  match func {
    // A bare or package-qualified call (`free(p)`, `@c.memcpy(...)`). A
    // `Type::name(...)` call is NOT a memory API even when the name matches:
    // `@optim.Bound::free()` is an enum constructor, not a heap release.
    Ident(id~, loc=_) => env.record_named(ident_name(id.name), loc)
    _ => ()
  }
  IterVisitor::visit_Expr_Apply(IterVisitor::base(env), func~, args~, loc~)
}

///|
impl IterVisitor for AuditVisitor with fn visit_Expr_DotApply(
  env,
  self~,
  method_name~,
  args~,
  return_self~,
  loc~,
) {
  env.record_named(method_name.name, loc)
  IterVisitor::visit_Expr_DotApply(
    IterVisitor::base(env),
    self~,
    method_name~,
    args~,
    return_self~,
    loc~,
  )
}

///|
/// | Audit one source text. Returns the candidates it contains and the number
/// | of parser reports (0 when the file parsed cleanly).
pub fn audit_source(
  source : String,
  file : String,
) -> (Array[Candidate], Int32) {
  let (impls, reports) = @parser.parse_string(source, name=file)
  let visitor = { file, candidates: [], }
  for impl_ in impls {
    IterVisitor::visit_Impl(visitor, impl_)
  }
  (visitor.candidates, reports.length())
}

///|
/// | Audit every package of the module at `root`.
///
/// | The walk is package based (the same package list the native run uses),
/// | so a nested module or workspace inside the target -- a `qa/` harness, a
/// | vendored checkout -- is not part of the evidence. Only `.mbt` files
/// | directly inside a package directory belong to the package.
pub fn audit_project(root : String) -> AuditReport {
  let base = @project.normalize_root(root)
  let candidates : Array[Candidate] = []
  let mut files = 0
  let mut parsed = 0
  let mut parse_errors = 0
  let mut unreadable = 0
  for pkg in find_packages(base) {
    let directory = if pkg == "." { base } else { base + "/" + pkg }
    let entries : Array[String] = []
    match (Some(@fs.read_dir(directory)) catch { _ => None }) {
      Some(list) =>
        for name in list {
          entries.push(name)
        }
      None => continue
    }
    sort_strings(entries)
    for name in entries {
      if !name.has_suffix(".mbt") {
        continue
      }
      let path = directory + "/" + name
      let is_directory = match (Some(@fs.is_dir(path)) catch { _ => None }) {
        Some(value) => value
        None => false
      }
      if is_directory {
        continue
      }
      files = files + 1
      let relative = if pkg == "." { name } else { pkg + "/" + name }
      let content = match
        (Some(@fs.read_file_to_string(path)) catch { _ => None }) {
        Some(text) => text
        None => {
          unreadable = unreadable + 1
          continue
        }
      }
      let (found, reports) = audit_source(content, relative)
      for candidate in found {
        candidates.push(candidate)
      }
      if reports == 0 {
        parsed = parsed + 1
      } else {
        parse_errors = parse_errors + 1
      }
    }
  }
  { source: base, files, parsed, parse_errors, unreadable, candidates, }
}

///|
/// | The candidates whose kind is in `kinds`, in the order they were found.
pub fn candidates_of(
  candidates : Array[Candidate],
  kinds : Array[String],
) -> Array[Candidate] {
  let out : Array[Candidate] = []
  for candidate in candidates {
    if kinds.contains(candidate.kind) {
      out.push(candidate)
    }
  }
  out
}

///|
/// | The count of candidates of one kind.
pub fn count_kind(candidates : Array[Candidate], kind : String) -> Int32 {
  let mut count = 0
  for candidate in candidates {
    if candidate.kind == kind {
      count = count + 1
    }
  }
  count
}

///|
/// | One greppable `CANDIDATE` line.
pub fn format_candidate(candidate : Candidate) -> String {
  "CANDIDATE\t\{candidate.file}:\{candidate.line}:\{candidate.column}\t\{candidate.kind}\t\{candidate.detail}"
}

///|
/// | The `CANDIDATE` lines of the given kinds.
pub fn candidate_lines(
  candidates : Array[Candidate],
  kinds : Array[String],
) -> Array[String] {
  let lines : Array[String] = []
  for candidate in candidates_of(candidates, kinds) {
    lines.push(format_candidate(candidate))
  }
  lines
}

///|
/// | The `SURFACE` lines of the memory kinds: one count per kind followed by
/// | one `SURFACE_SITE` line per call site.
pub fn surface_lines(candidates : Array[Candidate]) -> Array[String] {
  let lines : Array[String] = []
  for kind in memory_kinds() {
    lines.push("SURFACE\t\{kind}\t\{count_kind(candidates, kind)}")
  }
  for candidate in candidates_of(candidates, memory_kinds()) {
    let line = "SURFACE_SITE\t\{candidate.file}:\{candidate.line}:\{candidate.column}\t\{candidate.kind}\t\{candidate.detail}"
    lines.push(line)
  }
  lines
}

///|
/// | What a native AddressSanitizer run covers, stated the same way in every
/// | mode.
pub const ASAN_COVERAGE : String = "native ASan (CL=/fsanitize=address) instruments the C that the native backend generates for every package, so a heap overflow, a use-after-free or a double-free in generated code is caught; the MoonBit runtime is prebuilt and not instrumented, GC-managed arrays are checked by the runtime, and stack-use-after-return detection is off (detect_stack_use_after_return=0)"

///|
/// | What the leak-detection mode adds, and what it cannot claim.
pub const LEAK_COVERAGE : String = "the MSVC AddressSanitizer runtime on Windows has no LeakSanitizer: ASAN_OPTIONS detect_leaks=1 is rejected at startup (detect_leaks is not supported on this platform), so this run does not claim a dynamic leak check; what it establishes is the native AddressSanitizer result plus the static allocation/release surface below; the leaksanitizer engine tracks only allocations made through its own API (malloc/calloc/realloc/strdup/track), and a test binary that uses that API reports a leak as ERROR: LeakSanitizer and exits 23"

///|
/// | The evidence lines that accompany a native AddressSanitizer run of the
/// | target at `source`: what the instrumentation covers, what leak detection
/// | can and cannot claim, and the static memory surface of the target.
pub fn native_evidence_lines(
  source : String,
  leak_detection : Bool,
) -> Array[String] {
  let lines : Array[String] = []
  lines.push("EVIDENCE\t" + ASAN_COVERAGE)
  if leak_detection {
    lines.push("EVIDENCE\t" + LEAK_COVERAGE)
  }
  let report = audit_project(source)
  lines.push(
    "SURFACE_FILES\t\{report.files} (parsed=\{report.parsed}, incomplete=\{report.incomplete()})",
  )
  for line in surface_lines(report.candidates) {
    lines.push(line)
  }
  lines
}
