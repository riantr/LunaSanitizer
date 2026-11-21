# LunaFlow analysis report — asan/asan@0.1.0

> Trace-driven (dynamic-first) control-flow, data-flow, value-range and slicing analysis for a mooncakes.io module.

## 1. Acquisition and version pinning

| Item | Value |
| --- | --- |
| Requested coordinate | `asan/asan` |
| Resolved version | `0.1.0` |
| Pinning strategy | explicit local directory; no registry resolution performed |
| Source root | `.` |
| Declared target | `wasm` |
| Direct dependencies | (none) |

## 2. Ingestion statistics

| Metric | Value |
| --- | --- |
| Source files parsed | 24 |
| Functions extracted | 592 |
| Statements understood | 4150 |
| Statements unsupported | 1064 |
| Frontend coverage | 79.5% |
| Parse issues | 25 |
| CFG functions | 438 of 592 — the first 438 in file order; 154 functions had no CFG and can carry no CFG finding |
| Trace events | 4838 |
| Interpreted steps | 267 |
| Observed functions | 150 |
| Wall time (analyzer) | 105 ms |
| Selected level | L1 |

## 3. Proof-strength levels and funnel

The same program is analyzed at three proof strengths. Levels are cumulative: L2 adds abstract interpretation on top of L1, L3 adds contract verification on top of the escalated functions. `--funnel` runs all three and reports what each level adds.

### 3.1 Level definitions

| Level | Name | Engine | Input model | Result strength |
| --- | --- | --- | --- | --- |
| L1 | Interpreter | concrete execution on the formal interpreter | concrete boundary values (`--trials`) | observed facts; may miss unexecuted inputs and paths |
| L2 | Value | abstract interpretation over a value-set / interval domain | whole input sets (`Int` intervals, `Bool`/`String` sets, array length intervals) | exhaustive over the abstract state; may-taint and may-range alarms (false positives possible) |
| L3 | Proof-by-contract | WP-style weakest-precondition VC generation + interval decision | ACSL-style `//@ requires` / `//@ ensures` specs | `proved` / `failed` / `unknown` per verification condition; specs are mandatory |

### 3.2 Funnel

_Funnel not requested._ Run with `--funnel` (or `--level 2` / `--level 3`) to add the stronger levels.

## 4. Control-flow analysis

CFG nodes are built from the parsed statement tree; execution paths come from the concrete-execution trace engine. Dead/unreachable detection is static; path coverage and budget findings are dynamic. See `docs/design.md` §5 for the mapping rules.

### 4.1 CFG diagrams (top 8 by cyclomatic complexity)

