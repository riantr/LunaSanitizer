///|
priv struct Signature {
  ret : CType
  params : Array[CType]
  variadic : Bool
}

///|
priv struct Env {
  globals : Array[@ir.Global]
  global_index : Map[String, Int32]
  global_types : Map[String, CType]
  signatures : Map[String, Signature]
  mut strings : Int32
}

///|
fn Env::new() -> Env {
  let env : Env = {
    globals: [],
    global_index: Map([]),
    global_types: Map([]),
    signatures: Map([]),
    strings: 0,
  }
  env.add_builtins()
  env
}

///|
fn Env::declare_fn(
  self : Env,
  name : String,
  ret : CType,
  params : Array[CType],
  variadic~ : Bool = false,
) -> Unit {
  self.signatures[name] = { ret, params, variadic, }
}

///|
/// The libc interceptors the machine implements, with the signatures the
/// front end uses to convert arguments at the call boundary.
fn Env::add_builtins(self : Env) -> Unit {
  let voidp = Ptr(Void)
  let charp = Ptr(Int(8, true))
  let size_t = Int(64, false)
  let int = Int(32, true)
  self.declare_fn("malloc", voidp, [size_t])
  self.declare_fn("calloc", voidp, [size_t, size_t])
  self.declare_fn("realloc", voidp, [voidp, size_t])
  self.declare_fn("free", Void, [voidp])
  self.declare_fn("memcpy", voidp, [voidp, voidp, size_t])
  self.declare_fn("memmove", voidp, [voidp, voidp, size_t])
  self.declare_fn("memset", voidp, [voidp, int, size_t])
  self.declare_fn("memcmp", int, [voidp, voidp, size_t])
  self.declare_fn("strlen", size_t, [charp])
  self.declare_fn("printf", int, [charp], variadic=true)
  self.declare_fn("puts", int, [charp])
  self.declare_fn("putchar", int, [int])
  self.declare_fn("print_int", int, [Int(64, true)])
  self.declare_fn("print_str", int, [charp])
  self.declare_fn("exit", Void, [int])
  self.declare_fn("abort", Void, [])
  self.declare_fn("__msan_shadow", size_t, [size_t])
  self.declare_fn("__msan_uninit", int, [size_t])
}

///|
fn Env::add_string(self : Env, bytes : Bytes) -> Int32 {
  let idx = self.globals.length()
  self.globals.push({
    name: ".str.\{self.strings}",
    size: bytes.length(),
    init: Some(bytes),
  })
  self.strings += 1
  idx
}

///|
fn encode_le(
  value : UInt64,
  nbytes : Int32,
  out : Array[Byte],
  offset : Int32,
) -> Unit {
  for i in 0..<nbytes {
    out[offset + i] = ((value >> (i * 8)) & 0xFF).to_byte()
  }
}

///|
/// `char s[] = "abc"` and `int a[] = {1,2,3}` deduce their length from the
/// initializer, exactly as C does.
fn deduce_array(ty : CType, init : Initializer?) -> CType {
  match (ty, init) {
    (Ptr(of), Some(Single(e))) =>
      match e.node {
        Str(bytes) => Arr(of, bytes.length())
        _ => ty
      }
    (Ptr(of), Some(List(items))) => Arr(of, items.length())
    _ => ty
  }
}

///|
fn global_bytes(
  ty : CType,
  init : Initializer?,
  loc : @base.Loc,
) -> Bytes raise CompileError {
  let size = ty.size()
  let out : Array[Byte] = Array::make(size, 0)
  match init {
    None => ()
    Some(Single(e)) =>
      match e.node {
        Str(bytes) =>
          for i in 0..<bytes.length().min(size) {
            out[i] = bytes[i]
          }
        _ => encode_le(const_eval(e), size, out, 0)
      }
    Some(List(items)) => {
      let elem = ty.pointee()
      let esize = elem.size()
      for i in 0..<items.length() {
        if (i + 1) * esize > size {
          fail("too many initializers for '\{ty.format()}'", loc)
        }
        match items[i].node {
          Str(bytes) =>
            for j in 0..<bytes.length().min(esize) {
              out[i * esize + j] = bytes[j]
            }
          _ => encode_le(const_eval(items[i]), esize, out, i * esize)
        }
      }
    }
  }
  Bytes::from_array(out)
}

///|
/// Compile a parsed translation unit into the instrumented IR.
pub fn compile(unit : TranslationUnit) -> @ir.Program raise CompileError {
  let env = Env::new()
  for f in unit.funcs {
    let params : Array[CType] = f.params.map(p => p.ty)
    env.declare_fn(f.name, f.ret, params)
  }
  for g in unit.globals {
    let ty = deduce_array(g.ty, g.init)
    let bytes = global_bytes(ty, g.init, g.loc)
    env.global_index[g.name] = env.globals.length()
    env.global_types[g.name] = ty
    env.globals.push({ name: g.name, size: ty.size(), init: Some(bytes), })
  }
  let funcs : Array[@ir.Func] = []
  for f in unit.funcs {
    match f.body {
      Some(body) => funcs.push(compile_function(env, f, body))
      None => ()
    }
  }
  let has_main = funcs.iter().any(f => f.name == "main")
  if !has_main {
    raise Msg("no 'main' function to run")
  }
  { funcs, globals: env.globals, entry: "main", }
}

///|
/// Parse and compile in one step.
pub fn compile_source(
  source : String,
  file~ : String = "<source>",
) -> @ir.Program raise CompileError {
  compile(parse(source, file~))
}
