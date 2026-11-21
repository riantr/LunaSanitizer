///|
/// Validate an access of `size` bytes at the tagged pointer `ptr`.
///
/// This is the software equivalent of the tag check the hardware performs on
/// every load and store: the pointer must carry the tag of the block it
/// points into, the block must still be alive, and the bytes it names must be
/// inside the user region and addressable.
#callsite(autofill(loc))
pub fn Runtime::check_access(
  self : Runtime,
  ptr : TaggedPtr,
  size : Int64,
  access : AccessKind,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  ensure_init()
  if self.deactivated {
    return
  }
  if size <= 0L {
    return
  }
  let stack = [frame_from_loc(loc, "khwasan check")]
  let addr = ptr_address(ptr)
  let ptag = ptr_tag(ptr)
  if addr == 0L {
    self.report_error(
      WildPointer,
      0L,
      size.to_int(),
      access,
      ptr_tag=ptag,
      stack~,
    )
    return
  }
  let end = addr + size
  if end < addr {
    self.report_error(
      WildPointer,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      extra=["access of size \{size} overflows the address space"],
      stack~,
    )
    return
  }
  let chunk = self.find_chunk(addr)
  match chunk {
    Some(c) => self.check_in_chunk(c, addr, end, ptag, size, access, stack)
    None => self.check_outside_chunks(addr, size, access, ptag, stack)
  }
}

///|
/// Validate an access that falls inside a known chunk.
fn Runtime::check_in_chunk(
  self : Runtime,
  chunk : Chunk,
  addr : Int64,
  end : Int64,
  ptag : Int32,
  size : Int64,
  access : AccessKind,
  stack : StackTrace,
) -> Unit raise KhwasanError {
  match chunk.state {
    Allocated => ()
    _ => {
      // The block is gone: every pointer that still refers to it now carries
      // a tag the memory no longer has.
      self.report_error(
        UseAfterFree,
        addr,
        size.to_int(),
        access,
        ptr_tag=ptag,
        mem_tag=self.tags.get_tag(addr),
        extra=[
          "the block was released; pointers into it keep the tag 0x\{hex_tag(ptag)} while the memory now carries 0x\{hex_tag(self.tags.get_tag(addr))}",
        ],
        stack~,
      )
      return
    }
  }
  if !chunk.contains_user(addr) {
    // The address lands in one of the redzones.
    self.report_error(
      OutOfBounds,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      mem_tag=self.tags.get_tag(addr),
      extra=[
        "the access starts in a redzone of a \{chunk.user_size}-byte allocation",
      ],
      stack~,
    )
    return
  }
  if ptag != chunk.tag {
    // The pointer carries a tag the block does not have. When the tag is the
    // one of the previous occupant of this address, the pointer is stale.
    let kind = if chunk.prev_tag == ptag { UseAfterFree } else { TagMismatch }
    let extra = if chunk.prev_tag == ptag {
      [
        "the pointer carries the tag of the previous occupant of this address, so it is a stale pointer",
      ]
    } else {
      [
        "the pointer carries tag 0x\{hex_tag(ptag)} but the allocation carries tag 0x\{hex_tag(chunk.tag)}",
      ]
    }
    self.report_error(
      kind,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      mem_tag=chunk.tag,
      extra~,
      stack~,
    )
    return
  }
  match chunk.container_end {
    Some(container_end) => {
      let container_beg = match chunk.container_beg {
        Some(beg) => beg
        None => chunk.user_beg
      }
      if end > container_end || addr < container_beg {
        self.report_error(
          ContainerOverflow,
          addr,
          size.to_int(),
          access,
          ptr_tag=ptag,
          mem_tag=chunk.tag,
          extra=[
            "the access leaves the container [\{hex(container_beg)}, \{hex(container_end)}) of the allocation",
          ],
          stack~,
        )
        return
      }
    }
    None => ()
  }
  if end > chunk.user_beg + chunk.user_size {
    self.report_error(
      OutOfBounds,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      mem_tag=chunk.tag,
      extra=[
        "the access of \{size} bytes runs \{end - chunk.user_beg - chunk.user_size} bytes past the end of the allocation",
      ],
      stack~,
    )
    return
  }
  self.check_granules(chunk, addr, end, ptag, size, access, stack)
}

