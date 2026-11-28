# schedule.jsonc 格式规范

> 本文档是 HoundClassTable 各端的**唯一契约**。macOS、Windows/Linux、Android、shared/web 各自原生实现解析与计算，不共享内核代码；一致性完全由本文档和 `shared/fixtures/` 测试语料保证。任何字段或语义的变更都必须先改本文档并同步 fixtures。

## 概述

一个课表对应一个文件：`schedule.jsonc`。当前格式版本为 **2**。

- 格式为 **JSONC**（JSON with Comments）：
  - 允许 `//` 行注释与 `/* */` 块注释。
  - 允许尾逗号（trailing comma）。
  - 除上述两点外，语法与 JSON 一致（双引号字符串、UTF-8 编码）。
- 设计目标是**人类可读、可手改**。字段名固定小写，注释只用于说明，不携带语义。
- 时间字符串一律本地时间，不带时区；文件中不存储时区信息。
- v2 采用「时间表 + 课程表」分离的结构：
  - `timeLayouts` 定义一套或多套作息时间，每个时间点有**稳定 id**；
  - `grid` 以「星期 + 时间点 id」为 key，只描述课程内容，不关心具体钟点；
  - 因此更换作息（例如夏季/冬季）只需切换 `timeLayouts` 中的一套，`grid` 与原 id 保持不变。
- v2 还提供可选的**连堂**字段：规则的 `span` 与 break 时间点的 `interruptsSpan`。两者都有默认值，未使用连堂的旧文件保持有效，因此格式版本仍为 `2`，不升 v3。
- **连堂是规则的属性，大课间是时间点的属性**：`span` 写在 `grid` 规则上，声明从某节课起连续上几节；某次休息是否允许连堂跨过，由该 break 时间点的 `interruptsSpan` 决定。跨过打断型 break 的 `span` 在解析时报错，不会被静默截断。
- v2 还提供可选的**按星期时间表** `dayLayouts`：按星期与周次决定当天使用 `timeLayouts` 中的哪一套作息。未配置时完全等同旧行为，因此格式版本仍为 `2`，不升 v3。
- **v2 不兼容 v1**：v1 的 `timeSlots` 数组已被删除，`grid` 从按索引的数组改为按 id 的字典；`formatVersion` 必须为 `2`。读取端遇到 `1` 或其他不认识的版本应当拒绝并提示，不得按 v1 或混合结构解析。

## 顶层结构

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `formatVersion` | 整数 | 是 | 格式版本。v2 恒为 `2`。 |
| `meta` | 对象 | 是 | 课表元信息，见下。 |
| `timeLayouts` | 字典 | 是 | 时间表字典，key 为时间表 id，见下。 |
| `dayLayouts` | 对象 | 否 | 按星期配置的时间表规则；省略 = 全部使用 `meta.defaultTimeLayout`，见下。 |
| `subjects` | 字典 | 是 | 科目字典，见下。 |
| `grid` | 字典 | 是 | 课表网格，以时间点 id 为 key，见下。 |

连堂扩展没有新增顶层字段：`span` 属于 `grid` 中的规则，`interruptsSpan` 属于 `timeLayouts` 中的时间点。`formatVersion` 仍为 `2`；不含这两个字段的文件与引入连堂前的 v2 文件语义完全一致。`dayLayouts` 是另一个可选顶层字段，同样不改变 `formatVersion`；省略它时，文件行为与引入 `dayLayouts` 前完全一致。

### meta

```jsonc
"meta": {
  "name": "高二（3）班 秋季课表",  // 课表名称，任意字符串
  "semesterStart": "2025-09-01",  // 学期第一周内的一天，"YYYY-MM-DD"
  "defaultTimeLayout": "regular", // 默认使用的时间表 id，必须存在于 timeLayouts
}
```

- `semesterStart` 是周次计算的锚点：**第 1 周 = 包含 `semesterStart` 的那一周**。一周从周一开始，因此第 1 周周一是 `semesterStart` 所在周的周一。
- `semesterStart` 本身不必是周一。读取端不强制校验，按它所在周对齐到周一后计算周次与日期列。
- `defaultTimeLayout` 必填，且必须存在于 `timeLayouts` 中。调用方未显式选择时间表时，使用这一套。

### timeLayouts

