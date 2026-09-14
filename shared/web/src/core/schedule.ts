/**
 * 课表内核：类型、解析与"当前课 / 下一课"计算。
 * 语义以 docs/format.md 为唯一契约，并由 shared/fixtures 语料保证一致性。
 */

import { parseJsonc } from "./jsonc";

export type DayKey = "mon" | "tue" | "wed" | "thu" | "fri" | "sat" | "sun";

/** Date.getDay()（0=周日）到 grid key 的映射。 */
export const DAY_KEYS: DayKey[] = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];

export interface ScheduleMeta {
  name: string;
  /** 学期第一周周一，"YYYY-MM-DD"。 */
  semesterStart: string;
}

export interface TimeSlot {
  name: string;
  /** "HH:MM"，本地时间，start < end。 */
  start: string;
  end: string;
}

export interface Subject {
  name: string;
  color: string;
  teacher?: string;
  /** 科目默认教室，可被规则 location 覆盖。 */
  location?: string;
}

export type WeekParity = "odd" | "even";

export interface Rule {
  /** 逗号分隔的周次与闭区间，如 "1-8,10,12-16"。 */
  weeks: string;
  weekParity?: WeekParity;
  subject: string;
  /** 覆盖科目默认教室。 */
  location?: string;
}

export interface Schedule {
  formatVersion: number;
  meta: ScheduleMeta;
  timeSlots: TimeSlot[];
  subjects: Record<string, Subject>;
  grid: Partial<Record<DayKey, Rule[][]>>;
}

export interface ClassEntry {
  /** 节次数字，从 1 开始。 */
  slot: number;
  /** 科目 id（subjects 字典的 key）。 */
  subject: string;
  /** 解析后的教室：规则 location → 科目默认 location → null。 */
  location: string | null;
}

export interface NowAndNext {
  week: number;
  current: ClassEntry | null;
  next: ClassEntry | null;
}

/** 解析并校验 JSONC 课表文本。文件不合法时抛 Error。 */
export function parseSchedule(source: string): Schedule {
  const raw = parseJsonc(source) as Schedule;

  if (raw === null || typeof raw !== "object") {
    throw new Error("schedule: 顶层必须是对象");
  }
  if (raw.formatVersion !== 1) {
    throw new Error(`schedule: 不支持的 formatVersion: ${String(raw.formatVersion)}`);
  }
  if (!raw.meta || typeof raw.meta.name !== "string" || typeof raw.meta.semesterStart !== "string") {
    throw new Error("schedule: meta.name / meta.semesterStart 缺失");
  }
  if (!Array.isArray(raw.timeSlots) || !raw.subjects || !raw.grid) {
    throw new Error("schedule: timeSlots / subjects / grid 缺失");
  }

  // 规则引用的科目必须存在于 subjects 字典，否则为文件错误
  for (const cells of Object.values(raw.grid)) {
    for (const cell of cells) {
      for (const rule of cell) {
        if (!(rule.subject in raw.subjects)) {
          throw new Error(`schedule: 规则引用了未知科目 "${rule.subject}"`);
        }
        parseWeeks(rule.weeks); // 顺带校验 weeks 字符串
      }
    }
  }

  return raw;
}

/**
 * 解析 weeks 字符串（如 "1-8,10,12-16"）为闭区间列表 [[1,8],[10,10],[12,16]]。
 */
export function parseWeeks(weeks: string): Array<[number, number]> {
  return weeks.split(",").map((part) => {
    const m = part.trim().match(/^(\d+)(?:-(\d+))?$/);
    if (!m) throw new Error(`schedule: 非法 weeks 片段 "${part}"`);
    const lo = Number(m[1]);
    const hi = m[2] === undefined ? lo : Number(m[2]);
    if (hi < lo) throw new Error(`schedule: weeks 区间终点小于起点 "${part}"`);
    return [lo, hi];
  });
}

/** 周次 w 是否落在 weeks 字符串的某个周次或闭区间内。 */
export function weekIncluded(weeks: string, w: number): boolean {
  return parseWeeks(weeks).some(([lo, hi]) => lo <= w && w <= hi);
}

/** 一条规则在给定周次 w 下是否命中（weeks 区间 + weekParity 过滤）。 */
export function ruleMatches(rule: Rule, w: number): boolean {
  if (!weekIncluded(rule.weeks, w)) return false;
  if (rule.weekParity === "odd") return w % 2 === 1;
  if (rule.weekParity === "even") return w % 2 === 0;
  return true;
}

/**
 * 周次计算：w = floor((at 的日期 - semesterStart) / 7 天) + 1。
 * 早于 semesterStart 一律按第 1 周处理（clamp）。
 */
export function weekNumber(at: Date, semesterStart: string): number {
  const m = semesterStart.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) throw new Error(`schedule: 非法 semesterStart "${semesterStart}"`);
  // 用 UTC 刻度比较两个本地日期，避免 DST 造成的非整数天差
  const startUtc = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  const atUtc = Date.UTC(at.getFullYear(), at.getMonth(), at.getDate());
  const days = Math.floor((atUtc - startUtc) / 86_400_000);
  return Math.max(1, Math.floor(days / 7) + 1);
}

/** "HH:MM" 转为当天秒数。 */
function toSeconds(hhmm: string): number {
  const [h, m] = hhmm.split(":").map(Number);
  return h * 3600 + m * 60;
}

/** 取某天某节（slotIdx 从 0 开始）在该周命中的第一条规则，解析为 ClassEntry。 */
function resolveSlot(schedule: Schedule, day: DayKey, slotIdx: number, week: number): ClassEntry | null {
  const cells = schedule.grid[day];
  if (!cells) return null;
  const rules = cells[slotIdx];
  if (!rules) return null;
  const hit = rules.find((r) => ruleMatches(r, week));
  if (!hit) return null;
  return {
    slot: slotIdx + 1,
    subject: hit.subject,
    location: hit.location ?? schedule.subjects[hit.subject].location ?? null,
  };
}

/**
 * 当前课 / 下一课。
 * - 当前节次：start <= t < end（起点闭、终点开），命中规则才有课。
 * - 下一课：今天当前时刻之后（start > t）第一个有命中规则的节次；不跨天。
 */
export function currentAndNext(schedule: Schedule, at: Date): NowAndNext {
  const week = weekNumber(at, schedule.meta.semesterStart);
  const day = DAY_KEYS[at.getDay()];
  const t = at.getHours() * 3600 + at.getMinutes() * 60 + at.getSeconds();

  let current: ClassEntry | null = null;
  let next: ClassEntry | null = null;

  for (let i = 0; i < schedule.timeSlots.length; i++) {
    const slot = schedule.timeSlots[i];
    const start = toSeconds(slot.start);
    const end = toSeconds(slot.end);
    if (start <= t && t < end) {
      current = resolveSlot(schedule, day, i, week);
    } else if (t < start && next === null) {
      next = resolveSlot(schedule, day, i, week);
    }
  }

  return { week, current, next };
}
