/*
 * LeakSanitizer-style leak detection engine for MoonBit.
 *
 * The engine keeps a registry of live allocations. Every tracked allocation
 * records its size, the native stack that produced it and, for managed
 * (MoonBit heap) objects, the MoonBit source location of the tracking call.
 * At leak-check time the registry is walked, unreleased entries are grouped by
 * their allocation stack and reported in the LeakSanitizer report format.
 *
 * Two kinds of allocations are tracked:
 *
 *   - native: memory handed out by lsan_malloc / lsan_calloc / lsan_realloc.
 *     Nothing else can reclaim it, so a still-registered block at check time is
 *     a definite leak.
 *   - managed: MoonBit heap objects registered through lsan_register_managed.
 *     The registry entry is removed when MoonBit's collector reclaims the
 *     object, which is reported through the finalizer of an external object.
 */

/* backtrace() and backtrace_symbols() live in <execinfo.h>, which glibc
 * declares under _GNU_SOURCE; the toolchain compiles with -std=gnu17, which
 * does not define it on its own. */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include "moonbit.h"
#include "moonbit_runtime.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dbghelp.h>
#pragma comment(lib, "dbghelp.lib")
#else
#include <execinfo.h>
#include <pthread.h>
#include <unistd.h>
#endif

#define LSAN_MAX_FRAMES 64
#define LSAN_HASH_BUCKETS 1024
#define LSAN_MAX_SUPPRESSIONS 512
#define LSAN_PATTERN_MAX 512
#define LSAN_SYM_MAX 1024
#define LSAN_PATH_MAX 1024

#define LSAN_KIND_NATIVE 0
#define LSAN_KIND_MANAGED 1

/* ================================================================== */
/* Registry                                                            */
/* ================================================================== */

typedef struct lsan_record {
  void *ptr;   /* native allocation address, NULL for managed objects  */
  size_t size; /* tracked size in bytes                                */
  int64_t id;  /* stable identifier, also used as the managed key       */
  int kind;    /* LSAN_KIND_NATIVE or LSAN_KIND_MANAGED                 */
  int reported;/* already printed by a previous report                  */
  int nframes;
  void *frames[LSAN_MAX_FRAMES];
  char *loc; /* MoonBit source location, owned by the record           */
  struct lsan_record *hnext;
  struct lsan_record *next;
} lsan_record;

static lsan_record *g_records = NULL;
static lsan_record *g_buckets[LSAN_HASH_BUCKETS];
static int64_t g_next_id = 1;
static size_t g_live_bytes = 0;
static size_t g_live_count = 0;

static int g_enabled = 1;
static int g_detect_leaks = 1;
static int g_verbosity = 0;
static int g_report_objects = 0;
static int g_report_managed = 1;
static int g_max_leaks = 0;
static int g_exitcode = 23;
static int g_print_suppressions = 0;
static int g_print_report = 1;
static int g_exit_hook_installed = 0;
static int g_options_loaded = 0;

static char *g_suppressions_path = NULL;
static char *g_suppressions[LSAN_MAX_SUPPRESSIONS];
static int g_suppression_count = 0;
static int g_suppressed_count = 0;

#ifdef _WIN32
static CRITICAL_SECTION g_lock;
static INIT_ONCE g_lock_once = INIT_ONCE_STATIC_INIT;

static BOOL CALLBACK lsan_init_lock(PINIT_ONCE once, PVOID param, PVOID *ctx) {
  (void)once;
  (void)param;
  (void)ctx;
  InitializeCriticalSection(&g_lock);
  return TRUE;
}

static void lsan_lock(void) {
  InitOnceExecuteOnce(&g_lock_once, lsan_init_lock, NULL, NULL);
  EnterCriticalSection(&g_lock);
}

static void lsan_unlock(void) { LeaveCriticalSection(&g_lock); }

static long lsan_pid(void) { return (long)GetCurrentProcessId(); }
#else
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;

static void lsan_lock(void) { pthread_mutex_lock(&g_lock); }

static void lsan_unlock(void) { pthread_mutex_unlock(&g_lock); }

static long lsan_pid(void) { return (long)getpid(); }
#endif

static size_t lsan_hash_ptr(const void *p) {
  uintptr_t v = (uintptr_t)p;
  v = (v >> 4) ^ (v >> 13) ^ (v >> 27);
  return (size_t)(v % LSAN_HASH_BUCKETS);
}