#### `Runtime::do_leak_check` (lsan.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Runtime::do_leak_check"]):::entryNode
  n1(["exit"]):::exitNode
  n2["ensure_init()"]:::stmtNode
  n3["let empty : LeakReport = { leaks :[], total_bytes : 0, direct_bytes : 0, indirect_bytes..."]:::stmtNode
  n4{"if (self.lsan_is_turned_off() &#124;&#124; (self.lsan_ignore_interceptors #gt; 0))"}:::branchNode
  n5["self.last_leak_report = Some(empty)"]:::stmtNode
  n6["return empty"]:::stmtNode
  n7("merge"):::mergeNode
  n8["let reachable : Map[Int64, Unit] = Map::new()"]:::stmtNode
  n9["let counts : Map[Int64, Int32] = Map::new()"]:::stmtNode
  n10["let worklist : Array[Int64] =[]"]:::stmtNode
  n11{{"for root in self.collect_roots()"}}:::loopNode
  n12["self.scan_for_pointers( root.beg, root.size, reachable, worklist, counts, - 1 L,"]:::stmtNode
  n13[""]:::stmtNode
  n14("after-loop"):::mergeNode
  n15["let mut i = 0"]:::stmtNode
  n16{{"while (i #lt; worklist.length())"}}:::loopNode
  n17["let base = worklist[i]"]:::stmtNode
  n18["unsupported: match"]:::stmtNode
  n19["i = i + 1"]:::stmtNode
  n20("after-loop"):::mergeNode
  n21["let leaked : Array[Chunk] =[]"]:::stmtNode
  n22{{"for _, chunk in self.chunks"}}:::loopNode
  n23{"if chunk.state"}:::branchNode
  n24("merge"):::mergeNode
  n25[""]:::stmtNode
  n26["{ leaked.push(chunk)}"]:::stmtNode
  n27("after-loop"):::mergeNode
  n28["let indirect : Map[Int64, Unit] = Map::new()"]:::stmtNode
  n29["let leak_set : Map[Int64, Unit] = Map::new()"]:::stmtNode
  n30{{"for chunk in leaked"}}:::loopNode
  n31["leak_set[chunk.user_beg] =()"]:::stmtNode
  n32("after-loop"):::mergeNode
  n33{{"for chunk in leaked"}}:::loopNode
  n34["let mut addr = round_up_to(chunk.user_beg, LSAN_PTR_SIZE)"]:::stmtNode
  n35["let end = chunk.user_beg + chunk.user_size - LSAN_PTR_SIZE"]:::stmtNode
  n36{{"while (addr #lt;= end)"}}:::loopNode
  n37["let value = self.mem.read(addr, 8)"]:::stmtNode
  n38{"if (value #gt; 0)"}:::branchNode
  n39["unsupported: match"]:::stmtNode
  n40("merge"):::mergeNode
  n41["addr = addr + LSAN_PTR_SIZE"]:::stmtNode
  n42("after-loop"):::mergeNode
  n43("after-loop"):::mergeNode
  n44["let records : Array[LeakRecord] =[]"]:::stmtNode
  n45["let mut total = 0"]:::stmtNode
  n46["let mut direct_bytes = 0"]:::stmtNode
  n47["let mut indirect_bytes = 0"]:::stmtNode
  n48["let mut suppressed_bytes = 0"]:::stmtNode
  n49{{"for chunk in leaked"}}:::loopNode
  n50{"if self.leak_is_suppressed(chunk.alloc_stack)"}:::branchNode
  n51["suppressed_bytes = suppressed_bytes + chunk.user_size.to_int()"]:::stmtNode
  n52["continue"]:::stmtNode
  n53("merge"):::mergeNode
  n54["let is_direct = ! indirect.contains(chunk.user_beg)"]:::stmtNode
  n55["let size = chunk.user_size.to_int()"]:::stmtNode
  n56["total = total + size"]:::stmtNode
  n57{"if is_direct"}:::branchNode
  n58["direct_bytes = direct_bytes + size"]:::stmtNode
  n59["indirect_bytes = indirect_bytes + size"]:::stmtNode
  n60("merge"):::mergeNode
  n61["records.push({ addr : chunk.user_beg, size, direct : is_direct, stack : chunk.alloc_sta..."]:::stmtNode
  n62("after-loop"):::mergeNode
  n63["records.sort_by((a, b) =#gt; { if a.direct != b.direct { if a.direct { - 1} else { 1}} ..."]:::stmtNode
  n64[""]:::stmtNode
  n65{"if ((self.options.lsan_max_leaks #gt; 0) && (records.length() #gt; self.options.lsan_ma..."}:::branchNode
  n66{{"while (records.length() #gt; self.options.lsan_max_leaks)"}}:::loopNode
  n67["ignore(records.pop())"]:::stmtNode
  n68("after-loop"):::mergeNode
  n69("merge"):::mergeNode
  n70["let text = self.render_leak_report( records, total, direct_bytes, indirect_bytes, suppr..."]:::stmtNode
  n71["let report : LeakReport = { leaks : records, total_bytes : total, direct_bytes, indirec..."]:::stmtNode
  n72["self.last_leak_report = Some(report)"]:::stmtNode
  n73["self.stats.n_leaks = self.stats.n_leaks + records.length().to_int64()"]:::stmtNode
  n74{"if (records.length() #gt; 0)"}:::branchNode
  n75["self.emit(text)"]:::stmtNode
  n76{"if self.options.halt_on_error"}:::branchNode
  n77["let kind = if direct_bytes #gt; 0 { DirectLeak} else { IndirectLeak}"]:::stmtNode
  n78["self.report_error(kind, records[0].addr, records[0].size, Unknown, extra =[ /{total} by..."]:::stmtNode
  n79("merge"):::mergeNode
  n80("merge"):::mergeNode
  n81["report"]:::stmtNode
  n0 --> n2
  n2 --> n3
  n3 --> n4
  n5 --> n6
  n6 --> n1
  n4 -->|true| n5
  n4 -->|false| n7
  n7 --> n8
  n8 --> n9
  n9 --> n10
  n10 --> n11
  n12 --> n13
  n11 -->|true| n12
  n13 -.->|back| n11
  n11 -->|false| n14
  n14 --> n15
  n15 --> n16
  n17 --> n18
  n18 --> n19
  n16 -->|true| n17
  n19 -.->|back| n16
  n16 -->|false| n20
  n20 --> n21
  n21 --> n22
  n23 -->|true| n24
  n23 -->|false| n24
  n24 --> n25
  n25 --> n26
  n22 -->|true| n23
  n26 -.->|back| n22
  n22 -->|false| n27
  n27 --> n28
  n28 --> n29
  n29 --> n30
  n30 -->|true| n31
  n31 -.->|back| n30
  n30 -->|false| n32
  n32 --> n33
  n34 --> n35
  n35 --> n36
  n37 --> n38
  n38 -->|true| n39
  n39 --> n40
  n38 -->|false| n40
  n40 --> n41
  n36 -->|true| n37
  n41 -.->|back| n36
  n36 -->|false| n42
  n33 -->|true| n34
  n33 -.->|back| n33
  n33 -->|false| n43
  n43 --> n44
  n44 --> n45
  n45 --> n46
  n46 --> n47
  n47 --> n48
  n48 --> n49
  n51 --> n52
  n50 -->|true| n51
  n50 -->|false| n53
  n53 --> n54
  n54 --> n55
  n55 --> n56
  n56 --> n57
  n57 -->|true| n58
  n57 -->|false| n59
  n58 --> n60
  n59 --> n60
  n60 --> n61
  n49 -->|true| n50
  n61 -.->|back| n49
  n49 -->|false| n62
  n62 --> n63
  n63 --> n64
  n64 --> n65
  n66 -->|true| n67
  n67 -.->|back| n66
  n66 -->|false| n68
  n65 -->|true| n66
  n68 --> n69
  n65 -->|false| n69
  n69 --> n70
  n70 --> n71
  n71 --> n72
  n72 --> n73
  n73 --> n74
  n75 --> n76
  n77 --> n78
  n76 -->|true| n77
  n78 --> n79
  n76 -->|false| n79
  n74 -->|true| n75
  n79 --> n80
  n74 -->|false| n80
  n80 --> n81
  n81 --> n1
