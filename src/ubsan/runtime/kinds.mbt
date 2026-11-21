///|
/// Every fine-grained check UBSan supports, spelled exactly as the
/// corresponding `-fsanitize=` flag.
#derive(Eq)
pub(all) enum CheckKind {
  Alignment
  Bool
  Builtin
  ArrayBounds
  LocalBounds
  Enum
  FloatCastOverflow
  FloatDivideByZero
  Function
  ImplicitUnsignedIntegerTruncation
  ImplicitSignedIntegerTruncation
  ImplicitIntegerSignChange
  ImplicitBitfieldConversion
  IntegerDivideByZero
  NonnullAttribute
  Null
  NullabilityArg
  NullabilityAssign
  NullabilityReturn
  ObjectSize
  PointerOverflow
  Return
  ReturnsNonnullAttribute
  ShiftBase
  ShiftExponent
  UnsignedShiftBase
  SignedIntegerOverflow
  Unreachable
  UnsignedIntegerOverflow
  VlaBound
  Vptr
}

///|
pub extend CheckKind with Eq::{equal, not_equal}

///|
pub fn CheckKind::name(self : CheckKind) -> String {
  match self {
    Alignment => "alignment"
    Bool => "bool"
    Builtin => "builtin"
    ArrayBounds => "array-bounds"
    LocalBounds => "local-bounds"
    Enum => "enum"
    FloatCastOverflow => "float-cast-overflow"
    FloatDivideByZero => "float-divide-by-zero"
    Function => "function"
    ImplicitUnsignedIntegerTruncation => "implicit-unsigned-integer-truncation"
    ImplicitSignedIntegerTruncation => "implicit-signed-integer-truncation"
    ImplicitIntegerSignChange => "implicit-integer-sign-change"
    ImplicitBitfieldConversion => "implicit-bitfield-conversion"
    IntegerDivideByZero => "integer-divide-by-zero"
    NonnullAttribute => "nonnull-attribute"
    Null => "null"
    NullabilityArg => "nullability-arg"
    NullabilityAssign => "nullability-assign"
    NullabilityReturn => "nullability-return"
    ObjectSize => "object-size"
    PointerOverflow => "pointer-overflow"
    Return => "return"
    ReturnsNonnullAttribute => "returns-nonnull-attribute"
    ShiftBase => "shift-base"
    ShiftExponent => "shift-exponent"
    UnsignedShiftBase => "unsigned-shift-base"
    SignedIntegerOverflow => "signed-integer-overflow"
    Unreachable => "unreachable"
    UnsignedIntegerOverflow => "unsigned-integer-overflow"
    VlaBound => "vla-bound"
    Vptr => "vptr"
  }
}

///|
pub fn CheckKind::all() -> Array[CheckKind] {
  [
    Alignment,
    Bool,
    Builtin,
    ArrayBounds,
    LocalBounds,
    Enum,
    FloatCastOverflow,
    FloatDivideByZero,
    Function,
    ImplicitUnsignedIntegerTruncation,
    ImplicitSignedIntegerTruncation,
    ImplicitIntegerSignChange,
    ImplicitBitfieldConversion,
    IntegerDivideByZero,
    NonnullAttribute,
    Null,
    NullabilityArg,
    NullabilityAssign,
    NullabilityReturn,
    ObjectSize,
    PointerOverflow,
    Return,
    ReturnsNonnullAttribute,
    ShiftBase,
    ShiftExponent,
    UnsignedShiftBase,
    SignedIntegerOverflow,
    Unreachable,
    UnsignedIntegerOverflow,
    VlaBound,
    Vptr,
  ]
}