static lsan_record *lsan_record_new(int kind, size_t size) {
  lsan_record *rec = (lsan_record *)calloc(1, sizeof(lsan_record));
  if (rec == NULL) {
    return NULL;
  }
  rec->kind = kind;
  rec->size = size;
  rec->id = g_next_id++;
  rec->next = g_records;
  g_records = rec;
  g_live_bytes += size;
  g_live_count += 1;
  return rec;
}

static void lsan_record_free(lsan_record *rec) {
  g_live_bytes -= rec->size;
  g_live_count -= 1;
  free(rec->loc);
  free(rec);
}

static lsan_record *lsan_find_native(void *ptr) {
  size_t bucket = lsan_hash_ptr(ptr);
  for (lsan_record *rec = g_buckets[bucket]; rec != NULL; rec = rec->hnext) {
    if (rec->ptr == ptr) {
      return rec;
    }
  }
  return NULL;
}

static void lsan_insert_native(lsan_record *rec) {
  size_t bucket = lsan_hash_ptr(rec->ptr);
  rec->hnext = g_buckets[bucket];
  g_buckets[bucket] = rec;
}

static void lsan_remove_native(lsan_record *rec) {
  size_t bucket = lsan_hash_ptr(rec->ptr);
  lsan_record **slot = &g_buckets[bucket];
  while (*slot != NULL) {
    if (*slot == rec) {
      *slot = rec->hnext;
      rec->hnext = NULL;
      return;
    }
    slot = &(*slot)->hnext;
  }
}

/* Detaches the record from the global list and from the pointer hash. */
static void lsan_record_unlink(lsan_record *rec) {
  lsan_record **slot = &g_records;
  while (*slot != NULL) {
    if (*slot == rec) {
      *slot = rec->next;
      rec->next = NULL;
      break;
    }
    slot = &(*slot)->next;
  }
  if (rec->kind == LSAN_KIND_NATIVE && rec->ptr != NULL) {
    lsan_remove_native(rec);
  }
}

/* ================================================================== */
/* Stack capture and symbolization                                     */
/* ================================================================== */

/*
 * `skip` drops the innermost frames that belong to the tracking machinery so
 * that frame 0 is the public entry point (lsan_malloc and friends).
 */
/*
 * The frames of the tracking machinery are skipped so that frame 0 of a
 * report is the public entry point that produced the allocation. Keeping the
 * helpers out of line makes the frame count independent of the optimisation
 * level.
 */
#if defined(_MSC_VER)
#define LSAN_NOINLINE __declspec(noinline)
#elif defined(__GNUC__)
#define LSAN_NOINLINE __attribute__((noinline))
#else
#define LSAN_NOINLINE
#endif

static void lsan_symbolize(void *addr, char *name, size_t namelen, char *file,
                           size_t filelen);

LSAN_NOINLINE static void lsan_capture_stack(void **frames, int *nframes,
                                             int skip) {
#ifdef _WIN32
  USHORT n = CaptureStackBackTrace((ULONG)skip, (ULONG)(LSAN_MAX_FRAMES - skip),
                                    frames, NULL);
  *nframes = (int)n;
  if (getenv("LSAN_DEBUG_STACK")) {
    char name[LSAN_SYM_MAX];
    char file[LSAN_SYM_MAX];
    for (int i = 0; i < (int)n; i++) {
      lsan_symbolize(frames[i], name, sizeof(name), file, sizeof(file));
      fprintf(stderr, "[lsan] frame #%d %p %s (%s)\n", i, frames[i], name,
              file);
    }
  }
#else
  int n = backtrace(frames, LSAN_MAX_FRAMES);
  if (skip > n) {
    skip = n;
  }
  if (skip > 0) {
    memmove(frames, frames + skip, (size_t)(n - skip) * sizeof(void *));
    n -= skip;
  }
  *nframes = n;
#endif
}

