///|
/// The tests of the sanitizer engine drive the engine directly, without real
/// threads, so that an interleaving can be described exactly.

///|
/// A fresh engine for one test.
fn fresh(options : @tsan.Options) -> Unit {
  @tsan.initialize_with(options)
}

///|
/// The options with the defaults.
fn default_options() -> @tsan.Options {
  @tsan.Options::default()
}

///|
test "options: defaults" {
  let options = default_options()
  assert_eq(options.history_size, 4)
  assert_eq(options.exitcode, 66)
  assert_eq(options.halt_on_error, false)
  assert_eq(options.report_bugs, true)
  assert_eq(options.report_thread_leaks, true)
  assert_eq(options.detect_deadlocks, true)
  assert_eq(options.max_threads, 64)
}

///|
test "options: parse a full option string" {
  let options = @tsan.parse_options(
    "history_size=2:exitcode=70:halt_on_error=1:report_bugs=0:detect_deadlocks=false:log_path=out.txt",
  )
  assert_eq(options.history_size, 2)
  assert_eq(options.exitcode, 70)
  assert_eq(options.halt_on_error, true)
  assert_eq(options.report_bugs, false)
  assert_eq(options.detect_deadlocks, false)
  assert_eq(options.log_path, "out.txt")
}

///|
test "options: unknown flag is rejected" {
  let failed = try {
    let _ = @tsan.parse_options("no_such_option=1")
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "options: malformed value is rejected" {
  let bad_value = try {
    let _ = @tsan.parse_options("history_size=abc")
    false
  } catch {
    _ => true
  }
  assert_true(bad_value)
  let missing_value = try {
    let _ = @tsan.parse_options("history_size")
    false
  } catch {
    _ => true
  }
  assert_true(missing_value)
}

///|
test "race: two threads write the same address" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.access_as(2L, buf, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 1)
  assert_eq(@tsan.report_count(), 1)
  assert_eq(@tsan.report_kinds(), [0])
}

///|
test "race: a read and a write conflict" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.access_as(2L, buf, 8, @tsan.Read)
  assert_eq(@tsan.race_count(), 1)
}

///|
test "race: two reads do not conflict" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Read)
  @tsan.access_as(2L, buf, 8, @tsan.Read)
  assert_eq(@tsan.race_count(), 0)
}

///|
test "race: different addresses do not conflict" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.access_as(2L, buf + 8L, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 0)
}

///|
test "race: the same thread never races with itself" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 0)
}

///|
test "race: a mutex orders the accesses" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  let lock = @tsan.mutex_create()
  @tsan.mutex_lock_as(1L, lock)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.mutex_unlock_as(1L, lock)
  @tsan.mutex_lock_as(2L, lock)
  @tsan.access_as(2L, buf, 8, @tsan.Write)
  @tsan.mutex_unlock_as(2L, lock)
  assert_eq(@tsan.race_count(), 0)
}

///|
test "race: a mutex that is not shared does not order the accesses" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  let lock = @tsan.mutex_create()
  @tsan.mutex_lock_as(1L, lock)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.mutex_unlock_as(1L, lock)
  @tsan.access_as(2L, buf, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 1)
}

///|
test "race: two atomic accesses do not conflict" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.AtomicWrite)
  @tsan.access_as(2L, buf, 8, @tsan.AtomicRead)
  assert_eq(@tsan.race_count(), 0)
}

///|
test "race: an atomic access conflicts with a plain one" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.AtomicWrite)
  @tsan.access_as(2L, buf, 8, @tsan.Read)
  assert_eq(@tsan.race_count(), 1)
}

///|
test "race: report_bugs=0 collects without reporting" {
  let options = default_options()
  let opts = @ref.Ref(options)
  @tsan.apply_option(opts, "report_bugs", "0")
  fresh(opts.val)
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.access_as(2L, buf, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 1)
  assert_eq(@tsan.report_count(), 0)
}

///|
test "deadlock: a lock order inversion is reported" {
  fresh(default_options())
  let m1 = @tsan.mutex_create()
  let m2 = @tsan.mutex_create()
  @tsan.mutex_lock_as(1L, m1)
  @tsan.mutex_lock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m1)
  @tsan.mutex_lock_as(2L, m2)
  @tsan.mutex_lock_as(2L, m1)
  @tsan.mutex_unlock_as(2L, m1)
  @tsan.mutex_unlock_as(2L, m2)
  assert_eq(@tsan.report_count(), 1)
  assert_eq(@tsan.report_kinds(), [1])
}

///|
test "deadlock: the same order twice is fine" {
  fresh(default_options())
  let m1 = @tsan.mutex_create()
  let m2 = @tsan.mutex_create()
  @tsan.mutex_lock_as(1L, m1)
  @tsan.mutex_lock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m2)
  @tsan.mutex_unlock_as(1L, m1)
  @tsan.mutex_lock_as(2L, m1)
  @tsan.mutex_lock_as(2L, m2)
  @tsan.mutex_unlock_as(2L, m2)
  @tsan.mutex_unlock_as(2L, m1)
  assert_eq(@tsan.report_count(), 0)
}

///|
test "mutex: unlocking a free mutex is reported" {
  fresh(default_options())
  let lock = @tsan.mutex_create()
  @tsan.mutex_unlock_as(1L, lock)
  assert_eq(@tsan.report_count(), 1)
  assert_eq(@tsan.report_kinds(), [3])
}

///|
test "mutex: destroying a locked mutex is reported" {
  fresh(default_options())
  let lock = @tsan.mutex_create()
  @tsan.mutex_lock_as(1L, lock)
  @tsan.mutex_destroy(lock)
  assert_eq(@tsan.report_count(), 1)
  assert_eq(@tsan.report_kinds(), [2])
}

///|
test "annotations: release and acquire order the accesses" {
  fresh(default_options())
  let buf = @tsan.allocate(64)
  @tsan.access_as(1L, buf, 8, @tsan.Write)
  @tsan.release_as(1L, buf)
  @tsan.acquire_as(2L, buf)
  @tsan.access_as(2L, buf, 8, @tsan.Write)
  assert_eq(@tsan.race_count(), 0)
}