```

#### `Runtime::stack_allocate` (stack.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Runtime::stack_allocate"]):::entryNode
  n1(["exit"]):::exitNode
  n2["ensure_init()"]:::stmtNode
  n3["let tid = self.current_tid()"]:::stmtNode
  n4["let mut use_fake = self.options.detect_stack_use_after_return"]:::stmtNode
  n5["let mut payload = 0 L"]:::stmtNode
  n6{{"for _, size in locals"}}:::loopNode
  n7{"if (size #lt; 0)"}:::branchNode
  n8["self.report_error(NegativeSizeParam, 0 L, size.to_int("]:::stmtNode
  n9[""]:::stmtNode
  n10[", Unknown"]:::stmtNode
  n11[""]:::stmtNode
  n12("merge"):::mergeNode
  n13["payload = payload + round_up_to(size, 8 L"]:::stmtNode
  n14[""]:::stmtNode
  n15["+ STACK_MID_RZ"]:::stmtNode
  n16("after-loop"):::mergeNode
  n17["let total = STACK_LEFT_RZ + payload + STACK_RIGHT_RZ"]:::stmtNode
  n18["let mut base = 0 L"]:::stmtNode
  n19{"if use_fake"}:::branchNode
  n20["base = self.fake_stack_take(tid, total)"]:::stmtNode
  n21{"if (base == 0)"}:::branchNode
  n22["use_fake = false"]:::stmtNode
  n23("merge"):::mergeNode
  n24("merge"):::mergeNode
  n25{"if !use_fake"}:::branchNode
  n26["base = round_up_to(self.next_stack_region, 32 L"]:::stmtNode
  n27[""]:::stmtNode
  n28["self.next_stack_region = base + round_up_to(total, 32 L"]:::stmtNode
  n29[""]:::stmtNode
  n30("merge"):::mergeNode
  n31["self.mem.map_region(base, total)"]:::stmtNode
  n32["let frame : StackFrameDesc = { base, size : total, function, file, line, tid, locals :[..."]:::stmtNode
  n33{"if self.options.poison_stack"}:::branchNode
  n34["self.shadow.fast_poison(base, total, STACK_LEFT_REDZONE_MAGIC)"]:::stmtNode
  n35["self.shadow.poison_region(base, STACK_LEFT_RZ, STACK_LEFT_REDZONE_MAGIC)"]:::stmtNode
  n36("merge"):::mergeNode
  n37["let mut cursor = base + STACK_LEFT_RZ"]:::stmtNode
  n38["let last = locals.length() - 1"]:::stmtNode
  n39["let mut index = 0"]:::stmtNode
  n40{{"for name, size in locals"}}:::loopNode
  n41["let rounded = round_up_to(size, 8 L"]:::stmtNode
  n42[""]:::stmtNode
  n43["frame.locals.push({ name, beg : cursor, size, in_scope : true,})"]:::stmtNode
  n44{"if self.options.poison_stack"}:::branchNode
  n45["self.shadow.unpoison_region(cursor, size)"]:::stmtNode
  n46{"if (rounded #gt; size)"}:::branchNode
  n47["self.shadow.poison_region( cursor + size, rounded - size, STACK_PARTIAL_REDZONE_MAGIC,)"]:::stmtNode
  n48("merge"):::mergeNode
  n49["let magic = if index == last { STACK_RIGHT_REDZONE_MAGIC} else { STACK_MID_REDZONE_MAGIC}"]:::stmtNode
  n50["self.shadow.poison_region(cursor + rounded, STACK_MID_RZ, magic)"]:::stmtNode
  n51("merge"):::mergeNode
  n52["cursor = cursor + rounded + STACK_MID_RZ"]:::stmtNode
  n53["index = index + 1"]:::stmtNode
  n54("after-loop"):::mergeNode
  n55{"if (self.options.poison_stack && (locals.length() == 0))"}:::branchNode
  n56["self.shadow.poison_region(cursor, STACK_RIGHT_RZ, STACK_RIGHT_REDZONE_MAGIC)"]:::stmtNode
  n57("merge"):::mergeNode
  n58["self.stack_frames.set(base, frame)"]:::stmtNode
  n59["self.frames_dirty = true"]:::stmtNode
  n60["self.stats.n_stack_frames = self.stats.n_stack_frames + 1 L"]:::stmtNode
  n61{"if use_fake"}:::branchNode
  n62["unsupported: match"]:::stmtNode
  n63("merge"):::mergeNode
  n64["frame"]:::stmtNode
  n0 --> n2
  n2 --> n3
  n3 --> n4
  n4 --> n5
  n5 --> n6
  n8 --> n9
  n9 --> n10
  n10 --> n11
  n7 -->|true| n8
  n11 --> n12
  n7 -->|false| n12
  n12 --> n13
  n13 --> n14
  n14 --> n15
  n6 -->|true| n7
  n15 -.->|back| n6
  n6 -->|false| n16
  n16 --> n17
  n17 --> n18
  n18 --> n19
  n20 --> n21
  n21 -->|true| n22
  n22 --> n23
  n21 -->|false| n23
  n19 -->|true| n20
  n23 --> n24
  n19 -->|false| n24
  n24 --> n25
  n26 --> n27
  n27 --> n28
  n28 --> n29
  n25 -->|true| n26
  n29 --> n30
  n25 -->|false| n30
  n30 --> n31
  n31 --> n32
  n32 --> n33
  n34 --> n35
  n33 -->|true| n34
  n35 --> n36
  n33 -->|false| n36
  n36 --> n37
  n37 --> n38
  n38 --> n39
  n39 --> n40
  n41 --> n42
  n42 --> n43
  n43 --> n44
  n45 --> n46
  n46 -->|true| n47
  n47 --> n48
  n46 -->|false| n48
  n48 --> n49
  n49 --> n50
  n44 -->|true| n45
  n50 --> n51
  n44 -->|false| n51
  n51 --> n52
  n52 --> n53
  n40 -->|true| n41
  n53 -.->|back| n40
  n40 -->|false| n54
  n54 --> n55
  n55 -->|true| n56
  n56 --> n57
  n55 -->|false| n57
  n57 --> n58
  n58 --> n59
  n59 --> n60
  n60 --> n61
  n61 -->|true| n62
  n62 --> n63
  n61 -->|false| n63
  n63 --> n64
  n64 --> n1
```