时间表字典。key 为时间表 id（字符串，建议小写英文，如 `"regular"`、`"winter"`），value 为：

```jsonc
"regular": {
  "name": "常规作息",   // 显示名，必填
  "entries": [ /* 时间点，见下 */ ],
}
```

`entries` 是时间点数组，**按时间顺序（start 升序）排列**，每项：

```jsonc
{ "id": "p3", "name": "第3节", "type": "class", "start": "10:00", "end": "10:45" },
{ "id": "recess", "name": "第3-4节课间", "type": "break", "start": "10:45", "end": "10:55", "interruptsSpan": false },
{ "id": "p4", "name": "第4节", "type": "class", "start": "10:55", "end": "11:40" },
```

- `id`：时间点 id，字符串。同一套时间表内必须唯一；**在课表的所有时间表之间保持稳定**。不同时间表复用同一个 id 表示同一节课（例如两套作息的 `p1` 都是第 1 节）。id 是 `grid` 的 key，不要求可排序，也不要用数组下标代替。
- `name`：显示名，必填。判定结果中的 `slotName` 取自当前生效时间表的这一项。
- `type`：仅允许 `"class"` 或 `"break"`。`class` 是上课节次，参与 `grid` 匹配与下一课计算；`break` 是休息时段（午餐、课间操等），不参与 `grid` 匹配。
- `start` / `end`：`"HH:MM"`（24 小时制，本地时间），`start` 必须早于 `end`。
- `interruptsSpan`：可选布尔，**默认 `true`**。它只对 `type == "break"` 的时间点有意义：
  - `true`：**打断型 break**（大课间、午餐、课间操等），任何连堂跨度都不能跨过它；跨过它的 `span` 规则在解析时报错。
  - `false`：**普通短课间**，允许连堂跨过（例如第 3、4 节之间的 10 分钟课间）。
  - 出现在 `break` 上时必须是布尔值，其他类型为文件错误；出现在 `class` 上没有意义，读取端忽略。
- 时间表的 `entries` 正常不应互相重叠。若出现重叠，按数组顺序取**第一个**满足 `start <= t < end` 的项。

**多套时间表**：

- `timeLayouts` 可以只含一套，也可以含多套（例如夏季/冬季）。多套之间通过复用相同 id 对应同一节课，`grid` 因而不需要为每套作息复制一份。
- 同一 id 在不同时间表中可以有不同 `start` / `end`，也可以有不同 `name`；`grid` 只认 id，不关心具体钟点。
- 当前生效的时间表按以下优先级决定：**调用方显式选择 > `dayLayouts` 中当天第一条命中的规则 > `meta.defaultTimeLayout`**。未配置 `dayLayouts` 时，中间一步恒不命中，退化为「使用 `defaultTimeLayout`」，与旧行为完全一致。读取端可在测试或 UI 中显式选择，例如 `expected.json` 的 `layout` 字段。
- 切换时间表只改变时间点、显示名与 break 时段，不改变 `subjects` 与 `grid`。当前时间表中不存在的 id 不会被遍历到，`grid` 中对应的格子在该时间表下被忽略（**带 `span > 1` 的规则例外**，见下文校验）。
- **连堂是否被课间打断，取决于当前生效时间表**：同一份 `grid` 里的 `span` 规则，在 `regular` 中可能跨过一个 `interruptsSpan: false` 的短课间，而在 `winter` 中该 id 可能是打断型 break。写文件时要保证每一套时间表都满足 `span` 的校验。

### dayLayouts（可选：按星期选择时间表）

`dayLayouts` 把「星期 + 周次」映射到一套 `timeLayouts`，用于按天切换作息（例如第 9 周起周一改冬季作息，其余日子仍用常规作息）。它是 v2 的**可选扩展**：省略该字段、该天未配置或所有规则都未命中时，行为与旧文件完全一致，全部使用 `meta.defaultTimeLayout`。

```jsonc
"dayLayouts": {
  "mon": [
    { "weeks": "1-8",  "layout": "regular" },
    { "weeks": "9-18", "weekParity": "odd", "layout": "winter" },
  ],
  "tue": [ { "weeks": "1-18", "layout": "winter" } ],
}
```

