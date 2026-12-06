/*
 * Public C interface of the MoonBit leak sanitizer.
 *
 * Include this header from your own native stub and use the `lsan_*`
 * allocators instead of `malloc` and `free`. The blocks are then reported by
 * the leak check of the MoonBit program that links the stub.
 *
 * The header only declares the functions; the implementation lives in the
 * native stub of the `riantr/LunaSanitizer/src/leaksanitizer` package, which
 * has to be imported by the program.
 */

#ifndef LSAN_H_INCLUDED
#define LSAN_H_INCLUDED

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Tracked allocation. */
void *lsan_malloc(int64_t size);
void *lsan_calloc(int64_t count, int64_t size);
void *lsan_realloc(void *ptr, int64_t size);
void lsan_free(void *ptr);
char *lsan_strdup(const char *text);
char *lsan_strdup_bytes(const uint8_t *text, int64_t len);

/* Leak check. Returns the number of leaked allocations. */
int64_t lsan_check(void);

/* Registry statistics. */
int64_t lsan_live_count(void);
int64_t lsan_live_bytes(void);
int64_t lsan_suppressed_count(void);
int32_t lsan_suppression_count(void);

/* Control. */
void lsan_reset(void);
void lsan_set_enabled(int32_t enabled);
int32_t lsan_is_enabled(void);
void lsan_set_option(const uint8_t *key, int64_t key_len, const uint8_t *value,
                     int64_t value_len);
void lsan_add_suppression(const uint8_t *pattern, int64_t len);
void lsan_clear_suppressions(void);
void lsan_collect_garbage(void);

/* Option readers. */
int32_t lsan_get_detect_leaks(void);
int32_t lsan_get_exitcode(void);
int32_t lsan_get_verbosity(void);
int32_t lsan_get_report_objects(void);
int32_t lsan_get_report_managed(void);
int32_t lsan_get_max_leaks(void);
int32_t lsan_get_print_suppressions(void);
int32_t lsan_get_print_report(void);

#ifdef __cplusplus
}
#endif

#endif /* LSAN_H_INCLUDED */