#ifdef _WIN32
static void lsan_symbolize(void *addr, char *name, size_t namelen, char *file,
                           size_t filelen) {
  static int initialized = 0;
  static char symbuf[sizeof(SYMBOL_INFO) + 512];

  name[0] = '\0';
  file[0] = '\0';
  if (!initialized) {
    initialized = 1;
    SymSetOptions(SYMOPT_UNDNAME | SYMOPT_DEFERRED_LOADS | SYMOPT_LOAD_LINES);
    SymInitialize(GetCurrentProcess(), NULL, TRUE);
  }

  HANDLE process = GetCurrentProcess();
  SYMBOL_INFO *info = (SYMBOL_INFO *)symbuf;
  info->SizeOfStruct = sizeof(SYMBOL_INFO);
  info->MaxNameLen = 511;
  DWORD64 displacement = 0;
  if (SymFromAddr(process, (DWORD64)(uintptr_t)addr, &displacement, info)) {
    snprintf(name, namelen, "%s", info->Name);
  } else {
    snprintf(name, namelen, "?");
  }

  IMAGEHLP_LINE64 line;
  memset(&line, 0, sizeof(line));
  line.SizeOfStruct = sizeof(line);
  DWORD line_disp = 0;
  if (SymGetLineFromAddr64(process, (DWORD64)(uintptr_t)addr, &line_disp, &line) &&
      line.FileName != NULL) {
    snprintf(file, filelen, "%s:%lu", line.FileName,
             (unsigned long)line.LineNumber);
  }
}
#else
static void lsan_symbolize(void *addr, char *name, size_t namelen, char *file,
                           size_t filelen) {
  void *one = addr;
  char **symbols;

  name[0] = '\0';
  file[0] = '\0';
  symbols = backtrace_symbols(&one, 1);
  if (symbols == NULL) {
    snprintf(name, namelen, "?");
    return;
  }
  /* The rendering is "path(module+0xoffset) [0xaddress]". */
  const char *open_paren = strchr(symbols[0], '(');
  const char *plus = open_paren != NULL ? strchr(open_paren, '+') : NULL;
  const char *close = open_paren != NULL ? strchr(open_paren, ')') : NULL;
  if (open_paren != NULL && plus != NULL && close != NULL && plus < close) {
    size_t len = (size_t)(plus - open_paren - 1);
    if (len >= namelen) {
      len = namelen - 1;
    }
    memcpy(name, open_paren + 1, len);
    name[len] = '\0';
    if (len == 0) {
      snprintf(name, namelen, "?");
    }
  } else {
    snprintf(name, namelen, "%s", symbols[0]);
  }
  free(symbols);
}
#endif

/* ================================================================== */
/* Options                                                             */
/* ================================================================== */

static void lsan_print_options(void) {
  fprintf(stderr,
          "LeakSanitizer options:\n"
          "  detect_leaks=1|0        enable leak detection (default: 1)\n"
          "  exitcode=N              exit code used when leaks are found "
          "(default: 23)\n"
          "  verbosity=N             0: report only leaks, 1: also report "
          "live allocations\n"
          "  report_objects=1|0      report every object separately instead of "
          "grouping by stack\n"
          "  report_managed=1|0      report tracked MoonBit objects as well\n"
          "  max_leaks=N             maximum number of leak reports (0: "
          "unlimited)\n"
          "  print_suppressions=1|0  print the suppression rules that were "
          "applied\n"
          "  suppressions=PATH       file with suppression rules\n"
          "  help=1                  print this message\n");
}

static int lsan_parse_bool(const char *value) {
  if (value == NULL) {
    return 1;
  }
  if (strcmp(value, "0") == 0 || strcmp(value, "false") == 0 ||
      strcmp(value, "off") == 0 || strcmp(value, "no") == 0) {
    return 0;
  }
  return 1;
}

static void lsan_apply_option(const char *key, const char *value);

MOONBIT_FFI_EXPORT void lsan_clear_suppressions(void);

static void lsan_load_suppressions_file(const char *path) {
  FILE *file = fopen(path, "r");
  char line[LSAN_PATTERN_MAX];

  if (file == NULL) {
    fprintf(stderr,
            "LeakSanitizer: failed to open suppressions file \"%s\"\n", path);
    return;
  }
  while (fgets(line, sizeof(line), file) != NULL) {
    size_t len = strlen(line);
    while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) {
      line[--len] = '\0';
    }
    if (len == 0 || line[0] == '#') {
      continue;
    }
    const char *pattern = line;
    if (strncmp(pattern, "leak:", 5) == 0) {
      pattern += 5;
    }
    if (*pattern == '\0') {
      continue;
    }
    if (g_suppression_count < LSAN_MAX_SUPPRESSIONS) {
      char *copy = (char *)malloc(strlen(pattern) + 1);
      if (copy != NULL) {
        strcpy(copy, pattern);
        g_suppressions[g_suppression_count++] = copy;
      }
    }
  }
  fclose(file);
}

