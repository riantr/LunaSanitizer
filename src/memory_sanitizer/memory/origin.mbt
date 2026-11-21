///|
/// Create an origin node. Returns `NO_ORIGIN` when origin tracking is off.
pub fn Space::new_origin(
  self : Space,
  kind : @base.OriginKind,
  stack : Array[@base.Frame],
  prev~ : Int32 = @base.NO_ORIGIN,
) -> Int32 {
  if !self.options.track_origins {
    return @base.NO_ORIGIN
  }
  let id = self.origins.length()
  self.origins.push({ id, kind, stack, prev, })
  id
}

///|
pub fn Space::origin(self : Space, id : Int32) -> @base.Origin? {
  self.origins.get(id)
}

///|
/// Origin recorded for the 4-byte granule containing `addr`.
pub fn Space::origin_at(self : Space, addr : @base.Addr) -> Int32 {
  let g = addr / ORIGIN_GRANULE
  if g < 0 || g >= self.origin_map.length() {
    @base.NO_ORIGIN
  } else {
    self.origin_map[g]
  }
}

///|
/// Tag every granule touched by `addr..addr+size` with `id`.
pub fn Space::set_origin(
  self : Space,
  addr : @base.Addr,
  size : Int32,
  id : Int32,
) -> Unit {
  if !self.options.track_origins || id == @base.NO_ORIGIN {
    return
  }
  let first = addr / ORIGIN_GRANULE
  let last = (addr + size - 1) / ORIGIN_GRANULE
  for g in first..<=last {
    if g >= 0 && g < self.origin_map.length() {
      self.origin_map[g] = id
    }
  }
}

///|
/// Copy origin tags alongside a block move.
pub fn Space::move_origins(
  self : Space,
  dst : @base.Addr,
  src : @base.Addr,
  size : Int32,
) -> Unit {
  if !self.options.track_origins || size <= 0 {
    return
  }
  // Snapshot first so overlapping moves behave like memmove.
  let tags : Array[Int32] = []
  for i in 0..<size {
    tags.push(self.origin_at(src + i))
  }
  for i in 0..<size {
    let id = tags[i]
    if id != @base.NO_ORIGIN {
      self.set_origin(dst + i, 1, id)
    }
  }
}

///|
/// Walk an origin chain back to where the uninitialized value was created.
pub fn Space::origin_chain(self : Space, id : Int32) -> Array[@base.Origin] {
  let out : Array[@base.Origin] = []
  let mut cur = id
  let mut depth = 0
  while cur != @base.NO_ORIGIN && depth < 32 {
    match self.origins.get(cur) {
      Some(o) => {
        out.push(o)
        cur = o.prev
      }
      None => break
    }
    depth += 1
  }
  out
}
