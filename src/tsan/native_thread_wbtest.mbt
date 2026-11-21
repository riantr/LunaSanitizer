///|
/// The tests of the native backend: they use real operating system threads.
#cfg(target="native")
test "native: two threads that race are reported" {
  initialize_with(Options::default())
  let buf = allocate(64)
  let a = spawn("A", fn() {
    for _ in 0..<40 {
      write8(buf, 1)
      yield_now()
    }
  })
  let b = spawn("B", fn() {
    for _ in 0..<40 {
      write8(buf, 2)
      yield_now()
    }
  })
  join(a)
  join(b)
  assert_true(race_count() > 0)
}

///|
#cfg(target="native")
test "native: a mutex removes the race" {
  initialize_with(Options::default())
  let buf = allocate(64)
  let lock = mutex_create()
  let a = spawn("A", fn() {
    for _ in 0..<40 {
      mutex_lock(lock)
      write8(buf, 1)
      mutex_unlock(lock)
    }
  })
  let b = spawn("B", fn() {
    for _ in 0..<40 {
      mutex_lock(lock)
      write8(buf, 2)
      mutex_unlock(lock)
    }
  })
  join(a)
  join(b)
  assert_eq(race_count(), 0)
}

///|
#cfg(target="native")
test "native: a joined thread is not a leak" {
  initialize_with(Options::default())
  let a = spawn("short-lived", fn() { write8(allocate(16), 1) })
  join(a)
  let _ = finish()
  let mut leaks = 0
  for kind in report_kinds() {
    if kind == bug_kind_as_int(ThreadLeak) {
      leaks = leaks + 1
    }
  }
  assert_eq(leaks, 0)
}