static void lsan_apply_option(const char *key, const char *value) {
  if (strcmp(key, "detect_leaks") == 0) {
    g_detect_leaks = lsan_parse_bool(value);
  } else if (strcmp(key, "exitcode") == 0) {
    g_exitcode = value != NULL ? atoi(value) : 23;
  } else if (strcmp(key, "verbosity") == 0) {
    g_verbosity = value != NULL ? atoi(value) : 0;
  } else if (strcmp(key, "report_objects") == 0) {
    g_report_objects = lsan_parse_bool(value);
  } else if (strcmp(key, "report_managed") == 0) {
    g_report_managed = lsan_parse_bool(value);
  } else if (strcmp(key, "max_leaks") == 0) {
    g_max_leaks = value != NULL ? atoi(value) : 0;
  } else if (strcmp(key, "print_suppressions") == 0) {
    g_print_suppressions = lsan_parse_bool(value);
  } else if (strcmp(key, "print_report") == 0) {
    g_print_report = lsan_parse_bool(value);
  } else if (strcmp(key, "suppressions") == 0) {
    if (g_suppressions_path != NULL) {
      free(g_suppressions_path);
      g_suppressions_path = NULL;
    }
    if (value != NULL && *value != '\0') {
      g_suppressions_path = (char *)malloc(strlen(value) + 1);
      if (g_suppressions_path != NULL) {
        strcpy(g_suppressions_path, value);
        lsan_clear_suppressions();
        lsan_load_suppressions_file(value);
      }
    }
  } else if (strcmp(key, "help") == 0) {
    lsan_print_options();
  }
}

static void lsan_load_options(void) {
  const char *options;

  if (g_options_loaded) {
    return;
  }
  g_options_loaded = 1;

  options = getenv("LSAN_OPTIONS");
  if (options != NULL) {
    char *copy = (char *)malloc(strlen(options) + 1);
    if (copy != NULL) {
      strcpy(copy, options);
      char *cursor = copy;
      while (cursor != NULL && *cursor != '\0') {
        char *separator = strchr(cursor, ':');
        if (separator != NULL) {
          *separator = '\0';
        }
        char *equals = strchr(cursor, '=');
        if (equals != NULL) {
          *equals = '\0';
          lsan_apply_option(cursor, equals + 1);
        }
        cursor = separator != NULL ? separator + 1 : NULL;
      }
      free(copy);
    }
  }

  options = getenv("LSAN_SUPPRESSIONS");
  if (options != NULL && *options != '\0') {
    lsan_apply_option("suppressions", options);
  }
}

/* ================================================================== */
/* Suppressions                                                        */
/* ================================================================== */

static int lsan_contains(const char *haystack, const char *needle) {
  if (haystack == NULL || needle == NULL) {
    return 0;
  }
  return strstr(haystack, needle) != NULL;
}

static int lsan_record_suppressed(lsan_record *rec) {
  char name[LSAN_SYM_MAX];
  char file[LSAN_SYM_MAX];

  for (int i = 0; i < g_suppression_count; i++) {
    const char *pattern = g_suppressions[i];
    if (lsan_contains(rec->loc, pattern)) {
      return 1;
    }
    for (int f = 0; f < rec->nframes; f++) {
      lsan_symbolize(rec->frames[f], name, sizeof(name), file, sizeof(file));
      if (lsan_contains(name, pattern) || lsan_contains(file, pattern)) {
        return 1;
      }
    }
  }
  return 0;
}

/* ================================================================== */
/* Report                                                              */
/* ================================================================== */

static int lsan_same_stack(lsan_record *a, lsan_record *b) {
  if (a->nframes != b->nframes) {
    return 0;
  }
  for (int i = 0; i < a->nframes; i++) {
    if (a->frames[i] != b->frames[i]) {
      return 0;
    }
  }
  return 1;
}

static int lsan_same_loc(lsan_record *a, lsan_record *b) {
  if (a->loc == NULL || b->loc == NULL) {
    return a->loc == b->loc;
  }
  return strcmp(a->loc, b->loc) == 0;
}

static void lsan_print_stack(lsan_record *rec) {
  char name[LSAN_SYM_MAX];
  char file[LSAN_SYM_MAX];

  for (int i = 0; i < rec->nframes; i++) {
    void *addr = rec->frames[i];
    lsan_symbolize(addr, name, sizeof(name), file, sizeof(file));
    if (file[0] != '\0') {
      fprintf(stderr, "    #%d 0x%016llx in %s (%s)\n", i,
              (unsigned long long)(uintptr_t)addr, name[0] ? name : "?", file);
    } else {
      fprintf(stderr, "    #%d 0x%016llx in %s\n", i,
              (unsigned long long)(uintptr_t)addr, name[0] ? name : "?");
    }
  }
  if (rec->loc != NULL) {
    fprintf(stderr, "  %s\n", rec->loc);
  }
}

