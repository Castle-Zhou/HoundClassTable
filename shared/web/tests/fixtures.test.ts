import { describe, expect, it } from "vitest";
import { currentAndNext, parseSchedule, type BreakEntry, type ClassEntry, type Schedule } from "../src/core/schedule";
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

describe("shared/fixtures 语料（与 docs/format.md 语义逐字段比对）", () => {
  it("语料包含 29 个 case", () => {
    expect(cases).toHaveLength(29);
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
  function replaceOnce(needle: string, replacement: string): string {
    if (!highSchoolJsonc.includes(needle)) throw new Error(`fixture 中找不到待替换片段: ${needle}`);
    return highSchoolJsonc.replace(needle, replacement);
  }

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
