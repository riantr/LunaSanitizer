// A deliberately vulnerable MoonBit program used by the tests of
// DataFlowSanitizer. It must not be compiled as part of the tool.

/// | Reads a line from the standard input.
fn read_user_input() -> String {
  read_line()
}

/// | Runs a shell command.
fn run_command(command : String) -> Unit {
  exec(command)
}

/// | Builds a command out of untrusted input and runs it.
fn build_and_run(user_input : String) -> Unit {
  let command = "echo " + user_input
  run_command(command)
}

/// | A tainted value that reaches a sink through several steps.
fn indirect_flow(user_input : String) -> Unit {
  let intermediate = user_input
  let final_value = "prefix:" + intermediate
  exec(final_value)
}

/// | The same flow, but sanitized on the way.
fn sanitized_flow(user_input : String) -> Unit {
  let safe = escape_html(user_input)
  exec(safe)
}

/// | A tainted value that reaches a sink through a function call.
fn call_flow(user_input : String) -> Unit {
  run_command(user_input)
}

/// | A tainted value that is only used in a safe way.
fn safe_flow(user_input : String) -> String {
  let length = user_input.length()
  "ok".repeat(length)
}

fn main {
  let input = read_user_input()
  build_and_run(input)
  indirect_flow(input)
  sanitized_flow(input)
  call_flow(input)
  safe_flow(input)
}