static void lsan_print_group(lsan_record *representative, size_t bytes,
                             size_t objects) {
  fprintf(stderr,
          "\nDirect leak of %llu byte(s) in %llu object(s) allocated from:\n",
          (unsigned long long)bytes, (unsigned long long)objects);
  lsan_print_stack(representative);
}

/*
 * Walks the registry and reports every allocation that was never released.
 * When `only_new` is set, records that a previous report already printed are
 * skipped, so that the implicit check at process exit does not repeat the
 * output of an explicit check.
 *
 * Returns the number of leaked allocations.
 */
static int64_t lsan_do_report(int only_new) {
  lsan_record **groups = NULL;
  size_t group_count = 0;
  size_t group_capacity = 0;
  size_t *group_objects = NULL;
  size_t *group_bytes = NULL;
  int64_t leaked = 0;
  size_t total_bytes = 0;
  size_t total_objects = 0;
  int printed = 0;

  lsan_load_options();

  lsan_lock();
  for (lsan_record *rec = g_records; rec != NULL; rec = rec->next) {
    if (only_new && rec->reported) {
      continue;
    }
    if (rec->kind == LSAN_KIND_MANAGED && !g_report_managed) {
      rec->reported = 1;
      continue;
    }
    if (lsan_record_suppressed(rec)) {
      rec->reported = 1;
      g_suppressed_count++;
      continue;
    }
    leaked++;
    total_bytes += rec->size;
    total_objects++;
    rec->reported = 1;

    if (!g_report_objects) {
      int merged = 0;
      for (size_t i = 0; i < group_count; i++) {
        if (lsan_same_stack(groups[i], rec) && lsan_same_loc(groups[i], rec)) {
          group_objects[i] += 1;
          group_bytes[i] += rec->size;
          merged = 1;
          break;
        }
      }
      if (merged) {
        continue;
      }
    }

    if (g_max_leaks > 0 && printed >= g_max_leaks) {
      continue;
    }

    if (group_count == group_capacity) {
      size_t capacity = group_capacity == 0 ? 16 : group_capacity * 2;
      lsan_record **new_groups =
          (lsan_record **)realloc(groups, capacity * sizeof(lsan_record *));
      size_t *new_objects =
          (size_t *)realloc(group_objects, capacity * sizeof(size_t));
      size_t *new_bytes =
          (size_t *)realloc(group_bytes, capacity * sizeof(size_t));
      if (new_groups == NULL || new_objects == NULL || new_bytes == NULL) {
        free(new_groups);
        free(new_objects);
        free(new_bytes);
        break;
      }
      groups = new_groups;
      group_objects = new_objects;
      group_bytes = new_bytes;
      group_capacity = capacity;
    }
    groups[group_count] = rec;
    group_objects[group_count] = 1;
    group_bytes[group_count] = rec->size;
    group_count++;
    printed++;
  }
  lsan_unlock();

  if (leaked > 0 && g_print_report) {
    fprintf(stderr, "\n");
    fprintf(stderr, "=================================================================\n");
    fprintf(stderr, "==%ld==ERROR: LeakSanitizer: detected memory leaks\n",
            lsan_pid());
    for (size_t i = 0; i < group_count; i++) {
      lsan_print_group(groups[i], group_bytes[i], group_objects[i]);
    }
    if (g_max_leaks > 0 && total_objects > (size_t)g_max_leaks) {
      fprintf(stderr,
              "\nSuppressed %llu leak report(s) because max_leaks=%d\n",
              (unsigned long long)(total_objects - (size_t)g_max_leaks),
              g_max_leaks);
    }
    fprintf(stderr,
            "\nSUMMARY: LeakSanitizer: %llu byte(s) leaked in %llu allocation(s).\n",
            (unsigned long long)total_bytes, (unsigned long long)total_objects);
    if (g_print_suppressions && g_suppression_count > 0) {
      fprintf(stderr, "\nSuppressions used:\n");
      for (int i = 0; i < g_suppression_count; i++) {
        fprintf(stderr, "  leak:%s\n", g_suppressions[i]);
      }
    }
    fflush(stderr);
  }

  if (g_verbosity >= 1) {
    size_t live_bytes;
    size_t live_count;
    lsan_lock();
    live_bytes = g_live_bytes;
    live_count = g_live_count;
    lsan_unlock();
    fprintf(stderr,
            "LeakSanitizer: %llu byte(s) in %llu allocation(s) are tracked.\n",
            (unsigned long long)live_bytes, (unsigned long long)live_count);
  }

  free(groups);
  free(group_objects);
  free(group_bytes);
  return leaked;
}

