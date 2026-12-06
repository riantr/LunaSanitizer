/* Native bridge for the MoonBit RealtimeSanitizer runtime.
 *
 * MoonBit has no threads, no allocator hooks and no way to observe what the
 * program does inside the C runtime. Everything the sanitizer needs to know
 * about the host therefore lives here:
 *
 *   - the real-time context of the calling thread (thread local storage),
 *   - the interception of the calls that are not real-time safe,
 *   - real threads, real mutexes and real atomic operations,
 *   - the native heap the sanitizer itself hands out,
 *   - the stack trace of the calling thread.
 *
 * The MoonBit side registers a callback with `mbtsan_hook_register`; the
 * bridge calls it whenever an intercepted operation happens inside a real-time
 * context. The callback is the only way the C code reaches MoonBit code, so
 * the bridge keeps a re-entrancy guard: a violation report allocates memory,
 * and that allocation must not be reported as a violation of its own.
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdio.h>

/* exit() and abort() are declared in <stdlib.h>, but that header also
 * declares the malloc/calloc/realloc/free that this file replaces further
 * down, and glibc's declarations of those carry attributes that a plain
 * definition does not match. The two functions are therefore declared here
 * directly, and <stdlib.h> is left out on purpose. */
#if defined(__GNUC__)
void exit(int status) __attribute__((noreturn));
void abort(void) __attribute__((noreturn));
#else
void exit(int status);
void abort(void);
#endif

#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#include <pthread.h>
#include <errno.h>
#include <sys/time.h>
#include <syslog.h>
#include <dlfcn.h>
#include <execinfo.h>
#if defined(__linux__)
/* SYS_gettid, for a thread id that fits in the 32 bit ids the sanitizers use. */
#include <sys/syscall.h>
#endif
#endif

#if defined(_MSC_VER)
#define RTSAN_TLS __declspec(thread)
#elif defined(__GNUC__)
#define RTSAN_TLS __thread
#else
#define RTSAN_TLS
#endif

/* ------------------------------------------------------------------ */
/* Interception                                                       */
/* ------------------------------------------------------------------ */

/* The calls the sanitizer knows to be unsafe inside a real-time context. */
#define MBTSAN_CALL_MALLOC 1
#define MBTSAN_CALL_CALLOC 2
#define MBTSAN_CALL_REALLOC 3
#define MBTSAN_CALL_FREE 4
#define MBTSAN_CALL_MUTEX_LOCK 5
#define MBTSAN_CALL_MUTEX_UNLOCK 6
#define MBTSAN_CALL_SLEEP 7
#define MBTSAN_CALL_FILE_IO 8
#define MBTSAN_CALL_THREAD_CREATE 9
#define MBTSAN_CALL_PRINT 10

typedef int64_t (*mbtsan_hook_fn)(int64_t);

static mbtsan_hook_fn g_hook = 0;

/* The depth of the real-time context of the calling thread. */
static RTSAN_TLS int g_rt_depth = 0;

/* The depth of the `ScopedDisabler` nesting of the calling thread. */
static RTSAN_TLS int g_disable_depth = 0;

/* True while the bridge is inside the hook; guards against recursion. */
static RTSAN_TLS int g_in_hook = 0;

/* Set while the sanitizer renders a report; rendering allocates memory. */
static int g_suppressed = 0;

/* The number of intercepted calls, whatever the real-time context was.
 *
 * The counter tells two very different failures apart: "the program never
 * reached the interceptor" (the runtime routes its allocations somewhere the
 * interceptor does not see) and "the interceptor saw the call, but the
 * calling thread was not inside a real-time context". */
static int64_t g_intercept_count = 0;

/* The number of intercepted calls since the program started. */
int64_t mbtsan_intercept_count(void) { return g_intercept_count; }

/* True when the fast, frame pointer based unwinder is used. */
static int g_fast_unwind = 0;

void mbtsan_set_fast_unwind(int32_t value) { g_fast_unwind = value; }

void mbtsan_hook_register(mbtsan_hook_fn fn) { g_hook = fn; }

void mbtsan_hook_unregister(void) { g_hook = 0; }

/* Tell the bridge that the calling thread entered a real-time context. */
void mbtsan_enter_realtime(void) { g_rt_depth++; }

