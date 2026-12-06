/* Real-memory backend for AddressSanitizer on MoonBit's native/LLVM targets.
 *
 * MoonBit is garbage collected, so the only genuinely unsafe memory in a
 * MoonBit program is memory obtained through C interop. These primitives give
 * the sanitizer real addresses to poison, real bytes to read and write, and
 * real thread/stack introspection for LeakSanitizer root scanning.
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

#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#include <pthread.h>
#include <errno.h>
#include <malloc.h>
#include <sys/mman.h>
#if defined(__linux__)
/* SYS_gettid, for a thread id that fits in the 32 bit ids the sanitizers use. */
#include <sys/syscall.h>
#endif
#endif

int64_t mbhwasan_raw_malloc(int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)malloc((size_t)n);
}

int64_t mbhwasan_raw_calloc(int64_t n, int64_t size) {
  if (n < 0 || size < 0) return 0;
  return (int64_t)(uintptr_t)calloc((size_t)n, (size_t)size);
}

int64_t mbhwasan_raw_realloc(int64_t p, int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)realloc((void *)(uintptr_t)p, (size_t)n);
}

void mbhwasan_raw_free(int64_t p) { free((void *)(uintptr_t)p); }

int64_t mbhwasan_raw_aligned_alloc(int64_t alignment, int64_t n) {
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

void mbhwasan_raw_aligned_free(int64_t p) {
#if defined(_WIN32)
  _aligned_free((void *)(uintptr_t)p);
#else
  free((void *)(uintptr_t)p);
#endif
}

int64_t mbhwasan_raw_usable_size(int64_t p) {
#if defined(_WIN32)
  return (int64_t)_msize((void *)(uintptr_t)p);
#elif defined(__APPLE__)
  return (int64_t)malloc_size((void *)(uintptr_t)p);
#else
  return (int64_t)malloc_usable_size((void *)(uintptr_t)p);
#endif
}

int64_t mbhwasan_raw_read(int64_t p, int64_t width) {
  volatile uint8_t *base = (volatile uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: return (int64_t)*base;
    case 2: { uint16_t v; memcpy(&v, (void *)base, 2); return (int64_t)v; }
    case 4: { uint32_t v; memcpy(&v, (void *)base, 4); return (int64_t)v; }
    case 8: { uint64_t v; memcpy(&v, (void *)base, 8); return (int64_t)v; }
    default: return 0;
  }
}

void mbhwasan_raw_write(int64_t p, int64_t width, int64_t value) {
  uint8_t *base = (uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: *base = (uint8_t)value; break;
    case 2: { uint16_t v = (uint16_t)value; memcpy(base, &v, 2); break; }
    case 4: { uint32_t v = (uint32_t)value; memcpy(base, &v, 4); break; }
    case 8: { uint64_t v = (uint64_t)value; memcpy(base, &v, 8); break; }
    default: break;
  }
}

void mbhwasan_raw_copy(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memcpy((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mbhwasan_raw_move(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memmove((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mbhwasan_raw_fill(int64_t dst, int64_t value, int64_t n) {
  if (n > 0) memset((void *)(uintptr_t)dst, (int)value, (size_t)n);
}

int64_t mbhwasan_raw_sp(void) {
  volatile int64_t anchor = 0;
  return (int64_t)(uintptr_t)&anchor;
}

int64_t mbhwasan_raw_fp(void) {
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
int64_t mbhwasan_raw_tid(void) {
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

int64_t mbhwasan_raw_page_size(void) {
#ifdef _WIN32
  SYSTEM_INFO si;
  GetSystemInfo(&si);
  return (int64_t)si.dwPageSize;
#else
  return (int64_t)sysconf(_SC_PAGESIZE);
#endif
}

/* Bounds of the calling thread's stack. Both return 0 when unavailable. */
int64_t mbhwasan_raw_stack_lo(void) {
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

int64_t mbhwasan_raw_stack_hi(void) {
#ifdef _WIN32
  NT_TIB *tib = (NT_TIB *)NtCurrentTeb();
  return (int64_t)(uintptr_t)tib->StackBase;
#elif defined(__APPLE__)
  return (int64_t)(uintptr_t)pthread_get_stackaddr_np(pthread_self());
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
  return (int64_t)((uintptr_t)addr + size);
#else
  return 0;
#endif
}

#ifndef _WIN32
static int mbhwasan_probe_pipe[2] = {-1, -1};
#endif

/* Non-faulting readability probe, used when classifying wild pointers. */
int64_t mbhwasan_raw_probe(int64_t p) {
  if (p == 0) return 0;
#ifdef _WIN32
  MEMORY_BASIC_INFORMATION mbi;
  if (VirtualQuery((void *)(uintptr_t)p, &mbi, sizeof(mbi)) == 0) return 0;
  if (mbi.State != MEM_COMMIT) return 0;
  if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return 0;
  return 1;
#else
  if (mbhwasan_probe_pipe[0] < 0) {
    if (pipe(mbhwasan_probe_pipe) != 0) return 1;
  }
  long pg = sysconf(_SC_PAGESIZE);
  if (pg <= 0) pg = 4096;
  uintptr_t base = (uintptr_t)p & ~(uintptr_t)(pg - 1);
  ssize_t r = write(mbhwasan_probe_pipe[1], (const void *)base, (size_t)pg);
  /* Drain what we just wrote: the pipe is blocking, so leaving the bytes in it
   * would fill the kernel buffer after a few probes and hang the next write. */
  if (r > 0) {
    char drain[4096];
    ssize_t got = 0;
    while (got < r) {
      size_t want = (size_t)(r - got);
      if (want > sizeof(drain)) want = sizeof(drain);
      ssize_t n = read(mbhwasan_probe_pipe[0], drain, want);
      if (n <= 0) break;
      got += n;
    }
  }
  return r == (ssize_t)pg ? 1 : 0;
#endif
}

/* Reserve address space without committing it (shadow gap protection). */
int64_t mbhwasan_raw_reserve(int64_t addr, int64_t size) {
#ifdef _WIN32
  void *p = VirtualAlloc((void *)(uintptr_t)addr, (SIZE_T)size,
                         MEM_RESERVE, PAGE_NOACCESS);
  return (int64_t)(uintptr_t)p;
#else
  void *p = mmap((void *)(uintptr_t)addr, (size_t)size, PROT_NONE,
               MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
  return p == MAP_FAILED ? 0 : (int64_t)(uintptr_t)p;
#endif
}

int32_t mbhwasan_raw_release(int64_t addr, int64_t size) {
#ifdef _WIN32
  return VirtualFree((void *)(uintptr_t)addr, 0, MEM_RELEASE) ? 1 : 0;
#else
  return munmap((void *)(uintptr_t)addr, (size_t)size) == 0 ? 1 : 0;
#endif
}

#include <stdio.h>

/* Append `text_len` bytes at `text` to the file named by `path_len` bytes at
 * `path`. Both buffers are raw addresses so MoonBit can hand over memory it
 * filled through the sanitizer's own write primitives. Returns bytes written,
 * or -1 when the file could not be opened. */
int64_t mbhwasan_raw_file_append(int64_t path, int64_t path_len,
                               int64_t text, int64_t text_len) {
  if (path == 0 || path_len <= 0 || path_len > 4096) return -1;
  char name[4097];
  memcpy(name, (const void *)(uintptr_t)path, (size_t)path_len);
  name[path_len] = '\0';
  FILE *f = fopen(name, "ab");
  if (!f) return -1;
  int64_t written = 0;
  if (text != 0 && text_len > 0) {
    written = (int64_t)fwrite((const void *)(uintptr_t)text, 1,
                              (size_t)text_len, f);
  }
  fclose(f);
  return written;
}

int64_t mbhwasan_raw_getpid(void) {
#ifdef _WIN32
  return (int64_t)GetCurrentProcessId();
#else
  return (int64_t)getpid();
#endif
}

void mbhwasan_raw_sleep(int64_t seconds) {
  if (seconds <= 0) return;
#ifdef _WIN32
  Sleep((DWORD)(seconds * 1000));
#else
  sleep((unsigned int)seconds);
#endif
}

/* Copy the process command line into `buf`, at most `cap` bytes, NUL
 * terminated. Returns the number of bytes written excluding the terminator. */
int64_t mbhwasan_raw_cmdline(int64_t buf, int64_t cap) {
  if (buf == 0 || cap <= 1) return 0;
  char *out = (char *)(uintptr_t)buf;
#ifdef _WIN32
  const char *src = GetCommandLineA();
#else
  static char cached[4096];
  static int loaded = 0;
  if (!loaded) {
    loaded = 1;
    cached[0] = '\0';
    FILE *f = fopen("/proc/self/cmdline", "rb");
    if (f) {
      size_t n = fread(cached, 1, sizeof(cached) - 1, f);
      fclose(f);
      for (size_t i = 0; i + 1 < n; i++) {
        if (cached[i] == '\0') cached[i] = ' ';
      }
      cached[n] = '\0';
    }
  }
  const char *src = cached;
#endif
  int64_t n = 0;
  while (src[n] != '\0' && n < cap - 1) {
    out[n] = src[n];
    n++;
  }
  out[n] = '\0';
  return n;
}