///|
/// Where an uninitialized value came from. Mirrors MSan's origin kinds.
#derive(Eq, Debug)
pub(all) enum OriginKind {
  HeapAllocation
  StackAllocation
  GlobalVariable
  UninitStore
  Propagation
}

///|
/// One node of an origin chain. `prev` is `-1` when the chain ends.
#derive(Eq, Debug)
pub(all) struct Origin {
  id : Int32
  kind : OriginKind
  stack : Array[Frame]
  prev : Int32
}

///|
pub const NO_ORIGIN : Int32 = -1

///|
pub fn OriginKind::describe(self : OriginKind) -> String {
  match self {
    HeapAllocation => "a heap allocation"
    StackAllocation => "a stack allocation"
    GlobalVariable => "a global variable"
    UninitStore => "an uninitialized value stored to memory"
    Propagation => "a value propagated from another uninitialized value"
  }
}
