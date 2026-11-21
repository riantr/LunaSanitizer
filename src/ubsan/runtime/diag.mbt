///|
/// The arithmetic operator of an overflow diagnostic.
#derive(Eq)
pub(all) enum IntOp {
  Add
  Sub
  Mul
}

///|
pub extend IntOp with Eq::{equal, not_equal}

///|
pub fn IntOp::symbol(self : IntOp) -> String {
  match self {
    Add => "+"
    Sub => "-"
    Mul => "*"
  }
}

///|
/// Which of the four shift violations fired.
#derive(Eq)
pub(all) enum ShiftIssue {
  ExponentNegative
  ExponentTooLarge
  BaseNegative
  BaseOverflow
}

///|
pub extend ShiftIssue with Eq::{equal, not_equal}

///|
/// Mirrors `__ubsan::TypeCheckKind`, selecting the wording of a
/// null / misaligned / invalid-object diagnostic.
#derive(Eq)
pub(all) enum TypeCheckKind {
  ReferenceBinding
  MemberAccess
  MemberCall
  ConstructorCall
  DowncastPointer
  DowncastReference
  Upcast
  UpcastToVirtualBase
  NonnullAssign
}

///|
pub extend TypeCheckKind with Eq::{equal, not_equal}

///|
pub fn TypeCheckKind::prefix(self : TypeCheckKind) -> String {
  match self {
    ReferenceBinding => "reference binding to "
    MemberAccess => "member access within "
    MemberCall => "member call on "
    ConstructorCall => "constructor call on "
    DowncastPointer | DowncastReference => "downcast of "
    Upcast => "upcast of "
    UpcastToVirtualBase => "upcast to virtual base of "
    NonnullAssign => "assignment of "
  }
}

///|
pub fn TypeCheckKind::is_cast(self : TypeCheckKind) -> Bool {
  self is (DowncastPointer | DowncastReference | Upcast | UpcastToVirtualBase)
}

///|
/// Which branch of `__ubsan_handle_pointer_overflow` fired.
#derive(Eq)
pub(all) enum PointerOverflowKind {
  ZeroOffsetToNull
  NonZeroOffsetToNull
  NonNullToNull
  AdditionOverflow
  SubtractionOverflow
  IndexOverflow
}

///|
pub extend PointerOverflowKind with Eq::{equal, not_equal}

///|
/// A single instrumented violation, carrying the operands needed to render the
/// compiler-rt diagnostic text. This is the payload of `__ubsan_handle_*`.
pub(all) enum Check {
  IntegerOverflow(IntOp, Value, Value, TypeInfo)
  NegateOverflow(Value, TypeInfo)
  DivremOverflow(Value, Value, TypeInfo)
  IntegerDivideByZero
  ShiftOutOfBounds(ShiftIssue, Value, Value, TypeInfo)
  FloatCastOverflow(Value, TypeInfo)
  FloatDivideByZero
  ImplicitUnsignedTruncation(Value, TypeInfo, Value, TypeInfo)
  ImplicitSignedTruncation(Value, TypeInfo, Value, TypeInfo)
  ImplicitSignChange(Value, TypeInfo, Value, TypeInfo)
  ImplicitBitfieldConversion(Value, TypeInfo, Value, TypeInfo)
  TypeMismatch(TypeCheckKind, UInt64, TypeInfo, Int32, TypeInfo?)
  OutOfBounds(Value, TypeInfo)
  LocalOutOfBounds(Value, TypeInfo)
  InvalidValueLoad(Value, TypeInfo)
  FunctionTypeMismatch(String, TypeInfo)
  PointerOverflow(PointerOverflowKind, UInt64, UInt64)
  InvalidBuiltin(String)
  MissingReturn
  Unreachable
  VlaBoundNotPositive(Value)
  NonNullArg(Int32)
  NonNullReturn
  NullabilityArg(Int32)
  NullabilityAssign(TypeInfo)
  NullabilityReturn
}