///|
/// Validate every granule the access touches.
fn Runtime::check_granules(
  self : Runtime,
  chunk : Chunk,
  addr : Int64,
  end : Int64,
  ptag : Int32,
  size : Int64,
  access : AccessKind,
  stack : StackTrace,
) -> Unit raise KhwasanError {
  let granule = self.options.granule_size
  let mut cursor = addr
  while cursor < end {
    let g = round_down_to(cursor, granule)
    let g_end = g + granule
    let acc = self.tags.get_accessible(g)
    let offset = cursor - g
    let used = if end < g_end { end - cursor } else { g_end - cursor }
    if acc < 0 {
      self.report_error(
        WildPointer,
        cursor,
        size.to_int(),
        access,
        ptr_tag=ptag,
        extra=["the address is not covered by any tagged region"],
        stack~,
      )
      return
    }
    if offset + used > acc.to_int64() {
      // The bytes are poisoned. Inside the user region this is an explicit
      // poisoning; outside it is an overflow into a redzone.
      let kind = if chunk.contains_user(cursor) {
        UseAfterPoison
      } else {
        OutOfBounds
      }
      self.report_error(
        kind,
        cursor,
        size.to_int(),
        access,
        ptr_tag=ptag,
        mem_tag=self.tags.get_tag(g),
        extra=[
          "the access reaches into bytes that are not addressable (granule at \{hex(g)} has \{acc} addressable bytes)",
        ],
        stack~,
      )
      return
    }
    let mtag = self.tags.get_tag(g)
    if mtag != ptag {
      self.report_error(
        TagMismatch,
        cursor,
        size.to_int(),
        access,
        ptr_tag=ptag,
        mem_tag=mtag,
        extra=[
          "the memory of the granule at \{hex(g)} carries tag 0x\{hex_tag(mtag)} while the pointer carries 0x\{hex_tag(ptag)}",
        ],
        stack~,
      )
      return
    }
    cursor = g_end
  }
}

///|
/// Validate an access to an address that belongs to no allocation.
fn Runtime::check_outside_chunks(
  self : Runtime,
  addr : Int64,
  size : Int64,
  access : AccessKind,
  ptag : Int32,
  stack : StackTrace,
) -> Unit raise KhwasanError {
  if !self.tags.is_tracked(addr) {
    self.report_error(
      WildPointer,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      extra=["the address does not belong to any tagged allocation"],
      stack~,
    )
    return
  }
  let mtag = self.tags.get_tag(addr)
  if mtag != ptag {
    self.report_error(
      TagMismatch,
      addr,
      size.to_int(),
      access,
      ptr_tag=ptag,
      mem_tag=mtag,
      extra=[
        "the memory carries tag 0x\{hex_tag(mtag)} while the pointer carries 0x\{hex_tag(ptag)}",
      ],
      stack~,
    )
    return
  }
  self.report_error(
    WildPointer,
    addr,
    size.to_int(),
    access,
    ptr_tag=ptag,
    mem_tag=mtag,
    extra=["the address is not part of any allocation known to the sanitizer"],
    stack~,
  )
}

///|
/// Validate an access through an untagged address.
///
/// Only the bounds of the allocation can be checked, because there is no tag
/// to compare against. Use the tagged entry points whenever possible.
#callsite(autofill(loc))
pub fn Runtime::check_address(
  self : Runtime,
  addr : Int64,
  size : Int64,
  access : AccessKind,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  ensure_init()
  if self.deactivated || size <= 0L {
    return
  }
  let stack = [frame_from_loc(loc, "khwasan check")]
  match self.find_chunk(addr) {
    Some(c) =>
      if c.state != Allocated {
        self.report_error(UseAfterFree, addr, size.to_int(), access, stack~)
      } else if !c.contains_user(addr) || addr + size > c.user_beg + c.user_size {
        self.report_error(OutOfBounds, addr, size.to_int(), access, stack~)
      } else {
        ()
      }
    None => self.report_error(WildPointer, addr, size.to_int(), access, stack~)
  }
}

///|
/// Poison `[ptr, ptr + size)` so that later accesses to it are reported.
///
/// The bytes get a tag of their own, different from the tag of the block
/// they live in, exactly as a poisoned granule does on hardware.
pub fn Runtime::poison(self : Runtime, ptr : TaggedPtr, size : Int64) -> Unit {
  ensure_init()
  if size <= 0L {
    return
  }
  let addr = ptr_address(ptr)
  let chunk = self.find_chunk(addr)
  let base_tag = match chunk {
    Some(c) => c.tag
    None => ptr_tag(ptr)
  }
  let poison_tag = self.pick_tag(base_tag)
  self.tags.poison_range(addr, size, poison_tag)
  self.stats.n_poison = self.stats.n_poison + 1L
}

///|
/// Open `[ptr, ptr + size)` again and restore the tag of its block.
pub fn Runtime::unpoison(self : Runtime, ptr : TaggedPtr, size : Int64) -> Unit {
  ensure_init()
  if size <= 0L {
    return
  }
  let addr = ptr_address(ptr)
  let chunk = self.find_chunk(addr)
  let base_tag = match chunk {
    Some(c) => c.tag
    None => ptr_tag(ptr)
  }
  self.tags.unpoison_range(addr, size, base_tag)
}

///|
/// True when the bytes at `ptr` are poisoned.
pub fn Runtime::is_poisoned(self : Runtime, ptr : TaggedPtr) -> Bool {
  let addr = ptr_address(ptr)
  let chunk = self.find_chunk(addr)
  match chunk {
    Some(c) =>
      if c.state != Allocated {
        true
      } else if !c.contains_user(addr) {
        true
      } else {
        let acc = self.tags.get_accessible(addr)
        acc <= 0
      }
    None => !self.tags.is_tracked(addr)
  }
}

///|
/// True when the bytes at `ptr` are addressable.
pub fn Runtime::is_accessible(self : Runtime, ptr : TaggedPtr) -> Bool {
  !self.is_poisoned(ptr)
}