/* ================================================================== */
/* Exit hook                                                           */
/* ================================================================== */

static void lsan_exit_handler(void) {
  int64_t leaked;

  if (!g_enabled || !g_detect_leaks) {
    return;
  }
  leaked = lsan_do_report(1);
  if (leaked > 0 && g_exitcode != 0) {
    fflush(stdout);
    fflush(stderr);
    _exit(g_exitcode);
  }
}

static void lsan_install_exit_hook(void) {
  if (g_exit_hook_installed) {
    return;
  }
  g_exit_hook_installed = 1;
  atexit(lsan_exit_handler);
}

/* ================================================================== */
/* Public API                                                          */
/* ================================================================== */

/*
 * Allocates tracked native memory. The block stays in the registry until
 * lsan_free or lsan_realloc releases it.
 */
MOONBIT_FFI_EXPORT LSAN_NOINLINE void *lsan_malloc(int64_t size) {
  void *ptr;
  lsan_record *rec;

  if (size <= 0) {
    size = 1;
  }
  lsan_load_options();
  if (!g_enabled) {
    return malloc((size_t)size);
  }
  ptr = malloc((size_t)size);
  if (ptr == NULL) {
    return NULL;
  }
  lsan_install_exit_hook();

  lsan_lock();
  rec = lsan_record_new(LSAN_KIND_NATIVE, (size_t)size);
  if (rec != NULL) {
    rec->ptr = ptr;
    lsan_capture_stack(rec->frames, &rec->nframes, 2);
    lsan_insert_native(rec);
  }
  lsan_unlock();
  return ptr;
}

/*
 * Allocates zeroed tracked native memory.
 */
MOONBIT_FFI_EXPORT LSAN_NOINLINE void *lsan_calloc(int64_t count, int64_t size) {
  int64_t total;
  void *ptr;

  if (count <= 0 || size <= 0) {
    count = 1;
    size = 1;
  }
  total = count * size;
  ptr = lsan_malloc(total);
  if (ptr != NULL) {
    memset(ptr, 0, (size_t)total);
  }
  return ptr;
}

/*
 * Resizes a tracked allocation. Unknown pointers are treated as a fresh
 * allocation, matching the behaviour of the C library.
 */
MOONBIT_FFI_EXPORT LSAN_NOINLINE void *lsan_realloc(void *ptr, int64_t size) {
  lsan_record *rec;
  void *result;

  if (ptr == NULL) {
    return lsan_malloc(size);
  }
  if (size <= 0) {
    size = 1;
  }
  lsan_lock();
  rec = lsan_find_native(ptr);
  if (rec != NULL) {
    lsan_record_unlink(rec);
    lsan_record_free(rec);
  }
  lsan_unlock();

  result = realloc(ptr, (size_t)size);
  if (result == NULL) {
    return NULL;
  }
  if (g_enabled) {
    lsan_lock();
    rec = lsan_record_new(LSAN_KIND_NATIVE, (size_t)size);
    if (rec != NULL) {
      rec->ptr = result;
      lsan_capture_stack(rec->frames, &rec->nframes, 2);
      lsan_insert_native(rec);
    }
    lsan_unlock();
  }
  return result;
}

/*
 * Releases a tracked allocation. Pointers that were not handed out by
 * lsan_malloc are freed without being tracked.
 */
MOONBIT_FFI_EXPORT void lsan_free(void *ptr) {
  lsan_record *rec;

  if (ptr == NULL) {
    return;
  }
  lsan_lock();
  rec = lsan_find_native(ptr);
  if (rec != NULL) {
    lsan_record_unlink(rec);
    lsan_record_free(rec);
  }
  lsan_unlock();
  free(ptr);
}

/*
 * Returns the numeric address of a native pointer, for diagnostics.
 */
MOONBIT_FFI_EXPORT int64_t lsan_pointer_value(const void *ptr) {
  return (int64_t)(uintptr_t)ptr;
}

