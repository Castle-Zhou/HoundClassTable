# schedule.jsonc 格式规范

> 本文档是 HoundClassTable 各端的**唯一契约**。macOS、Windows/Linux、Android、shared/web 各自原生实现解析与计算，不共享内核代码；一致性完全由本文档和 `shared/fixtures/` 测试语料保证。任何字段或语义的变更都必须先改本文档并同步 fixtures。

## 概述

一个课表对应一个文件：`schedule.jsonc`。

- 格式为 **JSONC**（JSON with Comments）：
  - 允许 `//` 行注释与 `/* */` 块注释。
  - 允许尾逗号（trailing comma）。
  - 除上述两点外，语法与 JSON 一致（双引号字符串、UTF-8 编码）。
- 设计目标是**人类可读、可手改**。字段名固定小写，注释只用于说明，不携带语义。
- 时间字符串一律本地时间，不带时区；文件中不存储时区信息。

## 顶层结构

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `formatVersion` | 整数 | 是 | 格式版本。当前恒为 `1`。读取端遇到不认识的版本应当拒绝并提示。 |
| `meta` | 对象 | 是 | 课表元信息，见下。 |
| `timeSlots` | 数组 | 是 | 时间槽列表，见下。 |
| `subjects` | 字典 | 是 | 科目字典，见下。 |
| `grid` | 字典 | 是 | 课表网格，见下。 |

### meta

```jsonc
"meta": {
  "name": "高二（3）班 秋季课表",  // 课表名称，任意字符串
  "semesterStart": "2025-09-01",  // 学期第一周周一的日期，"YYYY-MM-DD"
}
```

- `semesterStart` 是周次计算的锚点：**第 1 周 = 包含 `semesterStart` 的那一周**（即 `semesterStart` 起每 7 天为一周）。
- `semesterStart` 本身应当是周一；读取端不强制校验，直接以该日期为第 1 周第 1 天起算。

### timeSlots

时间槽数组，每项：

```jsonc
{ "name": "第1节", "start": "08:00", "end": "08:45" }
```

- `start` / `end` 为 `"HH:MM"`（24 小时制，本地时间），`start` 必须早于 `end`。
- **数组顺序即节次序号**：第 1 个元素是第 1 节，以此类推。序号从 1 开始。
- 当前版本一份课表只有一套作息时间。[todo] 多套作息（夏季/冬季）计划在后续版本支持，格式将向后兼容扩展。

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

课表网格。key 为星期，取值为三字母小写英文：`"mon"`、`"tue"`、`"wed"`、`"thu"`、`"fri"`、`"sat"`、`"sun"`。

- value 为数组，**索引对应 `timeSlots` 的节次**：索引 0 = 第 1 节，索引 1 = 第 2 节，以此类推。
- 数组长度允许短于 `timeSlots`，缺失的尾部格子视为空数组 `[]`。
- 未出现的星期 key 视为该日全天空（等价于所有格子为 `[]`）。
- 空格子（该节无课）用空数组 `[]` 表示。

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

输入：一个带日期的本地时间 `t`（年月日 + 时分）。输出：周次 `w`、当前课 `current`、下一课 `next`。

1. **周次**：`w = floor((t 的日期 - semesterStart) / 7 天) + 1`。
   - `t` 的日期早于 `semesterStart` 时，**一律按第 1 周处理**（ clamp 到第 1 周，而不是视为非法）。这是各端必须统一的取舍。
2. **星期**：由 `t` 的日期取星期，映射到 `grid` 的 key。
3. **当前节次**：找到满足 `start <= t 的时间 < end` 的时间槽（**起点闭、终点开**）。落在两节之间、第一节开始之前、最后一节结束之后，则当前节次为空，`current = null`。
   - 当前节次存在时，按上面的规则匹配取该格子的命中规则；命中则 `current = { slot, subject, location }`，无命中（该节此周无课）则 `current = null`。
4. **下一课**：在**今天**当前时刻之后的各节次中，按节次顺序找第一个有命中规则的格子，作为 `next`。
   - 若当前正在上课，也从当前节次之后开始找（当前课不算"下一课"）。
   - **不跨天**：今天后续没有课了，`next = null`。不得回绕到明天。
5. **location 取值**：命中规则的 `location` 优先；省略时取科目的默认 `location`；两者都没有则为 `null`。

`current` / `next` 的值要么为 `null`，要么是对象：

```jsonc
{ "slot": 3, "subject": "physics", "location": null }
//  slot: 节次数字（从 1 开始）
//  subject: 科目 id（ subjects 字典的 key ）
//  location: 解析后的教室字符串，或 null
```

## 示例一：高中固定课表（单双周轮换）

高中场景：每周课表固定，仅个别课程按单双周轮换。学期 2025-09-01（周一）开始。

