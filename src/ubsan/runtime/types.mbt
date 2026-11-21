///|
/// The kind of a type descriptor, mirroring `__ubsan::TypeDescriptor::TypeKind`.
#derive(Eq)
pub(all) enum TypeKind {
  Integer
  Float
  Pointer
  Bool
  Enum
  Struct
  Function
  Void
}

///|
/// A type descriptor attached to every instrumented operation.
///
/// `name` is the C spelling that appears inside the single quotes of a UBSan
/// diagnostic; `bit_width` and `is_signed` drive the range arithmetic.
#derive(Eq)
pub(all) struct TypeInfo {
  name : String
  kind : TypeKind
  bit_width : Int32
  is_signed : Bool
}

///|
pub fn TypeInfo::integer(
  name : String,
  bit_width : Int32,
  is_signed : Bool,
) -> TypeInfo {
  TypeInfo::{ name, kind: Integer, bit_width, is_signed, }
}

///|
pub fn TypeInfo::floating(name : String, bit_width : Int32) -> TypeInfo {
  TypeInfo::{ name, kind: Float, bit_width, is_signed: true, }
}

///|
pub fn TypeInfo::boolean() -> TypeInfo {
  TypeInfo::{ name: "bool", kind: Bool, bit_width: 8, is_signed: false, }
}

///|
pub fn TypeInfo::enumeration(name : String) -> TypeInfo {
  TypeInfo::{ name, kind: Enum, bit_width: 32, is_signed: true, }
}

///|
pub fn TypeInfo::structure(name : String) -> TypeInfo {
  TypeInfo::{ name, kind: Struct, bit_width: 0, is_signed: false, }
}

///|
pub fn TypeInfo::function_type(name : String) -> TypeInfo {
  TypeInfo::{ name, kind: Function, bit_width: 0, is_signed: false, }
}

///|
pub fn TypeInfo::void_type() -> TypeInfo {
  TypeInfo::{ name: "void", kind: Void, bit_width: 0, is_signed: false, }
}

///|
pub fn TypeInfo::pointer_to(pointee : TypeInfo) -> TypeInfo {
  TypeInfo::{
    name: pointee.name + " *",
    kind: Pointer,
    bit_width: 64,
    is_signed: false,
  }
}

///|
/// The array type spelling used by `-fsanitize=bounds` diagnostics.
pub fn TypeInfo::array_of(elem : TypeInfo, count : Int32) -> TypeInfo {
  TypeInfo::{
    name: elem.name + " [\{count}]",
    kind: Struct,
    bit_width: elem.bit_width * count,
    is_signed: false,
  }
}

///|
pub fn TypeInfo::is_unsigned(self : TypeInfo) -> Bool {
  self.kind == Integer && !self.is_signed
}

///|
pub fn TypeInfo::is_integer(self : TypeInfo) -> Bool {
  self.kind == Integer
}

///|
/// Inclusive lower bound of a signed type of this width.
pub fn TypeInfo::signed_min(self : TypeInfo) -> Int64 {
  if self.bit_width >= 64 {
    -9223372036854775808L
  } else {
    -(1L << (self.bit_width - 1))
  }
}

///|
/// Inclusive upper bound of a signed type of this width.
pub fn TypeInfo::signed_max(self : TypeInfo) -> Int64 {
  if self.bit_width >= 64 {
    9223372036854775807L
  } else {
    (1L << (self.bit_width - 1)) - 1L
  }
}

///|
/// Inclusive upper bound of an unsigned type of this width.
pub fn TypeInfo::unsigned_max(self : TypeInfo) -> UInt64 {
  if self.bit_width >= 64 {
    18446744073709551615UL
  } else {
    (1UL << self.bit_width) - 1UL
  }
}

///|
pub let ty_schar : TypeInfo = TypeInfo::integer("signed char", 8, true)

///|
pub let ty_uchar : TypeInfo = TypeInfo::integer("unsigned char", 8, false)

///|
pub let ty_short : TypeInfo = TypeInfo::integer("short", 16, true)

///|
pub let ty_ushort : TypeInfo = TypeInfo::integer("unsigned short", 16, false)

///|
pub let ty_int : TypeInfo = TypeInfo::integer("int", 32, true)

///|
pub let ty_uint : TypeInfo = TypeInfo::integer("unsigned int", 32, false)

///|
pub let ty_long : TypeInfo = TypeInfo::integer("long", 64, true)

///|
pub let ty_ulong : TypeInfo = TypeInfo::integer("unsigned long", 64, false)

///|
pub let ty_float : TypeInfo = TypeInfo::floating("float", 32)

///|
pub let ty_double : TypeInfo = TypeInfo::floating("double", 64)

///|
pub let ty_bool : TypeInfo = TypeInfo::boolean()

///|
/// A value operand of an instrumented operation, mirroring `__ubsan::ValueHandle`.
///
/// Signed operands are stored sign-extended in `Int64` so that a single
/// formatter can render every integer width.
#derive(Eq)
pub(all) enum Value {
  Signed(Int64)
  Unsigned(UInt64)
  Real(Double)
  Address(UInt64)
}

///|
pub impl Show for Value with fn to_string(self : Value) -> String {
  match self {
    Signed(v) => v.to_string()
    Unsigned(v) => v.to_string()
    Real(v) => format_real(v)
    Address(v) => "0x" + v.to_string(radix=16)
  }
}

///|
pub extend Value with Show::{to_string, output}

///|
pub extend Value with Eq::{equal, not_equal}

///|
pub impl @debug.Debug for Value with fn to_repr(self : Value) -> @debug.Repr {
  @debug.Repr::literal(self.to_string())
}

///|
pub extend Value with @debug.Debug::{to_repr}

///|
pub extend TypeKind with Eq::{equal, not_equal}

///|
pub extend TypeInfo with Eq::{equal, not_equal}

///|
/// Render a floating point operand the way compiler-rt does: `nan`, `inf`,
/// `-inf`, otherwise the shortest round-trippable `%g`-style spelling.
pub fn format_real(v : Double) -> String {
  if v.is_nan() {
    "nan"
  } else if v.is_pos_inf() {
    "inf"
  } else if v.is_neg_inf() {
    "-inf"
  } else {
    v.to_string()
  }
}

///|
pub fn Value::of_int(v : Int32) -> Value {
  Signed(v.to_int64())
}

///|
pub fn Value::of_int16(v : Int16) -> Value {
  Signed(v.to_int().to_int64())
}

///|
pub fn Value::of_int64(v : Int64) -> Value {
  Signed(v)
}

///|
pub fn Value::of_byte(v : Byte) -> Value {
  Unsigned(v.to_uint().to_uint64())
}

///|
pub fn Value::of_uint16(v : UInt16) -> Value {
  Unsigned(v.to_uint().to_uint64())
}

///|
pub fn Value::of_uint(v : UInt32) -> Value {
  Unsigned(v.to_uint64())
}

///|
pub fn Value::of_uint64(v : UInt64) -> Value {
  Unsigned(v)
}

///|
pub fn Value::of_double(v : Double) -> Value {
  Real(v)
}

///|
pub fn Value::of_float(v : Float) -> Value {
  Real(v.to_double())
}

///|
pub fn Value::of_address(v : UInt64) -> Value {
  Address(v)
}