///|
/// The fine-grained check a violation belongs to, used for `-fsanitize=`
/// filtering and for suppression matching.
pub fn Check::kind(self : Check) -> CheckKind {
  match self {
    IntegerOverflow(_, _, _, ty) =>
      if ty.is_signed {
        SignedIntegerOverflow
      } else {
        UnsignedIntegerOverflow
      }
    NegateOverflow(_, ty) =>
      if ty.is_signed {
        SignedIntegerOverflow
      } else {
        UnsignedIntegerOverflow
      }
    DivremOverflow(_, _, _) => SignedIntegerOverflow
    IntegerDivideByZero => IntegerDivideByZero
    ShiftOutOfBounds(issue, _, _, ty) =>
      match issue {
        ExponentNegative | ExponentTooLarge => ShiftExponent
        BaseNegative => ShiftBase
        BaseOverflow => if ty.is_signed { ShiftBase } else { UnsignedShiftBase }
      }
    FloatCastOverflow(_, _) => FloatCastOverflow
    FloatDivideByZero => FloatDivideByZero
    ImplicitUnsignedTruncation(_, _, _, _) => ImplicitUnsignedIntegerTruncation
    ImplicitSignedTruncation(_, _, _, _) => ImplicitSignedIntegerTruncation
    ImplicitSignChange(_, _, _, _) => ImplicitIntegerSignChange
    ImplicitBitfieldConversion(_, _, _, _) => ImplicitBitfieldConversion
    TypeMismatch(tck, ptr, _, align, _) =>
      if ptr == 0UL {
        Null
      } else if align > 0 && ptr % align.to_uint64() != 0UL {
        Alignment
      } else if tck.is_cast() {
        Vptr
      } else {
        ObjectSize
      }
    OutOfBounds(_, _) => ArrayBounds
    LocalOutOfBounds(_, _) => LocalBounds
    InvalidValueLoad(_, ty) => if ty.kind == Bool { Bool } else { Enum }
    FunctionTypeMismatch(_, _) => Function
    PointerOverflow(_, _, _) => PointerOverflow
    InvalidBuiltin(_) => Builtin
    MissingReturn => Return
    Unreachable => Unreachable
    VlaBoundNotPositive(_) => VlaBound
    NonNullArg(_) => NonnullAttribute
    NonNullReturn => ReturnsNonnullAttribute
    NullabilityArg(_) => NullabilityArg
    NullabilityAssign(_) => NullabilityAssign
    NullabilityReturn => NullabilityReturn
  }
}

