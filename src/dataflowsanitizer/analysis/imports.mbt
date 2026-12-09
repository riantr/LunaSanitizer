///|
/// | The types of the packages the analysis relies on. `using` declarations
/// are package wide, so they all live in this file.
using @basic {type Location}

///|
using @syntax {
  type Expr,
  type Type,
  type Impl,
  type DeclBody,
  type TypeName,
  type LongIdent,
  type Func,
  type Parameter,
  type Var,
  type Pattern,
  type Case,
  type Label,
  type Accessor,
  type Argument,
  type FieldDef,
  type ArrayPattern,
  type ArrayPatterns,
  type InterpElem,
  type MultilineStringElem,
  type SpreadableElem,
  type ListComprehensionKind,
  type LexScanCasePattern,
}

///|
using @taint {
  type TaintInfo,
  type TaintMark,
  type Severity,
  type Policy,
  type SinkSpec,
}
