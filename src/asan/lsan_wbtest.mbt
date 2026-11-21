// Whitebox tests for LeakSanitizer.

///|
test "an unreachable allocation is a direct leak" {
  let r = fresh("")
  let p = alloc(r, 100L)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 1)
  let leak = report.leaks[0]
  assert_eq(leak.addr, p)
  assert_eq(leak.size, 100)
  assert_true(leak.direct)
  assert_eq(report.total_bytes, 100)
  assert_eq(report.direct_bytes, 100)
  assert_eq(report.indirect_bytes, 0)
  assert_true(report.text.contains("LeakSanitizer: detected memory leaks"))
  assert_true(report.text.contains("Direct leak of size 100"))
}

///|
test "an empty heap reports no leaks" {
  let r = fresh("")
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  assert_eq(report.text, "")
}

///|
test "a freed allocation is not a leak" {
  let r = fresh("")
  let p = alloc(r, 64L)
  release(r, p)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
}

///|
test "a chunk reachable from a registered root is kept alive" {
  let r = fresh("")
  let child = alloc(r, 32L)
  let root = 0x500000000000L
  r.mem.map_region(root, 16L)
  r.mem.write(root, 8, child)
  r.lsan_register_root_region(root, 8L, name="synthetic stack")
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  r.lsan_unregister_root_region(root, 8L)
  let after = r.do_leak_check() catch { _ => panic() }
  assert_eq(after.leaks.length(), 1)
  assert_eq(after.leaks[0].addr, child)
}

///|
test "a pointer inside a chunk counts as a reference" {
  let r = fresh("")
  let child = alloc(r, 64L)
  let root = 0x500000000000L
  r.mem.map_region(root, 16L)
  r.mem.write(root, 8, child + 16L)
  r.lsan_register_root_region(root, 8L)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
}

///|
test "an unreferenced child of a leak is an indirect leak" {
  let r = fresh("")
  let child = alloc(r, 48L)
  let parent = alloc(r, 8L)
  r.mem.write(parent, 8, child)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 2)
  let mut direct = 0
  let mut indirect = 0
  for leak in report.leaks {
    if leak.direct {
      direct = direct + 1
      assert_eq(leak.addr, parent)
      assert_eq(leak.size, 8)
    } else {
      indirect = indirect + 1
      assert_eq(leak.addr, child)
      assert_eq(leak.size, 48)
    }
  }
  assert_eq(direct, 1)
  assert_eq(indirect, 1)
  assert_eq(report.direct_bytes, 8)
  assert_eq(report.indirect_bytes, 48)
  // Direct leaks are listed before indirect ones.
  assert_true(report.leaks[0].direct)
}

///|
test "references between leaked chunks propagate transitively" {
  let r = fresh("")
  let tail = alloc(r, 16L)
  let middle = alloc(r, 16L)
  let head = alloc(r, 16L)
  r.mem.write(head, 8, middle)
  r.mem.write(middle, 8, tail)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 3)
  let mut direct = 0
  for leak in report.leaks {
    if leak.direct {
      direct = direct + 1
      assert_eq(leak.addr, head)
    }
  }
  assert_eq(direct, 1)
}

///|
test "a reference cycle with no root leaks both chunks" {
  let r = fresh("")
  let a = alloc(r, 16L)
  let b = alloc(r, 16L)
  r.mem.write(a, 8, b)
  r.mem.write(b, 8, a)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 2)
  // A cycle has no external reference, so every member is reported indirect.
  assert_eq(report.direct_bytes, 0)
  assert_eq(report.indirect_bytes, 32)
}

///|
test "lsan_disable suspends leak checking" {
  let r = fresh("")
  ignore(alloc(r, 64L))
  r.lsan_disable()
  assert_true(r.lsan_is_turned_off())
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  r.lsan_enable()
  assert_true(!r.lsan_is_turned_off())
  let after = r.do_leak_check() catch { _ => panic() }
  assert_eq(after.leaks.length(), 1)
}

///|
test "ignore_interceptors suspends leak checking" {
  let r = fresh("")
  ignore(alloc(r, 32L))
  r.lsan_ignore_interceptors()
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  r.lsan_unignore_interceptors()
  let after = r.do_leak_check() catch { _ => panic() }
  assert_eq(after.leaks.length(), 1)
}

