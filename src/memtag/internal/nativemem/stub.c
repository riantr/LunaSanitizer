/* Real-memory backend for the MemTagSanitizer runtime on MoonBit's native and
 * LLVM targets.
 *
 * Two jobs live here:
 *
 *   - the primitives that give the sanitizer real addresses to read, write and
 *     probe, and real thread and stack introspection;
 *   - the tag table of the native allocator. The bridge replaces the
 *     allocator of the process, so that every allocation the program makes
 *     carries a four bit tag, and it keeps the tag of every granule of every
 *     live allocation in a small hash table. The MoonBit side asks the table
 *     for the tag of an address when it checks an access.
 *
 * The replacement of the allocator is transparent: on Windows the static C
 * runtime exposes the raw heap functions, on the other platforms the real
 * functions are looked up in the runtime module. Tagging is off until the
 * sanitizer switches it on, so a program that never initialises the sanitizer
 * behaves exactly as before.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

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
#include <dlfcn.h>
#endif

/* ------------------------------------------------------------------ */
/* The real allocator                                                  */
/* ------------------------------------------------------------------ */

#if defined(_MSC_VER)
void *__cdecl _malloc_base(size_t size);
void __cdecl _free_base(void *ptr);
size_t __cdecl _msize(void *ptr);

static void *mt_real_malloc(size_t size) { return _malloc_base(size); }

static void *mt_real_calloc(size_t count, size_t size) {
  size_t total = count * size;
  void *ptr = _malloc_base(total ? total : 1);
  if (ptr) memset(ptr, 0, total);
  return ptr;
}

static void *mt_real_realloc(void *ptr, size_t size) {
  if (!ptr) return _malloc_base(size ? size : 1);
  if (!size) {
    _free_base(ptr);
    return 0;
  }
  size_t old = _msize(ptr);
  void *fresh = _malloc_base(size);
  if (!fresh) return 0;
  memcpy(fresh, ptr, old < size ? old : size);
  _free_base(ptr);
  return fresh;
}

static void mt_real_free(void *ptr) { _free_base(ptr); }
#else
static void *(*g_real_malloc)(size_t) = 0;
static void *(*g_real_calloc)(size_t, size_t) = 0;
static void *(*g_real_realloc)(void *, size_t) = 0;
static void (*g_real_free)(void *) = 0;

static void mt_resolve_allocator(void) {
  if (g_real_malloc) return;
  g_real_malloc = (void *(*)(size_t))dlsym(RTLD_NEXT, "malloc");
  g_real_calloc = (void *(*)(size_t, size_t))dlsym(RTLD_NEXT, "calloc");
  g_real_realloc = (void *(*)(void *, size_t))dlsym(RTLD_NEXT, "realloc");
  g_real_free = (void (*)(void *))dlsym(RTLD_NEXT, "free");
}

static void *mt_real_malloc(size_t size) {
  mt_resolve_allocator();
  if (!g_real_malloc) return 0;
  return g_real_malloc(size);
}

static void *mt_real_calloc(size_t count, size_t size) {
  mt_resolve_allocator();
  if (!g_real_calloc) return 0;
  return g_real_calloc(count, size);
}

static void *mt_real_realloc(void *ptr, size_t size) {
  mt_resolve_allocator();
  if (!g_real_realloc) return 0;
  return g_real_realloc(ptr, size);
}

static void mt_real_free(void *ptr) {
  mt_resolve_allocator();
  if (g_real_free) g_real_free(ptr);
}
#endif

/* ------------------------------------------------------------------ */
/* The tag table                                                      */
/* ------------------------------------------------------------------ */

/* One entry per granule of a live allocation. The key is the address of the
 * granule, the value its four bit tag. Every granule of an allocation also
 * carries the number of granules the allocation has, so that the entry of a
 * freed allocation can be found again from its base address alone. */
#define MT_TAG_TABLE_BITS 16
#define MT_TAG_TABLE_SIZE (1u << MT_TAG_TABLE_BITS)
#define MT_TAG_TOMBSTONE 0xffffffffffffffffULL

struct mt_tag_entry {
  uint64_t key;
  uint8_t tag;
  uint16_t granules;
};

static struct mt_tag_entry g_tag_table[MT_TAG_TABLE_SIZE];
static uint32_t g_tag_prng = 0x9e3779b9u;
static int32_t g_tagging_enabled = 0;
static int64_t g_tagged_allocations = 0;

