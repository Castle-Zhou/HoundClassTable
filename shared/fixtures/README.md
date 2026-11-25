# shared/fixtures — 跨端测试语料

## 用途

HoundClassTable 各平台（macOS、Windows/Linux、Android）各自原生实现课表解析与"当前课/下一课"计算，不共享内核代码。行为一致性靠两样东西保证：

1. [`docs/format.md`](../../docs/format.md) 的格式与语义契约；
2. 本目录的测试语料——所有端的内核单测都必须跑同一批 fixture，并逐项比对 `expected.json`。

## 文件

- `high-school.schedule.jsonc`：高中场景，格式 v2。两套时间表：默认的 `regular`（常规作息）与 `winter`（冬季作息，复用相同 entry id、整体后移 10 分钟），固定课表 + 单双周轮换（`weekParity`），中午有 `lunch` break。学期 2025-09-01（周一）开始。
- `university.schedule.jsonc`：大学场景，格式 v2。单套 `regular` 时间表；周次范围规则（`weeks` 区间与逗号列表）、前 8 周/后 8 周换课、教室覆盖（规则 `location` 覆盖科目默认教室），中午有 `lunch` break。学期 2025-09-08（周一）开始。
- `expected.json`：期望结果。每个 case 给出课表文件、求值时刻 `at`（带时区的本地时间）、可选的时间表 `layout`，以及期望的 `week` / `current` / `currentBreak` / `next`。

两个课表文件与 `docs/format.md` 中的示例一、示例二保持一致，改任何一边都要同步另一边。

## v2 结构要点

v2 把「时间表」与「课程表」分离，`formatVersion` 必须为 `2`，且与 v1 不兼容（没有 `timeSlots`，`grid` 不再按数组下标索引）。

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
        { "id": "lunch", "name": "午餐", "type": "break", "start": "11:40", "end": "13:30" },
      ],
    },
    // 其他时间表复用相同 id 表示同一节课
  },
  "subjects": { /* 与 v1 相同 */ },
  "grid": {
    // 星期 -> 时间点 id -> 周次规则数组；缺失的格子视为空
    "mon": {
      "p1": [ { "weeks": "1-20", "subject": "chinese" } ],
    },
  },
}
```

- `entries[].type` 仅 `"class"` / `"break"`；`start < end`；`start` / `end` 为本地 `"HH:MM"`。
- 时间点 id 是稳定标识，也是 `grid` 的 key。调整作息时间不需要改 `grid`。
- `grid` 缺失的星期或格子等同空；`break` 不参与 `grid` 匹配。
- 判定语义（周次计算、当前时段起点闭终点开、break 产生 `currentBreak`、规则按序取第一条命中、下一课不跨天等）以 `docs/format.md` 为准。

## expected.json 结构

```jsonc
{
  "cases": [
    {
      "file": "high-school.schedule.jsonc",     // 课表文件名（本目录内）
      "at": "2025-09-01T08:25:00+08:00",         // 求值时刻，ISO 8601 本地时间
      "layout": "winter",                        // 可选；省略 = meta.defaultTimeLayout
      "expect": {
        "week": 1,                               // 期望周次（semesterStart 起每 7 天一周；早于学期开始按第 1 周）
        "current": {                             // 当前课：null 或对象
          "slot": "p1",                          // 时间点 id（字符串）
          "slotName": "第1节",                   // 当前时间表中该 entry 的 name
          "subject": "chinese",                  // 科目 id（subjects 字典的 key）
          "location": null,                      // 解析后的教室，或 null
        },
        "currentBreak": null,                    // 当前 break：null 或 { id, name, start, end }
        "next": { "slot": "p2", "slotName": "第2节", "subject": "math", "location": null },
      },
    },
  ],
}
```

- `layout` 只在需要覆盖 `meta.defaultTimeLayout` 时出现；各端选择该时间表进行求值。
- `current` / `next` 为 `null`，或含 `slot`、`slotName`、`subject`、`location` 四个字段的对象。`slot` 是 id 字符串，不是节次数字。
- `currentBreak` 每个 case 都必须显式给出：平时为 `null`，落在 break 内时为 `{ "id", "name", "start", "end" }`（取自当前生效时间表）。
- `slotName` 也取自当前生效时间表；同 id 在不同时间表中可以改名。
- `location`：规则 `location` 优先，其次科目默认 `location`，否则 `null`。

## 各端如何消费

各端内核单测的统一流程：

1. 读取 `expected.json`，遍历 `cases`。
2. 对每个 case：加载 `file` 指定的 `.jsonc` 课表（用本端自己的 JSONC 解析器，需支持注释与尾逗号），按 case 的 `layout` 或课表的 `defaultTimeLayout` 选择时间表，按 `format.md` 的语义在 `at` 时刻求值。
3. 比对 `week`、`current`、`currentBreak`、`next` 四项，逐字段相等（`null` 与缺省不可混用；`current` / `next` 对象的四个字段都必须存在）。
4. 任一 case 不符即测试失败。

覆盖场景包括：课中、课间、课前、午餐 break、放学后、单周、双周、周次边界（大学第 8 周 vs 第 9 周换课）、周末、早于学期开始、下一课不跨天、下一课为空、教室覆盖与缺省、默认时间表与显式 `winter` 时间表。新增语义时应当同步补充 fixture 与 case。
