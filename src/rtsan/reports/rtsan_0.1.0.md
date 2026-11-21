# rtsan/rtsan 运行时报告 — 0.1.0

> 由 `moon run cmd/main --target native` 产生，演示实时上下文里的分配、阻塞调用、
> 互斥量、被 `scoped_disabler` 屏蔽的分配，以及真实工作线程里的违规。

| 项 | 值 |
| --- | --- |
| 模块 | `rtsan/rtsan` |
| 版本 | `0.1.0` |
| 目标 | `native`（真实操作系统线程） |
| 进程 id | `45848` |
| 检出的违规次数 | `7` |
| 报告条数 | `7` |

| 报告类型 | 次数 |
| --- | --- |
| `unsafe-library-call` | 6 |
| `blocking-call` | 1 |

## 原始输出

```text
=== 1. allocating inside a real-time context ===
==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `malloc` in real-time context!
    #0 cmd/main/main.mbt:46:3-46:22@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:46:3-46:22@rtsan/rtsan

==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `free` in real-time context!
    #0 cmd/main/main.mbt:46:3-46:22@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:46:3-46:22@rtsan/rtsan


=== 2. calling a blocking function inside a real-time context ===
==45848==ERROR: RealtimeSanitizer: blocking-call
Call to blocking function `wait_for_permission()` in real-time context!
    #0 cmd/main/main.mbt:57:3-57:22@rtsan/rtsan
SUMMARY: RealtimeSanitizer: blocking-call cmd/main/main.mbt:57:3-57:22@rtsan/rtsan


=== 3. taking a mutex inside a real-time context ===
==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `pthread_mutex_lock` in real-time context!
    #0 cmd/main/main.mbt:66:3-66:22@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:66:3-66:22@rtsan/rtsan

==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `pthread_mutex_unlock` in real-time context!
    #0 cmd/main/main.mbt:66:3-66:22@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:66:3-66:22@rtsan/rtsan


=== 4. the same allocation, but the checks are suspended ===

=== 5. a real thread that breaks the contract ===
==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `malloc` in real-time context!
    #0 cmd/main/main.mbt:97:5-97:24@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:97:5-97:24@rtsan/rtsan

==45848==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `free` in real-time context!
    #0 cmd/main/main.mbt:97:5-97:24@rtsan/rtsan
SUMMARY: RealtimeSanitizer: unsafe-library-call cmd/main/main.mbt:97:5-97:24@rtsan/rtsan

==45848==ERROR: RealtimeSanitizer: 7 errors reported (7 unique)

the sanitizer observed 7 violations
```