#if defined(_MSC_VER)
static volatile LONG g_tag_lock;

static void mt_lock(void) {
  while (InterlockedCompareExchange(&g_tag_lock, 1, 0) != 0) Sleep(0);
}

static void mt_unlock(void) { InterlockedExchange(&g_tag_lock, 0); }
#else
static volatile int g_tag_lock;

static void mt_lock(void) {
  while (__sync_lock_test_and_set(&g_tag_lock, 1) != 0) {
  }
}

static void mt_unlock(void) { __sync_lock_release(&g_tag_lock); }
#endif

static uint32_t mt_hash(uint64_t key) {
  uint32_t h = (uint32_t)((key >> 4) * 2654435761u);
  return h >> (32 - MT_TAG_TABLE_BITS);
}

static uint32_t mt_next_tag(void) {
  g_tag_prng ^= g_tag_prng << 13;
  g_tag_prng ^= g_tag_prng >> 17;
  g_tag_prng ^= g_tag_prng << 5;
  uint32_t tag = (g_tag_prng >> 16) & 0xfu;
  return tag == 0 ? 1u : tag;
}

/* Record the tag of every granule of [addr, addr + size). */
static void mt_tag_record(uint64_t addr, size_t size) {
  if (!g_tagging_enabled || addr == 0) return;
  uint8_t tag = (uint8_t)mt_next_tag();
  uint64_t first = addr & ~(uint64_t)15;
  uint64_t last = (addr + size - 1) & ~(uint64_t)15;
  uint16_t granules = (uint16_t)((last - first) / 16 + 1);
  mt_lock();
  for (uint64_t granule = first; granule <= last; granule += 16) {
    uint32_t slot = mt_hash(granule);
    for (uint32_t probe = 0; probe < MT_TAG_TABLE_SIZE; probe++) {
      uint32_t index = (slot + probe) & (MT_TAG_TABLE_SIZE - 1);
      struct mt_tag_entry *entry = &g_tag_table[index];
      if (entry->key == 0 || entry->key == MT_TAG_TOMBSTONE) {
        entry->key = granule;
        entry->tag = tag;
        entry->granules = granules;
        break;
      }
      if (entry->key == granule) {
        entry->tag = tag;
        entry->granules = granules;
        break;
      }
    }
  }
  g_tagged_allocations++;
  mt_unlock();
}

/* Forget the tag of every granule of the allocation that starts at `addr`. */
static void mt_tag_forget(uint64_t addr) {
  if (!g_tagging_enabled || addr == 0) return;
  uint64_t first = addr & ~(uint64_t)15;
  uint16_t granules = 0;
  mt_lock();
  uint32_t slot = mt_hash(first);
  for (uint32_t probe = 0; probe < MT_TAG_TABLE_SIZE; probe++) {
    uint32_t index = (slot + probe) & (MT_TAG_TABLE_SIZE - 1);
    struct mt_tag_entry *entry = &g_tag_table[index];
    if (entry->key == first) {
      granules = entry->granules;
      break;
    }
    if (entry->key == 0) break;
  }
  for (uint16_t i = 0; i < granules; i++) {
    uint64_t granule = first + (uint64_t)i * 16;
    uint32_t slot2 = mt_hash(granule);
    for (uint32_t probe = 0; probe < MT_TAG_TABLE_SIZE; probe++) {
      uint32_t index = (slot2 + probe) & (MT_TAG_TABLE_SIZE - 1);
      struct mt_tag_entry *entry = &g_tag_table[index];
      if (entry->key == granule) {
        entry->key = MT_TAG_TOMBSTONE;
        entry->tag = 0;
        entry->granules = 0;
        break;
      }
      if (entry->key == 0) break;
    }
  }
  mt_unlock();
}

/* The tag of the granule holding `addr`, or 0 when the address does not
 * belong to a tagged allocation. */
int32_t mbmemtag_native_tag_of(int64_t addr) {
  if (!g_tagging_enabled || addr == 0) return 0;
  uint64_t granule = ((uint64_t)addr) & ~(uint64_t)15;
  int32_t tag = 0;
  mt_lock();
  uint32_t slot = mt_hash(granule);
  for (uint32_t probe = 0; probe < MT_TAG_TABLE_SIZE; probe++) {
    uint32_t index = (slot + probe) & (MT_TAG_TABLE_SIZE - 1);
    struct mt_tag_entry *entry = &g_tag_table[index];
    if (entry->key == granule) {
      tag = (int32_t)entry->tag;
      break;
    }
    if (entry->key == 0) break;
  }
  mt_unlock();
  return tag;
}

