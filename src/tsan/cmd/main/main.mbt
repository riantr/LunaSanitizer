///|
/// A tour of the ThreadSanitizer runtime.
///
/// The first two cases use real operating system threads; the last two drive
/// the engine directly so that the interleaving is exactly known.
fn main raise {
  @tsan.initialize_with(@tsan.Options::default())
  let buf = @tsan.allocate(64)
  let guarded = @tsan.allocate(64)
  println("=== 1. two threads write the same word without synchronisation ===")
  run_race(buf)
  println("")
  println("=== 2. the same access, but guarded by a mutex ===")
  run_synchronised(guarded)
  println("")
  println("=== 3. a lock order inversion is a potential deadlock ===")
  run_lock_order_inversion()
  println("")
  println("=== 4. a thread that never finishes is a leak ===")
  run_thread_leak()
  let _ = @tsan.finish()
  let _ = @tsan.flush_reports()
  println("")
  println("races found: \{@tsan.race_count()}")
  @tsan.free(buf)
  @tsan.free(guarded)
}

///|
/// Two threads hammer the same word; the sanitizer must report the race.
fn run_race(buf : Int64) -> Unit raise {
  let a = @tsan.spawn("worker-A", fn() {
    for _ in 0..<50 {
      @tsan.write8(buf, 1)
      @tsan.yield_now()
    }
  })
  let b = @tsan.spawn("worker-B", fn() {
    for _ in 0..<50 {
      @tsan.write8(buf, 2)
      @tsan.yield_now()
    }
  })
  @tsan.join(a)
  @tsan.join(b)
}

///|
/// The same access, but both threads take the same mutex first.
fn run_synchronised(buf : Int64) -> Unit raise {
  let lock = @tsan.mutex_create()
  let a = @tsan.spawn("worker-A", fn() {
    for _ in 0..<50 {
      @tsan.mutex_lock(lock)
      @tsan.write8(buf, 3)
      @tsan.mutex_unlock(lock)
    }
  })
  let b = @tsan.spawn("worker-B", fn() {
    for _ in 0..<50 {
      @tsan.mutex_lock(lock)
      @tsan.write8(buf, 4)
      @tsan.mutex_unlock(lock)
    }
  })
  @tsan.join(a)
  @tsan.join(b)
  @tsan.mutex_destroy(lock)
  println("no race is reported for the synchronised accesses")
}

///|
/// Two threads take the two mutexes in opposite order.
///
/// The threads are simulated here: two real threads would simply deadlock,
/// and the sanitizer would never get to report the inversion.
fn run_lock_order_inversion() -> Unit {
  let m1 = @tsan.mutex_create()
  let m2 = @tsan.mutex_create()
  @tsan.func_entry()
  @tsan.mutex_lock_as(1L, m1)
  @tsan.mutex_lock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m1)
  @tsan.func_exit()
  @tsan.func_entry()
  @tsan.mutex_lock_as(2L, m2)
  @tsan.mutex_lock_as(2L, m1)
  @tsan.mutex_unlock_as(2L, m1)
  @tsan.mutex_unlock_as(2L, m2)
  @tsan.func_exit()
  @tsan.thread_finished(1L)
  @tsan.thread_finished(2L)
}

///|
/// A thread that is still running when the sanitizer finishes is a leak.
fn run_thread_leak() -> Unit raise {
  let _ = @tsan.spawn("leaky", fn() { @tsan.sleep_ms(300L) })
  // Give the leaked thread the time to register itself.
  @tsan.sleep_ms(50L)
}
