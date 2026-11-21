// Container annotations: `__sanitizer_annotate_contiguous_container` and the
// double-ended variant used by deque-like structures.
//
// A contiguous container reserves `[beg, end)` but only `[beg, mid)` is
// addressable. The tail `[mid, end)` carries `kAsanContiguousContainerMagic`
// (0xfc) so a read past `size()` but inside `capacity()` is reported as
// `container-overflow` instead of silently succeeding.

///|
/// ASan requires both ends of an annotated range to be granule aligned.
fn granule_aligned(addr : Int64) -> Bool {
  (addr & 7L) == 0L
}

///|
/// Rewrite the shadow of `[beg, end)` so that exactly `[active_beg, active_end)`
/// is addressable and the rest carries the container-overflow magic.
///
/// Granule-exact at the trailing edge: a granule straddling `active_end` keeps
/// its addressable prefix, so overflow is reported at the exact byte rather
/// than at a rounded boundary. The double-ended variant additionally starts
/// the window at `active_beg`, which ASan requires to be granule aligned.
fn Runtime::apply_container_window(
  self : Runtime,
  beg : Int64,
  end : Int64,
  active_beg : Int64,
  active_end : Int64,
) -> Unit {
  let g_end = round_up_to(end, 8L)
  let mut g = beg & -8L
  while g < g_end {
    let value = if g + 8L <= active_beg || g >= active_end {
      CONTAINER_OVERFLOW_MAGIC
    } else if g + 8L <= active_end {
      0
    } else {
      (active_end - g).to_int()
    }
    self.shadow.set(g, value)
    g = g + 8L
  }
}

///|
/// `__sanitizer_annotate_contiguous_container`.
///
/// `old_mid` is the previous end of the addressable region, `new_mid` the new
/// one. Growing unpoisons `[old_mid, new_mid)`, shrinking poisons
/// `[new_mid, old_mid)` with the container-overflow magic.
pub fn Runtime::annotate_contiguous_container(
  self : Runtime,
  beg : Int64,
  end : Int64,
  old_mid : Int64,
  new_mid : Int64,
) -> Unit raise AsanError {
  ensure_init()
  if !self.options.detect_container_overflow {
    return
  }
  if beg > end ||
    old_mid < beg ||
    old_mid > end ||
    new_mid < beg ||
    new_mid > end {
    self.report_error(InvalidPointerPair, beg, 0, Unknown, extra=[
      "container annotation requires beg <= old_mid <= end and beg <= new_mid <= end",
    ])
    return
  }
  if !granule_aligned(beg) || !granule_aligned(end) {
    self.report_error(InvalidPointerPair, beg, 0, Unknown, extra=[
      "container annotation range must be 8-byte aligned",
    ])
    return
  }
  if !self.mem.is_mapped_range(beg, end - beg) {
    self.report_error(InvalidPointerPair, beg, 0, Unknown, extra=[
      "\{self.describe_address(beg)}",
    ])
    return
  }
  self.apply_container_window(beg, end, beg, new_mid)
  match self.find_chunk(beg) {
    Some(chunk) => {
      chunk.container_beg = Some(beg)
      chunk.container_end = Some(new_mid)
    }
    None => ()
  }
}

///|
/// `__sanitizer_annotate_double_ended_contiguous_container`.
///
/// Used by deque: `[beg, end)` is the storage, `[old_beg_mid, old_end_mid)` the
/// addressable window. Both edges move independently.
pub fn Runtime::annotate_double_ended_contiguous_container(
  self : Runtime,
  beg : Int64,
  end : Int64,
  old_beg_mid : Int64,
  old_end_mid : Int64,
  new_beg_mid : Int64,
  new_end_mid : Int64,
) -> Unit raise AsanError {
  ensure_init()
  if !self.options.detect_container_overflow {
    return
  }
  if beg > end ||
    old_beg_mid < beg ||
    old_beg_mid > old_end_mid ||
    old_end_mid > end ||
    new_beg_mid < beg ||
    new_beg_mid > new_end_mid ||
    new_end_mid > end {
    self.report_error(InvalidPointerPair, beg, 0, Unknown, extra=[
      "invalid double-ended container annotation bounds",
    ])
    return
  }
  if !granule_aligned(beg) || !granule_aligned(end) {
    self.report_error(InvalidPointerPair, beg, 0, Unknown, extra=[
      "container annotation range must be 8-byte aligned",
    ])
    return
  }
  // Rewrite the whole window: the front edge poisons [beg, new_beg_mid) and
  // the back edge poisons [new_end_mid, end).
  self.apply_container_window(beg, end, new_beg_mid, new_end_mid)
  match self.find_chunk(beg) {
    Some(chunk) => {
      chunk.container_beg = Some(new_beg_mid)
      chunk.container_end = Some(new_end_mid)
    }
    None => ()
  }
}

///|
/// `__sanitizer_contiguous_container_find_bad_address`.
///
/// Returns the first address in `[beg, end)` whose shadow disagrees with the
/// declared layout (`[beg, mid)` addressable, `[mid, end)` poisoned), or 0 when
/// the annotation is consistent. std::vector uses this to verify itself.
pub fn Runtime::contiguous_container_find_bad_address(
  self : Runtime,
  beg : Int64,
  mid : Int64,
  end : Int64,
) -> Int64 {
  if beg > mid || mid > end {
    return beg
  }
  let g_end = round_up_to(end, 8L)
  let mut g = beg & -8L
  while g < g_end {
    let expected = if g + 8L <= mid {
      0
    } else if g >= mid {
      CONTAINER_OVERFLOW_MAGIC
    } else {
      (mid - g).to_int()
    }
    if self.shadow.get(g) != expected {
      return g
    }
    g = g + 8L
  }
  0L
}

///|
/// Poison the whole tail `[mid, end)` of a freshly constructed container.
pub fn Runtime::poison_container(
  self : Runtime,
  beg : Int64,
  end : Int64,
  mid : Int64,
) -> Unit raise AsanError {
  self.annotate_contiguous_container(beg, end, beg, mid)
}

///|
/// Remove a container annotation, making all of `[beg, end)` addressable.
pub fn Runtime::unpoison_container(
  self : Runtime,
  beg : Int64,
  end : Int64,
) -> Unit raise AsanError {
  self.annotate_contiguous_container(beg, end, beg, end)
  match self.find_chunk(beg) {
    Some(chunk) => {
      chunk.container_beg = None
      chunk.container_end = None
    }
    None => ()
  }
}

///|
/// True when `addr` is inside a chunk's annotated-but-inactive tail.
pub fn Runtime::is_container_overflow(self : Runtime, addr : Int64) -> Bool {
  match self.find_chunk(addr) {
    Some(chunk) =>
      match (chunk.container_beg, chunk.container_end) {
        (Some(beg), Some(mid)) =>
          addr >= beg &&
          addr >= mid &&
          self.shadow.get(addr) == CONTAINER_OVERFLOW_MAGIC
        (_, _) => false
      }
    None => false
  }
}
