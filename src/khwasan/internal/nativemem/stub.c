/* Native-memory backend for KernelHWAddressSanitizer on MoonBit's native
 * targets.
 *
 * KHWASan needs three things from the platform:
 *
 *   1. Real addresses, so that a tagged pointer can be dereferenced by C
 *      interop while the sanitizer still knows where it points.
 *   2. A random source for allocation tags. Tags must differ between
 *      allocations so that a stale pointer into a recycled block mismatches;
 *      they do not need to be secret.
 *   3. Optionally, the arm64 Memory Tagging Extension instructions, so the
 *      tag of a granule lives in the memory controller instead of a side
 *      table.
 */
/* pthread_getattr_np is a glibc extension: glibc declares it only when
 * _GNU_SOURCE is defined, and the toolchain compiles with -std=gnu17, which
 * does not define it on its own. Without this the Linux build fails with an
 * implicit declaration. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <time.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#include <pthread.h>
#include <fcntl.h>
#if defined(__linux__)
/* SYS_gettid, for a thread id that fits in the 32 bit ids the sanitizers use. */
#include <sys/syscall.h>
#endif
/* malloc_usable_size lives in <malloc.h> on glibc, malloc_size in
 * <malloc/malloc.h> on macOS. */
#if defined(__APPLE__)
#include <malloc/malloc.h>
#else
#include <malloc.h>
#endif
#endif

/* ------------------------------------------------------------------ */
/* Memory                                                              */
/* ------------------------------------------------------------------ */

int64_t mkhw_raw_malloc(int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)malloc((size_t)n);
}

int64_t mkhw_raw_calloc(int64_t n, int64_t size) {
  if (n < 0 || size < 0) return 0;
  return (int64_t)(uintptr_t)calloc((size_t)n, (size_t)size);
}

int64_t mkhw_raw_realloc(int64_t p, int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)realloc((void *)(uintptr_t)p, (size_t)n);
}

void mkhw_raw_free(int64_t p) { free((void *)(uintptr_t)p); }

int64_t mkhw_raw_aligned_alloc(int64_t alignment, int64_t n) {
  if (n < 0 || alignment <= 0) return 0;
#if defined(_WIN32)
  return (int64_t)(uintptr_t)_aligned_malloc((size_t)n, (size_t)alignment);
#elif defined(__APPLE__)
  void *out = NULL;
  if (posix_memalign(&out, (size_t)alignment, (size_t)n) != 0) return 0;
  return (int64_t)(uintptr_t)out;
#else
  size_t align = (size_t)alignment;
  size_t bytes = (size_t)n;
  if (bytes % align != 0) bytes += align - (bytes % align);
  return (int64_t)(uintptr_t)aligned_alloc(align, bytes);
#endif
}

void mkhw_raw_aligned_free(int64_t p) {
#if defined(_WIN32)
  _aligned_free((void *)(uintptr_t)p);
#else
  free((void *)(uintptr_t)p);
#endif
}

int64_t mkhw_raw_usable_size(int64_t p) {
#if defined(_WIN32)
  return (int64_t)_msize((void *)(uintptr_t)p);
#elif defined(__APPLE__)
  return (int64_t)malloc_size((void *)(uintptr_t)p);
#else
  return (int64_t)malloc_usable_size((void *)(uintptr_t)p);
#endif
}

/* ------------------------------------------------------------------ */
/* Raw memory access                                                   */
/* ------------------------------------------------------------------ */

int64_t mkhw_raw_read(int64_t p, int64_t width) {
  volatile uint8_t *base = (volatile uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: return (int64_t)*base;
    case 2: { uint16_t v; memcpy(&v, (void *)base, 2); return (int64_t)v; }
    case 4: { uint32_t v; memcpy(&v, (void *)base, 4); return (int64_t)v; }
    case 8: { uint64_t v; memcpy(&v, (void *)base, 8); return (int64_t)v; }
    default: return 0;
  }
}

void mkhw_raw_write(int64_t p, int64_t width, int64_t value) {
  uint8_t *base = (uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: *base = (uint8_t)value; break;
    case 2: { uint16_t v = (uint16_t)value; memcpy(base, &v, 2); break; }
    case 4: { uint32_t v = (uint32_t)value; memcpy(base, &v, 4); break; }
    case 8: { uint64_t v = (uint64_t)value; memcpy(base, &v, 8); break; }
    default: break;
  }
}

