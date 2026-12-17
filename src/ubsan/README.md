# ubsan — 用纯 MoonBit 实现的 UndefinedBehaviorSanitizer 核心

把 clang/compiler-rt 的 UBSan **运行时与检查库**搬到 MoonBit 上：31 项细粒度检查、
与 compiler-rt 逐字对齐的诊断文本、`UBSAN_OPTIONS` 解析、dedup / recover / halt / trap
语义、抑制文件，以及一个让指针类检查真正成立的 C 风格内存沙箱。

**这不是编译器前端。** clang 的 `-fsanitize=undefined` 由 CodeGen 在 IR 层插桩；
本库提供的是等价的「显式检查操作」API —— 把 `a + b` 写成 `@ubsan.add_int(a, b)`，
报告里的 `file:line:column` 由 `#callsite(autofill(loc))` 自动取自**调用方**源码位置。

```
moon test                              # 190 个测试
moon run cmd/ubsan -- --checks=all     # 29 个演示，触发全部 31 项检查
```

带**目标参数**（注册表坐标或路径）时不跑演示，而是对目标模块做静态审计：

```
moon run cmd/ubsan --target native -- ./my-project
moon run cmd/ubsan --target native -- ./my-project --out reports
```

逐包解析目标的 `.mbt` 文件并打印 `TOOL` 行（QA 工具坐标与版本）和
`MODE	static-audit`：`CANDIDATE` 行列出
除法 `/`、取余 `%`、移位 `<<`/`>>` 候选站点（`CANDIDATES` 为总数），有候选时
退出码 1、有文件解析不全且无候选时退出码 3、否则 0。`--out <dir>` 把报告另存为
`<dir>/LunaSanitizer-<version>_static-audit_<target>.txt`（目录不存在时创建，
stdout 末行输出 `RESULT_FILE` 路径），写文件失败时退出码 5；保存的文件首行同样是
`TOOL` 行。**这只是静态证据**：
MoonBit 没有 UBSan 插桩 pass，MSVC 也没有 UBSan 运行时；动态内存安全证据用
根 CLI 的 `moon run . --target native -- --memcheck ./my-project`。

---

## 真实输出

`moon run cmd/ubsan -- --checks=all` 的开头几条：

```
cmd/ubsan/demos.mbt:12:11: runtime error: signed integer overflow: 2147483647 + 1 cannot be represented in type 'int'
SUMMARY: UndefinedBehaviorSanitizer: signed-integer-overflow cmd/ubsan/demos.mbt:12:11 in demo_signed_overflow
cmd/ubsan/demos.mbt:15:11: runtime error: negation of -2147483648 cannot be represented in type 'int'; cast to an unsigned type to negate this value to itself
cmd/ubsan/demos.mbt:32:13: runtime error: division by zero
cmd/ubsan/demos.mbt:48:13: runtime error: division of -2147483648 by -1 cannot be represented in type 'int'
cmd/ubsan/demos.mbt:58:11: runtime error: shift exponent 32 is too large for 32-bit type 'int'
cmd/ubsan/demos.mbt:66:11: runtime error: left shift of negative value -1
```

`UBSAN_OPTIONS=print_stacktrace=1:report_error_type=1 moon run cmd/ubsan -- --checks=all --only=vptr`：

```
cmd/ubsan/demos.mbt:190:11: runtime error: [vptr] downcast of address 0x10000 which does not point to an object of type 'Derived'
cmd/ubsan/demos.mbt:190:11: note: object is of type 'Base'
    #0 in demo_vptr cmd/ubsan/demos.mbt:186:3
SUMMARY: UndefinedBehaviorSanitizer: vptr cmd/ubsan/demos.mbt:190:11 in demo_vptr
```

结尾的统计（`--checks=all`，共 49 条报告，覆盖全部 31 项检查）：

```
Reports by check:
  alignment: 1
  bool: 1
  builtin: 2
  ...
  vptr: 1
  total: 49
```

默认只开 `undefined` 组：33 条报告、19 种检查。

