///|
/// | The options the driver was invoked with.
pub(all) struct Options {
  mut target : String
  mut config : String?
  mut as_json : Bool
  mut list : Bool
  mut help : Bool
}

///|
/// | The usage message of the driver.
pub fn usage() -> String {
  let lines = [
    "riantr/LunaSanitizer -- the MoonBit sanitizer family", "", "Usage:", "  moonx riantr/LunaSanitizer@latest <target> [options]",
    "", "  <target>  a registry coordinate (author/module[@version]) or a path",
    "", "Options:", "  --config <file>  read the taint policy from a JSON file",
    "  --json           print the findings as JSON", "  --list           list the sanitizers in this module and exit",
    "  -h, --help       show this message", "", "Examples:", "  moonx riantr/LunaSanitizer@latest riantr/moonbit_doubleML@latest",
    "  moonx riantr/LunaSanitizer@latest ./my-project --json",
  ]
  let builder = StringBuilder()
  let mut first = true
  for line in lines {
    if !first {
      builder.write_string("\n")
    }
    first = false
    builder.write_string(line)
  }
  builder.to_string()
}

///|
/// | Parse the command line arguments.
///
/// | `args` is the whole argv, program name included, exactly as
/// | `moonbitlang/core/env.args()` returns it.
pub fn parse_options(args : Array[String]) -> Options {
  let options = {
    target: "",
    config: None,
    as_json: false,
    list: false,
    help: false,
  }
  let mut index = 1
  while index < args.length() {
    let argument = args[index]
    if argument == "--json" {
      options.as_json = true
    } else if argument == "--list" {
      options.list = true
    } else if argument == "--help" || argument == "-h" {
      options.help = true
    } else if argument == "--config" {
      index = index + 1
      if index < args.length() {
        options.config = Some(args[index])
      }
    } else if !argument.has_prefix("-") && options.target == "" {
      options.target = argument
    }
    index = index + 1
  }
  options
}

///|
/// | Run the driver and return the exit code.
///
/// | 0 means the target is clean (or the driver only printed help), 1 means
/// | the scan found something, 2 means the target could not be located and 3
/// | means the scan was clean but could not read every file of the target.
pub async fn run(args : Array[String]) -> Int32 {
  let options = parse_options(args)
  if options.help {
    println(usage())
    return 0
  }
  if options.list {
    print_family()
    return 0
  }
  if options.target == "" {
    println(usage())
    print_family()
    return 0
  }
  let target = options.target
  let directory = if is_coordinate(target) {
    let fetched = fetch(target)
    if fetched == "" {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
    fetched
  } else {
    if !@afs.exists(target) {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
    target
  }
  let policy = load_policy(options.config)
  scan(target, directory, policy, options.as_json)
}
