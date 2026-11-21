///|
/// Everything one sanitized run produces.
#derive(Debug)
pub(all) struct Outcome {
  /// False when the source did not compile.
  ok : Bool
  compile_error : String
  /// Sanitizer exit status: 0 clean, 1 defects found, 2 compile error.
  status : Int32
  /// The value the program returned.
  value : UInt64
  /// What the program printed.
  output : String
  /// The rendered MSan-style report, empty when the run is clean.
  report : String
  count : Int32
  steps : Int32
  abort_reason : String
}

///|
/// Compile and execute a C program under the sanitizer.
pub fn run(
  source : String,
  file~ : String = "<source>",
  options~ : @base.Options = @base.Options::default(),
) -> Outcome {
  let compiled = Ok(@lang.compile_source(source, file~)) catch { e => Err(e) }
  let program = match compiled {
    Ok(p) => p
    Err(Msg(m)) =>
      return {
        ok: false,
        compile_error: m,
        status: 2,
        value: 0,
        output: "",
        report: "",
        count: 0,
        steps: 0,
        abort_reason: "",
      }
  }
  let machine = @vm.Machine::new(program, options~)
  let status = machine.run()
  {
    ok: true,
    compile_error: "",
    status,
    value: machine.exit_value().bits,
    output: machine.output(),
    report: @report.render_all(machine.sink(), machine.space()),
    count: machine.sink().count(),
    steps: machine.steps(),
    abort_reason: machine.abort_reason(),
  }
}
