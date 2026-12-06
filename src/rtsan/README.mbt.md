# riantr/LunaSanitizer/rtsan

用 MoonBit 重写的 [RealtimeSanitizer](https://clang.llvm.org/docs/RealtimeSanitizer.html)
运行时。

RealtimeSanitizer（RTSan）检测的是**实时安全违规**：在必须按时完成的代码里
调用了执行时间不确定的函数——`malloc`、`free`、加锁、读文件、睡眠。上游的做法
是让用户用 `[[clang::nonblocking]]` 标出实时函数，运行时在拦截到这些调用时报错。

MoonBit 没有属性、没有编译器插桩、没有可移植的栈回溯，本库在 MoonBit 现有能力
范围内把这些检测**真的做出来**：实时上下文由用户显式标出，不实时安全的调用由
原生桥拦截（包括 MoonBit 垃圾收集器自己发出的分配，见[拦截层](#拦截层)里关于
各平台分配器的说明），报告按 compiler-rt 的格式输出。

## 快速开始

```moonbit nocheck
///|
fn main raise {
  @rtsan.initialize()
  // 标出一段实时代码：这里面只允许做实时安全的事
  @rtsan.nonblocking(() => {
    let buffer = @rtsan.allocate(64) // ← 这一行会被报告
    @rtsan.free(buffer)
  })
  let _ = @rtsan.finish()
}
```

输出（`src/rtsan/cmd/main` 的真实输出）：

```
==43372==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `malloc` in real-time context!
    #0 src/rtsan/cmd/main/main.mbt:46:3-46:22@riantr/LunaSanitizer
SUMMARY: RealtimeSanitizer: unsafe-library-call src/rtsan/cmd/main/main.mbt:46:3-46:22@riantr/LunaSanitizer
```

## 核心机制

### 实时上下文

上游用 `[[clang::nonblocking]]` 属性标出实时函数，MoonBit 没有属性，于是有三种
等价的写法：

| 写法 | 含义 |
| --- | --- |
| `@rtsan.nonblocking(body)` | `body` 在实时上下文里执行，可嵌套 |
| `@rtsan.enter_realtime()` / `@rtsan.exit_realtime()` | 手工进出实时上下文 |
| `@rtsan.__rtsan_enter_realtime()` / `@rtsan.__rtsan_exit_realtime()` | 与上游 C 接口同名同形 |

实时上下文是**线程局部**的：工作线程进入实时上下文，不影响主线程。

### 拦截层

实时上下文里发生的下列操作会被报告为 `unsafe-library-call`：

| 被拦截的调用 | 触发点 |
| --- | --- |
| `malloc` / `calloc` / `realloc` / `free` | C 层的分配器被替换，**包括 MoonBit 垃圾收集器的分配** |
| `pthread_mutex_lock` / `pthread_mutex_unlock` | `@rtsan.mutex_lock` / `@rtsan.mutex_unlock` |
| `sleep` | `@rtsan.sleep_ms` |
| `fopen` | 写报告文件 |
| `pthread_create` | `@rtsan.spawn` |

垃圾收集器的分配是最容易被忽略的一类违规：源码里看不到 `malloc`，但
`arr = arr + [x]` 在实时上下文里就会分配内存。这一层靠替换进程的分配器实现，
因此**没有显式标注的分配同样会被发现**。

不过这层拦截看到的是 **C 分配器**，而 MoonBit 运行时给垃圾收集器用的分配器
取决于工具链：Windows 的运行时用 C 分配器，Linux 的运行时默认用 mimalloc，
而 mimalloc 不走 C 的 `malloc`，替换不了。Linux 上要让垃圾收集器的分配也进入
拦截层，需要把运行时切回 C 分配器：

```sh
MOONBIT_ALLOCATOR=system moon run cmd/main
```

本仓库的 CI 就是这样跑原生测试的：断言保持原样，不因为平台不同而放松。

### 阻塞调用

用户自己写的、会阻塞的函数用 `@rtsan.blocking_call` 标出，它是上游
`[[clang::blocking]]` 属性的对应物：

```moonbit nocheck
@rtsan.nonblocking(() => {
  @rtsan.blocking_call("wait_for_permission", () => { () })
})
```

在实时上下文里调用它会得到一条 `blocking-call` 报告。

### 临时关闭检查

确有必要在实时上下文里做一次不安全操作时（例如初始化只做一次的缓冲区），用
`@rtsan.scoped_disabler` 关掉这段代码的检查——它是上游 `ScopedDisabler` 的对应物：

```moonbit nocheck
@rtsan.nonblocking(() => {
  @rtsan.scoped_disabler(() => {
    let buffer = @rtsan.allocate(64)
    @rtsan.free(buffer)
  })
})
```

### 抑制规则

`RTSAN_OPTIONS=suppressions=<文件>` 指向的抑制文件里，每行一条规则：

```
function-name-matches:malloc
call-stack-contains:src/render*
```

- `function-name-matches` 按**被拦截的调用名**抑制，通配符 `*`、`?` 可用。
- `call-stack-contains` 按**调用栈**抑制，栈里有匹配即抑制。

路径里带冒号（Windows 的盘符）时要用引号包起来：
`RTSAN_OPTIONS='suppressions="D:\path\supp.txt"'`。

### 报告

报告的格式与 compiler-rt 一致：

```
==43372==ERROR: RealtimeSanitizer: unsafe-library-call
Intercepted call to real-time unsafe function `malloc` in real-time context!
    #0 src/rtsan/cmd/main/main.mbt:46:3-46:22@riantr/LunaSanitizer
SUMMARY: RealtimeSanitizer: unsafe-library-call src/rtsan/cmd/main/main.mbt:46:3-46:22@riantr/LunaSanitizer
```

栈帧来自**逻辑栈**：MoonBit 没有编译器插桩，被检测的代码用 `@rtsan.func_entry()`
/ `@rtsan.func_exit()` 报告自己在哪。没有逻辑栈时，运行时退回原生栈（能符号化
就显示符号名，否则显示地址）。

程序可以接管两处回调，它们对应上游的 `__sanitizer_report_error_summary` 与
`__sanitizer_set_death_callback`：

```moonbit nocheck
@rtsan.set_error_summary_callback(fn(summary : String) { println(summary) })
@rtsan.set_death_callback(fn() { println("bye") })
```

### 运行选项

选项放在 `RTSAN_OPTIONS` 里，名字与默认值都跟上游一致：

| 选项 | 默认值 | 含义 |
| --- | --- | --- |
| `halt_on_error` | `true` | 第一次报错就退出 |
| `suppress_equal_stacks` | `true` | 同一个错误只报一次 |
| `print_stats_on_exit` | `false` | 退出时打印统计 |
| `color` | `"auto"` | 报告着色：`always`/`never`/`auto` |
| `fast_unwind_on_fatal` | `false` | 用基于帧指针的快速回溯 |
| `abort_on_error` | `false` | 报错后 `abort` 而不是退出 |
| `symbolize` | `true` | 把原生栈的地址变成符号名 |
| `suppressions` | `""` | 抑制规则文件 |
| `verify_interceptors` | `true` | 启动时检查拦截是否生效 |
| `verbosity` | `0` | 日志详细程度 |
| `exitcode` | `1` | 报错后的退出码 |
| `log_path` | `""` | 报告写到文件而不是标准输出 |
| `print_suppressions` | `false` | 打印用到的抑制规则 |
| `log_to_syslog` | `false` | 把报告写进系统日志 |

## 功能对照

| RealtimeSanitizer 能力 | 本库实现 |
| --- | --- |
| 实时上下文（`[[clang::nonblocking]]`） | `@rtsan.nonblocking` / `enter_realtime` |
| 阻塞调用（`[[clang::blocking]]`） | `@rtsan.blocking_call` |
| 临时关闭检查（`ScopedDisabler`） | `@rtsan.scoped_disabler` |
| 拦截 `malloc` / `calloc` / `realloc` / `free` | 替换进程的分配器 |
| 拦截互斥量 | `@rtsan.mutex_lock` / `mutex_unlock` |
| 拦截睡眠 | `@rtsan.sleep_ms` |
| 拦截线程创建 | `@rtsan.spawn` |
| 捕获垃圾收集器的分配 | 同上（分配器替换）；运行时用 mimalloc 的平台上需 `MOONBIT_ALLOCATOR=system` |
| `function-name-matches` 抑制 | 支持 |
| `call-stack-contains` 抑制 | 支持（逻辑栈） |
| `RTSAN_OPTIONS` | 支持上游的全部选项 |
| 报告格式 | 与 compiler-rt 一致：`==PID==ERROR:` / `SUMMARY:` / `#N` 帧 |
| `__rtsan_enable` / `__rtsan_disable` | `api.mbt`，同名同形 |
| `__sanitizer_report_error_summary` | `@rtsan.set_error_summary_callback` |
| `__sanitizer_set_death_callback` | `@rtsan.set_death_callback` |
| `verify_interceptors` | 启动时自检，失效时报错 |
| `print_stats_on_exit` | 退出时打印错误总数 |
| `symbolize` / `fast_unwind_on_fatal` | 原生栈捕获 + Windows `dbghelp` 符号化 |

## 真实线程

MoonBit 自身没有线程 API，但 `FuncRef` 可以作为裸函数指针交给 C。
`internal/nativemem` 里的 C 桩用 `CreateThread` / `pthread_create` 起真正的
操作系统线程，再通过该函数指针回调 MoonBit 侧：

```moonbit nocheck
let worker = @rtsan.spawn("audio-callback", () => {
  @rtsan.nonblocking(() => {
    let buffer = @rtsan.allocate(32) // 工作线程里的违规同样会被报告
    @rtsan.free(buffer)
  })
})
@rtsan.join(worker)
```

## 平台限制

这些是 MoonBit 的客观约束，不是实现偷懒：

- **实时上下文要显式标出。** MoonBit 没有属性系统，运行时无法知道哪个函数是
  实时函数，只能靠 `@rtsan.nonblocking` 之类的标注。
- **栈回溯靠逻辑栈。** MoonBit 没有可移植的展开器，报告里的帧来自
  `@rtsan.func_entry()`；没有标注时退回原生栈地址。地址要变成符号名需要调试
  信息：Windows 上是 exe 旁边的 `.pdb`，POSIX 上是带 `-g` 的二进制——MoonBit
  的原生构建默认都不产生，因此实际看到的通常是十六进制地址。
- **引用计数不是线程安全的。** MoonBit 的 GC 用非原子的引用计数，两个线程同时
  触碰同一个 GC 对象就会把计数写坏。因此本库把**引擎的全部共享状态**都放在
  一把真实互斥量后面：所有共享对象的访问、复制与释放都在锁内完成。
  代价是引擎的检查是串行的——RTSan 的算法本来就不追求并行度。
- **应用自己共享 MoonBit 对象仍然危险。** 引擎能保护自己，但用户代码若把同一个
  `Ref` / `Array` 交给两个线程，引用计数依然会被写坏。
- **被拦截的是原生调用。** MoonBit 自己的 `Array`、`String` 等在运行时分配，
  分配走的是被替换的分配器，所以**能被发现**；但纯 MoonBit 的纯计算没有别的
  实时风险，也就不需要拦截。
- **web 目标没有拦截层。** `wasm` / `wasm-gc` / `js` 没有 C 运行时可拦截，
  只有用户显式标注的阻塞调用与互斥量会被报告。

## 运行演示

```bash
moon run cmd/main --target native
```

演示依次展示：实时上下文里的分配、阻塞调用、互斥量、被 `scoped_disabler`
屏蔽的分配，以及真实工作线程里的违规。

致命模式（第一次报错就退出）：

```bash
RTSAN_OPTIONS="halt_on_error=true:exitcode=42" moon run cmd/exitcheck --target native
```

## 测试

```bash
moon test                     # 引擎测试（wasm-gc / native）
moon test --target native     # 追加拦截层与真实线程测试
```

## 目录

| 文件 | 职责 |
| --- | --- |
| `types.mbt` | 违规种类、被拦截的调用、栈帧 |
| `options.mbt` | `RTSAN_OPTIONS` 解析 |
| `suppression.mbt` | 抑制规则解析与通配匹配 |
| `tables.mbt` | 定容整数表（免分配的哈希表） |
| `thread_state.mbt` | 线程状态与逻辑栈 |
| `runtime.mbt` | 引擎：违规判定、去重、报告记录 |
| `report.mbt` | 报告结构与 compiler-rt 风格渲染 |
| `output.mbt` | 报告输出、`log_path`、抑制文件读取 |
| `instrument.mbt` | 公开 API（实时上下文、阻塞调用、禁用器、分配） |
| `api.mbt` | compiler-rt 形状的 `__rtsan_*` 接口 |
| `thread.mbt` | 真实线程后端（`spawn` / `join`） |
| `internal/nativemem` | C 桩：分配器替换、线程、互斥量、原子、栈捕获 |

## 许可

Apache-2.0
