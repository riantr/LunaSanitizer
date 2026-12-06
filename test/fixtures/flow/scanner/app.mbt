// The end of the flow: the untrusted path reaches the file system.
//
// This file must not be compiled as part of the tool.

///|
/// Loads the rule pack of a scan.
pub fn load_pack(root : String, baseline : String) -> Unit {
  let path = root + "/pack.json"
  read_file(path)
  write_file(root + "/baseline.json", baseline)
}