#### `Runtime::collect_roots` (lsan.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Runtime::collect_roots"]):::entryNode
  n1(["exit"]):::exitNode
  n2["let roots : Array[RootRegion] =[]"]:::stmtNode
  n3{"if self.options.lsan_use_stacks"}:::branchNode
  n4{{"for _, frame in self.stack_frames"}}:::loopNode
  n5{"if !frame.returned"}:::branchNode
  n6["roots.push({ name : frame.function, beg : frame.base, size : frame.size, kind : Stack,})"]:::stmtNode
  n7("merge"):::mergeNode
  n8("after-loop"):::mergeNode
  n9{{"for _, fs in self.fake_stacks"}}:::loopNode
  n10["roots.push({ name : fake stack, beg : fs.base, size : 1 L #lt;#lt; fs.size_log, kind : ..."]:::stmtNode
  n11("after-loop"):::mergeNode
  n12{"if @nativemem.available()"}:::branchNode
  n13["let lo = @nativemem.stack_lo()"]:::stmtNode
  n14["let hi = @nativemem.stack_hi()"]:::stmtNode
  n15["let sp = @nativemem.sp()"]:::stmtNode
  n16{"if (((hi #gt; lo) && (sp #gt;= lo)) && (sp #lt; hi))"}:::branchNode
  n17["roots.push({ name : thread stack, beg : sp, size : hi - sp, kind : Stack,})"]:::stmtNode
  n18("merge"):::mergeNode
  n19("merge"):::mergeNode
  n20("merge"):::mergeNode
  n21{"if self.options.lsan_use_globals"}:::branchNode
  n22{{"for _, g in self.globals"}}:::loopNode
  n23{"if g.registered"}:::branchNode
  n24["roots.push({ name : g.name, beg : g.beg, size : g.size, kind : Globals,})"]:::stmtNode
  n25("merge"):::mergeNode
  n26("after-loop"):::mergeNode
  n27("merge"):::mergeNode
  n28{{"for region in self.lsan_roots"}}:::loopNode
  n29["roots.push(region)"]:::stmtNode
  n30("after-loop"):::mergeNode
  n31["roots"]:::stmtNode
  n0 --> n2
  n2 --> n3
  n5 -->|true| n6
  n6 --> n7
  n5 -->|false| n7
  n4 -->|true| n5
  n6 -.->|back| n4
  n4 -->|false| n8
  n8 --> n9
  n9 -->|true| n10
  n10 -.->|back| n9
  n9 -->|false| n11
  n11 --> n12
  n13 --> n14
  n14 --> n15
  n15 --> n16
  n16 -->|true| n17
  n17 --> n18
  n16 -->|false| n18
  n12 -->|true| n13
  n18 --> n19
  n12 -->|false| n19
  n3 -->|true| n4
  n19 --> n20
  n3 -->|false| n20
  n20 --> n21
  n23 -->|true| n24
  n24 --> n25
  n23 -->|false| n25
  n22 -->|true| n23
  n24 -.->|back| n22
  n22 -->|false| n26
  n21 -->|true| n22
  n26 --> n27
  n21 -->|false| n27
  n27 --> n28
  n28 -->|true| n29
  n29 -.->|back| n28
  n28 -->|false| n30
  n30 --> n31
  n31 --> n1