/* Tell the bridge that the calling thread left a real-time context. */
void mbtsan_exit_realtime(void) {
  if (g_rt_depth > 0) g_rt_depth--;
}

/* The real-time depth of the calling thread. */
int32_t mbtsan_realtime_depth(void) { return (int32_t)g_rt_depth; }

/* True when the calling thread is inside a real-time context. */
int32_t mbtsan_in_realtime(void) { return g_rt_depth > 0 ? 1 : 0; }

/* Suspend the reporting of intercepted calls. */
void mbtsan_set_suppressed(int32_t value) { g_suppressed = value; }

/* True while the reporting is suspended. */
int32_t mbtsan_suppressed(void) { return g_suppressed; }

/* Suspend the checks of the calling thread; the `ScopedDisabler` of upstream
 * compiler-rt does the same thing. */
void mbtsan_disable(void) { g_disable_depth++; }

void mbtsan_enable(void) {
  if (g_disable_depth > 0) g_disable_depth--;
}

/* The number of suspended checks of the calling thread. */
int32_t mbtsan_disable_depth(void) { return (int32_t)g_disable_depth; }

/* Report an intercepted call to the sanitizer.
 *
 * The check is deliberately cheap: a thread that is not inside a real-time
 * context, or one that suspended the checks, only pays for two branches. */
static void mbtsan_notify(int64_t code) {
  g_intercept_count++;
  mbtsan_hook_fn hook = g_hook;
  if (!hook) return;
  if (g_rt_depth <= 0) return;
  if (g_disable_depth > 0) return;
  if (g_in_hook) return;
  if (g_suppressed) return;
  g_in_hook = 1;
  hook(code);
  g_in_hook = 0;
}

/* ------------------------------------------------------------------ */
/* The allocator                                                      */
/* ------------------------------------------------------------------ */

/* The bridge replaces the allocator of the process so that every allocation
 * of the program, including the ones the garbage collector of MoonBit makes,
 * passes through the sanitizer. The replacement forwards to the allocator of
 * the C runtime, so the program behaves exactly as before.
 *
 * On Windows the static C runtime exposes the raw heap functions; on a
 * dynamic runtime the real functions are looked up in the runtime module. */

#if defined(_MSC_VER)
void *__cdecl _malloc_base(size_t size);
void __cdecl _free_base(void *ptr);
size_t __cdecl _msize(void *ptr);

static void *mbtsan_raw_malloc(size_t size) { return _malloc_base(size); }

static void mbtsan_raw_free(void *ptr) { _free_base(ptr); }

static void *mbtsan_raw_calloc(size_t count, size_t size) {
  size_t total = count * size;
  void *ptr = _malloc_base(total ? total : 1);
  if (ptr) memset(ptr, 0, total);
  return ptr;
}

