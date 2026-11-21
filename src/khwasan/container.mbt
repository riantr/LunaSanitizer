///|
/// Container annotations.
///
/// A container is a region inside an allocation that a pointer is allowed to
/// reach. When the allocation itself is larger than the container, an access
/// that stays inside the allocation but leaves the container is a
/// container-overflow rather than a plain out-of-bounds access. This is how
/// a sanitizer distinguishes "the object is too small" from "the pointer
/// points at the wrong field".
///
/// The annotation is recorded on the chunk, so it survives in the report and
/// names the bounds the pointer was allowed to reach.

///|
/// Narrow the region the pointer at `ptr` may reach.
///
/// `size` is the length of the container and `container_size` the number of
/// bytes at its end that are addressable; the rest of the allocation stays
/// reachable for other pointers but not for this one.
pub fn Runtime::annotate_container(
  self : Runtime,
  ptr : TaggedPtr,
  size : Int64,
  container_size : Int64,
) -> Unit raise KhwasanError {
  ensure_init()
  if size <= 0L || container_size <= 0L {
    return
  }
  let addr = ptr_address(ptr)
  let chunk = match self.find_chunk(addr) {
    Some(c) => c
    None => {
      self.report_error(WildPointer, addr, size.to_int(), Read, extra=[
        "a container can only be annotated on an existing allocation",
      ])
      return
    }
  }
  let container_end = addr + size
  if container_end > chunk.user_beg + chunk.user_size {
    self.report_error(OutOfBounds, addr, size.to_int(), Write, extra=[
      "the container ends at \{hex(container_end)}, past the end of the \{chunk.user_size}-byte allocation",
    ])
    return
  }
  let container_beg = if container_size >= size {
    addr
  } else {
    container_end - container_size
  }
  chunk.container_beg = Some(container_beg)
  chunk.container_end = Some(container_end)
}

///|
/// Drop the container annotation of the allocation `ptr` belongs to.
pub fn Runtime::clear_container(self : Runtime, ptr : TaggedPtr) -> Unit {
  let addr = ptr_address(ptr)
  match self.find_chunk(addr) {
    Some(chunk) => {
      chunk.container_beg = None
      chunk.container_end = None
    }
    None => ()
  }
}

///|
/// The bounds of the container of the allocation `ptr` belongs to.
pub fn Runtime::container_bounds(
  self : Runtime,
  ptr : TaggedPtr,
) -> (Int64, Int64)? {
  let addr = ptr_address(ptr)
  match self.find_chunk(addr) {
    Some(chunk) =>
      match (chunk.container_beg, chunk.container_end) {
        (Some(beg), Some(end)) => Some((beg, end))
        _ => None
      }
    None => None
  }
}

///|
/// True when an access of `size` bytes at `ptr` leaves the container of its
/// allocation while staying inside the allocation.
pub fn Runtime::is_container_overflow(
  self : Runtime,
  ptr : TaggedPtr,
  size : Int64,
) -> Bool {
  let addr = ptr_address(ptr)
  match self.find_chunk(addr) {
    Some(chunk) =>
      match (chunk.container_beg, chunk.container_end) {
        (Some(beg), Some(end)) => addr + size > end || addr < beg
        _ => false
      }
    None => false
  }
}