```

#### `Runtime::allocate` (allocator.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Runtime::allocate"]):::entryNode
  n1(["exit"]):::exitNode
  n2["ensure_init()"]:::stmtNode
  n3{"if (user_size #lt; 0)"}:::branchNode
  n4["self.report_error(InvalidAllocationSize, 0 L, 0, Unknown, extra =[ requested allocation..."]:::stmtNode
  n5[""]:::stmtNode
  n6[""]:::stmtNode
  n7["return unmodelled expression"]:::stmtNode
  n8("merge"):::mergeNode
  n9["let cookie = if array_cookie && self.options.poison_array_cookie { ARRAY_COOKIE_SIZE} e..."]:::stmtNode
  n10["let payload = user_size + cookie"]:::stmtNode
  n11{"if (payload #gt; MAX_ALLOWED_MALLOC_SIZE)"}:::branchNode
  n12{"if self.options.allocator_may_return_null"}:::branchNode
  n13["return unmodelled expression"]:::stmtNode
  n14("merge"):::mergeNode
  n15["self.report_error(InvalidAllocationSize, 0 L, 0, Unknown, extra =[ requested allocation..."]:::stmtNode
  n16[""]:::stmtNode
  n17[""]:::stmtNode
  n18["return unmodelled expression"]:::stmtNode
  n19("merge"):::mergeNode
  n20{"if (alignment #lt;= 0)"}:::branchNode
  n21("merge"):::mergeNode
  n22[""]:::stmtNode
  n23[""]:::stmtNode
  n24["!= 0 L { self.report_error(InvalidAlignedAlloc, 0 L, 0, Unknown, extra =[ alignment /{a..."]:::stmtNode
  n25["let class_id = size_class_id(payload)"]:::stmtNode
  n26["let rounded = if class_id #gt; 0 { size_class_capacity(class_id)} else { round_up_to(pa..."]:::stmtNode
  n27["let rz = self.compute_redzone(user_size)"]:::stmtNode
  n28["let align = if alignment #gt; 16 L { alignment} else { 16 L}"]:::stmtNode
  n29["let pad = if align #gt; 16 L { align} else { 0 L}"]:::stmtNode
  n30["let total = rz + cookie + rounded + rz + pad"]:::stmtNode
  n31["let beg = self.take_region(class_id, total, alignment)"]:::stmtNode
  n32{"if (beg == 0)"}:::branchNode
  n33{"if self.options.allocator_may_return_null"}:::branchNode
  n34["return unmodelled expression"]:::stmtNode
  n35("merge"):::mergeNode
  n36["self.report_error(OutOfMemory, 0 L, 0, Unknown, extra =[ allocator is out of memory try..."]:::stmtNode
  n37[""]:::stmtNode
  n38[""]:::stmtNode
  n39["return unmodelled expression"]:::stmtNode
  n40("merge"):::mergeNode
  n41["let user_beg = round_up_to(beg + rz + cookie, align)"]:::stmtNode
  n42["let left_rz = user_beg - beg - cookie"]:::stmtNode
  n43["self.mem.map_region(beg, total)"]:::stmtNode
  n44["let chunk : Chunk = { alloc_beg : beg, user_beg, user_size, rounded_size : rounded - co..."]:::stmtNode
  n45["self.chunks.set(beg, chunk)"]:::stmtNode
  n46["self.user_index.set(user_beg, beg)"]:::stmtNode
  n47["self.chunks_dirty = true"]:::stmtNode
  n48{"if self.options.poison_heap"}:::branchNode
  n49["self.shadow.fast_poison(beg, total, HEAP_LEFT_REDZONE_MAGIC)"]:::stmtNode
  n50("merge"):::mergeNode
  n51["self.poison_chunk_redzones(chunk)"]:::stmtNode
  n52{"if zeroed"}:::branchNode
  n53["self.mem.fill(user_beg, user_size, 0)"]:::stmtNode
  n54{"if (self.options.max_malloc_fill_size #gt; 0)"}:::branchNode
  n55["let fill_len = if user_size #lt; self.options.max_malloc_fill_size.to_int64() { user_si..."]:::stmtNode
  n56["self.mem.fill(user_beg, fill_len, self.options.malloc_fill_byte)"]:::stmtNode
  n57("merge"):::mergeNode
  n58("merge"):::mergeNode
  n59["self.stats.n_malloc = self.stats.n_malloc + 1 L"]:::stmtNode
  n60["unsupported: match"]:::stmtNode
  n61["self.stats.live_bytes = self.stats.live_bytes + user_size"]:::stmtNode
  n62["self.stats.total_allocated_bytes = self.stats.total_allocated_bytes + user_size"]:::stmtNode
  n63{"if (self.stats.live_bytes #gt; self.stats.peak_live_bytes)"}:::branchNode
  n64["self.stats.peak_live_bytes = self.stats.live_bytes"]:::stmtNode
  n65("merge"):::mergeNode
  n66["user_beg"]:::stmtNode
  n0 --> n2
  n2 --> n3
  n4 --> n5
  n5 --> n6
  n6 --> n7
  n7 --> n1
  n3 -->|true| n4
  n3 -->|false| n8
  n8 --> n9
  n9 --> n10
  n10 --> n11
  n13 --> n1
  n12 -->|true| n13
  n12 -->|false| n14
  n14 --> n15
  n15 --> n16
  n16 --> n17
  n17 --> n18
  n18 --> n1
  n11 -->|true| n12
  n11 -->|false| n19
  n19 --> n20
  n20 -->|true| n21
  n20 -->|false| n21
  n21 --> n22
  n22 --> n23
  n23 --> n24
  n24 --> n25
  n25 --> n26
  n26 --> n27
  n27 --> n28
  n28 --> n29
  n29 --> n30
  n30 --> n31
  n31 --> n32
  n34 --> n1
  n33 -->|true| n34
  n33 -->|false| n35
  n35 --> n36
  n36 --> n37
  n37 --> n38
  n38 --> n39
  n39 --> n1
  n32 -->|true| n33
  n32 -->|false| n40
  n40 --> n41
  n41 --> n42
  n42 --> n43
  n43 --> n44
  n44 --> n45
  n45 --> n46
  n46 --> n47
  n47 --> n48
  n48 -->|true| n49
  n49 --> n50
  n48 -->|false| n50
  n50 --> n51
  n51 --> n52
  n55 --> n56
  n54 -->|true| n55
  n56 --> n57
  n54 -->|false| n57
  n52 -->|true| n53
  n52 -->|false| n54
  n53 --> n58
  n57 --> n58
  n58 --> n59
  n59 --> n60
  n60 --> n61
  n61 --> n62
  n62 --> n63
  n63 -->|true| n64
  n64 --> n65
  n63 -->|false| n65
  n65 --> n66
  n66 --> n1
```