- 第一层 key 为星期，取值为 `"mon"`…`"sun"`；未出现的星期等同不配置。
- 每天的值为**规则数组**，每项：
  - `weeks`：必填，语法与 `grid` 规则的 `weeks` 完全相同（逗号分隔的周次与闭区间，如 `"1-8,10,12-16"`）。
  - `weekParity`：可选，`"odd"` 或 `"even"`，省略 = 不限制单双周。
  - `layout`：必填，必须是 `timeLayouts` 的 key。
- 给定星期与周次 `w`，**按数组顺序**检查规则，取**第一条命中**的规则，使用其 `layout`；后面的规则不再参与。
- 命中条件与 `grid` 规则相同：`w` 落在 `weeks` 内，且 `weekParity` 省略或与 `w` 的奇偶性相符。
- 没有任何规则命中，或该星期未配置，或 `dayLayouts` 整体省略：使用 `meta.defaultTimeLayout`。
- 空数组 `[]` 与省略该星期等价（都回退默认）。
- **显式选择优先**：调用方显式指定了时间表（例如测试用例的 `layout` 字段、UI 的预览选择）时，直接使用 `timeLayouts[该 id]`，不再查询 `dayLayouts`。`dayLayouts` 只决定「未显式选择时」当天使用哪套作息。
- `dayLayouts` 只影响时间表选择（`entries`、`slotName`、break 时段），不改变 `subjects` 与 `grid`；`span` 校验仍按每一套 `timeLayouts` 独立执行。

**解析校验**（加载整个文件时执行，任一条不满足即为文件错误，读取端必须拒绝整个文件）：

- `dayLayouts` 必须是对象。
- key 必须是 `"mon"`…`"sun"` 之一；大小写不符、全称（如 `"monday"`）或其他 key 均为文件错误。
- 每天的值必须是数组。
- 每条规则的 `weeks` 必填且语法合法；`weekParity` 若出现必须是 `"odd"` / `"even"`。
- 每条规则的 `layout` 必填，且必须在 `timeLayouts` 中存在。校验与规则是否会在当前日期命中无关：即使某条规则永远不会被选中，非法 `layout` 也必须让整个文件加载失败。

### subjects

科目字典。key 为科目 id（字符串，建议小写英文），value：

```jsonc
"programming": {
  "name": "程序设计与算法基础I", // 显示名，必填
  "shortName": "程序设计",       // 可选，空间有限时的简称
  "color": "#50A14F",           // "#RRGGBB" 十六进制颜色，必填
  "teacher": "李老师",           // 可选
  "location": "B-203",          // 可选，该科目的默认教室
}
```

- `shortName` 是**可选简称**，用于菜单栏、课表格子等空间有限的展示；省略或为空字符串时视为未设置，由各端 UI 自行决定如何缩写。读取端不校验长度，也不要求它是 `name` 的子串。
- `location` 是**默认教室**，可被 grid 规则中的 `location` 覆盖。

### grid

课表网格。第一层 key 为星期，取值为三字母小写英文：`"mon"`、`"tue"`、`"wed"`、`"thu"`、`"fri"`、`"sat"`、`"sun"`。第二层 key 为**时间点 id**（`class` 类型的 entry id），value 为该格子的**周次规则数组**：

```jsonc
"mon": {
  "p1": [ { "weeks": "1-20", "subject": "chinese" } ],
  "p3": [
    { "weeks": "1-20", "weekParity": "odd",  "subject": "physics", "span": 2 },
    { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
  ],
  "p4": [],
}
```

- 未出现的星期 key 视为该日全天空。
- 星期内未出现的时间点 id 视为该格子为空。显式写 `[]` 与省略该 key 等价。
- `break` 类型的 id 不应出现在 `grid` 中；即使出现也不参与匹配。
- `grid` 的 key 是 id 而不是索引，因此调整作息、增删 `break` 都不会改变课程内容的位置。

每个格子是一个**周次规则数组**。规则结构：

```jsonc
{
  "weeks": "1-8,10",        // 必填。逗号分隔的周次与闭区间，如 "1-8,10,12-16"
  "weekParity": "odd",      // 可选。"odd" | "even"，省略 = 不限制单双周
  "subject": "physics",     // 必填。subjects 字典中的科目 id
  "location": "A-101",      // 可选。覆盖该科目的默认教室
  "span": 2,                // 可选。默认 1；从该时间点起连续覆盖的 class 时间点数
}
```