static void *mbtsan_raw_realloc(void *ptr, size_t size) {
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
#else
static void *(*g_real_malloc)(size_t) = 0;
static void *(*g_real_calloc)(size_t, size_t) = 0;
static void *(*g_real_realloc)(void *, size_t) = 0;
static void (*g_real_free)(void *) = 0;

static void mbtsan_resolve_allocator(void) {
  if (g_real_malloc) return;
  g_real_malloc = (void *(*)(size_t))dlsym(RTLD_NEXT, "malloc");
  g_real_calloc = (void *(*)(size_t, size_t))dlsym(RTLD_NEXT, "calloc");
  g_real_realloc = (void *(*)(void *, size_t))dlsym(RTLD_NEXT, "realloc");
  g_real_free = (void (*)(void *))dlsym(RTLD_NEXT, "free");
}

static void *mbtsan_raw_malloc(size_t size) {
  mbtsan_resolve_allocator();
  if (!g_real_malloc) return 0;
  return g_real_malloc(size);
}

static void mbtsan_raw_free(void *ptr) {
  mbtsan_resolve_allocator();
  if (!g_real_free) return;
  g_real_free(ptr);
}

static void *mbtsan_raw_calloc(size_t count, size_t size) {
  mbtsan_resolve_allocator();
  if (!g_real_calloc) return 0;
  return g_real_calloc(count, size);
}

static void *mbtsan_raw_realloc(void *ptr, size_t size) {
  mbtsan_resolve_allocator();
  if (!g_real_realloc) return 0;
  return g_real_realloc(ptr, size);
}
#endif

void *malloc(size_t size) {
  mbtsan_notify(MBTSAN_CALL_MALLOC);
  return mbtsan_raw_malloc(size ? size : 1);
}

void *calloc(size_t count, size_t size) {
  mbtsan_notify(MBTSAN_CALL_CALLOC);
  return mbtsan_raw_calloc(count, size);
}

void *realloc(void *ptr, size_t size) {
  mbtsan_notify(MBTSAN_CALL_REALLOC);
  return mbtsan_raw_realloc(ptr, size);
}

void free(void *ptr) {
  mbtsan_notify(MBTSAN_CALL_FREE);
  if (ptr) mbtsan_raw_free(ptr);
}

/* ------------------------------------------------------------------ */
/* Threads                                                            */
/* ------------------------------------------------------------------ */

typedef int64_t (*mbtsan_thread_fn)(int64_t);

static mbtsan_thread_fn g_thread_fn = 0;

void mbtsan_thread_callback_register(mbtsan_thread_fn fn) { g_thread_fn = fn; }

#ifdef _WIN32
typedef HANDLE mbtsan_handle;
#else
typedef pthread_t mbtsan_handle;
#endif

#ifdef _WIN32
static DWORD WINAPI mbtsan_trampoline_fn(LPVOID payload) {
  if (g_thread_fn) g_thread_fn((int64_t)(intptr_t)payload);
  return 0;
}
#else
static void *mbtsan_trampoline_fn(void *payload) {
  if (g_thread_fn) g_thread_fn((int64_t)(intptr_t)payload);
  return NULL;
}
#endif

#define MBTSAN_MAX_THREADS 512

static mbtsan_handle g_threads[MBTSAN_MAX_THREADS];
static int g_thread_slots[MBTSAN_MAX_THREADS];
static int g_thread_count = 0;

/* Start a real OS thread that runs the registered callback with `slot`.
 * Returns a handle id, or -1 when the thread could not be created. */
int64_t mbtsan_thread_start(int64_t slot) {
  if (g_thread_count >= MBTSAN_MAX_THREADS) return -1;
  mbtsan_notify(MBTSAN_CALL_THREAD_CREATE);
#ifdef _WIN32
  HANDLE h = CreateThread(NULL, 0, mbtsan_trampoline_fn, (LPVOID)(intptr_t)slot,
                          0, NULL);
#else
  pthread_t h;
  if (pthread_create(&h, NULL, mbtsan_trampoline_fn, (void *)(intptr_t)slot) != 0)
    return -1;
#endif
  if (!h) return -1;
  int idx = g_thread_count++;
  g_threads[idx] = h;
  g_thread_slots[idx] = (int)slot;
  return (int64_t)idx;
}

/* Wait for a thread to finish and release its slot. */
int32_t mbtsan_thread_join(int64_t handle) {
  if (handle < 0 || handle >= g_thread_count) return -1;
#ifdef _WIN32
  WaitForSingleObject(g_threads[handle], INFINITE);
  CloseHandle(g_threads[handle]);
#else
  pthread_join(g_threads[handle], NULL);
#endif
  g_threads[handle] = 0;
  return 0;
}

/* Platform thread identifier of the calling thread.
 *
 * `pthread_self()` is a POINTER on Linux, and the sanitizers key their
 * registries by a 32 bit id: truncating that pointer produced negative ids
 * on Linux, so a thread could not be found in its own registry. The kernel
 * thread id (Linux) and the platform thread id (macOS) are small positive
 * numbers that fit in such an id. */
int64_t mbtsan_tid(void) {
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

/* ------------------------------------------------------------------ */
/* Mutexes                                                            */
/* ------------------------------------------------------------------ */

#define MBTSAN_MAX_MUTEXES 1024

#ifdef _WIN32
static CRITICAL_SECTION g_mutexes[MBTSAN_MAX_MUTEXES];
static LONG g_mutex_state[MBTSAN_MAX_MUTEXES];
#else
static pthread_mutex_t g_mutexes[MBTSAN_MAX_MUTEXES];
static int g_mutex_state[MBTSAN_MAX_MUTEXES];
#endif

static int g_mutex_count = 0;

/* The first mutex of the bridge belongs to the sanitizer engine; the mutexes
 * the program uses start at one. */
static void mbtsan_init_mutexes(void) {
  if (g_mutex_count > 0) return;
#ifdef _WIN32
  InitializeCriticalSection(&g_mutexes[0]);
  g_mutex_state[0] = 1;
#else
  pthread_mutexattr_t attr;
  pthread_mutexattr_init(&attr);
  pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&g_mutexes[0], &attr);
  pthread_mutexattr_destroy(&attr);
  g_mutex_state[0] = 1;
#endif
  g_mutex_count = 1;
}

/* Create a real mutex; returns its id, or -1 on failure.
 *
 * The mutex is recursive: the sanitizer takes the lock of its engine while it
 * reports a violation, and the report itself allocates memory, which passes
 * through the allocator of the process. */
int64_t mbtsan_mutex_create(void) {
  mbtsan_init_mutexes();
  if (g_mutex_count >= MBTSAN_MAX_MUTEXES) return -1;
  int idx = g_mutex_count++;
#ifdef _WIN32
  InitializeCriticalSection(&g_mutexes[idx]);
  g_mutex_state[idx] = 1;
#else
  pthread_mutexattr_t attr;
  pthread_mutexattr_init(&attr);
  pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&g_mutexes[idx], &attr);
  pthread_mutexattr_destroy(&attr);
  g_mutex_state[idx] = 1;
#endif
  return (int64_t)idx;
}

