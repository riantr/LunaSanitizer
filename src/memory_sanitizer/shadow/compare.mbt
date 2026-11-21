///|
/// Comparison predicates, keeping signed and unsigned ordering distinct.
#derive(Eq, Debug)
pub(all) enum Pred {
  Eq
  Ne
  Ult
  Ule
  Ugt
  Uge
  Slt
  Sle
  Sgt
  Sge
}

///|
pub fn Pred::is_equality(self : Pred) -> Bool {
  self is (Eq | Ne)
}

///|
/// Compare two values, producing a C `int` (0 or 1).
///
/// Any taint in either operand normally taints the single result bit. Equality
/// is sharper: a differing bit that is *known in both* operands already decides
/// the answer, so the result stays defined.
pub fn Val::cmp(pred : Pred, a : Val, b : Val) -> Val {
  let decided = if pred.is_equality() {
    let diff = (a.bits ^ b.bits) & a.known_mask() & b.known_mask()
    diff != 0
  } else {
    false
  }
  let uninit = !decided && (a.shadow != 0 || b.shadow != 0)
  Val::bool_value(eval_pred(pred, a, b), uninit)
}

///|
fn eval_pred(pred : Pred, a : Val, b : Val) -> Bool {
  match pred {
    Eq => a.bits == b.bits
    Ne => a.bits != b.bits
    Ult => a.bits < b.bits
    Ule => a.bits <= b.bits
    Ugt => a.bits > b.bits
    Uge => a.bits >= b.bits
    Slt => a.signed_bits() < b.signed_bits()
    Sle => a.signed_bits() <= b.signed_bits()
    Sgt => a.signed_bits() > b.signed_bits()
    Sge => a.signed_bits() >= b.signed_bits()
  }
}

///|
/// A value is known to be non-zero when some *defined* bit is set.
pub fn Val::known_nonzero(self : Val) -> Bool {
  (self.bits & self.known_mask()) != 0
}

///|
pub fn Val::known_zero(self : Val) -> Bool {
  self.shadow == 0 && self.bits == 0
}

///|
pub fn Val::logical_not(a : Val) -> Val {
  if a.known_nonzero() {
    return Val::bool_value(false, false)
  }
  Val::bool_value(a.bits == 0, a.shadow != 0)
}

///|
pub fn Val::logical_and(a : Val, b : Val) -> Val {
  if a.known_zero() || b.known_zero() {
    return Val::bool_value(false, false)
  }
  if a.known_nonzero() && b.known_nonzero() {
    return Val::bool_value(true, false)
  }
  Val::bool_value(a.truthy() && b.truthy(), true)
}

///|
pub fn Val::logical_or(a : Val, b : Val) -> Val {
  if a.known_nonzero() || b.known_nonzero() {
    return Val::bool_value(true, false)
  }
  if a.known_zero() && b.known_zero() {
    return Val::bool_value(false, false)
  }
  Val::bool_value(a.truthy() || b.truthy(), true)
}