```jsonc
// 高中固定课表示例：单双周轮换
// 与 shared/fixtures/high-school.schedule.jsonc 内容一致
{
  "formatVersion": 1,

  "meta": {
    "name": "高二（3）班 秋季课表",
    // 2025-09-01 是周一，第 1 周从这一天开始
    "semesterStart": "2025-09-01",
  },

  "timeSlots": [
    { "name": "第1节", "start": "08:00", "end": "08:45" },
    { "name": "第2节", "start": "08:55", "end": "09:40" },
    { "name": "第3节", "start": "10:00", "end": "10:45" },
    { "name": "第4节", "start": "10:55", "end": "11:40" },
    { "name": "第5节", "start": "14:00", "end": "14:45" },
    { "name": "第6节", "start": "14:55", "end": "15:40" },
    { "name": "第7节", "start": "15:55", "end": "16:40" },
  ],

  "subjects": {
    "chinese":   { "name": "语文", "color": "#C0392B", "teacher": "张老师" },
    "math":      { "name": "数学", "color": "#2980B9" },
    "english":   { "name": "英语", "color": "#27AE60" },
    "physics":   { "name": "物理", "color": "#8E44AD" },
    "chemistry": { "name": "化学", "color": "#D35400" },
    "pe":        { "name": "体育", "color": "#16A085" },
  },

  "grid": {
    "mon": [
      /* 第1节 */ [ { "weeks": "1-20", "subject": "chinese" } ],
      /* 第2节 */ [ { "weeks": "1-20", "subject": "math" } ],
      /* 第3节：单周物理、双周化学 */
      [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "physics" },
        { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
      ],
      /* 第4节 */ [],
      /* 第5节 */ [ { "weeks": "1-20", "subject": "english" } ],
      /* 第6节：单周体育、双周物理 */
      [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "pe" },
        { "weeks": "1-20", "weekParity": "even", "subject": "physics" },
      ],
      /* 第7节 */ [],
    ],
    "tue": [
      [ { "weeks": "1-20", "subject": "math" } ],
      [ { "weeks": "1-20", "subject": "chinese" } ],
      [ { "weeks": "1-20", "subject": "english" } ],
      [],
      [ { "weeks": "1-20", "subject": "chemistry" } ],
      [],
      [],
    ],
    // 其余工作日从略（本示例中 wed-fri 全天为空）
    // 周末不出现 = 全天空
  }
}
```

## 示例二：大学周次范围课表

大学场景：同一节课在不同周次范围上是不同的课。学期 2025-09-08（周一）开始。周一第 1 节前 8 周是高等数学，第 9 周起换成程序设计；周一第 3 节仅单周有大学英语；周一第 5 节只在第 3–6 周和第 10 周有大学物理；周三第 2 节第 9 周起加开高等数学。

```jsonc
// 大学周次范围课表示例：前 8 周 / 后 8 周不同课 + 教室
// 与 shared/fixtures/university.schedule.jsonc 内容一致
{
  "formatVersion": 1,

  "meta": {
    "name": "2025 秋季学期 · 计算机一班",
    // 本学期 2025-09-08（周一）开始
    "semesterStart": "2025-09-08",
  },

  "timeSlots": [
    { "name": "第1节", "start": "08:30", "end": "09:15" },
    { "name": "第2节", "start": "09:25", "end": "10:10" },
    { "name": "第3节", "start": "10:30", "end": "11:15" },
    { "name": "第4节", "start": "11:25", "end": "12:10" },
    { "name": "第5节", "start": "14:00", "end": "14:45" },
    { "name": "第6节", "start": "14:55", "end": "15:40" },
  ],

  "subjects": {
    // 科目可以带默认教室，规则里的 location 会覆盖它
    "calculus":    { "name": "高等数学",   "color": "#4A90D9", "teacher": "王教授", "location": "A-101" },
    "programming": { "name": "程序设计基础", "color": "#50A14F", "teacher": "李老师" },
    "english":     { "name": "大学英语",   "color": "#E5C07B", "teacher": "Smith" },
    "physics":     { "name": "大学物理",   "color": "#C678DD" },
  },

  "grid": {
    "mon": [
      /* 第1节：1-8 周高数，9-16 周换成程序设计 */
      [
        { "weeks": "1-8",  "subject": "calculus" },
        { "weeks": "9-16", "subject": "programming", "location": "B-203" },
      ],
      /* 第2节 */ [],
      /* 第3节：仅单周有大学英语 */
      [ { "weeks": "1-16", "weekParity": "odd", "subject": "english", "location": "C-305" } ],
      /* 第4节 */ [],
      /* 第5节：只在第 3-6 周和第 10 周 */
      [ { "weeks": "3-6,10", "subject": "physics" } ],
      /* 第6节 */ [],
    ],
    "wed": [
      [],
      /* 第2节：第 9 周起加开高数 */
      [ { "weeks": "9-16", "subject": "calculus", "location": "A-102" } ],
      [],
      [],
      [],
      [],
    ],
  }
}
```