/* Switch the tagging of the native allocator on or off. */
void mbmemtag_set_native_tagging(int32_t enabled) {
  g_tagging_enabled = enabled ? 1 : 0;
}

/* True when the native allocator tags the memory it hands out. */
int32_t mbmemtag_native_tagging_enabled(void) { return g_tagging_enabled; }

/* The number of allocations the native allocator has tagged. */
int64_t mbmemtag_native_tagged_allocations(void) {
  return g_tagged_allocations;
}

/* ------------------------------------------------------------------ */
/* The replaced allocator                                              */
/* ------------------------------------------------------------------ */

void *malloc(size_t size) {
  void *ptr = mt_real_malloc(size ? size : 1);
  if (ptr) mt_tag_record((uint64_t)(uintptr_t)ptr, size);
  return ptr;
}

void *calloc(size_t count, size_t size) {
  void *ptr = mt_real_calloc(count, size);
  if (ptr) mt_tag_record((uint64_t)(uintptr_t)ptr, count * size);
  return ptr;
}

void *realloc(void *ptr, size_t size) {
  /* The old allocation is forgotten first: the real realloc may hand back the
   * same address, and the new tag has to survive. */
  if (ptr) mt_tag_forget((uint64_t)(uintptr_t)ptr);
  void *fresh = mt_real_realloc(ptr, size);
  if (fresh) mt_tag_record((uint64_t)(uintptr_t)fresh, size);
  return fresh;
}

void free(void *ptr) {
  if (!ptr) return;
  mt_tag_forget((uint64_t)(uintptr_t)ptr);
  mt_real_free(ptr);
}

/* ------------------------------------------------------------------ */
/* ------------------------------------------------------------------ */
/* The primitives of the sanitizer.
 *
 * They go through the replaced allocator of the process, so that the memory
 * the sanitizer itself uses carries a tag as well. */

int64_t mbmemtag_raw_malloc(int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)malloc((size_t)n);
}

int64_t mbmemtag_raw_calloc(int64_t n, int64_t size) {
  if (n < 0 || size < 0) return 0;
  return (int64_t)(uintptr_t)calloc((size_t)n, (size_t)size);
}

int64_t mbmemtag_raw_realloc(int64_t p, int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)realloc((void *)(uintptr_t)p, (size_t)n);
}

void mbmemtag_raw_free(int64_t p) { free((void *)(uintptr_t)p); }