---

## 31 项检查

| `-fsanitize=` 拼写 | 入口 API |
| --- | --- |
| `signed-integer-overflow` | `add_int` / `sub_int` / `mul_int` / `neg_int` / `div_int` / `rem_int`（及 `int16` / `int64` / `byte` 变体） |
| `unsigned-integer-overflow` | `add_uint` / `sub_uint` / `mul_uint` / `neg_uint`（及 `uint16` / `uint64` / `byte` 变体） |
| `integer-divide-by-zero` | `div_*` / `rem_*` |
| `shift-exponent` | `shl_*` / `shr_*`（指数为负或 ≥ 位宽） |
| `shift-base` | `shl_*`（负数左移、有符号左移溢出） |
| `unsigned-shift-base` | `shl_uint*`（无符号左移溢出） |
| `float-cast-overflow` | `cast_double_to_*` / `cast_float_to_*`（14 个目标类型） |
| `float-divide-by-zero` | `div_float` / `div_double` |
| `implicit-unsigned-integer-truncation` | `implicit_convert` / `assign_*` |
| `implicit-signed-integer-truncation` | `implicit_convert` / `assign_*` |
| `implicit-integer-sign-change` | `implicit_convert` / `assign_*` |
| `implicit-bitfield-conversion` | `assign_bitfield` |
| `null` | `check_pointer` / `load` / `store` / `check_downcast`（地址为 0） |
| `alignment` | 同上（地址未对齐） |
| `object-size` | 同上（访问越出对象边界） |
| `vptr` | `check_downcast`（动态类型不匹配） |
| `array-bounds` | `array_at` |
| `local-bounds` | `array_at(local_bounds=true)` |
| `bool` | `load_bool` / `load(ty_bool)`（读到 0/1 以外的值） |
| `enum` | `load_enum`（读到枚举值列表以外的值） |
| `function` | `call_function`（函数指针类型不匹配） |
| `pointer-overflow` | `ptr_add` / `ptr_sub` / `ptr_index`（6 个分支） |
| `builtin` | `builtin_clz` / `builtin_ctz` / `builtin_clzll` / `builtin_ctzll`（传入 0） |
| `return` | `missing_return` |
| `unreachable` | `builtin_unreachable` |
| `vla-bound` | `vla_bound`（边界 ≤ 0） |
| `nonnull-attribute` | `check_nonnull_arg` |
| `returns-nonnull-attribute` | `check_nonnull_return` |
| `nullability-arg` | `check_nullability_arg` |
| `nullability-assign` | `check_nullability_assign` |
| `nullability-return` | `check_nullability_return` |

`moon run cmd/ubsan -- --list-checks` 可打印全部拼写。

### 检查组

`expand_group` / `CheckSet::parse` 支持 clang 的全部分组：

| 组名 | 成员数 | 说明 |
| --- | --- | --- |
| `undefined` / `undefined-trap` | 19 | 只含真正的 UB |
| `integer` | 8 | 溢出 + 移位 + 除零 + 隐式整数转换 |
| `implicit-conversion` | 4 | 含 bitfield |
| `implicit-integer-conversion` | 3 | 不含 bitfield |
| `implicit-integer-truncation` | 2 | 只含截断 |
| `implicit-integer-arithmetic-value-change` | 2 | 有符号截断 + 符号改变 |
| `nullability` | 3 | `nullability-*` |
| `shift` | 2 | `shift-base` + `shift-exponent` |
| `bounds` | 2 | `array-bounds` + `local-bounds` |
| `default-ub` | 7 | 不需要类型信息的廉价检查 |
| `all` | 31 | 全部 |

`undefined` **刻意排除**了非 UB 的检查：`unsigned-integer-overflow`、
`unsigned-shift-base`、`implicit-*`、`vptr`、`nullability-*`，以及 `local-bounds`
和 `float-divide-by-zero`。注意 `nonnull-attribute` / `returns-nonnull-attribute`
**在** `undefined` 里。

`-` 前缀表示关闭，最后一次提及生效：