- `span`：可选整数，默认 `1`，必须 `>= 1`。声明 `span > 1` 时，锚点必须是 `class` 时间点，规则覆盖从锚点开始的 `span` 个**连续的 `class` 时间点**：
  - `break` 时间点不计数，但按 `interruptsSpan` 决定能否被跨过：`false` 的短课间可以跨过，`true` 的大课间/午餐不能跨过。
  - `span: 1`（或缺省）表示单节，只覆盖锚点自身；`span: 2` 表示连堂两节，以此类推。
  - 连堂是规则的属性：`p3` 的规则写 `span: 2`，就覆盖 `p3` 和它之后的第一个 `class` 时间点（通常是 `p4`）；`p4` 自己不需要再写规则。
  - 规则覆盖的 `class` 时间点按**当前生效时间表**的 `entries` 顺序计算；不同 layout 中 id 相同即视为同一节课。
- `span > 1` 的规则必须在**每一套** `timeLayouts` 中都成立，校验规则见下。
- 规则匹配语义不变：给定周次 `w`，逐条检查格子内的规则，**取第一条命中的规则**。
- 一条规则命中，当且仅当：
  - `w` 落在 `weeks` 的某个周次或闭区间（含端点）内；且
  - `weekParity` 省略，或 `w` 的奇偶性与之相符（`odd` = 奇数周，`even` = 偶数周）。
- 没有任何规则命中时，该格子视为无课。
- `subject` 必须存在于 `subjects` 字典中，否则为文件错误。

#### `span` 的解析校验

以下校验在加载整个文件时执行；任一条不满足即为**文件错误**，读取端必须拒绝整个文件，不能静默截断 `span` 或忽略该规则。

- `span` 必须是整数且 `>= 1`；非整数、`0`、负数均为文件错误。
- `span > 1` 只能出现在锚点是 `class` 时间点的规则上。对每一条这样的规则，在**每一套** `timeLayouts` 中分别检查：
  - **锚点必须存在且是 `class`**。锚点 id 在该套时间表中不存在，或对应时间点不是 `class`，报错。这是对「当前时间表中不存在的 id 被忽略」的例外：连堂声明了跨多个物理时间点的范围，必须在每套作息中都能成立。
  - **必须有足够的 `class` 时间点**。从锚点起按 `entries` 顺序数出 `span` 个 `class` 时间点；不足 `span` 个则报错。
  - **不能跨过打断型 break**。锚点与第 `span` 个 `class` 时间点之间（按 `entries` 顺序）若存在 `interruptsSpan != false` 的 `break`，报错。
- 上述检查对文件中的**每一套** `timeLayouts` 都执行，而不是只检查 `meta.defaultTimeLayout`。
- `span: 1` 显式写出与省略等价；`span: 1` 不要求锚点在所有时间表中都存在（该格子在不含此 id 的时间表中照常被忽略）。

## 当前课 / 下一课的判定语义

输入：一个带日期的本地时间 `t`（年月日 + 时分），以及可选的时间表选择。输出：周次 `w`、当前课 `current`、当前休息时段 `currentBreak`、下一课 `next`。

1. **周次**：先取 `semesterStart` 所在周的周一 `weekOneMonday`，再算 `w = floor((t 的日期 - weekOneMonday) / 7 天) + 1`。
   - `semesterStart` 不必是周一；例如 `semesterStart` 是周二时，第 1 周从它前一天的周一开始。
   - `t` 的日期早于 `weekOneMonday` 时，**一律按第 1 周处理**（clamp 到第 1 周，而不是视为非法）。这是各端必须统一的取舍。
2. **星期**：由 `t` 的日期取星期，映射到 `grid` 的 key。
3. **当天时间表**：先按第 1 步的周次 `w` 与第 2 步的星期，选出当天使用的时间表：
   - 调用方显式指定了 `layout` 时，直接使用 `timeLayouts[layout]`；
   - 否则查 `dayLayouts[星期]`，按数组顺序取第一条命中第 `w` 周的规则，使用其 `layout`；
   - 没有显式选择且没有规则命中（包括该天未配置或 `dayLayouts` 省略）时，使用 `meta.defaultTimeLayout`。

   后续的 entry 遍历、`slotName`、break 信息以及 `span` 覆盖范围，都取自这套**当天生效的时间表**。同一天内 `dayLayouts` 不会因时刻变化而切换；它只由日期（星期 + 周次）决定。
