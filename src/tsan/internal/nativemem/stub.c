/* Native bridge for the MoonBit ThreadSanitizer runtime.
 *
 * MoonBit's own runtime is single threaded and its garbage collector is not
 * safe to drive from several OS threads at once, so everything that genuinely
 * needs to run in parallel lives here: real threads, real mutexes, real
 * atomic operations and the native heap whose addresses the sanitizer
 * instruments.
 *
 * MoonBit code reaches a real thread through a `FuncRef`, which the compiler
 * lowers to a plain C function pointer. The trampoline below calls it with the
 * task slot the MoonBit side allocated, and the MoonBit side looks the task
 * body up in its own registry.
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#ifdef _WIN32
#include <windows.h>
#include <intrin.h>
#else
#include <unistd.h>
#include <pthread.h>
#include <errno.h>
#include <sys/time.h>
#if defined(__linux__)
/* SYS_gettid, for a thread id that fits in the 32 bit ids the sanitizers use. */
#include <sys/syscall.h>
#endif
#endif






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

/* Create a real mutex; returns its id, or -1 on failure. */
int64_t mbtsan_mutex_create(void) {
  if (g_mutex_count >= MBTSAN_MAX_MUTEXES) return -1;
  int idx = g_mutex_count++;
#ifdef _WIN32
  InitializeCriticalSection(&g_mutexes[idx]);
  g_mutex_state[idx] = 1;
#else
  pthread_mutex_init(&g_mutexes[idx], NULL);
  g_mutex_state[idx] = 1;
#endif
  return (int64_t)idx;
}

int32_t mbtsan_mutex_lock(int64_t id) {
  if (id < 0 || id >= g_mutex_count || !g_mutex_state[id]) return -1;
#ifdef _WIN32
  EnterCriticalSection(&g_mutexes[id]);
#else
  pthread_mutex_lock(&g_mutexes[id]);
#endif
  return 0;
}

int32_t mbtsan_mutex_unlock(int64_t id) {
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
                                               (int32_t)desired, (int32_t)expected);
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
  return (int64_t)__atomic_exchange_n(p, (int32_t)v, __ATOMIC_SEQ_CST);
}

static int64_t mbtsan_atomic_cas32_impl(volatile int32_t *p, int64_t expected,
                                   int64_t desired) {
  int32_t want = (int32_t)expected;
  __atomic_compare_exchange_n(p, &want, (int32_t)desired, 0, __ATOMIC_SEQ_CST,
                               __ATOMIC_SEQ_CST);
  return (int64_t)want;
}

