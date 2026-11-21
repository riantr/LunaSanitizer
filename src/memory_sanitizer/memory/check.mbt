///|
/// Result of validating a memory range before an access.
#derive(Eq, Debug)
pub(all) enum AccessCheck {
  Ok
  Violation(@base.ErrorKind, @base.AllocMeta?, @base.Region)
}

///|
pub fn AccessCheck::is_ok(self : AccessCheck) -> Bool {
  self is Ok
}

///|
/// Validate `addr..addr+size`. Both endpoints are checked, and a range that
/// straddles two objects is reported against the object it starts in.
pub fn Space::check(
  self : Space,
  addr : @base.Addr,
  size : Int32,
) -> AccessCheck {
  if size <= 0 {
    return Ok
  }
  if !in_bounds(addr, size) {
    let region = @base.region_of(addr)
    return Violation(
      if region is Null {
        @base.ErrorKind::NullDereference
      } else {
        WildAccess
      },
      None,
      region,
    )
  }
  let first = self.check_one(addr)
  if !first.is_ok() {
    return first
  }
  let last = self.check_one(addr + size - 1)
  if !last.is_ok() {
    return last
  }
  match (self.find(addr), self.find(addr + size - 1)) {
    (Some(a), Some(b)) =>
      if a.id == b.id {
        Ok
      } else {
        Violation(
          overflow_kind(a, addr + size - 1),
          Some(a),
          @base.region_of(addr),
        )
      }
    _ => Ok
  }
}

///|
fn Space::check_one(self : Space, addr : @base.Addr) -> AccessCheck {
  let region = @base.region_of(addr)
  match self.find_index(addr) {
    Some(i) => {
      let m = self.allocs[i]
      if m.contains(addr) {
        if m.state is Freed {
          Violation(freed_kind(m), Some(m), region)
        } else {
          Ok
        }
      } else {
        Violation(overflow_kind(m, addr), Some(m), region)
      }
    }
    None =>
      match self.find_stale(addr) {
        Some(m) =>
          if m.contains(addr) {
            Violation(freed_kind(m), Some(m), region)
          } else {
            Violation(overflow_kind(m, addr), Some(m), region)
          }
        None =>
          Violation(
            if region is Null {
              @base.ErrorKind::NullDereference
            } else {
              WildAccess
            },
            None,
            region,
          )
      }
  }
}

///|
/// A released stack frame is a use-after-return, not a heap use-after-free.
fn freed_kind(m : @base.AllocMeta) -> @base.ErrorKind {
  match m.kind {
    Stack => StackUseAfterReturn
    Heap | Global => UseAfterFree
  }
}

///|
fn overflow_kind(m : @base.AllocMeta, addr : @base.Addr) -> @base.ErrorKind {
  match m.kind {
    Stack => StackBufferOverflow
    Global => GlobalBufferOverflow
    Heap => if addr < m.base { HeapBufferUnderflow } else { HeapBufferOverflow }
  }
}