#### `parse_int` (options.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry parse_int"]):::entryNode
  n1(["exit"]):::exitNode
  n2["let trimmed = text.trim()"]:::stmtNode
  n3{"if (trimmed == #quot;#quot;)"}:::branchNode
  n4["return None"]:::stmtNode
  n5("merge"):::mergeNode
  n6["let mut value = 0 L"]:::stmtNode
  n7["let mut negative = false"]:::stmtNode
  n8["let mut i = 0"]:::stmtNode
  n9{"if (trimmed[0] == -struct literal)"}:::branchNode
  n10{"if (trimmed[0] == #quot;+#quot;)"}:::branchNode
  n11["i = 1"]:::stmtNode
  n12("merge"):::mergeNode
  n13("merge"):::mergeNode
  n14{"if (i #gt;= trimmed.length())"}:::branchNode
  n15["return None"]:::stmtNode
  n16("merge"):::mergeNode
  n17{{"while (i #lt; trimmed.length())"}}:::loopNode
  n18["let c = trimmed[i].to_int()"]:::stmtNode
  n19{"if ((c #lt; 48) &#124;&#124; (c #gt; 57))"}:::branchNode
  n20["return None"]:::stmtNode
  n21("merge"):::mergeNode
  n22["value = value * 10 L +(c - 48"]:::stmtNode
  n23[""]:::stmtNode
  n24[".to_int64("]:::stmtNode
  n25[""]:::stmtNode
  n26{"if (value #gt; -2147483648)"}:::branchNode
  n27["return None"]:::stmtNode
  n28("merge"):::mergeNode
  n29["i = i + 1"]:::stmtNode
  n30("after-loop"):::mergeNode
  n31{"if negative"}:::branchNode
  n32["Some((- value).to_int())"]:::stmtNode
  n33{"if (value #gt; 2147483647)"}:::branchNode
  n34["return None"]:::stmtNode
  n35("merge"):::mergeNode
  n36["Some(value.to_int())"]:::stmtNode
  n37("merge"):::mergeNode
  n0 --> n2
  n2 --> n3
  n4 --> n1
  n3 -->|true| n4
  n3 -->|false| n5
  n5 --> n6
  n6 --> n7
  n7 --> n8
  n8 --> n9
  n10 -->|true| n11
  n11 --> n12
  n10 -->|false| n12
  n9 -->|false| n10
  n9 -->|true| n13
  n12 --> n13
  n13 --> n14
  n15 --> n1
  n14 -->|true| n15
  n14 -->|false| n16
  n16 --> n17
  n18 --> n19
  n20 --> n1
  n19 -->|true| n20
  n19 -->|false| n21
  n21 --> n22
  n22 --> n23
  n23 --> n24
  n24 --> n25
  n25 --> n26
  n27 --> n1
  n26 -->|true| n27
  n26 -->|false| n28
  n28 --> n29
  n17 -->|true| n18
  n29 -.->|back| n17
  n17 -->|false| n30
  n30 --> n31
  n34 --> n1
  n33 -->|true| n34
  n33 -->|false| n35
  n35 --> n36
  n31 -->|true| n32
  n31 -->|false| n33
  n32 --> n37
  n36 --> n37
  n37 --> n1
```

#### `Shadow::poison_region` (shadow.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Shadow::poison_region"]):::entryNode
  n1(["exit"]):::exitNode
  n2{"if (size #lt;= 0)"}:::branchNode
  n3["return"]:::stmtNode
  n4("merge"):::mergeNode
  n5["let end = beg + size"]:::stmtNode
  n6["let mut cursor = beg"]:::stmtNode
  n7{"if (cursor & 7)"}:::branchNode
  n8("merge"):::mergeNode
  n9[""]:::stmtNode
  n10["!= 0 L { let granule = cursor & - 8 L let old = self.get(granule) let prefix =(cursor &..."]:::stmtNode
  n11["let aligned_end = end & - 8 L"]:::stmtNode
  n12{"if (cursor #lt; aligned_end)"}:::branchNode
  n13["self.fast_poison(cursor, aligned_end - cursor, value)"]:::stmtNode
  n14["cursor = aligned_end"]:::stmtNode
  n15("merge"):::mergeNode
  n16{"if (cursor #lt; end)"}:::branchNode
  n17["let old = self.get(cursor)"]:::stmtNode
  n18["let keep =(end & 7 L"]:::stmtNode
  n19[""]:::stmtNode
  n20[".to_int("]:::stmtNode
  n21[""]:::stmtNode
  n22{"if self.poison_partial"}:::branchNode
  n23{"if (old #lt; 128)"}:::branchNode
  n24["self.set(cursor, if old #lt;= keep { value} else { old})"]:::stmtNode
  n25("merge"):::mergeNode
  n26{"if (old #lt; 128)"}:::branchNode
  n27["self.set(cursor, value)"]:::stmtNode
  n28("merge"):::mergeNode
  n29("merge"):::mergeNode
  n30("merge"):::mergeNode
  n0 --> n2
  n3 --> n1
  n2 -->|true| n3
  n2 -->|false| n4
  n4 --> n5
  n5 --> n6
  n6 --> n7
  n7 -->|true| n8
  n7 -->|false| n8
  n8 --> n9
  n9 --> n10
  n10 --> n11
  n11 --> n12
  n13 --> n14
  n12 -->|true| n13
  n14 --> n15
  n12 -->|false| n15
  n15 --> n16
  n17 --> n18
  n18 --> n19
  n19 --> n20
  n20 --> n21
  n21 --> n22
  n23 -->|true| n24
  n24 --> n25
  n23 -->|false| n25
  n26 -->|true| n27
  n27 --> n28
  n26 -->|false| n28
  n22 -->|true| n23
  n22 -->|false| n26
  n25 --> n29
  n28 --> n29
  n16 -->|true| n17
  n29 --> n30
  n16 -->|false| n30
  n30 --> n1
```