static int64_t mbtsan_atomic_fetch_add32_impl(volatile int32_t *p, int64_t v) {
  return (int64_t)__atomic_fetch_add(p, (int32_t)v, __ATOMIC_SEQ_CST);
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
/* Event log                                                          */
/* ------------------------------------------------------------------ */

/* The workers of the sanitizer run MoonBit code, and the garbage collector
 * of MoonBit is not safe to drive from several threads at once. The workers
 * therefore never touch the state of the sanitizer; they only append events
 * to a log that lives in native memory. The thread that drives the program
 * reads the log and runs the detection there. */

#define MBTSAN_MAX_LOGS 64
#define MBTSAN_LOG_CAPACITY 8192
#define MBTSAN_TEXT_CAPACITY 256

typedef struct {
  int64_t ts;
  int64_t tid;
  int64_t addr;
  int64_t loc_ptr;
  int64_t text_ptr;
  int32_t size;
  int32_t kind;
  int32_t text_len;
  int32_t mutex_id;
} mbtsan_event;

typedef struct {
  mbtsan_event *events;
  int64_t count;
  int64_t capacity;
  int64_t last_loc_ptr;
  int64_t text_buf;
  int32_t text_len;
} mbtsan_log;

static mbtsan_log *g_logs[MBTSAN_MAX_LOGS];
static int g_log_count = 0;
static long g_ts_counter = 0;

static long mbtsan_next_ts(void) {
#ifdef _MSC_VER
  return _InterlockedExchangeAdd(&g_ts_counter, 1) + 1;
#else
  return __atomic_add_fetch(&g_ts_counter, 1, __ATOMIC_SEQ_CST);
#endif
}

/* Create an event log; returns its handle, or -1 on failure. */
int64_t mbtsan_log_create(void) {
  if (g_log_count >= MBTSAN_MAX_LOGS) return -1;
  mbtsan_log *log = (mbtsan_log *)calloc(1, sizeof(mbtsan_log));
  if (!log) return -1;
  log->capacity = MBTSAN_LOG_CAPACITY;
  log->events = (mbtsan_event *)calloc((size_t)log->capacity, sizeof(mbtsan_event));
  log->text_buf = (int64_t)calloc(MBTSAN_TEXT_CAPACITY, 1);
  if (!log->events || !log->text_buf) return -1;
  g_logs[g_log_count] = log;
  g_log_count++;
  return (int64_t)(g_log_count - 1);
}

/* Append an event to a log. */
int32_t mbtsan_log_push(int64_t handle, int64_t tid, int64_t addr, int32_t size,
                        int32_t kind, int64_t loc_ptr, int64_t mutex_id) {
  if (handle < 0 || handle >= g_log_count) return -1;
  mbtsan_log *log = g_logs[handle];
  if (log->count >= log->capacity) return -1;
  mbtsan_event *e = &log->events[log->count];
  e->ts = (int64_t)mbtsan_next_ts();
  e->tid = tid;
  e->addr = addr;
  e->size = size;
  e->kind = kind;
  e->loc_ptr = loc_ptr;
  e->text_ptr = log->text_buf;
  e->text_len = log->text_len;
  e->mutex_id = (int32_t)mutex_id;
  log->count++;
  return 0;
}

/* True when the text of the location has to be rendered again. */
int32_t mbtsan_log_location_changed(int64_t handle, int64_t loc_ptr) {
  if (handle < 0 || handle >= g_log_count) return 1;
  mbtsan_log *log = g_logs[handle];
  return log->last_loc_ptr == loc_ptr ? 0 : 1;
}

/* Store the rendered text of a location in the log. */
int32_t mbtsan_log_set_text(int64_t handle, int64_t loc_ptr, int64_t text,
                             int32_t len) {
  if (handle < 0 || handle >= g_log_count) return -1;
  mbtsan_log *log = g_logs[handle];
  if (len > MBTSAN_TEXT_CAPACITY) len = MBTSAN_TEXT_CAPACITY;
  memcpy((void *)(uintptr_t)log->text_buf, (const void *)(uintptr_t)text,
         (size_t)len);
  log->text_len = len;
  log->last_loc_ptr = loc_ptr;
  return 0;
}

/* The number of events a log holds. */
int64_t mbtsan_log_count(int64_t handle) {
  if (handle < 0 || handle >= g_log_count) return 0;
  return g_logs[handle]->count;
}

/* Read one event of a log. Returns 0 on success. */
int32_t mbtsan_log_get(int64_t handle, int64_t index, int64_t out) {
  if (handle < 0 || handle >= g_log_count) return -1;
  mbtsan_log *log = g_logs[handle];
  if (index < 0 || index >= log->count) return -1;
  memcpy((void *)(uintptr_t)out, (const void *)&log->events[index],
         sizeof(mbtsan_event));
  return 0;
}

/* Release a log. */
void mbtsan_log_destroy(int64_t handle) {
  if (handle < 0 || handle >= g_log_count) return;
  mbtsan_log *log = g_logs[handle];
  free(log->events);
  free((void *)(uintptr_t)log->text_buf);
  free(log);
  g_logs[handle] = NULL;
}

/* ------------------------------------------------------------------ */
/* Misc                                                               */
/* ------------------------------------------------------------------ */

void mbtsan_sleep_ms(int64_t ms) {
  if (ms <= 0) return;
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
