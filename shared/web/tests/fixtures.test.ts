import { describe, expect, it } from "vitest";
import {
  currentAndNext,
  layoutIdFor,
  parseSchedule,
  type BreakEntry,
  type ClassEntry,
  type Schedule,
} from "../src/core/schedule";
import expectedJson from "../../fixtures/expected.json?raw";
import highSchoolJsonc from "../../fixtures/high-school.schedule.jsonc?raw";
import invalidSpanJsonc from "../../fixtures/invalid-span-across-break.schedule.jsonc?raw";
import universityJsonc from "../../fixtures/university.schedule.jsonc?raw";

/** 语料文件内容（经 Vite ?raw 原样内联，避免依赖 node:fs 类型）。 */
const FIXTURE_SOURCES: Record<string, string> = {
  "high-school.schedule.jsonc": highSchoolJsonc,
  "university.schedule.jsonc": universityJsonc,
};

interface ExpectedCase {
  file: string;
  /** ISO 8601 本地时间（带时区偏移，如 "2025-09-01T08:25:00+08:00"）。 */
  at: string;
  /** 可选的时间表 id；省略 = meta.defaultTimeLayout。 */
  layout?: string;
  comment?: string;
  expect: {
    week: number;
    current: ClassEntry | null;
    currentBreak: BreakEntry | null;
    next: ClassEntry | null;
  };
}

/**
 * 把带时区偏移的 ISO 字符串转成本地 Date。
 * 只取年月日时分部分构造本地时间，与机器时区无关——
 * 契约规定时间字符串一律本地时间，偏移量不参与语义。
 */
function toLocalDate(at: string): Date {
  const m = at.match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?/);
  if (!m) throw new Error(`非法 at: ${at}`);
  return new Date(
    Number(m[1]),
    Number(m[2]) - 1,
    Number(m[3]),
    Number(m[4]),
    Number(m[5]),
    Number(m[6] ?? "0"),
  );
}

const { cases } = JSON.parse(expectedJson) as { cases: ExpectedCase[] };

const scheduleCache = new Map<string, Schedule>();
function loadSchedule(file: string): Schedule {
  let s = scheduleCache.get(file);
  if (!s) {
    const source = FIXTURE_SOURCES[file];
    if (source === undefined) throw new Error(`未知 fixture 文件: ${file}`);
    s = parseSchedule(source);
    scheduleCache.set(file, s);
  }
  return s;
}

function replaceOnce(needle: string, replacement: string): string {
  if (!highSchoolJsonc.includes(needle)) throw new Error(`fixture 中找不到待替换片段: ${needle}`);
  return highSchoolJsonc.replace(needle, replacement);
}

/** high-school 中 dayLayouts.mon 的原始规则行，用于替换成测试规则。 */
const MON_LAYOUT_RULES = '"mon": [ { "weeks": "9-18", "layout": "winter" } ],';

function replaceMonLayoutRules(arrayLiteral: string): string {
  return replaceOnce(MON_LAYOUT_RULES, `"mon": ${arrayLiteral},`);
}

describe("shared/fixtures 语料（与 docs/format.md 语义逐字段比对）", () => {
  it("语料包含 31 个 case", () => {
    expect(cases).toHaveLength(31);
  });

  it.each(cases.map((c, i) => [i, c.comment ?? c.at, c] as const))("case %d: %s", (_i, _label, c) => {
    const schedule = loadSchedule(c.file);
    const result = currentAndNext(schedule, toLocalDate(c.at), c.layout);
    const label = c.comment ?? c.at;
    expect(result.week, `${label} — week`).toBe(c.expect.week);
    expect(result.current, `${label} — current`).toEqual(c.expect.current);
    expect(result.currentBreak, `${label} — currentBreak`).toEqual(c.expect.currentBreak);
    expect(result.next, `${label} — next`).toEqual(c.expect.next);
  });

  it("拒绝 span 跨越打断型 break 的课表", () => {
    expect(() => parseSchedule(invalidSpanJsonc)).toThrow(/跨过.*break/);
  });
});

describe("span 解析校验", () => {
  it("span 必须是 >= 1 的整数", () => {
    expect(() => parseSchedule(replaceOnce('"span": 2', '"span": 0'))).toThrow(/span/);
    expect(() => parseSchedule(replaceOnce('"span": 2', '"span": 1.5'))).toThrow(/span/);
  });

  it("span > 1 的锚点必须在每一套时间表中存在", () => {
    const source = replaceOnce(
      '{ "id": "p3", "name": "第3节", "type": "class", "start": "10:10", "end": "10:55" }',
      '{ "id": "p3-winter", "name": "第3节", "type": "class", "start": "10:10", "end": "10:55" }',
    );
    expect(() => parseSchedule(source)).toThrow(/锚点.*不存在/);
  });

  it("span > 1 的锚点必须是 class", () => {
    const source = replaceOnce(
      '{ "id": "p3", "name": "第3节", "type": "class", "start": "10:10", "end": "10:55" }',
      '{ "id": "p3", "name": "第3节", "type": "break", "start": "10:10", "end": "10:55" }',
    );
    expect(() => parseSchedule(source)).toThrow(/不是 class/);
  });

  it("span > 1 不能超出剩余的 class 时间点", () => {
    expect(() => parseSchedule(replaceOnce('"span": 2', '"span": 9'))).toThrow(/class 时间点不足/);
  });

  it("break 上的 interruptsSpan 必须是布尔值", () => {
    expect(() => parseSchedule(replaceOnce('"interruptsSpan": false', '"interruptsSpan": "no"'))).toThrow(
      /interruptsSpan/,
    );
  });
});