/*
 * Copies a NUL terminated string into tracked native memory.
 */
MOONBIT_FFI_EXPORT char *lsan_strdup(const char *text) {
  size_t len;
  char *copy;

  if (text == NULL) {
    return NULL;
  }
  len = strlen(text);
  copy = (char *)lsan_malloc((int64_t)len + 1);
  if (copy != NULL) {
    memcpy(copy, text, len + 1);
  }
  return copy;
}

/*
 * Copies a byte sequence into tracked native memory and appends a NUL
 * terminator, so that the result can be used as a C string.
 */
MOONBIT_FFI_EXPORT char *lsan_strdup_bytes(const uint8_t *text, int64_t len) {
  char *copy;

  if (text == NULL || len < 0) {
    return NULL;
  }
  copy = (char *)lsan_malloc(len + 1);
  if (copy != NULL) {
    memcpy(copy, text, (size_t)len);
    copy[len] = '\0';
  }
  return copy;
}

/*
 * Registers a MoonBit heap object. `loc` is the UTF-8 encoded source location
 * of the tracking call and `loc_len` its length in bytes.
 */
MOONBIT_FFI_EXPORT LSAN_NOINLINE int64_t lsan_register_managed(int64_t size,
                                                   const uint8_t *loc,
                                                   int64_t loc_len) {
  lsan_record *rec;

  lsan_load_options();
  if (!g_enabled) {
    return 0;
  }
  lsan_install_exit_hook();

  lsan_lock();
  rec = lsan_record_new(LSAN_KIND_MANAGED, size > 0 ? (size_t)size : 0);
  if (rec == NULL) {
    lsan_unlock();
    return 0;
  }
  if (loc != NULL && loc_len > 0) {
    rec->loc = (char *)malloc((size_t)loc_len + 1);
    if (rec->loc != NULL) {
      memcpy(rec->loc, loc, (size_t)loc_len);
      rec->loc[loc_len] = '\0';
    }
  }
  lsan_capture_stack(rec->frames, &rec->nframes, 2);
  lsan_unlock();
  return rec->id;
}

/*
 * Removes a managed object from the registry. Called from the finalizer of the
 * external object that guards the tracked value.
 */
MOONBIT_FFI_EXPORT void lsan_release_managed(int64_t id) {
  lsan_record **slot;

  if (id == 0) {
    return;
  }
  lsan_lock();
  slot = &g_records;
  while (*slot != NULL) {
    if ((*slot)->id == id && (*slot)->kind == LSAN_KIND_MANAGED) {
      lsan_record *rec = *slot;
      lsan_record_unlink(rec);
      lsan_record_free(rec);
      break;
    }
    slot = &(*slot)->next;
  }
  lsan_unlock();
}

/*
 * The finalizer of the external object that guards a tracked MoonBit value.
 * MoonBit calls it once the value became unreachable, which is exactly the
 * moment at which the tracked object stops being a leak candidate.
 */
static void lsan_guard_finalize(void *self) {
  int64_t id = *(int64_t *)self;
  lsan_release_managed(id);
}

/*
 * Creates the lifetime guard for a tracked MoonBit value. The returned object
 * is an ordinary MoonBit external object, so the runtime drops it as soon as
 * the tracked value becomes unreachable and the finalizer above removes the
 * tracking record.
 */
MOONBIT_FFI_EXPORT void *lsan_make_guard(int64_t id) {
  int64_t *payload = (int64_t *)moonbit_make_external_object(
      lsan_guard_finalize, (uint32_t)sizeof(int64_t));
  if (payload != NULL) {
    *payload = id;
  }
  return payload;
}

/*
 * Drops every suppression rule.
 */
MOONBIT_FFI_EXPORT void lsan_clear_suppressions(void) {
  int i;
  lsan_lock();
  for (i = 0; i < g_suppression_count; i++) {
    free(g_suppressions[i]);
    g_suppressions[i] = NULL;
  }
  g_suppression_count = 0;
  lsan_unlock();
}

/*
 * Adds a single suppression rule. The pattern is matched against the MoonBit
 * source location of a tracked object and against the symbols of its
 * allocation stack.
 */
MOONBIT_FFI_EXPORT void lsan_add_suppression(const uint8_t *pattern,
                                              int64_t len) {
  char *copy;

  if (pattern == NULL || len <= 0 || g_suppression_count >= LSAN_MAX_SUPPRESSIONS) {
    return;
  }
  copy = (char *)malloc((size_t)len + 1);
  if (copy == NULL) {
    return;
  }
  memcpy(copy, pattern, (size_t)len);
  copy[len] = '\0';
  lsan_lock();
  g_suppressions[g_suppression_count++] = copy;
  lsan_unlock();
}

