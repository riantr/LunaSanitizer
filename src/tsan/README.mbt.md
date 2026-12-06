# riantr/LunaSanitizer/tsan

用 MoonBit 重写的 [ThreadSanitizer](https://github.com/google/sanitizers) 运行时。

ThreadSanitizer 的价值不是"跑得快"，而是**在并发程序出错的那一刻告诉你哪儿错了**：
两个线程在没有任何同步的情况下碰同一块内存，它会指出是谁写、谁读、地址是多少、两边的调用栈分别是什么。

本库在 MoonBit 现有能力范围内把这些检测**真的做出来**——不是把竞态打印出来，是用
happens-before（先行发生）关系算出两个访问是否并发，再按 compiler-rt 的格式出报告。

## 快速开始

```moonbit nocheck
///|
fn main raise {
  @tsan.initialize_with(@tsan.Options::default())
  let buf = @tsan.allocate(64)

  let a = @tsan.spawn("worker-A", fn() { @tsan.write8(buf, 1) })
  let b = @tsan.spawn("worker-B", fn() { @tsan.write8(buf, 2) })
  @tsan.join(a)
  @tsan.join(b)
  let _ = @tsan.finish()
  let _ = @tsan.flush_reports()
}
```

输出（`src/tsan/cmd/main` 的真实输出）：

```
WARNING: ThreadSanitizer: data race (pid=53204)
  Write of size 8 at 0x000002bb44e232c0 by thread worker-B:
    #0 src/tsan/cmd/main/main.mbt:40:7-40:27@riantr/LunaSanitizer
  Previous Write of size 8 at 0x000002bb44e232c0 by thread worker-A:
    #0 src/tsan/cmd/main/main.mbt:34:7-34:27@riantr/LunaSanitizer
  Location is heap block of size 64 at 0x000002bb44e232c0
SUMMARY: ThreadSanitizer: data race (pid=53204)
```

## 核心机制

### 影子内存

和上游 TSan 一样，八字节应用内存对应一个影子槽位。影子表在 `initialize_with`
时**一次性预分配**（默认 32768 个槽位，每槽位记住 `history_size` 次访问），
所以插桩热路径上没有任何分配——这在 MoonBit 上是硬约束，原因见"平台限制"。

地址会被折叠进影子表的大小，因此不同地址可能落到同一槽位。此时影子记录里保存的
地址与查询地址不符，该记录直接作废：这只会**漏报**，绝不会**误报**。

### 向量时钟

每个线程持有一个向量时钟，并且**带版本**：每次 publish（解锁、原子写、线程退出）
或 acquire（加锁、原子读）都会产生一个新版本。影子记录只存
`(线程, 版本号)` 两个整数，因此记录一次访问不需要复制时钟。

判断两个访问是否并发，用的是教科书里的定义：两个时钟互不支配（neither
happens-before the other）即为并发。

### happens-before 的来源

| 来源 | 语义 |
| --- | --- |
| `mutex_lock` / `mutex_unlock` | 解锁方 publish 时钟，加锁方 acquire |
| `atomic_store*` | 原子写 publish 时钟 |
| `atomic_load*` | 原子读 acquire 时钟 |
| `release` / `acquire` | 用户显式标注的发布与订阅 |
| `join` | join 方 acquire 被 join 线程的时钟 |
| `func_entry` / `func_exit` | 维护逻辑调用栈 |

读读不冲突；两个原子访问之间不冲突（硬件已经定序）；原子访问与普通访问冲突，
可以用 `report_atomic_races=0` 关掉。

### 锁序倒置

每次"持有 A 时再拿 B"都会在锁序图里记一条 `A -> B`。当新边形成环时，报告
**potential deadlock**——这正是真实死锁的前兆。

## 功能对照

| ThreadSanitizer 能力 | 本库实现 |
| --- | --- |
| 数据竞争检测（写写、写读） | `Runtime::access`，向量时钟 + 影子内存 |
| 读读不报 | `AccessType::is_write` 判定 |
| 原子访问与普通访问的竞争 | `report_atomic_races` 开关 |
| 同一线程不与自己竞争 | 影子记录按线程区分 |
| 锁序倒置（potential deadlock） | `LockOrder` 锁序图，DFS 找环 |
| 解锁未加锁的互斥量 | `UnlockUnlockedMutex` 报告 |
| 销毁仍被持有的互斥量 | `DestroyLockedMutex` 报告 |
| 线程泄漏 | `ThreadLeak` 报告，`report_thread_leaks` 开关 |
| 影子内存 | 32768 槽位预分配，地址折叠 + 地址校验 |
| 逻辑调用栈 | `func_entry` / `func_exit` |
| `__tsan_read` / `__tsan_write` | `api.mbt`，与 compiler-rt 同名同形 |
| `__tsan_read_range` / `__tsan_write_range` | 同上 |
| `__tsan_atomic{8,16,32,64}_load` / `_store` | 同上 |
| `__tsan_atomic32/64_compare_exchange_val` | 同上 |
| `__tsan_atomic32/64_fetch_add` | 同上 |
| `__tsan_mutex_create` / `_destroy` | 同上 |
| `__tsan_mutex_pre_lock` / `_post_lock` | 同上 |
| `__tsan_mutex_pre_unlock` / `_post_unlock` | 同上 |
| `__tsan_rwlock_*` | 复用互斥量模型 |
| `__tsan_thread_create` / `_destroy` / `_join` | 同上 |
| `__tsan_func_entry` / `_exit` | 同上 |
| `__tsan_release` / `_acquire` | 同上 |
| `__tsan_external_read` / `_write` | 同上 |
| `TSAN_OPTIONS` | `history_size` / `exitcode` / `halt_on_error` / `abort_on_error` / `report_bugs` / `report_thread_leaks` / `detect_deadlocks` / `second_deadlock_stack` / `second_race_stack` / `verbosity` / `log_path` / `suppressions` / `print_suppressions` / `force_seq_cst_atomics` / `report_atomic_races` / `max_threads` |
| 报告格式 | 与 compiler-rt 一致：`WARNING:` / `SUMMARY:` / `#N` 帧 |
| 报告去重 | 同一对线程在同一地址只报一次 |

## 真实线程

MoonBit 自身没有线程 API，但 `FuncRef` 可以作为裸函数指针交给 C。
`internal/nativemem` 里的 C 桩用 `CreateThread` / `pthread_create` 起真正的
操作系统线程，再通过该函数指针回调 MoonBit 侧：

```moonbit nocheck
let t = @tsan.spawn("worker", fn() {
  @tsan.write8(buf, 1)
})
@tsan.join(t)
```

线程体是普通的 MoonBit 闭包，它执行的每一次插桩访问都会被引擎检查。

## 平台限制

这些是 MoonBit 的客观约束，不是实现偷懒：

- **引用计数不是线程安全的。** MoonBit 的 GC 用非原子的引用计数，两个线程同时
  触碰同一个 GC 对象就会把计数写坏。因此本库把**引擎的全部共享状态**都放在
  一把真实互斥量后面：所有共享对象的访问、复制与释放都在锁内完成。
  代价是引擎的检查是串行的——TSan 的算法本来就不追求并行度。
- **应用自己共享 MoonBit 对象仍然危险。** 引擎能保护自己，但用户代码若把同一个
  `Ref` / `Array` 交给两个线程，引用计数依然会被写坏。本库能检测的是**原生内存**
  上的竞争，这也是上游 TSan 的插桩面。
- **可寻址的内存是原生内存。** MoonBit 的堆由 GC 管理，拿不到稳定的机器地址，
  因此 `allocate` 走 `malloc`，`read*` / `write*` 直接读写那块内存。
- **报告在驱动线程上打印。** 打印要分配内存，而分配会牵动 GC；因此报告先记在
  预分配的表里，由 `flush_reports()` 在主线程渲染。`join` 会顺带刷新一次。
- **向量时钟版本有限。** 每个线程默认 32 个版本，超出后时钟停止推进——少报，
  不误报。
- **没有 POSIX 信号。** `abort_on_error` 只记录不触发；等价能力是 `halt_on_error`
  以 `exitcode` 退出。

## 运行演示

```bash
moon run cmd/main --target native
```

演示依次展示：真实数据竞争、互斥量消除竞争、锁序倒置、线程泄漏。

## 测试

```bash
moon test                     # 引擎测试（wasm-gc / native）
moon test --target native     # 追加真实线程测试
```

## 目录

| 文件 | 职责 |
| --- | --- |
| `shadow.mbt` | 影子内存、影子记录、地址折叠 |
| `vector_clock.mbt` | 向量时钟与先行发生判定 |
| `thread_state.mbt` | 线程状态、时钟版本、逻辑调用栈 |
| `mutex_model.mbt` | 互斥量表与锁序图 |
| `tables.mbt` | 定容整数表（免分配的哈希表） |
| `runtime.mbt` | 引擎：访问检查、竞争判定、报告生成 |
| `report.mbt` | 报告结构与 compiler-rt 风格渲染 |
| `options.mbt` | `TSAN_OPTIONS` 解析 |
| `instrument.mbt` | 插桩 API（读写、原子、注解、互斥量） |
| `api.mbt` | compiler-rt 形状的 `__tsan_*` 接口 |
| `thread.mbt` | 真实线程后端（`spawn` / `join`） |
| `output.mbt` | 报告输出与 `log_path` |
| `internal/nativemem` | C 桩：线程、互斥量、原子、原生内存 |

## 许可

Apache-2.0
