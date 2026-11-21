///|
/// A vector clock over a fixed number of thread slots.
///
/// The clock implements the happens-before relation the race detector relies
/// on: `a` happens-before `b` exactly when every component of `a` is smaller
/// than or equal to the matching component of `b`.
pub(all) struct VectorClock {
  clock : FixedArray[Int64]
}

///|
/// A fresh clock with `size` components, all set to zero.
pub fn VectorClock::new(size : Int32) -> VectorClock {
  { clock: FixedArray::make(size, 0L), }
}

///|
/// Number of thread slots this clock covers.
pub fn VectorClock::size(self : VectorClock) -> Int32 {
  self.clock.length()
}

///|
/// The component owned by the thread with index `index`.
pub fn VectorClock::get(self : VectorClock, index : Int32) -> Int64 {
  if index < 0 || index >= self.clock.length() {
    return 0L
  }
  self.clock[index]
}

///|
/// Overwrite the component owned by the thread with index `index`.
pub fn VectorClock::set(
  self : VectorClock,
  index : Int32,
  value : Int64,
) -> Unit {
  if index < 0 || index >= self.clock.length() {
    return
  }
  self.clock[index] = value
}

///|
/// Advance the calling thread's own component.
///
/// This is the release half of a synchronisation event: it publishes
/// everything the thread did so far.
pub fn VectorClock::advance(self : VectorClock, index : Int32) -> Unit {
  if index < 0 || index >= self.clock.length() {
    return
  }
  self.clock[index] = self.clock[index] + 1L
}

///|
/// Merge another clock into this one, component wise maximum.
///
/// This is the acquire half of a synchronisation event: it takes over
/// everything the other thread had published.
pub fn VectorClock::merge(self : VectorClock, other : VectorClock) -> Unit {
  let n = if self.clock.length() < other.clock.length() {
    self.clock.length()
  } else {
    other.clock.length()
  }
  let mut i = 0
  while i < n {
    if self.clock[i] < other.clock[i] {
      self.clock[i] = other.clock[i]
    }
    i = i + 1
  }
}

///|
/// Set every component back to zero.
pub fn VectorClock::clear(self : VectorClock) -> Unit {
  let mut i = 0
  while i < self.clock.length() {
    self.clock[i] = 0L
    i = i + 1
  }
}

///|
/// Copy the components of this clock into another one.
///
/// Unlike `copy` this does not allocate, which matters on the hot path.
pub fn VectorClock::copy_into(self : VectorClock, other : VectorClock) -> Unit {
  let n = if self.clock.length() < other.clock.length() {
    self.clock.length()
  } else {
    other.clock.length()
  }
  let mut i = 0
  while i < n {
    other.clock[i] = self.clock[i]
    i = i + 1
  }
}

///|
/// True when this clock happens-before `other`.
pub fn VectorClock::happens_before(
  self : VectorClock,
  other : VectorClock,
) -> Bool {
  let n = if self.clock.length() < other.clock.length() {
    self.clock.length()
  } else {
    other.clock.length()
  }
  let mut i = 0
  while i < n {
    if self.clock[i] > other.clock[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// True when neither clock happens-before the other.
///
/// Two accesses with incomparable clocks are concurrent, which is exactly
/// what a data race is.
pub fn VectorClock::concurrent_with(
  self : VectorClock,
  other : VectorClock,
) -> Bool {
  !self.happens_before(other) && !other.happens_before(self)
}

///|
/// An independent copy of this clock.
pub fn VectorClock::copy(self : VectorClock) -> VectorClock {
  let out = FixedArray::make(self.clock.length(), 0L)
  let mut i = 0
  while i < self.clock.length() {
    out[i] = self.clock[i]
    i = i + 1
  }
  { clock: out, }
}

///|
/// A compact textual rendering, used by the debug dump.
pub fn VectorClock::to_string(self : VectorClock) -> String {
  let sb = StringBuilder()
  sb.write_string("[")
  let mut i = 0
  while i < self.clock.length() {
    if i > 0 {
      sb.write_string(",")
    }
    sb.write_string(self.clock[i].to_string())
    i = i + 1
  }
  sb.write_string("]")
  sb.to_string()
}