///|
/// Expand a `-fsanitize=` group name into its member checks.
///
/// `undefined` deliberately excludes the checks that are not undefined
/// behavior (unsigned overflow, implicit conversions, unsigned shift base,
/// vptr, nullability) plus `local-bounds` and `float-divide-by-zero`.
pub fn expand_group(name : String) -> Array[CheckKind]? {
  match name {
    "undefined" | "undefined-trap" =>
      Some([
        Alignment,
        Bool,
        Builtin,
        ArrayBounds,
        Enum,
        FloatCastOverflow,
        Function,
        IntegerDivideByZero,
        NonnullAttribute,
        Null,
        ObjectSize,
        PointerOverflow,
        Return,
        ReturnsNonnullAttribute,
        ShiftBase,
        ShiftExponent,
        SignedIntegerOverflow,
        Unreachable,
        VlaBound,
      ])
    "integer" =>
      Some([
        SignedIntegerOverflow,
        UnsignedIntegerOverflow,
        ShiftBase,
        ShiftExponent,
        IntegerDivideByZero,
        ImplicitUnsignedIntegerTruncation,
        ImplicitSignedIntegerTruncation,
        ImplicitIntegerSignChange,
      ])
    "implicit-integer-conversion" =>
      Some([
        ImplicitUnsignedIntegerTruncation,
        ImplicitSignedIntegerTruncation,
        ImplicitIntegerSignChange,
      ])
    "implicit-conversion" =>
      Some([
        ImplicitUnsignedIntegerTruncation,
        ImplicitSignedIntegerTruncation,
        ImplicitIntegerSignChange,
        ImplicitBitfieldConversion,
      ])
    "implicit-integer-truncation" =>
      Some([ImplicitUnsignedIntegerTruncation, ImplicitSignedIntegerTruncation])
    "implicit-integer-arithmetic-value-change" =>
      Some([ImplicitSignedIntegerTruncation, ImplicitIntegerSignChange])
    "nullability" =>
      Some([NullabilityArg, NullabilityAssign, NullabilityReturn])
    "shift" => Some([ShiftBase, ShiftExponent])
    "bounds" => Some([ArrayBounds, LocalBounds])
    "default-ub" =>
      Some([
        Bool,
        IntegerDivideByZero,
        Return,
        ReturnsNonnullAttribute,
        ShiftExponent,
        Unreachable,
        VlaBound,
      ])
    "all" => Some(CheckKind::all())
    _ => None
  }
}

///|
/// Resolve a single flag spelling to the checks it enables.
pub fn resolve_check_name(name : String) -> Array[CheckKind] {
  match expand_group(name) {
    Some(kinds) => kinds
    None => {
      for kind in CheckKind::all() {
        if kind.name() == name {
          return [kind]
        }
      }
      []
    }
  }
}

///|
/// The set of checks enabled for a run, built from a `-fsanitize=` style
/// comma separated specification. A `-` prefix disables, and the last
/// mention of a check wins.
pub(all) struct CheckSet {
  enabled : Map[String, Bool]
}

///|
pub fn CheckSet::empty() -> CheckSet {
  CheckSet::{ enabled: Map([]), }
}

///|
pub fn CheckSet::all() -> CheckSet {
  let set = CheckSet::empty()
  for kind in CheckKind::all() {
    set.enable(kind)
  }
  set
}

///|
pub fn CheckSet::undefined() -> CheckSet {
  CheckSet::parse("undefined")
}

///|
pub fn CheckSet::parse(spec : String) -> CheckSet {
  let set = CheckSet::empty()
  for token in spec.split(",") {
    let text = token.trim().to_owned()
    if text.is_empty() {
      continue
    }
    let (negated, name) = if text.has_prefix("-") {
      (true, text[1:].to_owned())
    } else {
      (false, text)
    }
    for kind in resolve_check_name(name) {
      if negated {
        set.disable(kind)
      } else {
        set.enable(kind)
      }
    }
  }
  set
}

///|
pub fn CheckSet::enable(self : CheckSet, kind : CheckKind) -> Unit {
  self.enabled[kind.name()] = true
}

///|
pub fn CheckSet::disable(self : CheckSet, kind : CheckKind) -> Unit {
  self.enabled[kind.name()] = false
}

///|
pub fn CheckSet::contains(self : CheckSet, kind : CheckKind) -> Bool {
  match self.enabled.get(kind.name()) {
    Some(v) => v
    None => false
  }
}

///|
pub fn CheckSet::enabled_kinds(self : CheckSet) -> Array[CheckKind] {
  let out : Array[CheckKind] = []
  for kind in CheckKind::all() {
    if self.contains(kind) {
      out.push(kind)
    }
  }
  out
}