describe("dayLayouts 按星期选择时间表", () => {
  it("命中规则时使用规则指定的时间表", () => {
    const schedule = parseSchedule(highSchoolJsonc);
    expect(layoutIdFor(schedule, "mon", 8)).toBe("regular");
    expect(layoutIdFor(schedule, "mon", 9)).toBe("winter");
    expect(layoutIdFor(schedule, "mon", 18)).toBe("winter");
    expect(layoutIdFor(schedule, "mon", 19)).toBe("regular");
  });

  it("该天未配置、未配置 dayLayouts 或规则为空时回退默认时间表", () => {
    const highSchool = parseSchedule(highSchoolJsonc);
    expect(layoutIdFor(highSchool, "tue", 10)).toBe("regular");
    expect(layoutIdFor(highSchool, "sun", 1)).toBe("regular");

    const university = loadSchedule("university.schedule.jsonc");
    expect(layoutIdFor(university, "mon", 9)).toBe("regular");

    const empty = parseSchedule(replaceMonLayoutRules("[]"));
    expect(layoutIdFor(empty, "mon", 10)).toBe("regular");
  });

  it("按数组顺序取第一条命中的规则", () => {
    const winterFirst = parseSchedule(
      replaceMonLayoutRules(
        '[{ "weeks": "9-18", "layout": "winter" }, { "weeks": "1-20", "layout": "regular" }]',
      ),
    );
    expect(layoutIdFor(winterFirst, "mon", 10)).toBe("winter");

    const regularFirst = parseSchedule(
      replaceMonLayoutRules(
        '[{ "weeks": "1-20", "layout": "regular" }, { "weeks": "9-18", "layout": "winter" }]',
      ),
    );
    expect(layoutIdFor(regularFirst, "mon", 10)).toBe("regular");
  });

  it("weekParity 参与命中判断", () => {
    const schedule = parseSchedule(
      replaceMonLayoutRules('[{ "weeks": "1-20", "weekParity": "even", "layout": "winter" }]'),
    );
    expect(layoutIdFor(schedule, "mon", 10)).toBe("winter");
    expect(layoutIdFor(schedule, "mon", 9)).toBe("regular");
  });

  it("选中的时间表决定 current / currentBreak 的 entry 遍历", () => {
    const schedule = parseSchedule(highSchoolJsonc);
    const at = toLocalDate("2025-10-27T11:45:00+08:00"); // 第 9 周周一，dayLayouts 命中 winter

    const auto = currentAndNext(schedule, at);
    expect(auto.current).toMatchObject({
      slot: "p4",
      slotName: "第4节",
      blockStart: "p3",
      span: 2,
      subject: "physics",
    });
    expect(auto.currentBreak).toBeNull();

    // 显式 layoutId 优先：regular 下 11:45 已在午餐内。
    const explicit = currentAndNext(schedule, at, "regular");
    expect(explicit.current).toBeNull();
    expect(explicit.currentBreak).toEqual({ id: "lunch", name: "午餐", start: "11:40", end: "13:30" });
  });
});

describe("dayLayouts 解析校验", () => {
  const DAY_LAYOUTS_BLOCK = [
    '  "dayLayouts": {',
    '    "mon": [ { "weeks": "9-18", "layout": "winter" } ],',
    "  },",
  ].join("\n");

  it("dayLayouts 必须是对象", () => {
    const source = replaceOnce(DAY_LAYOUTS_BLOCK, '"dayLayouts": [],');
    expect(() => parseSchedule(source)).toThrow(/dayLayouts 必须是对象/);
  });

  it("星期 key 必须是 mon…sun", () => {
    const source = replaceOnce(MON_LAYOUT_RULES, '"monday": [ { "weeks": "9-18", "layout": "winter" } ],');
    expect(() => parseSchedule(source)).toThrow(/key "monday" 非法/);
  });

  it("每天的值必须是规则数组", () => {
    const source = replaceOnce(MON_LAYOUT_RULES, '"mon": { "weeks": "9-18", "layout": "winter" },');
    expect(() => parseSchedule(source)).toThrow(/dayLayouts\.mon 必须是规则数组/);
  });

  it("规则必须提供合法的 weeks", () => {
    const source = replaceMonLayoutRules('[{ "weeks": "9..18", "layout": "winter" }]');
    expect(() => parseSchedule(source)).toThrow(/weeks/);
  });

  it("规则的 weekParity 必须是 odd / even", () => {
    const source = replaceMonLayoutRules(
      '[{ "weeks": "9-18", "weekParity": "weekly", "layout": "winter" }]',
    );
    expect(() => parseSchedule(source)).toThrow(/weekParity/);
  });

  it("规则必须同时提供 weeks 与 layout", () => {
    expect(() => parseSchedule(replaceMonLayoutRules('[{ "weeks": "9-18" }]'))).toThrow(
      /缺少 weeks \/ layout/,
    );
    expect(() => parseSchedule(replaceMonLayoutRules('[{ "layout": "winter" }]'))).toThrow(
      /缺少 weeks \/ layout/,
    );
  });

  it("非法 layout 让整个文件加载失败，即使规则永远不命中", () => {
    const source = replaceMonLayoutRules('[{ "weeks": "900-901", "layout": "spring" }]');
    expect(() => parseSchedule(source)).toThrow(/未知时间表 "spring"/);
  });
});