int32_t mbtsan_mutex_lock(int64_t id) {
  mbtsan_init_mutexes();
  if (id < 0 || id >= g_mutex_count || !g_mutex_state[id]) return -1;
#ifdef _WIN32
  EnterCriticalSection(&g_mutexes[id]);
#else
  pthread_mutex_lock(&g_mutexes[id]);
#endif
  return 0;
}

int32_t mbtsan_mutex_unlock(int64_t id) {
  mbtsan_init_mutexes();
  if (id < 0 || id >= g_mutex_count || !g_mutex_state[id]) return -1;
#ifdef _WIN32
  LeaveCriticalSection(&g_mutexes[id]);
#else
  pthread_mutex_unlock(&g_mutexes[id]);
#endif
  return 0;
}

int32_t mbtsan_mutex_destroy(int64_t id) {
  if (id < 0 || id >= g_mutex_count || !g_mutex_state[id]) return -1;
#ifdef _WIN32
  DeleteCriticalSection(&g_mutexes[id]);
#else
  pthread_mutex_destroy(&g_mutexes[id]);
#endif
  g_mutex_state[id] = 0;
  return 0;
}

/* The sanitizer numbers its mutexes on its own; the bridge remembers which
 * native mutex belongs to which number so that the instrumented code can
 * lock a mutex without touching the state of the sanitizer. */
static int64_t g_native_mutex_by_logical[MBTSAN_MAX_MUTEXES + 1];

int32_t mbtsan_mutex_bind(int64_t logical, int64_t native) {
  if (logical < 0 || logical > MBTSAN_MAX_MUTEXES) return -1;
  g_native_mutex_by_logical[logical] = native;
  return 0;
}

int64_t mbtsan_mutex_native(int64_t logical) {
  if (logical < 0 || logical > MBTSAN_MAX_MUTEXES) return -1;
  return g_native_mutex_by_logical[logical];
}

/* ------------------------------------------------------------------ */
/* Atomics                                                            */
/* ------------------------------------------------------------------ */

#if defined(_MSC_VER)

static int64_t mbtsan_atomic_load64_impl(volatile int64_t *p) {
  return _InterlockedCompareExchange64((volatile int64_t *)p, 0, 0);
}

static int64_t mbtsan_atomic_exchange64_impl(volatile int64_t *p, int64_t v) {
  return _InterlockedExchange64((volatile int64_t *)p, v);
}

static int64_t mbtsan_atomic_cas64_impl(volatile int64_t *p, int64_t expected,
                                    int64_t desired) {
  return _InterlockedCompareExchange64((volatile int64_t *)p, desired, expected);
}