4. **当前时段**：按 `entries` 数组顺序遍历，取第一个满足 `start <= t < end` 的项（**起点闭、终点开**）。
   - 该项是 `break`：`current = null`，`currentBreak = { id, name, start, end }`。
   - 该项是 `class`（记作 X）：`currentBreak = null`；按下面的**覆盖解析**求 X 在本周的课程，结果可能为 `null`。
   - 没有任何 entry 包含 `t`（两节之间、第一节课前、最后一节课后）：`current = null` 且 `currentBreak = null`。
5. **覆盖解析**：给定一个 `class` 时间点 X，求它在第 `w` 周的课程与连堂信息。
   1. 在 X **之前**的 `class` 时间点中，**由近到远**寻找锚点 A：A 的某条规则命中第 `w` 周，且该规则的 `span` 覆盖 X（X 位于从 A 起连续 `span` 个 `class` 时间点之内）。取第一个满足条件的锚点（即离 X 最近的那个）。
   2. 找到：`subject` / `location` 取该规则；输出 `slot = X.id`、`slotName = X.name`、`blockStart = A.id`、`span = 该规则的 span`。
   3. 没找到：使用 X **自己**的规则（按数组顺序取第一条命中）。命中时输出 `slot = X.id`、`slotName = X.name`、`blockStart = X.id`、`span = 该规则的 span`（默认 `1`）；没有命中则 X 本周无课。
   - 只有 `span >= 2` 的规则可能覆盖其他时间点。`span = 1` 的规则只覆盖锚点自身，不参与对 X 的覆盖搜索，因此**不会截断**更早的 `span` 规则对 X 的覆盖（最近锚点优先只在「能覆盖 X」的规则之间比较）。
   - 多个 `span` 规则都覆盖 X 时，锚点离 X 最近的那条生效。
   - 这允许「前几周连堂、后几周拆开」：`span` 规则只对它命中的周次生效；未命中的周次，X 按自己的规则解析（X 自己的规则也可能带 `span`）。
6. **当前课**：`t` 落在 `class` 时间点 X 内时，`current = 覆盖解析(X)`。若 `current` 非 `null`，则当前连堂块的范围是「从 `blockStart` 起连续 `span` 个 `class` 时间点」，与课程来自自身规则还是更早的覆盖规则无关。
7. **下一课**：
   - 若 `current` 非 `null`：`next` 从**当前连堂块最后一个 `class` 时间点之后**开始，按 `entries` 顺序找今天第一个有效课程（覆盖解析非 `null`）的 `class` 时间点。`span = 1` 时块只有当前节，等价于从下一节开始找。
     - 例如正在上 `p3`、连堂到 `p4`，`next` 是 `p5`，**不能是 `p4`**。
   - 否则（`current = null`）：从 `t` 所在 entry 之后（没有 entry 包含 `t` 时，从 `start > t` 的时间点）开始，按顺序找今天第一个有效课程的 `class` 时间点。
   - `t` 落在 `interruptsSpan: false` 的短课间内：`current = null`，`currentBreak` = 该 break；`next` 仍按上一条从 break 之后扫描。若该 break 位于某个命中周的连堂块内，块内下一节会通过覆盖解析得到，因此 `next` 带该块的 `blockStart` / `span`（如 `p4`）；若该 break 不在任何连堂块内，`next` 就是 break 之后第一个有效课程的 `class` 时间点。
   - `t` 落在打断型 break（大课间 / 午餐，即 `interruptsSpan != false`）内，或两时间点之间、课前、课后：`current = null`；`next` 仍按顺序找今天下一个有效课程的 `class` 时间点。
   - `break` 不参与 `next`。**不跨天**：今天后续没有课了，`next = null`，不得回绕到明天。
