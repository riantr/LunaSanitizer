///|
/// A fixture the parser cannot read: the `let` on the third line has no
/// name, so the parser rejects it.
fn broken() {
  let = 1
}
