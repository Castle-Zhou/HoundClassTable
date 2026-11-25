import { describe, expect, it } from "vitest";
import { currentAndNext, parseSchedule, type BreakEntry, type ClassEntry, type Schedule } from "../src/core/schedule";
import expectedJson from "../../fixtures/expected.json?raw";
import highSchoolJsonc from "../../fixtures/high-school.schedule.jsonc?raw";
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
  it("语料包含 26 个 case", () => {
    expect(cases).toHaveLength(26);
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
});
