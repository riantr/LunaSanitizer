# tsan/tsan 运行时报告 — 0.1.0

> 由 `moon run cmd/main --target native` 产生，演示真实线程下的数据竞争、
> 锁序倒置与线程泄漏三类检测。

| 项 | 值 |
| --- | --- |
| 模块 | `tsan/tsan` |
| 版本 | `0.1.0` |
| 目标 | `native`（真实操作系统线程） |
| 进程 id | `46064` |
| 检出的竞争次数 | `83` |
| 报告条数 | 3 |

| 报告类型 | 次数 |
| --- | --- |
| `data race` | 1 |
| `potential deadlock` | 1 |
| `thread leak` | 1 |

## 原始输出

```text
=== 1. two threads write the same word without synchronisation ===
WARNING: ThreadSanitizer: data race (pid=46064)
  Write of size 8 at 0x000001cc98302c10 by thread worker-B:
    #0 cmd/main/main.mbt:40:7-40:27@tsan/tsan
  Previous Write of size 8 at 0x000001cc98302c10 by thread worker-A:
    #0 cmd/main/main.mbt:34:7-34:27@tsan/tsan
  Location is heap block of size 64 at 0x000001cc98302c10
SUMMARY: ThreadSanitizer: data race (pid=46064)


=== 2. the same access, but guarded by a mutex ===
no race is reported for the synchronised accesses

=== 3. a lock order inversion is a potential deadlock ===

=== 4. a thread that never finishes is a leak ===
WARNING: ThreadSanitizer: potential deadlock (pid=46064)
  Mutex M2 (0x2) locked by thread thread here:
  Mutex M3 (0x3) locked by thread thread here:
SUMMARY: ThreadSanitizer: potential deadlock (pid=46064)

WARNING: ThreadSanitizer: thread leak (pid=46064)
  Thread leaky (tid=42268) is still running:
SUMMARY: ThreadSanitizer: thread leak (pid=46064)


races found: 83
```