///|
/// Render the `runtime error: ...` text, following compiler-rt's wording.
pub fn Check::message(self : Check) -> String {
  match self {
    IntegerOverflow(op, lhs, rhs, ty) => {
      let signedness = if ty.is_signed { "signed" } else { "unsigned" }
      "\{signedness} integer overflow: \{lhs} \{op.symbol()} \{rhs} cannot be represented in type '\{ty.name}'"
    }
    NegateOverflow(v, ty) =>
      "negation of \{v} cannot be represented in type '\{ty.name}'; cast to an unsigned type to negate this value to itself"
    DivremOverflow(lhs, rhs, ty) =>
      "division of \{lhs} by \{rhs} cannot be represented in type '\{ty.name}'"
    IntegerDivideByZero => "division by zero"
    ShiftOutOfBounds(issue, lhs, rhs, ty) =>
      match issue {
        ExponentNegative => "shift exponent \{rhs} is negative"
        ExponentTooLarge =>
          "shift exponent \{rhs} is too large for \{ty.bit_width}-bit type '\{ty.name}'"
        BaseNegative => "left shift of negative value \{lhs}"
        BaseOverflow =>
          "left shift of \{lhs} by \{rhs} places cannot be represented in type '\{ty.name}'"
      }
    FloatCastOverflow(v, ty) =>
      "value \{v} is outside the range of representable values of type '\{ty.name}'"
    FloatDivideByZero => "division by zero"
    ImplicitUnsignedTruncation(from, from_ty, to, to_ty) =>
      implicit_conversion_text(from, from_ty, to, to_ty)
    ImplicitSignedTruncation(from, from_ty, to, to_ty) =>
      implicit_conversion_text(from, from_ty, to, to_ty)
    ImplicitSignChange(from, from_ty, to, to_ty) =>
      implicit_conversion_text(from, from_ty, to, to_ty)
    ImplicitBitfieldConversion(from, from_ty, to, to_ty) =>
      implicit_conversion_text(from, from_ty, to, to_ty)
    TypeMismatch(tck, ptr, ty, align, _) => {
      let prefix = tck.prefix()
      if ptr == 0UL {
        prefix + "null pointer of type '\{ty.name}'"
      } else if align > 0 && ptr % align.to_uint64() != 0UL {
        let addr = Value::of_address(ptr)
        prefix +
        "misaligned address \{addr} for type '\{ty.name}', which requires \{align} byte alignment"
      } else {
        let addr = Value::of_address(ptr)
        prefix +
        "address \{addr} which does not point to an object of type '\{ty.name}'"
      }
    }
    OutOfBounds(index, ty) =>
      "index \{index} out of bounds for type '\{ty.name}'"
    LocalOutOfBounds(index, ty) =>
      "index \{index} out of bounds for type '\{ty.name}'"
    InvalidValueLoad(v, ty) =>
      "load of value \{v}, which is not a valid value for type '\{ty.name}'"
    FunctionTypeMismatch(name, ty) =>
      "call to function \{name} through pointer to incorrect function type '\{ty.name}'"
    PointerOverflow(kind, base, result) => {
      let b = Value::of_address(base)
      let r = Value::of_address(result)
      match kind {
        ZeroOffsetToNull => "applying zero offset to null pointer"
        NonZeroOffsetToNull => "applying non-zero offset \{r} to null pointer"
        NonNullToNull =>
          "applying non-zero offset \{b} to non-null pointer resulted in null pointer"
        AdditionOverflow =>
          "addition of unsigned offset to \{b} overflowed to \{r}"
        SubtractionOverflow =>
          "subtraction of unsigned offset from \{b} overflowed to \{r}"
        IndexOverflow =>
          "pointer index expression with base \{b} overflowed to \{r}"
      }
    }
    InvalidBuiltin(name) =>
      "passing zero to \{name}(), which is not a valid argument"
    MissingReturn =>
      "execution reached the end of a value-returning function without returning a value"
    Unreachable => "execution reached a __builtin_unreachable() call"
    VlaBoundNotPositive(v) =>
      "variable length array bound evaluates to non-positive value \{v}"
    NonNullArg(index) =>
      "null pointer passed as argument \{index}, which is declared to never be null"
    NonNullReturn =>
      "null pointer returned from function declared to never return null"
    NullabilityArg(index) =>
      "null passed as argument \{index}, which is declared to never be null"
    NullabilityAssign(ty) =>
      "null assigned to lvalue of type '\{ty.name}', which is declared to never be null"
    NullabilityReturn =>
      "null returned from function declared to never return null"
  }
}

///|
fn implicit_conversion_text(
  from : Value,
  from_ty : TypeInfo,
  to : Value,
  to_ty : TypeInfo,
) -> String {
  let from_signedness = if from_ty.is_signed { "signed" } else { "unsigned" }
  let to_signedness = if to_ty.is_signed { "signed" } else { "unsigned" }
  "implicit conversion from type '\{from_ty.name}' of value '\{from}' (\{from_ty.bit_width}-bit, \{from_signedness}) to type '\{to_ty.name}' changed the value to '\{to}' (\{to_ty.bit_width}-bit, \{to_signedness})"
}

///|
/// Extra note lines printed under the main diagnostic, e.g. the dynamic type
/// of an object that failed a downcast.
pub fn Check::notes(self : Check) -> Array[String] {
  match self {
    TypeMismatch(tck, ptr, _, _, Some(actual)) =>
      if ptr != 0UL && tck.is_cast() {
        ["object is of type '\{actual.name}'"]
      } else {
        []
      }
    _ => []
  }
}

///|
/// One entry of the instrumentation frame stack.
///
/// MoonBit exposes no runtime backtrace, so the sanitizer maintains its own
/// stack of instrumented call sites; `print_stacktrace=1` renders these.
#derive(Eq)
pub(all) struct Frame {
  function : String
  loc : Loc
}

///|
pub extend Frame with Eq::{equal, not_equal}

///|
pub fn Frame::make(function : String, loc : Loc) -> Frame {
  Frame::{ function, loc, }
}