#### `Options::validate` (options.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Options::validate"]):::entryNode
  n1(["exit"]):::exitNode
  n2{"if (self.redzone #lt; 16)"}:::branchNode
  n3["raise OptionsError(redzone must be at least 16"]:::stmtNode
  n4[""]:::stmtNode
  n5("merge"):::mergeNode
  n6{"if (self.max_redzone #lt; self.redzone)"}:::branchNode
  n7["raise OptionsError(max_redzone must be #gt;= redzone"]:::stmtNode
  n8[""]:::stmtNode
  n9("merge"):::mergeNode
  n10{"if (self.max_redzone #gt; (1 #lt;#lt; 16))"}:::branchNode
  n11["raise OptionsError(max_redzone must be #lt;= 65536"]:::stmtNode
  n12[""]:::stmtNode
  n13("merge"):::mergeNode
  n14{"if (self.quarantine_size_mb #lt; 0)"}:::branchNode
  n15["raise OptionsError(quarantine_size_mb must be non-negative"]:::stmtNode
  n16[""]:::stmtNode
  n17("merge"):::mergeNode
  n18{"if ((self.malloc_context_size #lt; 0) &#124;&#124; (self.malloc_context_size #gt; (1 #l..."}:::branchNode
  n19["raise OptionsError(malloc_context_size out of range"]:::stmtNode
  n20[""]:::stmtNode
  n21("merge"):::mergeNode
  n22{"if (self.max_uar_stack_size_log #lt; self.min_uar_stack_size_log)"}:::branchNode
  n23["raise OptionsError( max_uar_stack_size_log must be #gt;= min_uar_stack_size_log,"]:::stmtNode
  n24[""]:::stmtNode
  n25("merge"):::mergeNode
  n26{"if ((self.min_uar_stack_size_log #lt; 10) &#124;&#124; (self.max_uar_stack_size_log #gt..."}:::branchNode
  n27["raise OptionsError(uar stack size log out of range"]:::stmtNode
  n28[""]:::stmtNode
  n29("merge"):::mergeNode
  n0 --> n2
  n3 --> n4
  n2 -->|true| n3
  n4 --> n5
  n2 -->|false| n5
  n5 --> n6
  n7 --> n8
  n6 -->|true| n7
  n8 --> n9
  n6 -->|false| n9
  n9 --> n10
  n11 --> n12
  n10 -->|true| n11
  n12 --> n13
  n10 -->|false| n13
  n13 --> n14
  n15 --> n16
  n14 -->|true| n15
  n16 --> n17
  n14 -->|false| n17
  n17 --> n18
  n19 --> n20
  n18 -->|true| n19
  n20 --> n21
  n18 -->|false| n21
  n21 --> n22
  n23 --> n24
  n22 -->|true| n23
  n24 --> n25
  n22 -->|false| n25
  n25 --> n26
  n27 --> n28
  n26 -->|true| n27
  n28 --> n29
  n26 -->|false| n29
  n29 --> n1
```

#### `Runtime::at_exit` (lsan.mbt)

```mermaid
flowchart TD
  classDef entryNode fill:#dcedc8,stroke:#33691e,stroke-width:2px
  classDef exitNode fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef branchNode fill:#fff9c4,stroke:#f9a825
  classDef loopNode fill:#e1bee7,stroke:#6a1b9a
  classDef mergeNode fill:#eceff1,stroke:#607d8b
  classDef deadNode fill:#eeeeee,stroke:#9e9e9e
  classDef stmtNode fill:#e3f2fd,stroke:#1565c0
  n0(["entry Runtime::at_exit"]):::entryNode
  n1(["exit"]):::exitNode
  n2{"if self.exit_hook_ran"}:::branchNode
  n3["return"]:::stmtNode
  n4("merge"):::mergeNode
  n5["self.exit_hook_ran = true"]:::stmtNode
  n6{"if (self.options.atexit && self.options.print_cmdline)"}:::branchNode
  n7["self.emit(AddressSanitizer: exit-time hook )"]:::stmtNode
  n8("merge"):::mergeNode
  n9{"if (self.options.detect_leaks && self.options.leak_check_at_exit)"}:::branchNode
  n10["ignore(self.do_leak_check())"]:::stmtNode
  n11("merge"):::mergeNode
  n12{"if self.options.print_stats"}:::branchNode
  n13["self.emit(self.render_stats())"]:::stmtNode
  n14("merge"):::mergeNode
  n15{"if (self.options.print_module_map #gt; 0)"}:::branchNode
  n16["self.emit(self.render_module_map())"]:::stmtNode
  n17("merge"):::mergeNode
  n18{"if self.options.unmap_shadow_on_exit"}:::branchNode
  n19["self.shadow.clear()"]:::stmtNode
  n20("merge"):::mergeNode
  n0 --> n2
  n3 --> n1
  n2 -->|true| n3
  n2 -->|false| n4
  n4 --> n5
  n5 --> n6
  n6 -->|true| n7
  n7 --> n8
  n6 -->|false| n8
  n8 --> n9
  n9 -->|true| n10
  n10 --> n11
  n9 -->|false| n11
  n11 --> n12
  n12 -->|true| n13
  n13 --> n14
  n12 -->|false| n14
  n14 --> n15
  n15 -->|true| n16
  n16 --> n17
  n15 -->|false| n17
  n17 --> n18
  n18 -->|true| n19
  n19 --> n20
  n18 -->|false| n20
  n20 --> n1
