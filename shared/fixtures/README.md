# shared/fixtures — 跨端测试语料

## 用途

HoundClassTable 各平台（macOS、Windows/Linux、Android）各自原生实现课表解析与"当前课/下一课"计算，不共享内核代码。行为一致性靠两样东西保证：

1. [`docs/format.md`](../../docs/format.md) 的格式与语义契约；
2. 本目录的测试语料——所有端的内核单测都必须跑同一批 fixture，并逐项比对 `expected.json`。

## 文件

- `high-school.schedule.jsonc`：高中场景，格式 v2。两套时间表：默认的 `regular`（常规作息）与 `winter`（冬季作息，复用相同 entry id、整体后移 10 分钟）；固定课表 + 单双周轮换（`weekParity`）；单周第 3 节物理连堂到第 4 节（`span: 2`），两节之间是 `interruptsSpan: false` 的 `recess` 短课间；中午有 `lunch` break。学期 2025-09-01（周一）开始。
- `university.schedule.jsonc`：大学场景，格式 v2。单套 `regular` 时间表；周次范围规则（`weeks` 区间与逗号列表）、前 8 周/后 8 周换课、教室覆盖（规则 `location` 覆盖科目默认教室），中午有 `lunch` break。不使用 `span`，用于验证缺省值：所有输出对象的 `blockStart == slot`、`span == 1`。学期 2025-09-08（周一）开始。
- `invalid-span-across-break.schedule.jsonc`：**负向语料，不是有效课表**。基于 high-school，把第 3、4 节之间的短课间换成打断型「大课间」（省略 `interruptsSpan`，即默认 `true`），而 `p3` 仍声明 `span: 2`。四端解析器都必须拒绝该文件并报错，不能把 `span` 截断成 `1`。该文件**不出现在** `expected.json` 中。
- `expected.json`：期望结果。每个 case 给出课表文件、求值时刻 `at`（带时区的本地时间）、可选的时间表 `layout`，以及期望的 `week` / `current` / `currentBreak` / `next`。

两个有效课表文件与 `docs/format.md` 中的示例一、示例二保持一致，改任何一边都要同步另一边。`invalid-span-across-break.schedule.jsonc` 是新增的负向文件，文档中作为反例说明。

## v2 结构要点

v2 把「时间表」与「课程表」分离，`formatVersion` 必须为 `2`，且与 v1 不兼容（没有 `timeSlots`，`grid` 不再按数组下标索引）。连堂是 v2 的**向后兼容可选扩展**，不升版本：不使用 `span` / `interruptsSpan` 的旧文件仍然有效。

```jsonc
{
  "formatVersion": 2,
  "meta": {
    "name": "高二（3）班 秋季课表",
    "semesterStart": "2025-09-01",
    "defaultTimeLayout": "regular",   // 必填，必须存在于 timeLayouts
  },
  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        // 按 start 升序；同一 layout 内 id 唯一
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
        { "id": "p3", "name": "第3节", "type": "class", "start": "10:00", "end": "10:45" },
        // interruptsSpan 可选，默认 true；false = 普通短课间，允许连堂跨过
        { "id": "recess", "name": "第3-4节课间", "type": "break", "start": "10:45", "end": "10:55", "interruptsSpan": false },
        { "id": "p4", "name": "第4节", "type": "class", "start": "10:55", "end": "11:40" },
        { "id": "lunch", "name": "午餐", "type": "break", "start": "11:40", "end": "13:30" },
      ],
    },
    // 其他时间表复用相同 id 表示同一节课
  },
  "subjects": { /* 与 v1 相同 */ },
  "grid": {
    // 星期 -> 时间点 id -> 周次规则数组；缺失的格子视为空
    "mon": {
      // span 可选，默认 1；从锚点起连续覆盖 span 个 class 时间点
      "p3": [
        { "weeks": "1-20", "weekParity": "odd",  "subject": "physics", "span": 2 },
        { "weeks": "1-20", "weekParity": "even", "subject": "chemistry" },
      ],
      "p4": [],
    },
  },
}
```

- `entries[].type` 仅 `"class"` / `"break"`；`start < end`；`start` / `end` 为本地 `"HH:MM"`。
- `entries[].interruptsSpan` 仅对 `break` 有意义：`true`（默认）= 打断连堂（大课间、午餐），`false` = 普通短课间，允许连堂跨过。
- `grid` 规则的 `span` 可选，整数且 `>= 1`，默认 `1`；声明 `span > 1` 时锚点必须是 `class` 时间点。
- **连堂是规则的属性，大课间是时间点的属性**：`span` 写在规则上，`interruptsSpan` 写在 break 时间点上。跨过 `interruptsSpan != false` 的 break 的 `span` 在解析时报错，不静默截断；`span` 还必须在该文件每一套时间表中都有足够的 class 时间点。
- 时间点 id 是稳定标识，也是 `grid` 的 key。调整作息时间不需要改 `grid`。
- `grid` 缺失的星期或格子等同空；`break` 不参与 `grid` 匹配。
- 判定语义（周次计算、覆盖解析、当前课/下一课、短课间、next 跳过连堂块、下一课不跨天等）以 `docs/format.md` 为准。