int64_t mbmemtag_raw_aligned_alloc(int64_t alignment, int64_t n) {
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

void mbmemtag_raw_aligned_free(int64_t p) {
#if defined(_WIN32)
  _aligned_free((void *)(uintptr_t)p);
#else
  free((void *)(uintptr_t)p);
#endif
}

int64_t mbmemtag_raw_usable_size(int64_t p) {
#if defined(_WIN32)
  return (int64_t)_msize((void *)(uintptr_t)p);
#elif defined(__APPLE__)
  return (int64_t)malloc_size((void *)(uintptr_t)p);
#else
  return (int64_t)malloc_usable_size((void *)(uintptr_t)p);
#endif
}

int64_t mbmemtag_raw_read(int64_t p, int64_t width) {
  volatile uint8_t *base = (volatile uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: return (int64_t)*base;
    case 2: { uint16_t v; memcpy(&v, (void *)base, 2); return (int64_t)v; }
    case 4: { uint32_t v; memcpy(&v, (void *)base, 4); return (int64_t)v; }
    case 8: { uint64_t v; memcpy(&v, (void *)base, 8); return (int64_t)v; }
    default: return 0;
  }
}

void mbmemtag_raw_write(int64_t p, int64_t width, int64_t value) {
  uint8_t *base = (uint8_t *)(uintptr_t)p;
  switch (width) {
    case 1: *base = (uint8_t)value; break;
    case 2: { uint16_t v = (uint16_t)value; memcpy(base, &v, 2); break; }
    case 4: { uint32_t v = (uint32_t)value; memcpy(base, &v, 4); break; }
    case 8: { uint64_t v = (uint64_t)value; memcpy(base, &v, 8); break; }
    default: break;
  }
}

void mbmemtag_raw_copy(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memcpy((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mbmemtag_raw_move(int64_t dst, int64_t src, int64_t n) {
  if (n > 0) memmove((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
}

void mbmemtag_raw_fill(int64_t dst, int64_t value, int64_t n) {
  if (n > 0) memset((void *)(uintptr_t)dst, (int)value, (size_t)n);
}

int64_t mbmemtag_raw_sp(void) {
  volatile int64_t anchor = 0;
  return (int64_t)(uintptr_t)&anchor;
}

int64_t mbmemtag_raw_fp(void) {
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
int64_t mbmemtag_raw_tid(void) {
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

int64_t mbmemtag_raw_page_size(void) {
#ifdef _WIN32
  SYSTEM_INFO si;
  GetSystemInfo(&si);
  return (int64_t)si.dwPageSize;
#else
  return (int64_t)sysconf(_SC_PAGESIZE);
#endif
}

/* Bounds of the calling thread's stack. Both return 0 when unavailable. */
int64_t mbmemtag_raw_stack_lo(void) {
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

int64_t mbmemtag_raw_stack_hi(void) {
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
  return (int64_t)(uintptr_t)addr + size;
#else
  return 0;
#endif
}

#ifndef _WIN32
static int mbmemtag_probe_pipe[2] = {-1, -1};
#endif

/* Non-faulting readability probe, used when classifying wild pointers. */
int64_t mbmemtag_raw_probe(int64_t p) {
  if (p == 0) return 0;
#ifdef _WIN32
  MEMORY_BASIC_INFORMATION mbi;
  if (VirtualQuery((void *)(uintptr_t)p, &mbi, sizeof(mbi)) == 0) return 0;
  if (mbi.State != MEM_COMMIT) return 0;
  if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return 0;
  return 1;
#else
  if (mbmemtag_probe_pipe[0] < 0) {
    if (pipe(mbmemtag_probe_pipe) != 0) return 1;
  }
  long pg = sysconf(_SC_PAGESIZE);
  if (pg <= 0) pg = 4096;
  uintptr_t base = (uintptr_t)p & ~(uintptr_t)(pg - 1);
  ssize_t r = write(mbmemtag_probe_pipe[1], (const void *)base, (size_t)pg);
  /* Drain what we just wrote: the pipe is blocking, so leaving the bytes in it
   * would fill the kernel buffer after a few probes and hang the next write. */
  if (r > 0) {
    char drain[4096];
    ssize_t got = 0;
    while (got < r) {
      size_t want = (size_t)(r - got);
      if (want > sizeof(drain)) want = sizeof(drain);
      ssize_t n = read(mbmemtag_probe_pipe[0], drain, want);
      if (n <= 0) break;
      got += n;
    }
  }
  return r == (ssize_t)pg ? 1 : 0;
#endif
}

/* Reserve address space without committing it (shadow gap protection). */
int64_t mbmemtag_raw_reserve(int64_t addr, int64_t size) {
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

int32_t mbmemtag_raw_release(int64_t addr, int64_t size) {
#ifdef _WIN32
  return VirtualFree((void *)(uintptr_t)addr, 0, MEM_RELEASE) ? 1 : 0;
#else
  return munmap((void *)(uintptr_t)addr, (size_t)size) == 0 ? 1 : 0;
#endif
}

/* Append `text_len` bytes at `text` to the file named by `path_len` bytes at
 * `path`. Both buffers are raw addresses so MoonBit can hand over memory it
 * filled through the sanitizer's own write primitives. Returns bytes written,
 * or -1 when the file could not be opened. */
int64_t mbmemtag_raw_file_append(int64_t path, int64_t path_len,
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

int64_t mbmemtag_raw_getpid(void) {
#ifdef _WIN32
  return (int64_t)GetCurrentProcessId();
#else
  return (int64_t)getpid();
#endif
}

void mbmemtag_raw_sleep(int64_t seconds) {
  if (seconds <= 0) return;
#ifdef _WIN32
  Sleep((DWORD)(seconds * 1000));
#else
  sleep((unsigned int)seconds);
#endif
}

/* Copy the process command line into `buf`, at most `cap` bytes, NUL
 * terminated. Returns the number of bytes written excluding the terminator. */
int64_t mbmemtag_raw_cmdline(int64_t buf, int64_t cap) {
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
