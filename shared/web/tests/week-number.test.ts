import { describe, expect, it } from "vitest";
import { weekNumber } from "../src/core/schedule";

function date(year: number, month: number, day: number): Date {
  return new Date(year, month - 1, day);
}

describe("weekNumber", () => {
  it("以周一为起点计算普通学期", () => {
    const start = "2025-09-01"; // 周一
    expect(weekNumber(date(2025, 9, 1), start)).toBe(1);
    expect(weekNumber(date(2025, 9, 7), start)).toBe(1);
    expect(weekNumber(date(2025, 9, 8), start)).toBe(2);
    expect(weekNumber(date(2025, 10, 27), start)).toBe(9);
  });

  it("semesterStart 不是周一时对齐到所在周的周一", () => {
    const start = "2026-09-01"; // 周二；第 1 周周一是 2026-08-31
    expect(weekNumber(date(2026, 8, 31), start)).toBe(1);
    expect(weekNumber(date(2026, 9, 1), start)).toBe(1);
    expect(weekNumber(date(2026, 9, 6), start)).toBe(1);
    expect(weekNumber(date(2026, 9, 7), start)).toBe(2);
    expect(weekNumber(date(2026, 11, 28), start)).toBe(13);
    expect(weekNumber(date(2026, 11, 30), start)).toBe(14);
  });

  it("第 1 周之前 clamp 到第 1 周", () => {
    expect(weekNumber(date(2026, 8, 30), "2026-09-01")).toBe(1);
  });
});