8. **location 取值**：命中规则的 `location` 优先；省略时取科目的默认 `location`；两者都没有则为 `null`。
9. **对象形状**：
   - `current` / `next` 为 `null`，或：

     ```jsonc
     {
       "slot": "p4",              // 当前物理时间点 id（不是连堂起点）
       "slotName": "第4节",       // 当前时间表中该物理时间点的 name
       "blockStart": "p3",        // 连堂起点 id；非连堂时等于 slot
       "span": 2,                 // 该规则覆盖的连续 class 时间点数；非连堂时为 1
       "subject": "physics",      // 科目 id（subjects 字典的 key）
       "location": null,          // 解析后的教室字符串，或 null
     }
     ```

   - 所有 `current` / `next` 对象都必须**显式包含** `blockStart` 与 `span`，即使没有连堂：
     - 非连堂：`blockStart == slot`，`span == 1`。
     - 连堂：`slot` 是正在上的那一节（如 `p4`），`blockStart` 是块起点（如 `p3`），`span` 是整个块的节数（如 `2`）。
   - `currentBreak` 为 `null`，或：

     ```jsonc
     { "id": "lunch", "name": "午餐", "start": "11:40", "end": "13:30" }
     ```

     `currentBreak` 只在 `t` 落在 `break` entry 内时出现；落在 `class` entry 内但该周无课时，`current` 与 `currentBreak` 都为 `null`。即使该 `break` 位于连堂块内（`interruptsSpan: false` 的短课间），`current` 仍为 `null`，`currentBreak` 的结构不变。

## 示例一：高中固定课表（单双周轮换 + 连堂 + 多套作息）

高中场景：每周课表固定，仅个别课程按单双周轮换；默认使用常规作息，另有一套冬季作息，复用相同的时间点 id，所有时间整体后移 10 分钟。`dayLayouts` 让第 9-18 周的周一使用冬季作息，其余周次和星期仍回退常规作息。学期 2025-09-01（周一）开始。

单周第 3 节物理连堂到第 4 节（`span: 2`），两节之间是一个 `interruptsSpan: false` 的普通短课间；双周第 3 节只上化学单节，第 4 节无课。因此同一份 `p3` 规则数组既表达了「单周连堂」，也表达了「双周拆开」。

```jsonc
// 高中固定课表示例：单双周轮换 + 连堂 + 多套作息
// 与 docs/format.md 示例一内容一致
{
  "formatVersion": 2,

  "meta": {
    "name": "高二（3）班 秋季课表",
    // 2025-09-01 是周一，第 1 周从这一天开始
    "semesterStart": "2025-09-01",
    // 未指定时间表时使用常规作息
    "defaultTimeLayout": "regular",
  },

  // 第 9-18 周的周一改用冬季作息；其余周次/星期回退 defaultTimeLayout
  "dayLayouts": {
    "mon": [ { "weeks": "9-18", "layout": "winter" } ],
  },

  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
        { "id": "p2", "name": "第2节", "type": "class", "start": "08:55", "end": "09:40" },
        { "id": "p3", "name": "第3节", "type": "class", "start": "10:00", "end": "10:45" },
        // 普通短课间：interruptsSpan 为 false，连堂可以跨过它
        { "id": "recess", "name": "第3-4节课间", "type": "break", "start": "10:45", "end": "10:55", "interruptsSpan": false },
        { "id": "p4", "name": "第4节", "type": "class", "start": "10:55", "end": "11:40" },
        { "id": "lunch", "name": "午餐", "type": "break", "start": "11:40", "end": "13:30" },
        { "id": "p5", "name": "第5节", "type": "class", "start": "14:00", "end": "14:45" },
        { "id": "p6", "name": "第6节", "type": "class", "start": "14:55", "end": "15:40" },
        { "id": "p7", "name": "第7节", "type": "class", "start": "15:55", "end": "16:40" },
      ],
    },
    "winter": {
      "name": "冬季作息",
      // 复用 regular 的 id（同 id = 同一节课），整体后移 10 分钟；grid 无需改动
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:10", "end": "08:55" },
        { "id": "p2", "name": "第2节", "type": "class", "start": "09:05", "end": "09:50" },
        { "id": "p3", "name": "第3节", "type": "class", "start": "10:10", "end": "10:55" },
        // 与 regular 的 recess 同 id，同样不打断连堂
        { "id": "recess", "name": "第3-4节课间", "type": "break", "start": "10:55", "end": "11:05", "interruptsSpan": false },
        { "id": "p4", "name": "第4节", "type": "class", "start": "11:05", "end": "11:50" },
        { "id": "lunch", "name": "午餐", "type": "break", "start": "11:50", "end": "13:40" },
        { "id": "p5", "name": "第5节", "type": "class", "start": "14:10", "end": "14:55" },
        { "id": "p6", "name": "第6节", "type": "class", "start": "15:05", "end": "15:50" },
        { "id": "p7", "name": "第7节", "type": "class", "start": "16:05", "end": "16:50" },
      ],
    },
  },

  "subjects": {
    "chinese":   { "name": "语文", "color": "#C0392B", "teacher": "张老师" },
    "math":      { "name": "数学", "color": "#2980B9" },
    "english":   { "name": "英语", "color": "#27AE60" },
    "physics":   { "name": "物理", "color": "#8E44AD" },
    "chemistry": { "name": "化学", "color": "#D35400" },
    "pe":        { "name": "体育", "color": "#16A085" },
  },

  "grid": {
    "mon": {
      /* 第1节 */ "p1": [ { "weeks": "1-20", "subject": "chinese" } ],
      /* 第2节 */ "p2": [ { "weeks": "1-20", "subject": "math" } ],
      /* 第3节：单周物理连堂（第3-4节，可跨 recess），双周化学单节 */
      "p3": [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "physics", "span": 2 },
        { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
      ],
      /* 第4节：单周由 p3 的 span 规则覆盖，双周无课 */ "p4": [],
      /* 第5节 */ "p5": [ { "weeks": "1-20", "subject": "english" } ],
      /* 第6节：单周体育、双周物理 */
      "p6": [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "pe" },
        { "weeks": "1-20", "weekParity": "even", "subject": "physics" },
      ],
      // 第7节无课；缺失的格子等同于空
    },
    "tue": {
      "p1": [ { "weeks": "1-20", "subject": "math" } ],
      "p2": [ { "weeks": "1-20", "subject": "chinese" } ],
      "p3": [ { "weeks": "1-20", "subject": "english" } ],
      // 第4节无课；缺失的格子等同于空
      "p5": [ { "weeks": "1-20", "subject": "chemistry" } ],
      "p6": [],
      // 第7节无课
    },
    // 其余工作日从略（本示例中 wed-fri 全天为空）
    // 周末不出现 = 全天空
  }
}
```