/*
 * The number of suppression rules that are currently active.
 */
MOONBIT_FFI_EXPORT int32_t lsan_suppression_count(void) {
  return (int32_t)g_suppression_count;
}

/*
 * Runs a leak check and prints the report. Returns the number of leaked
 * allocations.
 */
MOONBIT_FFI_EXPORT int64_t lsan_check(void) {
  lsan_load_options();
  if (!g_enabled || !g_detect_leaks) {
    return 0;
  }
  return lsan_do_report(0);
}

/*
 * Number of allocations that are currently tracked.
 */
MOONBIT_FFI_EXPORT int64_t lsan_live_count(void) {
  int64_t count;
  lsan_lock();
  count = (int64_t)g_live_count;
  lsan_unlock();
  return count;
}

/*
 * Number of bytes that are currently tracked.
 */
MOONBIT_FFI_EXPORT int64_t lsan_live_bytes(void) {
  int64_t bytes;
  lsan_lock();
  bytes = (int64_t)g_live_bytes;
  lsan_unlock();
  return bytes;
}

/*
 * Drops every tracked allocation without freeing the underlying memory. Used by
 * tests that want a clean slate.
 */
MOONBIT_FFI_EXPORT void lsan_reset(void) {
  lsan_record *rec;

  lsan_lock();
  rec = g_records;
  g_records = NULL;
  memset(g_buckets, 0, sizeof(g_buckets));
  g_live_bytes = 0;
  g_live_count = 0;
  while (rec != NULL) {
    lsan_record *next = rec->next;
    free(rec->loc);
    free(rec);
    rec = next;
  }
  lsan_unlock();
}

/*
 * Enables or disables tracking. While disabled, allocations are not recorded
 * and leak checks report nothing.
 */
MOONBIT_FFI_EXPORT void lsan_set_enabled(int32_t enabled) {
  g_enabled = enabled ? 1 : 0;
}

MOONBIT_FFI_EXPORT int32_t lsan_is_enabled(void) { return g_enabled; }

/*
 * Sets a single option, using the same names as the LSAN_OPTIONS environment
 * variable. Both the key and the value are UTF-8 byte sequences.
 */
MOONBIT_FFI_EXPORT void lsan_set_option(const uint8_t *key, int64_t key_len,
                                         const uint8_t *value,
                                         int64_t value_len) {
  char *key_copy = (char *)malloc((size_t)key_len + 1);
  char *value_copy = (char *)malloc((size_t)value_len + 1);

  lsan_load_options();
  if (key_copy == NULL || value_copy == NULL) {
    free(key_copy);
    free(value_copy);
    return;
  }
  memcpy(key_copy, key, (size_t)key_len);
  key_copy[key_len] = '\0';
  memcpy(value_copy, value, (size_t)value_len);
  value_copy[value_len] = '\0';
  lsan_apply_option(key_copy, value_copy);
  free(key_copy);
  free(value_copy);
}

/*
 * Reads back the value of an option.
 */
MOONBIT_FFI_EXPORT int32_t lsan_get_detect_leaks(void) {
  lsan_load_options();
  return g_detect_leaks;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_exitcode(void) {
  lsan_load_options();
  return g_exitcode;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_verbosity(void) {
  lsan_load_options();
  return g_verbosity;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_report_objects(void) {
  lsan_load_options();
  return g_report_objects;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_max_leaks(void) {
  lsan_load_options();
  return g_max_leaks;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_print_suppressions(void) {
  lsan_load_options();
  return g_print_suppressions;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_print_report(void) {
  lsan_load_options();
  return g_print_report;
}

MOONBIT_FFI_EXPORT int32_t lsan_get_report_managed(void) {
  lsan_load_options();
  return g_report_managed;
}

/*
 * Number of allocations that were hidden by a suppression rule.
 */
MOONBIT_FFI_EXPORT int64_t lsan_suppressed_count(void) {
  return (int64_t)g_suppressed_count;
}

/*
 * Collects the garbage that reference cycles keep alive, so that objects that
 * are unreachable are reclaimed before the leak check runs.
 */
MOONBIT_FFI_EXPORT void lsan_collect_garbage(void) {
  moonbit_flush_cycles();
}