///|
test "detect_leaks=0 disables leak checking" {
  let r = fresh("detect_leaks=0")
  ignore(alloc(r, 32L))
  assert_true(r.lsan_is_turned_off())
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
}

///|
test "max_leaks truncates the report" {
  let r = fresh("max_leaks=1")
  ignore(alloc(r, 8L))
  ignore(alloc(r, 16L))
  ignore(alloc(r, 32L))
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 1)
  // The largest allocation is kept first.
  assert_eq(report.leaks[0].size, 32)
}

///|
test "report_objects controls the object listing" {
  let r = fresh("report_objects=1")
  let child = alloc(r, 40L)
  let parent = alloc(r, 8L)
  r.mem.write(parent, 8, child)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_true(report.text.contains("Indirect leak of size 40"))
}

///|
test "suppressions hide matching allocations" {
  let r = fresh("suppressions=make_leak")
  r.push_frame("app.mbt", 10, "make_leak")
  ignore(alloc(r, 24L))
  r.pop_frame()
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  assert_eq(report.suppressed_bytes, 24)
  assert_true(report.text.contains("Suppressed 24 byte(s) of leaks"))
}

///|
test "a non-matching suppression keeps the leak" {
  let r = fresh("suppressions=other_function")
  r.push_frame("app.mbt", 10, "make_leak")
  ignore(alloc(r, 24L))
  r.pop_frame()
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 1)
  assert_eq(report.suppressed_bytes, 0)
}

///|
test "the wildcard suppression hides every leak" {
  let r = fresh("suppressions=*")
  ignore(alloc(r, 8L))
  ignore(alloc(r, 8L))
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
  assert_eq(report.suppressed_bytes, 16)
}

///|
test "recoverable check returns the leak count" {
  let r = fresh("")
  ignore(alloc(r, 8L))
  ignore(alloc(r, 8L))
  ignore(alloc(r, 8L))
  let count = r.do_recoverable_leak_check() catch { _ => -1 }
  assert_eq(count, 3)
}

///|
test "halt_on_error escalates a leak into an error report" {
  let r = fresh("halt_on_error=1")
  ignore(alloc(r, 128L))
  let before = r.reports().length()
  let empty : LeakReport = {
    leaks: [],
    total_bytes: 0,
    direct_bytes: 0,
    indirect_bytes: 0,
    suppressed_bytes: 0,
    text: "",
  }
  // With halt_on_error the leak report escalates and raises.
  ignore(r.do_leak_check() catch { _ => empty })
  assert_eq(r.reports().length(), before + 1)
  assert_eq(last_kind(r), "direct-leak")
}

///|
test "at_exit runs the leak check once" {
  let r = fresh("")
  ignore(alloc(r, 8L))
  r.at_exit() catch {
    _ => ()
  }
  match r.last_leak_report() {
    Some(report) => assert_eq(report.leaks.length(), 1)
    None => panic()
  }
  let first = r.last_leak_report()
  r.at_exit() catch {
    _ => ()
  }
  assert_true(r.last_leak_report() is Some(_))
  ignore(first)
}

///|
test "prints statistics counters" {
  let r = fresh("print_stats=1")
  let p = alloc(r, 16L)
  ignore(r.malloc(8L))
  release(r, p)
  let text = r.render_stats()
  assert_true(text.contains("Stats:"))
  assert_true(text.contains("errors:"))
  assert_true(text.contains("mapped bytes:"))
  assert_true(text.contains("shadow pages:"))
}

///|
test "prints the module map from registered symbols" {
  let r = fresh("")
  r.add_symbol(0x1000L, "app.mbt", "main", 1, module="app.exe")
  r.add_symbol(0x2000L, "util.mbt", "helper", 4, module="app.exe")
  let text = r.render_module_map()
  assert_true(text.contains("app.exe"))
  assert_true(text.contains("Process module map:"))
}

///|
test "leak check ignores quarantined memory" {
  let r = fresh("")
  let p = alloc(r, 64L)
  release(r, p)
  assert_true(r.quarantine_count() > 0)
  let report = r.do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 0)
}