```moonbit
CheckSet::parse("undefined,-null")        // undefined 去掉 null
CheckSet::parse("all,-integer,vptr")      // 全开，关掉 integer 组，再单独打开 vptr
CheckSet::parse("shift,-shift-base")      // 只剩 shift-exponent
```

---

## `UBSAN_OPTIONS`

冒号分隔的 `key=value`，与 compiler-rt 一致。未识别的 key 不报错，而是收集到
`unknown_flags`（对应 compiler-rt 的 "unknown flag" 警告）。

| key | 默认 | 作用 |
| --- | --- | --- |
| `halt_on_error` | `0` | 首条报告后终止 |
| `print_stacktrace` | `0` | 打印 instrumentation frame 栈 |
| `print_summary` | `1` | 打印 `SUMMARY:` 行 |
| `report_error_type` | `0` | 在 `runtime error:` 后加 `[check-name]` |
| `silence_unsigned_overflow` | `0` | 静默 `unsigned-integer-overflow` |
| `symbolize` | `1` | 见下方「平台差异」 |
| `dedup` | `1` | 同一 `check@file:line:col` 只报告一次 |
| `log_path` | 空 | 报告写入文件而非 stderr |
| `suppressions` | 空 | 抑制文件路径 |
| `strip_path_components` | `0` | 正数去掉前 N 段路径，负数只保留后 N 段 |
| `ignore_overflow_pattern` | 空 | 见下方「平台差异」 |

布尔值接受 `1` / `true` / `yes` / `on`（大小写不敏感），其余一律为假。

```bash
UBSAN_OPTIONS=halt_on_error=1 moon run cmd/ubsan -- --checks=all   # 退出码 1
UBSAN_OPTIONS=print_summary=0:strip_path_components=2 moon run cmd/ubsan
UBSAN_OPTIONS=log_path=ubsan.log moon run cmd/ubsan -- --checks=all  # 99 行
UBSAN_OPTIONS=suppressions=demo.supp moon run cmd/ubsan -- --checks=all  # 49 → 43
UBSAN_OPTIONS=silence_unsigned_overflow=1 moon run cmd/ubsan -- --checks=unsigned-integer-overflow  # 0
```

`dedup` 只压制输出，不丢计数：`Runtime::hits_at(kind, loc)` 返回该位置被命中的总次数
（含首次），`Runtime::count_of(kind)` 返回**已报告**的次数。

### 抑制文件

每行 `check-name:pattern`，`#` 注释与空行忽略。pattern 不含 `*` 时是子串匹配，
含 `*` 时是首尾锚定的通配匹配；同时尝试匹配文件名和当前函数名。

```
# demo.supp
signed-integer-overflow:demos.mbt
null:*
```

malformed 行（没有冒号）会进入 `unknown_flags`，不会中断解析。

---

## 内存沙箱

MoonBit 没有裸指针，所以 `memory` 包实现了一个真实的 C 风格地址空间：每个对象有
base、size、alignment、声明类型、可选动态类型，以及**后备字节**。`load` / `store`
真的按小端读写这些字节，不是只查元数据的 mock。

```moonbit
let space = @ubsan.AddressSpace::new()
let base = space.alloc_array(@ubsan.ty_int, 4)     // 声明类型是 'int [4]'

let _ = @ubsan.array_at(base, @ubsan.ty_int, 4, 4, space~)
// index 4 out of bounds for type 'int [4]'

let _ = @ubsan.load_int(base + 16UL, space~)
// reference binding to address 0x10010 which does not point to an object of type 'int'

let b = space.alloc(@ubsan.ty_bool)
let _ = space.write_bytes(b, 1, 2UL)
let _ = @ubsan.load_bool(b, space~)
// load of value 2, which is not a valid value for type 'bool'
```

`alloc(ty, align~=0, dynamic_ty~=None)`、`alloc_array(elem, count)`、`free(addr)`、
`find(addr)`、`find_base(addr)`、`set_dynamic_ty(addr, ty)`、`read_bytes(addr, n)`、
`write_bytes(addr, n, value)`、`reset()`。`default_space` 是进程级默认沙箱，
所有指针类 API 的 `space~` 默认指向它。

