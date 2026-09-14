# shared/fixtures — 跨端测试语料

## 用途

HoundClassTable 各平台（macOS、Windows/Linux、Android）各自原生实现课表解析与"当前课/下一课"计算，不共享内核代码。行为一致性靠两样东西保证：

1. [`docs/format.md`](../../docs/format.md) 的格式与语义契约；
2. 本目录的测试语料——所有端的内核单测都必须跑同一批 fixture，并逐项比对 `expected.json`。

## 文件

- `high-school.schedule.jsonc`：高中场景。固定课表 + 单双周轮换（`weekParity`）。学期 2025-09-01（周一）开始。
- `university.schedule.jsonc`：大学场景。周次范围规则（`weeks` 区间与逗号列表）、前 8 周/后 8 周换课、教室覆盖（规则 `location` 覆盖科目默认教室）。学期 2025-09-08（周一）开始。
- `expected.json`：期望结果。每个 case 给出课表文件、求值时刻 `at`（带时区的本地时间），以及期望的 `week` / `current` / `next`。

两个课表文件与 `docs/format.md` 中的示例一、示例二保持一致，改任何一边都要同步另一边。

## expected.json 结构

```jsonc
{
  "cases": [
    {
      "file": "high-school.schedule.jsonc",   // 课表文件名（本目录内）
      "at": "2025-09-01T08:25:00+08:00",       // 求值时刻，ISO 8601 本地时间
      "expect": {
        "week": 1,                             // 期望周次（semesterStart 起每 7 天一周；早于学期开始按第 1 周）
        "current": null,                       // 当前课：null 或下面对象
        "next": { "slot": 1, "subject": "chinese", "location": null }
      }
    }
  ]
}
```

`current` / `next` 为 `null`，或对象：

- `slot`：节次数字，从 1 开始（对应 `timeSlots` 顺序）。
- `subject`：科目 id（`subjects` 字典的 key，不是显示名）。
- `location`：解析后的教室（规则 `location` 优先，其次科目默认 `location`，否则 `null`）。

判定语义（周次计算、时间槽起闭终开、规则按序取第一条命中、下一课不跨天等）以 `docs/format.md` 为准。

## 各端如何消费

各端内核单测的统一流程：

1. 读取 `expected.json`，遍历 `cases`。
2. 对每个 case：加载 `file` 指定的 `.jsonc` 课表（用本端自己的 JSONC 解析器），按 `format.md` 的语义在 `at` 时刻求值。
3. 比对 `week`、`current`、`next` 三项，逐字段相等（`location: null` 与缺省不可混用）。
4. 任一 case 不符即测试失败。

覆盖场景包括：课中、课间、课前、放学后、单周、双周、周次边界（大学第 8 周 vs 第 9 周换课）、周末、早于学期开始、下一课不跨天、教室覆盖与缺省。新增语义时应当同步补充 fixture 与 case。