## expected.json 结构

```jsonc
{
  "cases": [
    {
      "file": "high-school.schedule.jsonc",     // 课表文件名（本目录内）
      "at": "2025-09-01T11:10:00+08:00",         // 求值时刻，ISO 8601 本地时间
      "layout": "winter",                        // 可选；省略 = meta.defaultTimeLayout
      "expect": {
        "week": 1,                               // 期望周次（semesterStart 起每 7 天一周；早于学期开始按第 1 周）
        "current": {                             // 当前课：null 或对象
          "slot": "p4",                          // 当前物理时间点 id（字符串）
          "slotName": "第4节",                   // 当前时间表中该物理时间点的 name
          "blockStart": "p3",                    // 连堂起点 id；非连堂时等于 slot
          "span": 2,                             // 该规则覆盖的连续 class 时间点数；非连堂时为 1
          "subject": "physics",                  // 科目 id（subjects 字典的 key）
          "location": null,                      // 解析后的教室，或 null
        },
        "currentBreak": null,                    // 当前 break：null 或 { id, name, start, end }
        "next": {
          "slot": "p5",
          "slotName": "第5节",
          "blockStart": "p5",
          "span": 1,
          "subject": "english",
          "location": null,
        },
      },
    },
  ],
}
```

- `layout` 只在需要覆盖 `meta.defaultTimeLayout` 时出现；各端选择该时间表进行求值。
- `current` / `next` 为 `null`，或含 `slot`、`slotName`、`blockStart`、`span`、`subject`、`location` **六个字段**的对象，缺一不可。`slot` 是当前物理时间点 id，不是节次数字；`blockStart` 是连堂起点 id。
- 非连堂时 `blockStart == slot`、`span == 1`；连堂时 `slot` 是正在上的那一节（如 `p4`），`blockStart` 是块起点（如 `p3`），`span` 是块内节数（如 `2`）。
- `currentBreak` 每个 case 都必须显式给出：平时为 `null`，落在 break 内时为 `{ "id", "name", "start", "end" }`（取自当前生效时间表）。落在连堂块内的短课间时同样如此，`current` 仍为 `null`。
- `slotName` 也取自当前生效时间表；同 id 在不同时间表中可以改名。
- `location`：规则 `location` 优先，其次科目默认 `location`，否则 `null`。
- 当前共 **29 个 case**（高中 15 个、大学 14 个），覆盖连堂块起点、块内后续节、块内短课间、单双周未命中、next 跳过块等场景。

## 各端如何消费

各端内核单测的统一流程：

1. 读取 `expected.json`，遍历 `cases`。
2. 对每个 case：加载 `file` 指定的 `.jsonc` 课表（用本端自己的 JSONC 解析器，需支持注释与尾逗号），先按 `docs/format.md` 执行解析校验（包括 `span` 的校验），再按 case 的 `layout` 或课表的 `defaultTimeLayout` 选择时间表，按 `format.md` 的语义在 `at` 时刻求值。
3. 比对 `week`、`current`、`currentBreak`、`next` 四项，逐字段相等（`null` 与缺省不可混用；`current` / `next` 对象的六个字段都必须存在）。
4. 任一 case 不符即测试失败。
5. 负向测试：加载 `invalid-span-across-break.schedule.jsonc` 必须失败（解析/校验报错）。拒绝原因应是 `p3` 的 `span: 2` 跨过了 `p3` 与 `p4` 之间的打断型 break（`big-break` 未写 `interruptsSpan`，默认 `true`）。

覆盖场景包括：课中、课间、课前、午餐 break、放学后、单周、双周、周次边界（大学第 8 周 vs 第 9 周换课）、周末、早于学期开始、下一课不跨天、下一课为空、教室覆盖与缺省、默认时间表与显式 `winter` 时间表、连堂块起点与块内后续节（`blockStart`/`span`）、块内短课间（`interruptsSpan: false`）、span 规则未命中的周次、`next` 跳过当前连堂块，以及跨打断型 break 的非法 `span` 负向用例。新增语义时应当同步补充 fixture 与 case。
