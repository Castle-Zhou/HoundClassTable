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
- **v2 不兼容 v1**：v1 的 `timeSlots` 数组已被删除，`grid` 从按索引的数组改为按 id 的字典；`formatVersion` 必须为 `2`。读取端遇到 `1` 或其他不认识的版本应当拒绝并提示，不得按 v1 或混合结构解析。

## 顶层结构

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `formatVersion` | 整数 | 是 | 格式版本。v2 恒为 `2`。 |
| `meta` | 对象 | 是 | 课表元信息，见下。 |
| `timeLayouts` | 字典 | 是 | 时间表字典，key 为时间表 id，见下。 |
| `subjects` | 字典 | 是 | 科目字典，见下。 |
| `grid` | 字典 | 是 | 课表网格，以时间点 id 为 key，见下。 |

### meta

```jsonc
"meta": {
  "name": "高二（3）班 秋季课表",  // 课表名称，任意字符串
  "semesterStart": "2025-09-01",  // 学期第一周周一的日期，"YYYY-MM-DD"
  "defaultTimeLayout": "regular", // 默认使用的时间表 id，必须存在于 timeLayouts
}
```

- `semesterStart` 是周次计算的锚点：**第 1 周 = 包含 `semesterStart` 的那一周**（即 `semesterStart` 起每 7 天为一周）。
- `semesterStart` 本身应当是周一；读取端不强制校验，直接以该日期为第 1 周第 1 天起算。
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
{ "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" }
```

- `id`：时间点 id，字符串。同一套时间表内必须唯一；**在课表的所有时间表之间保持稳定**。不同时间表复用同一个 id 表示同一节课（例如两套作息的 `p1` 都是第 1 节）。id 是 `grid` 的 key，不要求可排序，也不要用数组下标代替。
- `name`：显示名，必填。判定结果中的 `slotName` 取自当前生效时间表的这一项。
- `type`：仅允许 `"class"` 或 `"break"`。`class` 是上课节次，参与 `grid` 匹配与下一课计算；`break` 是休息时段（午餐、课间操等），不参与 `grid` 匹配。
- `start` / `end`：`"HH:MM"`（24 小时制，本地时间），`start` 必须早于 `end`。
- 时间表的 `entries` 正常不应互相重叠。若出现重叠，按数组顺序取**第一个**满足 `start <= t < end` 的项。

**多套时间表**：

- `timeLayouts` 可以只含一套，也可以含多套（例如夏季/冬季）。多套之间通过复用相同 id 对应同一节课，`grid` 因而不需要为每套作息复制一份。
- 同一 id 在不同时间表中可以有不同 `start` / `end`，也可以有不同 `name`；`grid` 只认 id，不关心具体钟点。
- 当前生效的时间表由调用方选择；未指定时使用 `meta.defaultTimeLayout`。当前版本默认只使用 `defaultTimeLayout`，但多套时间表的语义按本文档定义（读取端可在测试或后续 UI 中显式选择，例如 `expected.json` 的 `layout` 字段）。
- 切换时间表只改变时间点、显示名与 break 时段，不改变 `subjects` 与 `grid`。当前时间表中不存在的 id 不会被遍历到，`grid` 中对应的格子在该时间表下被忽略。

### subjects

科目字典。key 为科目 id（字符串，建议小写英文），value：

```jsonc
"physics": {
  "name": "物理",            // 显示名，必填
  "color": "#8E44AD",        // "#RRGGBB" 十六进制颜色，必填
  "teacher": "张老师",        // 可选
  "location": "B-201",       // 可选，该科目的默认教室
}
```

- `location` 是**默认教室**，可被 grid 规则中的 `location` 覆盖。

### grid

课表网格。第一层 key 为星期，取值为三字母小写英文：`"mon"`、`"tue"`、`"wed"`、`"thu"`、`"fri"`、`"sat"`、`"sun"`。第二层 key 为**时间点 id**（`class` 类型的 entry id），value 为该格子的**周次规则数组**：

```jsonc
"mon": {
  "p1": [ { "weeks": "1-20", "subject": "chinese" } ],
  "p3": [
    { "weeks": "1-20", "weekParity": "odd",  "subject": "physics" },
    { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
  ],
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
}
```

规则匹配语义：

- 给定周次 `w`，逐条检查格子内的规则，**取第一条命中的规则**。
- 一条规则命中，当且仅当：
  - `w` 落在 `weeks` 的某个周次或闭区间（含端点）内；且
  - `weekParity` 省略，或 `w` 的奇偶性与之相符（`odd` = 奇数周，`even` = 偶数周）。
- 没有任何规则命中时，该格子视为无课。
- `subject` 必须存在于 `subjects` 字典中，否则为文件错误。

## 当前课 / 下一课的判定语义

输入：一个带日期的本地时间 `t`（年月日 + 时分），以及可选的时间表选择。输出：周次 `w`、当前课 `current`、当前休息时段 `currentBreak`、下一课 `next`。

1. **周次**：`w = floor((t 的日期 - semesterStart) / 7 天) + 1`。
   - `t` 的日期早于 `semesterStart` 时，**一律按第 1 周处理**（clamp 到第 1 周，而不是视为非法）。这是各端必须统一的取舍。
2. **星期**：由 `t` 的日期取星期，映射到 `grid` 的 key。
3. **时间表**：调用方指定了 `layout` 时使用 `timeLayouts[layout]`，否则使用 `meta.defaultTimeLayout`。后续的 entry 遍历、`slotName` 与 break 信息都取自当前生效的时间表。
4. **当前时段**：按 `entries` 数组顺序遍历，取第一个满足 `start <= t < end` 的项（**起点闭、终点开**）。
   - 该项是 `break`：`current = null`，`currentBreak = { id, name, start, end }`。
   - 该项是 `class`：`currentBreak = null`；再按该周次匹配 `grid[星期][entry.id]` 的规则：
     - 命中：`current = { slot: entry.id, slotName: entry.name, subject, location }`；
     - 无命中（该节此周无课）：`current = null`。
   - 没有任何 entry 包含 `t`（两节之间、第一节课前、最后一节课后）：`current = null` 且 `currentBreak = null`。
5. **下一课**：只考察**今天**、当前生效时间表中 `type == "class"` 且 `start > t` 的 entry，按 `entries` 顺序找第一个在 `grid[星期][entry.id]` 中有命中规则的格子，作为 `next`。
   - `break` 跳过，不参与下一课。
   - 当前正在上的课（`start <= t`）不算“下一课”，即使它没有命中规则也不会回退。
   - **不跨天**：今天后续没有课了，`next = null`。不得回绕到明天。
   - 若当前时间位于 `break` 内，`next` 自然是 break 之后第一节有课的 class entry。
6. **location 取值**：命中规则的 `location` 优先；省略时取科目的默认 `location`；两者都没有则为 `null`。
7. **对象形状**：
   - `current` / `next` 为 `null`，或：

     ```jsonc
     {
       "slot": "p1",              // 时间点 id（字符串，grid 的 key）
       "slotName": "第1节",       // 当前时间表中该 entry 的 name
       "subject": "chinese",      // 科目 id（subjects 字典的 key）
       "location": null,          // 解析后的教室字符串，或 null
     }
     ```

   - `currentBreak` 为 `null`，或：

     ```jsonc
     { "id": "lunch", "name": "午餐", "start": "11:40", "end": "13:30" }
     ```

     `currentBreak` 只在 `t` 落在 `break` entry 内时出现；落在 `class` entry 内但该周无课时，`current` 与 `currentBreak` 都为 `null`。

## 示例一：高中固定课表（单双周轮换 + 多套作息）

高中场景：每周课表固定，仅个别课程按单双周轮换；默认使用常规作息，另有一套冬季作息，复用相同的时间点 id，所有时间整体后移 10 分钟。学期 2025-09-01（周一）开始。

```jsonc
// 高中固定课表示例：单双周轮换 + 多套作息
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

  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
        { "id": "p2", "name": "第2节", "type": "class", "start": "08:55", "end": "09:40" },
        { "id": "p3", "name": "第3节", "type": "class", "start": "10:00", "end": "10:45" },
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
      /* 第3节：单周物理、双周化学 */
      "p3": [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "physics" },
        { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
      ],
      /* 第4节无课 */ "p4": [],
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

## 示例二：大学周次范围课表

大学场景：同一节课在不同周次范围上是不同的课。学期 2025-09-08（周一）开始。周一第 1 节前 8 周是高等数学，第 9 周起换成程序设计；周一第 3 节仅单周有大学英语；周一第 5 节只在第 3–6 周和第 10 周有大学物理；周三第 2 节第 9 周起加开高等数学。中午 12:10–14:00 为午餐 break。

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
    "programming": { "name": "程序设计基础", "color": "#50A14F", "teacher": "李老师" },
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