`check_pointer` / `load` / `store` 的 `tck~` 选择诊断前缀：`ReferenceBinding`（默认）、
`MemberAccess`、`MemberCall`、`ConstructorCall`、`DowncastPointer`、`DowncastReference`、
`Upcast`、`UpcastToVirtualBase`、`NonnullAssign`。其中只有四种 cast 会归类到 `vptr`，
其余按 null / alignment / object-size 分支判定。

`vptr` 检查靠 `dynamic_ty`：

```moonbit
let base_ty = @ubsan.TypeInfo::structure("Base")
let derived = @ubsan.TypeInfo::structure("Derived")
let p = space.alloc(base_ty, dynamic_ty=Some(base_ty))
let _ = @ubsan.check_downcast(p, derived, space~)
// downcast of address 0x10000 which does not point to an object of type 'Derived'
// note: object is of type 'Base'
```

---

## 在自己的代码里使用

```moonbit
let rt = @ubsan.Runtime::new(
  @ubsan.Options::parse("print_stacktrace=1:report_error_type=1"),
  @ubsan.CheckSet::parse("undefined,-null"),
)
rt.set_sink(@ubsan.Sink::Memory([]))     // 或 Stderr / Custom(fn(line) { ... })
rt.set_on_halt(fn(code) { ... })         // 替换默认的 @env.exit

rt.push_frame(@ubsan.Frame::make("my_func", loc))
let sum = @ubsan.add_int(2147483647, 1, rt~)   // loc 自动取自本行
rt.pop_frame()

let lines = rt.captured_lines()
```

不传 `rt~` 时使用 `@ubsan.global`，它由 `UBSAN_OPTIONS` 环境变量构造，默认开
`undefined` 组。

`Runtime::enabled(kind)` 让调用方跳过那些注定被过滤掉的工作。
`Runtime::reset()` 清空 dedup / 计数 / frame 栈，便于测试复用。

### 报告流程

`Runtime::report` 的顺序与 compiler-rt 一致：

```
已 halt → 检查未启用 → strip_path_components → trap（直接终止，不出报告）
→ silence_unsigned_overflow → 抑制匹配 → dedup → 输出报告 → 计数
→ halt_on_error 或 no_recover 命中则终止
```

`Options::no_recover` 与 `Options::trap` 对应编译期的 `-fno-sanitize-recover=` 和
`-fsanitize-trap=`，由嵌入方设置（`UBSAN_OPTIONS` 不会改它们）。

---

## 与 clang / compiler-rt 的平台差异

这些是 MoonBit 平台能力造成的**真实偏差**，不是遗漏：

1. **浮点转整数的 recover 值。** 判定条件与 compiler-rt 完全一致
   （`min - 1 < v < max + 1`，NaN 一律越界）。但 MoonBit/wasm 用饱和转换
   （NaN → 0，±inf → INT_MAX/INT_MIN），x86 的 `cvttsd2si` 给的是 INT_MIN。
   报告文本相同，recover 模式下返回的值不同。

2. **移位按操作数自身宽度判定。** C 会先做整型提升（`char`/`short` → `int`），
   所以 clang 认为 `shl` 的合法指数上限是 32；MoonBit 不做提升，本库按自身宽度
   判定（`shl_byte` 上限 8）。窄类型上的行为与 clang 不同。

3. **整数除零无法 recover。** wasm 的整数除零是不可捕获的 trap，所以 `div_*` /
   `rem_*` 先检查、发报告，然后 `raise UbsanTrap`。C 在这里是 SIGFPE，同样无法继续。
   `INT_MIN / -1` 走同一条路径。

4. **指针地址来自沙箱。** 不是进程真实地址，`free` 后的对象会被标记为不可访问。

