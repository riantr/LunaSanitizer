///|
/// The state the sanitizer keeps for one thread.
///
/// The logical stack of a thread is written by the thread itself, so it needs
/// no lock; only the table that holds the states is shared.
pub(all) struct ThreadState {
  /// The identifier of the thread.
  mut tid : Int64
  /// The name of the thread.
  mut name : String
  /// The logical stack of the thread, innermost frame last.
  mut frames : FixedArray[StackFrame]
  /// The number of frames of the stack.
  mut frame_count : Int32
  /// False once the thread finished.
  mut alive : Bool
}

///|
/// A fresh thread state with room for `depth` frames.
pub fn ThreadState::new(
  tid : Int64,
  name : String,
  depth : Int32,
) -> ThreadState {
  // Every frame needs its own slot: `FixedArray::make` would let all of
  // them share a single one.
  let frames = FixedArray::make(depth, { loc: "", })
  let mut i = 1
  while i < depth {
    frames[i] = { loc: "", }
    i = i + 1
  }
  { tid, name, frames, frame_count: 0, alive: true, }
}

///|
/// Forget the logical stack of the thread.
pub fn ThreadState::reset(
  self : ThreadState,
  tid : Int64,
  name : String,
) -> Unit {
  self.tid = tid
  self.name = name
  self.frame_count = 0
  self.alive = true
}

///|
/// Push a logical stack frame.
pub fn ThreadState::push_frame(self : ThreadState, loc : String) -> Unit {
  let len = self.frame_count
  if len >= self.frames.length() {
    return
  }
  self.frames[len] = { loc, }
  self.frame_count = len + 1
}

///|
/// Pop the innermost logical stack frame.
pub fn ThreadState::pop_frame(self : ThreadState) -> Unit {
  if self.frame_count > 0 {
    self.frame_count = self.frame_count - 1
  }
}

///|
/// The logical stack of the thread, innermost frame first.
///
/// The frames are copied into a fresh array, which allocates; the sanitizer
/// therefore only calls this on the thread that renders the reports.
pub fn ThreadState::stack_trace(self : ThreadState) -> Array[StackFrame] {
  let out = []
  let mut i = self.frame_count - 1
  while i >= 0 {
    out.push(self.frames[i])
    i = i - 1
  }
  out
}

///|
/// Copy the logical stack of the thread into `target`.
///
/// The copy does not allocate, which matters because the sanitizer takes it
/// while it reports a violation.
pub fn ThreadState::copy_frames(
  self : ThreadState,
  target : FixedArray[StackFrame],
) -> Int32 {
  let mut i = 0
  let mut n = 0
  while i < self.frame_count && n < target.length() {
    target[n] = self.frames[i]
    n = n + 1
    i = i + 1
  }
  n
}
