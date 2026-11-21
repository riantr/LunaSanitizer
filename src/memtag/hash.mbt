// A small hash used by upstream's allocation bisection.
//
// compiler-rt bisects a bug report by hashing an allocation's size together
// with the frames of its stack trace, so that only the allocations that can
// possibly be responsible keep their tag. The hash is the MurMur2 builder from
// `sanitizer_common/sanitizer_hash.h`, reproduced here so that the bisection
// behaves the same way.

///|
/// The MurMur2 hash builder upstream uses.
priv struct MurMur2HashBuilder {
  mut h : Int64
}

///|
fn MurMur2HashBuilder::new(init : Int64) -> MurMur2HashBuilder {
  { h: 0x9747b28cL ^ (init & 0xffffffffL), }
}

///|
fn MurMur2HashBuilder::add(self : MurMur2HashBuilder, k : Int64) -> Unit {
  let m = 0x5bd1e995L
  let mask = 0xffffffffL
  let mut x = k & mask
  x = (x * m) & mask
  x = x ^ (x >> 24)
  x = (x * m) & mask
  self.h = (self.h * m) & mask
  self.h = self.h ^ x
}

///|
fn MurMur2HashBuilder::get(self : MurMur2HashBuilder) -> Int64 {
  let m = 0x5bd1e995L
  let mask = 0xffffffffL
  let mut x = self.h
  x = x ^ (x >> 13)
  x = (x * m) & mask
  x = x ^ (x >> 15)
  x & mask
}

///|
/// The hash of an allocation, as upstream's `malloc_hash` computes it.
///
/// The size of the allocation and the page offsets of its stack frames go into
/// the hash, so that two allocations of the same size from different call
/// sites get different hashes.
pub fn malloc_hash(stack : StackTrace, orig_size : Int64) -> Int64 {
  let len = if stack.length() < 7 { stack.length() } else { 7 }
  let h = MurMur2HashBuilder::new(len.to_int64())
  h.add(orig_size)
  let mut i = 1
  while i < len {
    h.add(stack[i].pc & 0xfffL)
    i = i + 1
  }
  h.get()
}
