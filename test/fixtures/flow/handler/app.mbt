// The middle of the flow: the record arrives from another package, its
// fields are taken out, and they travel through a tuple.
//
// This file must not be compiled as part of the tool.

///|
/// The request the server package builds.
pub(all) struct Request {
  root : String
  baseline : String
}

///|
pub fn handle(request : Request) -> Unit {
  let (root, baseline) = (request.root, request.baseline)
  @scanner.load_pack(root, baseline)
}