void mkhw_raw_copy(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memcpy((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mkhw_raw_move(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memmove((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mkhw_raw_fill(int64_t dst, int64_t value, int64_t n) {
  if (n > 0) memset((void *)(uintptr_t)dst, (int)value, (size_t)n);
}

/* ------------------------------------------------------------------ */
/* Random source for allocation tags                                   */
/* ------------------------------------------------------------------ */

int64_t mkhw_raw_tid(void);

/* splitmix64: cheap, well-distributed, and good enough to give every
 * allocation a distinct tag with overwhelming probability. */
static uint64_t mkhw_rng_state = 0;

static uint64_t mkhw_splitmix64(uint64_t *state) {
  uint64_t z = (*state += 0x9E3779B97F4A7C15ULL);
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
  return z ^ (z >> 31);
}

/* Best-effort OS entropy. Resolved dynamically so the library never needs a
 * link-time dependency on a system library. */
static uint64_t mkhw_os_entropy(void) {
#if defined(_WIN32)
  typedef LONG(WINAPI *BCryptGenRandomFn)(void *, unsigned char *, ULONG, ULONG);
  HMODULE advapi = LoadLibraryA("Advapi32.dll");
  if (advapi) {
    BCryptGenRandomFn fn =
        (BCryptGenRandomFn)(void *)GetProcAddress(advapi, "BCryptGenRandom");
    if (fn) {
      unsigned char buf[8] = {0};
      if (fn(NULL, buf, sizeof(buf), 0) == 0) {
        uint64_t v = 0;
        for (int i = 0; i < 8; i++) v |= (uint64_t)buf[i] << (i * 8);
        FreeLibrary(advapi);
        return v;
      }
    }
    FreeLibrary(advapi);
  }
#else
  int fd = open("/dev/urandom", O_RDONLY);
  if (fd >= 0) {
    unsigned char buf[8] = {0};
    ssize_t n = read(fd, buf, sizeof(buf));
    close(fd);
    if (n == (ssize_t)sizeof(buf)) {
      uint64_t v = 0;
      for (int i = 0; i < 8; i++) v |= (uint64_t)buf[i] << (i * 8);
      return v;
    }
  }
#endif
  return 0;
}

int64_t mkhw_raw_random(void) {
  if (mkhw_rng_state == 0) {
    uint64_t seed = mkhw_os_entropy();
    if (seed == 0) {
      seed = (uint64_t)time(NULL);
      seed ^= (uint64_t)(uintptr_t)&mkhw_rng_state;
      seed ^= ((uint64_t)mkhw_raw_tid()) << 32;
    }
    mkhw_rng_state = seed | 1ULL;
  }
  return (int64_t)mkhw_splitmix64(&mkhw_rng_state);
}

/* ------------------------------------------------------------------ */
/* Thread and stack introspection                                       */
/* ------------------------------------------------------------------ */

/* Taking the address of a local is the portable way to learn the stack
 * pointer; MSVC warns about it, so the warning is silenced here. */
#pragma warning(push)
#pragma warning(disable : 4172)
int64_t mkhw_raw_sp(void) {
  volatile int64_t anchor = 0;
  return (int64_t)(uintptr_t)&anchor;
}
#pragma warning(pop)

int64_t mkhw_raw_fp(void) {
#if defined(_MSC_VER) && defined(_M_X64)
  return (int64_t)(uintptr_t)_AddressOfReturnAddress();
#else
  volatile int64_t anchor = 0;
  return (int64_t)(uintptr_t)&anchor;
#endif
}

/* The platform thread id of the calling thread.
 *
 * `pthread_self()` is a POINTER on Linux, and the sanitizers key their
 * registries by a 32 bit id: truncating that pointer produced negative ids
 * on Linux, so a thread could not be found in its own registry. The kernel
 * thread id (Linux) and the platform thread id (macOS) are small positive
 * numbers that fit in such an id. */
int64_t mkhw_raw_tid(void) {
#ifdef _WIN32
  return (int64_t)GetCurrentThreadId();
#elif defined(__APPLE__)
  uint64_t tid = 0;
  pthread_threadid_np(NULL, &tid);
  return (int64_t)tid;
#elif defined(__linux__)
  return (int64_t)syscall(SYS_gettid);
#else
  return (int64_t)(uintptr_t)pthread_self();
#endif
}

int64_t mkhw_raw_page_size(void) {
#ifdef _WIN32
  SYSTEM_INFO si;
  GetSystemInfo(&si);
  return (int64_t)si.dwPageSize;
#else
  return (int64_t)sysconf(_SC_PAGESIZE);
#endif
}

int64_t mkhw_raw_stack_lo(void) {
#ifdef _WIN32
  NT_TIB *tib = (NT_TIB *)NtCurrentTeb();
  return (int64_t)(uintptr_t)tib->StackLimit;
#elif defined(__APPLE__)
  pthread_t self = pthread_self();
  return (int64_t)((uintptr_t)pthread_get_stackaddr_np(self) -
                   pthread_get_stacksize_np(self));
#elif defined(__linux__)
  pthread_attr_t attr;
  void *addr = NULL;
  size_t size = 0;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) return 0;
  if (pthread_attr_getstack(&attr, &addr, &size) != 0) {
    pthread_attr_destroy(&attr);
    return 0;
  }
  pthread_attr_destroy(&attr);
  return (int64_t)(uintptr_t)addr;
#else
  return 0;
#endif
}

int64_t mkhw_raw_stack_hi(void) {
#ifdef _WIN32
  NT_TIB *tib = (NT_TIB *)NtCurrentTeb();
  return (int64_t)(uintptr_t)tib->StackBase;
#elif defined(__APPLE__)
  pthread_t self = pthread_self();
  return (int64_t)(uintptr_t)pthread_get_stackaddr_np(self);
#elif defined(__linux__)
  pthread_attr_t attr;
  void *addr = NULL;
  size_t size = 0;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) return 0;
  if (pthread_attr_getstack(&attr, &addr, &size) != 0) {
    pthread_attr_destroy(&attr);
    return 0;
  }
  pthread_attr_destroy(&attr);
  return (int64_t)(uintptr_t)addr + (int64_t)size;
#else
  return 0;
#endif
}

/* Non-faulting readability probe, used when classifying wild pointers. */
int64_t mkhw_raw_probe(int64_t p) {
  if (p == 0) return 0;
#ifdef _WIN32
  MEMORY_BASIC_INFORMATION mbi;
  if (VirtualQuery((void *)(uintptr_t)p, &mbi, sizeof(mbi)) == 0) return 0;
  if (mbi.State != MEM_COMMIT) return 0;
  if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return 0;
  return 1;
#else
  /* Write to the page through a pipe: a faulting page makes write() fail
   * with EFAULT instead of killing the process. */
  int fds[2];
  if (pipe(fds) != 0) return 1;
  long pg = sysconf(_SC_PAGESIZE);
  if (pg <= 0) pg = 4096;
  uintptr_t base = (uintptr_t)p & ~(uintptr_t)(pg - 1);
  ssize_t r = write(fds[1], (const void *)base, (size_t)pg);
  if (r > 0) {
    char drain[4096];
    ssize_t got = 0;
    while (got < r) {
      size_t want = (size_t)(r - got);
      if (want > sizeof(drain)) want = sizeof(drain);
      ssize_t n = read(fds[0], drain, want);
      if (n <= 0) break;
      got += n;
    }
  }
  close(fds[0]);
  close(fds[1]);
  return r == (ssize_t)pg ? 1 : 0;
#endif
}

int64_t mkhw_raw_getpid(void) {
#ifdef _WIN32
  return (int64_t)GetCurrentProcessId();
#else
  return (int64_t)getpid();
#endif
}

/* Append `text_len` bytes at `text` to the file named by the NUL-terminated
 * string at `path`. Both buffers are raw byte arrays so MoonBit can hand over
 * memory it filled through the sanitizer's own write primitives. Returns the
 * number of bytes written, or -1 when the file could not be opened. */
int64_t mkhw_raw_file_append(const uint8_t *path, const uint8_t *text,
                             int64_t text_len) {
  if (path == NULL || text == NULL || text_len < 0) return -1;
  char name[4097];
  size_t n = 0;
  while (n < sizeof(name) - 1 && path[n] != 0) {
    name[n] = (char)path[n];
    n++;
  }
  name[n] = '\0';
  FILE *f = fopen(name, "ab");
  if (!f) return -1;
  int64_t written = 0;
  if (text_len > 0) written = (int64_t)fwrite(text, 1, (size_t)text_len, f);
  fclose(f);
  return written;
}

/* The runtime's external-object factory, used to attach a finalizer to a
 * tagged buffer so that the garbage collector releases it. Declared here so
 * that the stub does not depend on the runtime's include path. */
extern void *moonbit_make_external_object(void (*finalize)(void *self),
                                          uint32_t payload_size);

#define MKHW_MAX_PENDING 4096
static void *mkhw_pending[MKHW_MAX_PENDING];
static int mkhw_pending_count = 0;

/* Runs when the garbage collector reclaims the guard object. It only records
 * the address; the sanitizer picks the release up on its next pass, because
 * calling back into managed code from a finalizer is not safe. */
static void mkhw_guard_finalize(void *self) {
  int64_t base = *(int64_t *)self;
  if (mkhw_pending_count < MKHW_MAX_PENDING) {
    mkhw_pending[mkhw_pending_count++] = (void *)(uintptr_t)base;
  }
}

/* Create a guard object that remembers `base` and releases it when the
 * garbage collector reclaims it. */
int64_t mkhw_make_guard(int64_t base) {
  void *payload = moonbit_make_external_object(mkhw_guard_finalize,
                                               (uint32_t)sizeof(int64_t));
  if (payload == NULL) return 0;
  *(int64_t *)payload = base;
  return (int64_t)(uintptr_t)payload;
}

/* Ask the runtime to run a collection cycle, so that unreachable objects are
 * reclaimed and their finalizers run. */
extern void moonbit_flush_cycles(void);

void mkhw_flush_cycles(void) { moonbit_flush_cycles(); }

/* Move the addresses of the guards the collector reclaimed into `buf` and
 * return how many were written. */
int64_t mkhw_drain_released(int64_t *buf, int64_t cap) {
  int64_t n = 0;
  while (n < cap && mkhw_pending_count > 0) {
    mkhw_pending_count--;
    buf[n++] = (int64_t)(uintptr_t)mkhw_pending[mkhw_pending_count];
  }
  return n;
}

/* ------------------------------------------------------------------ */
/* arm64 Memory Tagging Extension                                       */
/* ------------------------------------------------------------------ */

/* MTE is available when the compiler targets an arm64 CPU that implements the
 * extension. `mkhw_raw_mte_enable` additionally asks the Linux kernel to accept
 * tagged user pointers; without that the CPU would fault on a tagged access. */
#if defined(__aarch64__) && defined(__ARM_FEATURE_MTE)
#define MKHW_HAVE_MTE 1
#endif

int64_t mkhw_raw_have_mte(void) {
#ifdef MKHW_HAVE_MTE
  return 1;
#else
  return 0;
#endif
}

int64_t mkhw_raw_mte_enable(void) {
#ifdef MKHW_HAVE_MTE
#if defined(__linux__)
  /* PR_SET_TAGGED_ADDR_CTRL / PR_TAGGED_ADDR_ENABLE landed in Linux 6.10; the
   * headers of older kernels do not define them. */
#ifndef PR_SET_TAGGED_ADDR_CTRL
#define PR_SET_TAGGED_ADDR_CTRL 55
#endif
#ifndef PR_TAGGED_ADDR_ENABLE
#define PR_TAGGED_ADDR_ENABLE 1
#endif
#include <sys/prctl.h>
  return prctl(PR_SET_TAGGED_ADDR_CTRL, PR_TAGGED_ADDR_ENABLE, 0, 0, 0) == 0 ? 1 : 0;
#else
  return 0;
#endif
#else
  return 0;
#endif
}

void mkhw_raw_set_tag(int64_t p, int64_t tag) {
#ifdef MKHW_HAVE_MTE
  __asm__ __volatile__("stg %0, [%1]" ::"r"((uint64_t)tag), "r"((uint64_t)p)
                       : "memory");
#else
  (void)p;
  (void)tag;
#endif
}

int64_t mkhw_raw_get_tag(int64_t p) {
#ifdef MKHW_HAVE_MTE
  uint64_t tag = 0;
  __asm__ __volatile__("ldrg %0, [%1]" : "=r"(tag) : "r"((uint64_t)p));
  return (int64_t)(tag & 0xff);
#else
  (void)p;
  return -1;
#endif
}