该示例的判定结果（与 `shared/fixtures/expected.json` 一致）：

| 时刻（2025 年） | 周次 | `current` | `currentBreak` | `next` |
| --- | --- | --- | --- | --- |
| 09-01 10:20 | 第 1 周（单周） | `p3` 物理，`blockStart: "p3"`，`span: 2` | `null` | `p5` 英语，`blockStart: "p5"`，`span: 1`（跳过块内 `p4`） |
| 09-01 10:50 | 第 1 周（单周） | `null` | `recess`（10:45–10:55） | `p4` 物理，`blockStart: "p3"`，`span: 2` |
| 09-01 11:00 | 第 1 周（单周） | `p4` 物理，`blockStart: "p3"`，`span: 2` | `null` | `p5` 英语，`blockStart: "p5"`，`span: 1` |
| 09-08 10:20 | 第 2 周（双周） | `p3` 化学，`blockStart: "p3"`，`span: 1` | `null` | `p5` 英语，`blockStart: "p5"`，`span: 1` |
| 09-08 11:00 | 第 2 周（双周） | `null`（`p4` 本周无课） | `null` | `p5` 英语，`blockStart: "p5"`，`span: 1` |
| 10-20 08:05 | 第 8 周 | `p1` 语文，`blockStart: "p1"`，`span: 1` | `null` | `p2` 数学，`blockStart: "p2"`，`span: 1` |
| 11-03 08:05 | 第 10 周 | `null`（winter 第 1 节 08:10 才开始） | `null` | `p1` 语文，`blockStart: "p1"`，`span: 1` |

注意 09-01 10:20 的 `next` 是 `p5`：当前课 `p3` 命中一个 `span: 2` 的连堂块，`next` 必须跳过块内剩余的 `p4`。

10-20（第 8 周）未命中 `dayLayouts` 的 `9-18` 规则，因此仍用 `regular`，08:05 已在上第 1 节语文；11-03（第 10 周）命中规则，改用 `winter`，第 1 节 08:10 才开始，所以 08:05 的 `current` 为 `null`，`next` 是第 1 节语文。

**反例：大课间打断连堂。** 如果把上面的 `recess` 换成未写 `interruptsSpan` 的 break（默认 `true`）：