```

### 4.2 CFG findings

| Rule | Severity | Function | Location | Message | Method | Confidence |
| --- | --- | --- | --- | --- | --- | --- |
| UNREACHABLE | info | Runtime::fake_stack_class | stack.mbt:352 | CFG node has no incoming edge | static | 0.9 |
| DEAD-CODE | info | Runtime::fake_stack_class | stack.mbt:355 | statement is unreachable after an unconditional exit | static | 0.95 |
| INFINITE-LOOP | warning | Runtime::fake_stack_class | stack.mbt:352 | loop has a back edge but no exit edge (condition is constant true or unparsed) | static | 0.75 |
| DEAD-CODE | info | size_class_id | allocator.mbt:56 | statement is unreachable after an unconditional exit | static | 0.95 |
| DEAD-CODE | info | size_class_id | allocator.mbt:56 | statement is unreachable after an unconditional exit | static | 0.95 |
| DEAD-CODE | info | size_class_id | allocator.mbt:56 | statement is unreachable after an unconditional exit | static | 0.95 |
| DEAD-CODE | info | size_class_id | allocator.mbt:56 | statement is unreachable after an unconditional exit | static | 0.95 |
| DEAD-CODE | info | size_class_id | allocator.mbt:56 | statement is unreachable after an unconditional exit | static | 0.95 |

### 4.3 Static vs dynamic attribution

| Signal | Method | What a hit means | Known limitation |
| --- | --- | --- | --- |
| Unreachable statement | static | no CFG predecessor; often after `return`/`break` | parser gaps can hide real predecessors |
| Infinite loop | static + dynamic | constant-true condition without break, or iteration cap reached | loops whose exit depends on unmodelled calls are reported as *budget*, not proven infinite |
| Uncovered code | dynamic (coverage import) | zero hits in the observed test suite | absence of execution is not proof of dead code |

## 5. Data flow and taint

Sources are entry-function parameters (and `@env.args` when the frontend sees it); propagation follows recorded definitions and the variables read by each statement; sinks are array-index expressions and allocation sizes. The graph below is the *observed* propagation, not a may-analysis over all inputs.

```mermaid
flowchart LR
  classDef src fill:#ffcdd2,stroke:#b71c1c,stroke-width:2px
  classDef step fill:#fff9c4,stroke:#f9a825
  classDef sink fill:#c8e6c9,stroke:#1b5e20,stroke-width:2px
  t0["source: rt"]:::src
  t1["source: addr"]:::src
  t2["source: size"]:::src
  t3["source: addr"]:::src
  t4["source: size"]:::src
  t5["source: addr"]:::src
  t6["source: size"]:::src
  t7["source: addr"]:::src
  t8["source: size"]:::src
  t9["source: addr"]:::src
  t10["source: size"]:::src
  t11["source: addr"]:::src
  t12["source: size"]:::src
  t13["source: addr"]:::src
  t14["source: size"]:::src
  t15["source: addr"]:::src
  t16["source: size"]:::src
  t17["source: addr"]:::src
  t18["source: size"]:::src
  t19["source: addr"]:::src
  t20["source: size"]:::src
  t21["source: addr"]:::src
  t22["source: size"]:::src
  t23["source: addr"]:::src
  t24["source: size"]:::src
  t25["source: addr"]:::src
  t26["source: size"]:::src
  t27["source: addr"]:::src
  t28["source: size"]:::src
  t29["source: addr"]:::src
  t30["source: size"]:::src
  t31["source: addr"]:::src
  t32["source: size"]:::src
  t33["source: addr"]:::src
  t34["source: addr"]:::src
  t35["source: addr"]:::src
  t36["source: addr"]:::src
  t37["source: addr"]:::src
  t38["source: addr"]:::src
  t39["source: size"]:::src
```

### 5.1 Taint sinks

_No findings._

### 5.2 L2 abstract findings (may-analysis)

_Level 2 was not executed._ Run with `--level 2` or `--funnel`.


## 6. Value ranges

Ranges are the union of concrete samples across synthesized input trials. They are *observed* intervals, not abstract-interpretation fixpoints: a missing input can hide a wider interval.

### 6.1 Per-program-point observations

Every definition event is keyed by function, source line and variable, so a value can be inspected at the exact program point that produced it (the full stream is in the JSONL trace).

| Function | Line | Variable | Observed values |
| --- | --- | --- | --- |
| main | 27 | p | ? |
| main | 21 | rt | ? |
| main | 16 | mode | ? |
| __asan_addr_is_in_fake_stack | 364 | rt | () |
| __asan_get_current_fake_stack | 354 | rt | () |
| __sanitizer_print_stack_trace | 462 | rt | () |
| __sanitizer_start_switch_fiber | 586 | _ | -1 |
| __sanitizer_finish_switch_fiber | 599 | _ | -1 |
| __sanitizer_start_switch_fiber | 585 | rt | () |
| __sanitizer_finish_switch_fiber | 598 | rt | () |

### 6.2 Function-level range union (L1)

| Function | Variable | Min | Max | Samples | Observed values | First site |
| --- | --- | --- | --- | --- | --- | --- |
| __sanitizer_start_switch_fiber | _ | -1 | -1 | 8 | -1 | api.mbt:586:3 |
| __sanitizer_finish_switch_fiber | _ | -1 | -1 | 8 | -1 | api.mbt:599:3 |

### 6.3 Abstract may-ranges (L2)

_Level 2 was not executed._

## 7. Program slicing

_No slice requested._

## 8. Contracts and verification conditions (L3)

_Level 3 was not executed._ Run with `--level 3` or `--funnel`.

## 9. Method summary

| Capability | Engine | Precision statement |
| --- | --- | --- |
| CFG + dead/unreachable | static (syntax-directed) | sound relative to the parsed subset; parser gaps are reported |
| Path coverage | dynamic (trace) | exact for executed trials; no guarantee for unexecuted paths |
| Taint (L1) | dynamic + symbolic labels | flow-sensitive within a trial; container field sensitivity is coarse |
| Taint (L2) | abstract interpretation | may-analysis over the input abstraction; loop widening loses precision |
| Ranges (L1) | dynamic sampling | union of observed values; not a proof |
| Ranges (L2) | interval / value-set domain | over-approximation at widening; sound relative to the abstract semantics |
| Contracts (L3) | WP-style VC + interval decision | `proved` only from entailed preconditions; `unknown` when facts are insufficient |
| Slicing | dynamic dependence graph | exact for the recorded trace; not a static closure |

## 10. Reproduction

```text
LunaFlow analyze asan/asan@latest --out reports/ --funnel
```

Full method description, comparison with Frama-C/TIS, Joern, CodeQL, SVF and Soot, and the acceptance tests are in `docs/design.md`.
