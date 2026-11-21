///|
/// A tour of the RealtimeSanitizer runtime.
///
/// The cases below show the three ways a program breaks the real time
/// contract: it allocates inside a real-time context, it calls a function
/// that blocks, and it takes a mutex. The last case shows that a scoped
/// disabler hides the same allocation from the sanitizer.
fn main raise {
  let options = @rtsan.Options::default()
  options.halt_on_error = false
  options.print_stats_on_exit = true
  @rtsan.initialize_with(options)

  println("=== 1. allocating inside a real-time context ===")
  allocate_in_real_time()
  let _ = @rtsan.flush_reports()

  println("")
  println("=== 2. calling a blocking function inside a real-time context ===")
  call_blocking_function()
  let _ = @rtsan.flush_reports()

  println("")
  println("=== 3. taking a mutex inside a real-time context ===")
  lock_mutex_in_real_time()
  let _ = @rtsan.flush_reports()

  println("")
  println("=== 4. the same allocation, but the checks are suspended ===")
  allocate_with_disabler()
  let _ = @rtsan.flush_reports()

  println("")
  println("=== 5. a real thread that breaks the contract ===")
  run_worker()
  let _ = @rtsan.flush_reports()

  let violations = @rtsan.finish()
  println("")
  println("the sanitizer observed \{violations} violations")
}

///|
/// Allocate memory inside a real-time context.
fn allocate_in_real_time() -> Unit raise {
  @rtsan.func_entry()
  @rtsan.nonblocking(() => {
    let buffer = @rtsan.allocate(64)
    @rtsan.free(buffer)
  })
  @rtsan.func_exit()
}

///|
/// Call a function that blocks inside a real-time context.
fn call_blocking_function() -> Unit raise {
  @rtsan.func_entry()
  @rtsan.nonblocking(() => @rtsan.blocking_call("wait_for_permission", () => ()))
  @rtsan.func_exit()
}

///|
/// Take a mutex inside a real-time context.
fn lock_mutex_in_real_time() -> Unit raise {
  let mutex = @rtsan.mutex_create()
  @rtsan.func_entry()
  @rtsan.nonblocking(() => {
    @rtsan.mutex_lock(mutex)
    @rtsan.mutex_unlock(mutex)
  })
  @rtsan.func_exit()
  @rtsan.mutex_destroy(mutex)
}

///|
/// Allocate memory inside a real-time context while the checks of the
/// sanitizer are suspended.
fn allocate_with_disabler() -> Unit raise {
  @rtsan.func_entry()
  @rtsan.nonblocking(() => {
    @rtsan.scoped_disabler(() => {
      let buffer = @rtsan.allocate(64)
      @rtsan.free(buffer)
    })
  })
  @rtsan.func_exit()
}

///|
/// Run a real operating system thread that breaks the real time contract.
fn run_worker() -> Unit raise {
  if !@rtsan.threads_available() {
    println("this build has no real threads")
    return
  }
  let worker = @rtsan.spawn("audio-callback", () => {
    @rtsan.func_entry()
    @rtsan.nonblocking(() => {
      let buffer = @rtsan.allocate(32)
      @rtsan.free(buffer)
    })
    @rtsan.func_exit()
  })
  @rtsan.join(worker)
}