```jsonc
{ "id": "big-break", "name": "大课间", "type": "break", "start": "10:45", "end": "10:55" },
```

而 `p3` 仍声明 `"span": 2`，则文件解析失败：`p3` 到 `p4` 之间存在打断型 break。读取端必须拒绝整个文件并报错，**不能把 `span` 截断成 1，也不能忽略该规则继续求值**。负向语料 `shared/fixtures/invalid-span-across-break.schedule.jsonc` 覆盖该情况，四端解析器都必须拒绝它。

## 示例二：大学周次范围课表

大学场景：同一节课在不同周次范围上是不同的课。学期 2025-09-08（周一）开始。周一第 1 节前 8 周是高等数学，第 9 周起换成程序设计；周一第 3 节仅单周有大学英语；周一第 5 节只在第 3–6 周和第 10 周有大学物理；周三第 2 节第 9 周起加开高等数学。中午 12:10–14:00 为午餐 break。该示例**未配置 `dayLayouts`**，所有判定都使用 `meta.defaultTimeLayout`（`regular`），行为与引入 `dayLayouts` 前的 v2 文件完全一致。

```jsonc
// 大学周次范围课表示例：前 8 周 / 后 8 周不同课 + 教室
// 与 docs/format.md 示例二内容一致
{
  "formatVersion": 2,

  "meta": {
    "name": "2025 秋季学期 · 计算机一班",
    // 本学期 2025-09-08（周一）开始
    "semesterStart": "2025-09-08",
    "defaultTimeLayout": "regular",
  },

  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:30", "end": "09:15" },
        { "id": "p2", "name": "第2节", "type": "class", "start": "09:25", "end": "10:10" },
        { "id": "p3", "name": "第3节", "type": "class", "start": "10:30", "end": "11:15" },
        { "id": "p4", "name": "第4节", "type": "class", "start": "11:25", "end": "12:10" },
        { "id": "lunch", "name": "午餐", "type": "break", "start": "12:10", "end": "14:00" },
        { "id": "p5", "name": "第5节", "type": "class", "start": "14:00", "end": "14:45" },
        { "id": "p6", "name": "第6节", "type": "class", "start": "14:55", "end": "15:40" },
      ],
    },
  },

  "subjects": {
    // 科目可以带默认教室，规则里的 location 会覆盖它
    "calculus":    { "name": "高等数学",   "color": "#4A90D9", "teacher": "王教授", "location": "A-101" },
    "programming": { "name": "程序设计基础", "shortName": "程序设计", "color": "#50A14F", "teacher": "李老师" },
    "english":     { "name": "大学英语",   "color": "#E5C07B", "teacher": "Smith" },
    "physics":     { "name": "大学物理",   "color": "#C678DD" },
  },

  "grid": {
    "mon": {
      /* 第1节：1-8 周高数，9-16 周换成程序设计 */
      "p1": [
        { "weeks": "1-8",  "subject": "calculus" },
        { "weeks": "9-16", "subject": "programming", "location": "B-203" },
      ],
      /* 第2节无课 */ "p2": [],
      /* 第3节：仅单周有大学英语 */
      "p3": [ { "weeks": "1-16", "weekParity": "odd", "subject": "english", "location": "C-305" } ],
      /* 第4节无课 */ "p4": [],
      /* 第5节：只在第 3-6 周和第 10 周 */
      "p5": [ { "weeks": "3-6,10", "subject": "physics" } ],
      // 第6节无课；缺失的格子等同于空
    },
    "wed": {
      // 第1节无课
      /* 第2节：第 9 周起加开高数 */
      "p2": [ { "weeks": "9-16", "subject": "calculus", "location": "A-102" } ],
      // 第3-6节无课；缺失的格子等同于空
    },
  }
}
```

该示例没有使用 `span`，所有连堂字段都取默认值：每个 `current` / `next` 的 `blockStart` 都等于 `slot`、`span` 为 `1`。例如 `2025-09-08T08:45`（第 1 周）的 `current` 是：

```jsonc
{ "slot": "p1", "slotName": "第1节", "blockStart": "p1", "span": 1, "subject": "calculus", "location": "A-101" }
```

`next` 是（单周第 3 节有大学英语）：

```jsonc
{ "slot": "p3", "slotName": "第3节", "blockStart": "p3", "span": 1, "subject": "english", "location": "C-305" }
```