5. **没有运行时 backtrace。** `print_stacktrace=1` 打印的是显式维护的 `Frame` 栈，
   需要调用方 `push_frame` / `pop_frame`。栈为空时输出 `#0 in <unknown> <loc>`。

6. **`log_path` 不追加 `.pid`。** MoonBit 不暴露进程号。另外 `UBSAN_OPTIONS` 用
   `:` 分隔，Windows 绝对路径 `D:/...` 会被截断 —— 请用相对路径。

7. **`symbolize` 只被解析和保存。** frame 本身就带函数名和源码位置，且 MoonBit
   没有可调用的外部符号化器。

8. **`ignore_overflow_pattern` 只被解析和保存。** clang 靠匹配周围的
   `if (a + b < a)` IR 来识别这些惯用法，运行时看不到这个上下文。
   在本库里请改用抑制文件。

9. **`-fsanitize=vptr` 的完整 C++ 语义。** 只建模了「对象的动态类型 vs 目标类型」，
   没有 vtable 布局、虚基类偏移或 `dynamic_cast` 的完整规则。

---

## 项目结构

```
moon.mod                  preferred_target = "wasm"（cmd/ubsan 用到 async/fs）
ubsan.mbt                 门面：pub using 重导出 runtime + memory 的词汇表
arith.mbt                 加减乘除余、取负（8/16/32/64 位，有/无符号）
overflow.mbt              溢出判定谓词
shift.mbt                 左移右移
float.mbt                 浮点→整数转换、浮点除零
convert.mbt               隐式转换与位域赋值
pointer.mbt               指针类检查（null/alignment/object-size/vptr/bounds/overflow）
misc.mbt                  builtin、return、unreachable、vla、nonnull、nullability
runtime/
  kinds.mbt               CheckKind、检查组展开、CheckSet
  options.mbt             UBSAN_OPTIONS、抑制文件、glob 匹配
  loc.mbt                 Loc、SourceLoc 解析、strip_path_components
  diag.mbt                Check / IntOp / ShiftIssue / TypeCheckKind / Frame、诊断文本
  types.mbt               TypeInfo / TypeKind / Value
  runtime.mbt             Runtime、Sink、报告流程、dedup、计数
memory/memory.mbt         C 风格地址空间
cmd/ubsan/                CLI：29 个演示 + 选项处理
demo.supp                 抑制文件示例
```

## 测试

190 个 whitebox 测试，`moon check` 零错误零警告。

| 文件 | 数量 | 覆盖 |
| --- | --- | --- |
| `arith_wbtest.mbt` | 21 | 各宽度算术的触发与干净用例、报告文本 |
| `overflow_wbtest.mbt` | 4 | **与 BigInt 精确算术对拍 36,780 次**（边界 + 每类型每运算 1500 随机） |
| `float_wbtest.mbt` | 14 | 14 个转换目标的范围边界、NaN/inf、浮点除零 |
| `convert_wbtest.mbt` | 12 | 截断 / 符号改变 / 位域，含不触发的情形 |
| `pointer_wbtest.mbt` | 31 | 沙箱上的 null/对齐/对象大小/bounds/vptr/overflow 全分支 |
| `misc_wbtest.mbt` | 10 | builtin、return、unreachable、vla、nonnull、nullability |
| `runtime/diag_wbtest.mbt` | 24 | **全部 26 个 Check 变体**的 kind 归类与逐字诊断文本 |
| `runtime/kinds_wbtest.mbt` | 20 | 31 项检查、所有组成员、`-` 取反与最后生效 |
| `runtime/options_wbtest.mbt` | 22 | 默认值、布尔拼写、路径、未知 flag、抑制、glob |
| `runtime/runtime_wbtest.mbt` | 20 | 报告文本、SUMMARY、dedup、halt/no_recover/trap、栈、reset |
| `runtime/loc_wbtest.mbt` | 12 | `SourceLoc` 解析（含 Windows 盘符与连字符目录）、路径裁剪 |

```bash
moon fmt && moon check && moon test
moon run cmd/ubsan -- --checks=all
```

## License

Apache-2.0