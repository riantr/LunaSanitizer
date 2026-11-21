///|
/// A runnable demonstration program, written in the C subset the front end
/// accepts. `expect` describes the defect the sanitizer should find.
#derive(Debug)
pub(all) struct Example {
  name : String
  title : String
  source : String
  expect : String
}

///|
pub fn all() -> Array[Example] {
  [
    {
      name: "uninit-stack",
      title: "Branch on an uninitialized local",
      expect: "use-of-uninitialized-value (conditional branch), origin: stack allocation",
      source: (
        #|// The canonical MemorySanitizer example.
        #|int main() {
        #|  int x;
        #|  if (x)
        #|    return 1;
        #|  return 0;
        #|}
      ),
    },
    {
      name: "uninit-heap",
      title: "malloc does not initialize, calloc does",
      expect: "use-of-uninitialized-value (return value), origin: heap allocation",
      source: (
        #|int main() {
        #|  int *p = malloc(sizeof(int));
        #|  int v = *p;
        #|  free(p);
        #|  return v;
        #|}
      ),
    },
    {
      name: "origin-chain",
      title: "Taint travels through a call and a store",
      expect: "origin chain: conditional branch <- uninit store <- heap allocation",
      source: (
        #|int read_first(int *p) {
        #|  return p[0];
        #|}
        #|
        #|int main() {
        #|  int *raw = malloc(2 * sizeof(int));
        #|  int copy = read_first(raw);
        #|  int local;
        #|  local = copy;
        #|  free(raw);
        #|  if (local)
        #|    return 1;
        #|  return 0;
        #|}
      ),
    },
    {
      name: "heap-overflow",
      title: "Write past the end of a heap block",
      expect: "heap-buffer-overflow, 0 bytes after a 16-byte region",
      source: (
        #|int main() {
        #|  int *a = malloc(4 * sizeof(int));
        #|  for (int i = 0; i <= 4; i++)
        #|    a[i] = i;
        #|  free(a);
        #|  return 0;
        #|}
      ),
    },
    {
      name: "use-after-free",
      title: "Read a block after it was freed",
      expect: "heap-use-after-free, with both allocation and free stacks",
      source: (
        #|int main() {
        #|  char *p = malloc(8);
        #|  p[0] = 'x';
        #|  free(p);
        #|  return p[0];
        #|}
      ),
    },
    {
      name: "double-free",
      title: "Free the same block twice",
      expect: "attempting double-free",
      source: (
        #|int main() {
        #|  char *p = malloc(8);
        #|  free(p);
        #|  free(p);
        #|  return 0;
        #|}
      ),
    },
    {
      name: "stack-overflow",
      title: "Index past the end of a local array",
      expect: "stack-buffer-overflow",
      source: (
        #|int main() {
        #|  int a[4];
        #|  a[4] = 1;
        #|  return a[0];
        #|}
      ),
    },
    {
      name: "leak",
      title: "Lose the last pointer to a live block",
      expect: "LeakSanitizer: direct leak of 32 bytes in 1 object",
      source: (
        #|int main() {
        #|  char *p = malloc(32);
        #|  p[0] = 1;
        #|  p = 0;
        #|  return 0;
        #|}
      ),
    },
    {
      name: "uninit-printf",
      title: "An uninitialized value reaches an external function",
      expect: "use-of-uninitialized-value (syscall argument 2 of printf)",
      source: (
        #|int main() {
        #|  int x;
        #|  printf("value = %d\n", x);
        #|  return 0;
        #|}
      ),
    },
    {
      name: "accumulator",
      title: "An uninitialized accumulator in a loop",
      expect: "use-of-uninitialized-value (return value), origin: uninit store <- stack",
      source: (
        #|int main() {
        #|  int sum;
        #|  for (int i = 1; i <= 4; i++)
        #|    sum += i;
        #|  return sum;
        #|}
      ),
    },
    {
      name: "precision",
      title: "Bit-precise propagation: masks can clear taint",
      expect: "no report: x & 0 and x * 0 are fully known, partial keeps 4 tainted bits",
      source: (
        #|// MSan is bit-precise: an operation whose result does not depend on
        #|// the unknown bits produces a known result.
        #|int main() {
        #|  int x;
        #|  int masked = x & 0;
        #|  int zeroed = x * 0;
        #|  // Only the low four bits of this one still depend on x.
        #|  int partial = (x & 0xFF) >> 4;
        #|  printf("%d %d\n", masked, zeroed);
        #|  printf("shadow(partial) = 0x%x\n", (unsigned)__msan_shadow(partial));
        #|  return masked + zeroed;
        #|}
      ),
    },
    {
      name: "clean",
      title: "A correct program reports nothing",
      expect: "no diagnostics, exit status 0",
      source: (
        #|int sum(int *a, int n) {
        #|  int s = 0;
        #|  for (int i = 0; i < n; i++)
        #|    s += a[i];
        #|  return s;
        #|}
        #|
        #|int main() {
        #|  int *a = calloc(4, sizeof(int));
        #|  for (int i = 0; i < 4; i++)
        #|    a[i] = i * i;
        #|  int total = sum(a, 4);
        #|  free(a);
        #|  printf("total = %d\n", total);
        #|  return total == 14 ? 0 : 1;
        #|}
      ),
    },
  ]
}

///|
pub fn find(name : String) -> Example? {
  for e in all() {
    if e.name == name {
      return Some(e)
    }
  }
  None
}

///|
pub fn names() -> Array[String] {
  all().map(e => e.name)
}
