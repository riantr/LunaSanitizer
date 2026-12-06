// The client side of a flow that the corpus showed to be real: untrusted
// input goes into a record, and the record is handed to another package.
//
// The shape matters more than the size. A flow that crosses a package
// boundary, travels through a record field and comes back out of a tuple
// destructuring is the shape the analyser found in a scanned project, and
// none of the small fixtures covered it.
//
// This file must not be compiled as part of the tool.

///|
/// A request built out of untrusted input.
pub(all) struct Request {
  root : String
  baseline : String
}

///|
fn main {
  let line = read_line()
  let request = Request::{ root: line, baseline: line }
  @handler.handle(request)
}
