///|
fn run_c(
  source : String,
  options~ : @base.Options = @base.Options::default(),
) -> @vm.Machine raise {
  let program = @lang.compile_source(source, file="t.c")
  let m = @vm.Machine::new(program, options~)
  ignore(m.run())
  m
}

///|
fn kind(m : @vm.Machine) -> @base.ErrorKind? {
  match m.sink().diagnostics().get(0) {
    Some(d) => Some(d.kind)
    None => None
  }
}

///|
fn uninit_use(u : @base.UninitUse) -> @base.ErrorKind? {
  Some(@base.ErrorKind::UseOfUninitializedValue(u))
}

///|
test "the canonical MSan example: branching on an uninitialized local" {
  let m = run_c(
    (
      #|int main() {
      #|  int x;
      #|  if (x) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 1)
  assert_eq(kind(m), uninit_use(Branch))
  let text = @report.render_all(m.sink(), m.space())
  assert_true(text.contains("use-of-uninitialized-value"))
  assert_true(text.contains("conditional branch"))
  assert_true(text.contains("t.c:3"))
  assert_true(text.contains("created by a stack allocation"))
}

///|
test "an initialized local is clean" {
  let m = run_c(
    (
      #|int main() {
      #|  int x = 0;
      #|  if (x) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 0)
  assert_eq(@report.render_all(m.sink(), m.space()), "")
}

///|
test "malloc leaves memory tainted, calloc does not" {
  let bad = run_c(
    (
      #|int main() {
      #|  int *p = malloc(sizeof(int));
      #|  int v = *p;
      #|  free(p);
      #|  return v;
      #|}
    ),
  )
  assert_eq(kind(bad), uninit_use(ReturnValue))
  let good = run_c(
    (
      #|int main() {
      #|  int *p = calloc(1, sizeof(int));
      #|  int v = *p;
      #|  free(p);
      #|  return v;
      #|}
    ),
  )
  assert_eq(good.sink().count(), 0)
  assert_eq(good.exit_value().bits, 0)
}

///|
test "heap buffer overflow is located precisely" {
  let m = run_c(
    (
      #|int main() {
      #|  int *p = malloc(4 * sizeof(int));
      #|  p[4] = 1;
      #|  free(p);
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(m), Some(@base.ErrorKind::HeapBufferOverflow))
  let d = m.sink().diagnostics()[0]
  assert_true(d.is_write)
  assert_eq(d.access_size, 4)
  let text = @report.render(d, m.space())
  assert_true(text.contains("heap-buffer-overflow"))
  assert_true(text.contains("0 bytes after 16-byte heap region"))
}

///|
test "heap underflow, use after free and double free" {
  let under = run_c(
    (
      #|int main() {
      #|  int *p = malloc(16);
      #|  p[-1] = 0;
      #|  free(p);
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(under), Some(@base.ErrorKind::HeapBufferUnderflow))
  let uaf = run_c(
    (
      #|int main() {
      #|  int *p = malloc(4);
      #|  free(p);
      #|  return *p;
      #|}
    ),
  )
  assert_eq(kind(uaf), Some(@base.ErrorKind::UseAfterFree))
  let dbl = run_c(
    (
      #|int main() {
      #|  int *p = malloc(4);
      #|  free(p);
      #|  free(p);
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(dbl), Some(@base.ErrorKind::DoubleFree))
}

///|
test "leaks are reported at exit" {
  let m = run_c(
    (
      #|int main() {
      #|  char *p = malloc(32);
      #|  p[0] = 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  let text = @report.render_all(m.sink(), m.space())
  assert_true(text.contains("LeakSanitizer: detected memory leaks"))
  assert_true(text.contains("Direct leak of 32 byte(s) in 1 object(s)"))
}

///|
test "stack and global overflows are distinguished" {
  let st = run_c(
    (
      #|int main() {
      #|  int a[4];
      #|  a[4] = 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(st), Some(@base.ErrorKind::StackBufferOverflow))
  let gl = run_c(
    (
      #|int g[2];
      #|int main() {
      #|  g[2] = 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(gl), Some(@base.ErrorKind::GlobalBufferOverflow))
}

///|
test "origins survive a call and a store" {
  let m = run_c(
    (
      #|int load(int *p) { return *p; }
      #|int main() {
      #|  int *p = malloc(sizeof(int));
      #|  int x = load(p);
      #|  free(p);
      #|  if (x) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(m), uninit_use(Branch))
  let d = m.sink().diagnostics()[0]
  let chain = m.space().origin_chain(d.origin)
  assert_true(chain.length() >= 2)
  assert_true(chain[chain.length() - 1].kind is HeapAllocation)
  let text = @report.render(d, m.space())
  assert_true(text.contains("created by a heap allocation"))
}

///|
test "taint propagates through arithmetic but not through a zero mask" {
  let masked = run_c(
    (
      #|int main() {
      #|  int x;
      #|  int y = x & 0;
      #|  return y;
      #|}
    ),
  )
  assert_eq(masked.sink().count(), 0)
  assert_eq(masked.exit_value().bits, 0)
  let added = run_c(
    (
      #|int main() {
      #|  int x;
      #|  int y = x + 1;
      #|  if (y) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(added), uninit_use(Branch))
  let multiplied = run_c(
    (
      #|int main() {
      #|  int x;
      #|  int y = x * 0;
      #|  return y;
      #|}
    ),
  )
  assert_eq(multiplied.sink().count(), 0)
}

///|
test "an uninitialized accumulator in a for loop" {
  let m = run_c(
    (
      #|int main() {
      #|  int s;
      #|  for (int i = 0; i < 4; i++) s += i;
      #|  return s;
      #|}
    ),
  )
  assert_eq(kind(m), uninit_use(ReturnValue))
  let d = m.sink().diagnostics()[0]
  let chain = m.space().origin_chain(d.origin)
  assert_true(chain[0].kind is UninitStore)
  assert_true(chain[chain.length() - 1].kind is StackAllocation)
}

///|
test "while with break and continue computes the right answer" {
  let m = run_c(
    (
      #|int main() {
      #|  int i = 0;
      #|  int s = 0;
      #|  while (i < 10) {
      #|    i++;
      #|    if (i == 3) continue;
      #|    if (i == 8) break;
      #|    s += i;
      #|  }
      #|  return s;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 25)
}

///|
test "do while, ternary and short circuit logic" {
  let m = run_c(
    (
      #|int main() {
      #|  int i = 0;
      #|  do { i++; } while (i < 5);
      #|  int a = 0;
      #|  int b = 5;
      #|  int c = a && b;
      #|  int d = a || b;
      #|  int e = c ? 10 : 20;
      #|  return i + d + e;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 26)
}

///|
test "short circuit avoids reporting on the unreached operand" {
  let m = run_c(
    (
      #|int main() {
      #|  int x;
      #|  int zero = 0;
      #|  if (zero && x) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
}

///|
test "pointer arithmetic, array decay and pointer difference" {
  let m = run_c(
    (
      #|int main() {
      #|  int a[3] = {1, 2, 3};
      #|  int *p = a;
      #|  p++;
      #|  int x = *p;
      #|  int y = p - a;
      #|  return x + y;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 3)
}

///|
test "strings, strlen and printf" {
  let m = run_c(
    (
      #|int main() {
      #|  char s[] = "hello";
      #|  printf("%s %d\n", s, strlen(s));
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.output(), "hello 5\n")
}

///|
test "printf reports an uninitialized argument" {
  let m = run_c(
    (
      #|int main() {
      #|  int x;
      #|  printf("%d\n", x);
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(m), uninit_use(SyscallArg))
  assert_true(
    @report.render_all(m.sink(), m.space()).contains("argument 2 of 'printf'"),
  )
}

///|
test "memcpy carries taint and memset clears it" {
  let copied = run_c(
    (
      #|int main() {
      #|  char src[4];
      #|  char dst[4];
      #|  memcpy(dst, src, 4);
      #|  if (dst[0]) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(copied), uninit_use(Branch))
  let cleared = run_c(
    (
      #|int main() {
      #|  char b[4];
      #|  memset(b, 0, 4);
      #|  if (b[0]) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(cleared.sink().count(), 0)
}

///|
test "globals are zero initialized" {
  let m = run_c(
    (
      #|int g;
      #|int a[3] = {1, 2};
      #|int main() {
      #|  if (g) return 1;
      #|  if (a[2]) return 2;
      #|  return a[0] + a[1];
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 3)
}

///|
test "partial array initializers zero the rest, bare arrays do not" {
  let zeroed = run_c(
    (
      #|int main() {
      #|  int a[4] = {1, 2};
      #|  if (a[3]) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(zeroed.sink().count(), 0)
  let bare = run_c(
    (
      #|int main() {
      #|  int a[4];
      #|  if (a[0]) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(bare), uninit_use(Branch))
}

///|
test "sizeof yields the LP64 sizes" {
  let m = run_c(
    (
      #|int main() {
      #|  int a[5];
      #|  return sizeof(int) + sizeof(long) + sizeof(char) + sizeof(int*) + sizeof(a);
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 4 + 8 + 1 + 8 + 20)
}

///|
test "casts, signedness and shift direction" {
  let m = run_c(
    (
      #|int main() {
      #|  unsigned int u = 0xFFFFFFFF;
      #|  int s = (int)u;
      #|  if (s < 0 && u > 0) return 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(m.exit_value().bits, 1)
  let shifts = run_c(
    (
      #|int main() {
      #|  int s = -8;
      #|  int a = s >> 1;
      #|  unsigned int u = 0xFFFFFFF8;
      #|  unsigned int b = u >> 1;
      #|  return a + (int)b;
      #|}
    ),
  )
  assert_eq(shifts.sink().count(), 0)
  assert_eq(shifts.exit_value().bits, 2147483640)
}

///|
test "recursion and value passing" {
  let m = run_c(
    (
      #|int fact(int n) {
      #|  if (n <= 1) return 1;
      #|  return n * fact(n - 1);
      #|}
      #|int main() { return fact(5); }
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 120)
}

///|
test "char parameters keep their narrow width" {
  let m = run_c(
    (
      #|int identity(char c) { return c; }
      #|int main() {
      #|  char buf[2] = {65, 66};
      #|  return identity(buf[0]) + identity(buf[1]);
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 131)
}

///|
test "an uninitialized pointer is reported before dereferencing" {
  let m = run_c(
    (
      #|int main() {
      #|  int *p;
      #|  return *p;
      #|}
    ),
  )
  assert_eq(kind(m), uninit_use(PointerDereference))
}

///|
test "an uninitialized divisor is reported" {
  let m = run_c(
    (
      #|int main() {
      #|  int x;
      #|  return 10 / x;
      #|}
    ),
  )
  assert_eq(kind(m), uninit_use(Divisor))
}

///|
test "inner scopes shadow outer declarations" {
  let m = run_c(
    (
      #|int main() {
      #|  int x = 1;
      #|  { int x = 2; }
      #|  return x;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 1)
}

///|
test "the shadow intrinsics expose the engine state" {
  let m = run_c(
    (
      #|int main() {
      #|  int x;
      #|  char *p = (char*)&x;
      #|  p[0] = 1;
      #|  return __msan_uninit(x) + (int)__msan_shadow(x);
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  // One known byte leaves three tainted ones: shadow 0xFFFFFF00.
  assert_eq(m.exit_value().bits, 1 + 0xFFFFFF00)
}

///|
test "halt_on_error=false collects several reports" {
  let opts = @base.Options::default()
  opts.halt_on_error = false
  let m = run_c(
    (
      #|int main() {
      #|  int a;
      #|  int b;
      #|  if (a) return 1;
      #|  if (b) return 2;
      #|  return 0;
      #|}
    ),
    options=opts,
  )
  assert_eq(m.sink().count(), 2)
}

///|
test "compile errors are reported with a location" {
  let undeclared = Ok(@lang.compile_source("int main() { return y; }")) catch {
    e => Err(e)
  }
  assert_true(undeclared is Err(_))
  let no_main = Ok(@lang.compile_source("int f() { return 0; }")) catch {
    e => Err(e)
  }
  assert_true(no_main is Err(_))
  let bad_syntax = Ok(@lang.compile_source("int main() { return 1 }")) catch {
    e => Err(e)
  }
  assert_true(bad_syntax is Err(_))
}

///|
test "returning the address of a local is a use-after-return" {
  let m = run_c(
    (
      #|int* g() {
      #|  int t = 5;
      #|  return &t;
      #|}
      #|int main() {
      #|  int *p = g();
      #|  return *p;
      #|}
    ),
  )
  assert_eq(kind(m), Some(@base.ErrorKind::StackUseAfterReturn))
  let text = @report.render_all(m.sink(), m.space())
  assert_true(text.contains("stack-use-after-return"))
}

///|
test "multi-dimensional arrays index, size and overflow correctly" {
  let m = run_c(
    (
      #|int main() {
      #|  int a[2][3];
      #|  for (int i = 0; i < 2; i++)
      #|    for (int j = 0; j < 3; j++)
      #|      a[i][j] = i * 3 + j;
      #|  int s = 0;
      #|  for (int i = 0; i < 2; i++)
      #|    for (int j = 0; j < 3; j++)
      #|      s += a[i][j];
      #|  return s + sizeof(a);
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 15 + 24)
  let over = run_c(
    (
      #|int main() {
      #|  int a[2][3];
      #|  a[1][3] = 1;
      #|  return 0;
      #|}
    ),
  )
  assert_eq(kind(over), Some(@base.ErrorKind::StackBufferOverflow))
  assert_true(
    @report.render(over.sink().diagnostics()[0], over.space()).contains(
      "24-byte stack variable 'a'",
    ),
  )
}

///|
test "preprocessor lines and comments are skipped" {
  let m = run_c(
    (
      #|#include <stdio.h>
      #|#define N 4
      #|// a comment
      #|/* another
      #|   comment */
      #|int main() {
      #|  int a[4] = {1, 2, 3, 4};
      #|  int s = 0;
      #|  for (int i = 0; i < 4; i++) s += a[i];
      #|  return s;
      #|}
    ),
  )
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 10)
}