static int64_t mbtsan_atomic_fetch_add64_impl(volatile int64_t *p, int64_t v) {
  return _InterlockedExchangeAdd64((volatile int64_t *)p, v);
}

static int64_t mbtsan_atomic_load32_impl(volatile int32_t *p) {
  return (int64_t)_InterlockedCompareExchange((volatile int32_t *)p, 0, 0);
}

static int64_t mbtsan_atomic_exchange32_impl(volatile int32_t *p, int64_t v) {
  return (int64_t)_InterlockedExchange((volatile int32_t *)p, (int32_t)v);
}

static int64_t mbtsan_atomic_cas32_impl(volatile int32_t *p, int64_t expected,
                                   int64_t desired) {
  return (int64_t)_InterlockedCompareExchange((volatile int32_t *)p,
                                               (int32_t)desired,
                                               (int32_t)expected);
}

static int64_t mbtsan_atomic_fetch_add32_impl(volatile int32_t *p, int64_t v) {
  return (int64_t)_InterlockedExchangeAdd((volatile int32_t *)p, (int32_t)v);
}

#else

static int64_t mbtsan_atomic_load64_impl(volatile int64_t *p) {
  return __atomic_load_n(p, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_exchange64_impl(volatile int64_t *p, int64_t v) {
  return __atomic_exchange_n(p, v, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_cas64_impl(volatile int64_t *p, int64_t expected,
                                    int64_t desired) {
  int64_t want = expected;
  __atomic_compare_exchange_n(p, &want, desired, 0, __ATOMIC_SEQ_CST,
                               __ATOMIC_SEQ_CST);
  return want;
}

static int64_t mbtsan_atomic_fetch_add64_impl(volatile int64_t *p, int64_t v) {
  return __atomic_fetch_add(p, v, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_load32_impl(volatile int32_t *p) {
  return (int64_t)__atomic_load_n(p, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_exchange32_impl(volatile int32_t *p, int64_t v) {
  return (int64_t)__atomic_exchange_n(p, v, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_cas32_impl(volatile int32_t *p, int64_t expected,
                                   int64_t desired) {
  int32_t want = (int32_t)expected;
  __atomic_compare_exchange_n(p, &want, desired, 0, __ATOMIC_SEQ_CST,
                               __ATOMIC_SEQ_CST);
  return (int64_t)want;
}

static int64_t mbtsan_atomic_fetch_add32_impl(volatile int32_t *p, int64_t v) {
  return (int64_t)__atomic_fetch_add(p, v, __ATOMIC_SEQ_CST);
}

#endif

int64_t mbtsan_atomic_load8(int64_t addr) {
  volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
  return (int64_t)*p;
}

int64_t mbtsan_atomic_load16(int64_t addr) {
  volatile uint16_t *p = (volatile uint16_t *)(uintptr_t)addr;
  return (int64_t)*p;
}

int64_t mbtsan_atomic_load32(int64_t addr) {
  volatile int32_t *p = (volatile int32_t *)(uintptr_t)addr;
  return mbtsan_atomic_load32_impl(p);
}

int64_t mbtsan_atomic_load64(int64_t addr) {
  volatile int64_t *p = (volatile int64_t *)(uintptr_t)addr;
  return mbtsan_atomic_load64_impl(p);
}

int64_t mbtsan_atomic_exchange8(int64_t addr, int64_t v) {
  volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
  uint8_t old = *p;
  *p = (uint8_t)v;
  return (int64_t)old;
}

int64_t mbtsan_atomic_exchange16(int64_t addr, int64_t v) {
  volatile uint16_t *p = (volatile uint16_t *)(uintptr_t)addr;
  uint16_t old = *p;
  *p = (uint16_t)v;
  return (int64_t)old;
}

int64_t mbtsan_atomic_exchange32(int64_t addr, int64_t v) {
  volatile int32_t *p = (volatile int32_t *)(uintptr_t)addr;
  return mbtsan_atomic_exchange32_impl(p, v);
}

int64_t mbtsan_atomic_exchange64(int64_t addr, int64_t v) {
  volatile int64_t *p = (volatile int64_t *)(uintptr_t)addr;
  return mbtsan_atomic_exchange64_impl(p, v);
}

int64_t mbtsan_atomic_cas32(int64_t addr, int64_t expected, int64_t desired) {
  volatile int32_t *p = (volatile int32_t *)(uintptr_t)addr;
  return mbtsan_atomic_cas32_impl(p, expected, desired);
}

int64_t mbtsan_atomic_cas64(int64_t addr, int64_t expected, int64_t desired) {
  volatile int64_t *p = (volatile int64_t *)(uintptr_t)addr;
  return mbtsan_atomic_cas64_impl(p, expected, desired);
}

int64_t mbtsan_atomic_fetch_add32(int64_t addr, int64_t v) {
  volatile int32_t *p = (volatile int32_t *)(uintptr_t)addr;
  return mbtsan_atomic_fetch_add32_impl(p, v);
}

int64_t mbtsan_atomic_fetch_add64(int64_t addr, int64_t v) {
  volatile int64_t *p = (volatile int64_t *)(uintptr_t)addr;
  return mbtsan_atomic_fetch_add64_impl(p, v);
}

/* ------------------------------------------------------------------ */
/* Plain memory access                                                */
/* ------------------------------------------------------------------ */

int64_t mbtsan_read(int64_t addr, int64_t width) {
  volatile uint8_t *base = (volatile uint8_t *)(uintptr_t)addr;
  switch (width) {
    case 1: return (int64_t)*base;
    case 2: { volatile uint16_t *p = (volatile uint16_t *)(uintptr_t)addr; return (int64_t)*p; }
    case 4: { volatile uint32_t *p = (volatile uint32_t *)(uintptr_t)addr; return (int64_t)*p; }
    case 8: { volatile uint64_t *p = (volatile uint64_t *)(uintptr_t)addr; return (int64_t)*p; }
    default: return 0;
  }
}

int32_t mbtsan_write(int64_t addr, int64_t width, int64_t value) {
  switch (width) {
    case 1: { volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr; *p = (uint8_t)value; break; }
    case 2: { volatile uint16_t *p = (volatile uint16_t *)(uintptr_t)addr; *p = (uint16_t)value; break; }
    case 4: { volatile uint32_t *p = (volatile uint32_t *)(uintptr_t)addr; *p = (uint32_t)value; break; }
    case 8: { volatile uint64_t *p = (volatile uint64_t *)(uintptr_t)addr; *p = (uint64_t)value; break; }
    default: return -1;
  }
  return 0;
}

int64_t mbtsan_malloc(int64_t n) {
  if (n < 0) return 0;
  return (int64_t)(uintptr_t)malloc((size_t)n);
}

void mbtsan_free(int64_t p) { free((void *)(uintptr_t)p); }

/* ------------------------------------------------------------------ */
/* Stack traces                                                       */
/* ------------------------------------------------------------------ */

/* Capture the return addresses of the calling thread.
 *
 * The addresses are written into the buffer the caller provides; the number
 * of captured frames is returned. */
int32_t mbtsan_capture_stack(int64_t out, int32_t max) {
  if (!out || max <= 0) return 0;
#ifdef _WIN32
  void *frames[64];
  int count = max < 64 ? (int)max : 64;
  int captured = 0;
  if (g_fast_unwind) {
    /* The frame pointer based unwinder is fast, but it needs the program to
     * be compiled without frame pointer omission. */
    captured = (int)CaptureStackBackTrace(0, (DWORD)count, frames, 0);
  } else {
    /* The unwinder of the kernel walks the stack even when the program was
     * compiled without frame pointers. */
    typedef USHORT(WINAPI *mbtsan_capture_fn)(DWORD, DWORD, PVOID *, PVOID);
    HMODULE ntdll = GetModuleHandleA("ntdll.dll");
    mbtsan_capture_fn slow = ntdll
                                 ? (mbtsan_capture_fn)GetProcAddress(
                                     ntdll, "RtlCaptureStackBackTrace"
                                   )
                                 : 0;
    if (slow) {
      captured = (int)slow(0, (DWORD)count, frames, 0);
    } else {
      captured = (int)CaptureStackBackTrace(0, (DWORD)count, frames, 0);
    }
  }
  int32_t i;
  for (i = 0; i < (int32_t)captured; i++) {
    ((int64_t *)(uintptr_t)out)[i] = (int64_t)(intptr_t)frames[i];
  }
  return (int32_t)captured;
#else
  void *frames[64];
  int count = max < 64 ? (int)max : 64;
  int captured = backtrace(frames, count);
  int32_t i;
  for (i = 0; i < (int32_t)captured; i++) {
    ((int64_t *)(uintptr_t)out)[i] = (int64_t)(intptr_t)frames[i];
  }
  return (int32_t)captured;
#endif
}

/* ------------------------------------------------------------------ */
/* Symbolization                                                      */
/* ------------------------------------------------------------------ */

#ifdef _WIN32

/* The symbolizer of Windows needs the debug information of the program.
 * `dbghelp` is loaded on demand so that a program without a debug
 * information file still runs. */
typedef struct {
  int ready;
  int failed;
  HMODULE module;
  int (*sym_initialize)(HANDLE, PCSTR, BOOL);
  int (*sym_from_addr)(HANDLE, DWORD64, DWORD64, void *);
  int (*sym_get_line)(HANDLE, DWORD64, DWORD32, DWORD64, void *);
  void (*sym_cleanup)(HANDLE);
} mbtsan_syms;

typedef struct {
  DWORD64 size;
  DWORD64 mod_base;
  DWORD32 flags;
  char name[512];
} mbtsan_symbol_info;

typedef struct {
  DWORD64 size;
  void *module;
  DWORD32 flags;
  DWORD64 address;
  DWORD line;
  char file[MAX_PATH];
} mbtsan_line_info;

static mbtsan_syms g_syms = {0, 0, 0, 0, 0, 0, 0};

static void mbtsan_syms_load(void) {
  if (g_syms.ready || g_syms.failed) return;
  g_syms.module = LoadLibraryA("dbghelp.dll");
  if (!g_syms.module) {
    g_syms.failed = 1;
    return;
  }
  g_syms.sym_initialize =
      (int (*)(HANDLE, PCSTR, BOOL))GetProcAddress(g_syms.module, "SymInitialize");
  g_syms.sym_from_addr =
      (int (*)(HANDLE, DWORD64, DWORD64, void *))GetProcAddress(g_syms.module, "SymFromAddr");
  g_syms.sym_get_line =
      (int (*)(HANDLE, DWORD64, DWORD32, DWORD64, void *))GetProcAddress(g_syms.module, "SymGetLineFromAddr64");
  g_syms.sym_cleanup =
      (void (*)(HANDLE))GetProcAddress(g_syms.module, "SymCleanup");
  if (!g_syms.sym_initialize || !g_syms.sym_from_addr) {
    g_syms.failed = 1;
    return;
  }
  char path[1024];
  DWORD len = GetModuleFileNameA(0, path, (DWORD)sizeof(path));
  if (len == 0 || len >= sizeof(path)) {
    g_syms.failed = 1;
    return;
  }
  if (!g_syms.sym_initialize(GetCurrentProcess(), path, TRUE)) {
    g_syms.failed = 1;
    return;
  }
  g_syms.ready = 1;
}

/* Write the description of `addr` into `out`.
 *
 * The buffer holds at most `len` bytes including the terminating zero. The
 * result is the number of bytes that were written. */
int32_t mbtsan_symbolize(int64_t addr, int64_t out, int32_t len) {
  if (!out || len <= 0) return 0;
  char *buffer = (char *)(uintptr_t)out;
  buffer[0] = 0;
  mbtsan_syms_load();
  if (!g_syms.ready) return 0;
  mbtsan_symbol_info symbol;
  memset(&symbol, 0, sizeof(symbol));
  symbol.size = sizeof(symbol);
  symbol.name[sizeof(symbol.name) - 1] = 0;
  if (!g_syms.sym_from_addr(GetCurrentProcess(), (DWORD64)addr, 0, &symbol))
    return 0;
  int written = 0;
  if (symbol.name[0]) {
    written = _snprintf(buffer, (size_t)len, "%s", symbol.name);
  } else {
    written = _snprintf(buffer, (size_t)len, "0x%llx", (unsigned long long)addr);
  }
  if (written < 0) return 0;
  if (written >= len) return len - 1;
  /* The line of the symbol is only known when the program was built with
   * debug information; the name alone is still useful. */
  if (g_syms.sym_get_line) {
    mbtsan_line_info line;
    memset(&line, 0, sizeof(line));
    line.size = sizeof(line);
    if (g_syms.sym_get_line(GetCurrentProcess(), (DWORD64)addr, 0, 0, &line)) {
      int more = _snprintf(buffer + written, (size_t)(len - written), " at %s:%u",
                           line.file, (unsigned)line.line);
      if (more > 0) {
        written = written + more;
        if (written >= len) written = len - 1;
      }
    }
  }
  return (int32_t)written;
}

#else

int32_t mbtsan_symbolize(int64_t addr, int64_t out, int32_t len) {
  (void)addr;
  if (out && len > 0) ((char *)(uintptr_t)out)[0] = 0;
  return 0;
}

#endif

/* ------------------------------------------------------------------ */
/* Misc                                                               */
/* ------------------------------------------------------------------ */

void mbtsan_sleep_ms(int64_t ms) {
  if (ms <= 0) return;
  mbtsan_notify(MBTSAN_CALL_SLEEP);
#ifdef _WIN32
  Sleep((DWORD)ms);
#else
  struct timespec ts;
  ts.tv_sec = (time_t)(ms / 1000);
  ts.tv_nsec = (long)((ms % 1000) * 1000000L);
  nanosleep(&ts, NULL);
#endif
}

int64_t mbtsan_now_ms(void) {
#ifdef _WIN32
  return (int64_t)GetTickCount64();
#else
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000L);
#endif
}

int64_t mbtsan_getpid(void) {
#ifdef _WIN32
  return (int64_t)GetCurrentProcessId();
#else
  return (int64_t)getpid();
#endif
}

/* Append raw bytes to a file; returns bytes written or -1 on failure. */
int64_t mbtsan_file_append(int64_t path, int64_t path_len, int64_t text,
                           int64_t text_len) {
  if (path == 0 || path_len <= 0 || path_len > 4096) return -1;
  mbtsan_notify(MBTSAN_CALL_FILE_IO);
  char name[4097];
  memcpy(name, (const void *)(uintptr_t)path, (size_t)path_len);
  name[path_len] = '\0';
  FILE *f = fopen(name, "ab");
  if (!f) return -1;
  int64_t written = 0;
  if (text != 0 && text_len > 0) {
    written = (int64_t)fwrite((const void *)(uintptr_t)text, 1, (size_t)text_len, f);
  }
  fclose(f);
  return written;
}

/* Read a file into the buffer; returns the number of bytes read, or -1. */int64_t mbtsan_file_read(int64_t path, int64_t path_len, int64_t out,
                         int64_t max) {
  if (path == 0 || path_len <= 0 || path_len > 4096) return -1;
  if (!out || max <= 0) return -1;
  char name[4097];
  memcpy(name, (const void *)(uintptr_t)path, (size_t)path_len);
  name[path_len] = '\0';
  FILE *f = fopen(name, "rb");
  if (!f) return -1;
  int64_t read = (int64_t)fread((void *)(uintptr_t)out, 1, (size_t)max, f);
  fclose(f);
  return read;
}

/* Leave the process with the given exit code. */
void mbtsan_exit(int64_t code) { exit((int)code); }

/* Abort the process. */
void mbtsan_abort(void) { abort(); }

/* Write a message to the system log.
 *
 * The message is written verbatim, so the caller has to add the line breaks
 * it wants. */
void mbtsan_syslog(int64_t text, int64_t text_len) {
  if (!text || text_len <= 0) return;
#ifdef _WIN32
  char *message = (char *)malloc((size_t)text_len + 1);
  if (!message) return;
  memcpy(message, (const void *)(uintptr_t)text, (size_t)text_len);
  message[text_len] = '\0';
  OutputDebugStringA(message);
  free(message);
#else
  char *message = (char *)malloc((size_t)text_len + 1);
  if (!message) return;
  memcpy(message, (const void *)(uintptr_t)text, (size_t)text_len);
  message[text_len] = '\0';
  openlog("RealtimeSanitizer", LOG_PID, LOG_USER);
  syslog(LOG_ERR, "%s", message);
  closelog();
  free(message);
#endif
}
