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
  /** 默认时间表 id，必须存在于 timeLayouts。 */
  defaultTimeLayout: string;
}

/** 时间点类型：class 参与网格与下一课；break 只提供休息时段。 */
export type EntryType = "class" | "break";

export interface TimeEntry {
  /** 时间点 id，同一套时间表内唯一，也是 grid 的 key。 */
  id: string;
  name: string;
  type: EntryType;
  /** "HH:MM"，本地时间，start < end。 */
  start: string;
  end: string;
}

export interface TimeLayout {
  name: string;
  /** 按 start 升序排列的时间点。 */
  entries: TimeEntry[];
}

/** 当前生效时间表中的 break 时段。 */
export interface BreakEntry {
  id: string;
  name: string;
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
  timeLayouts: Record<string, TimeLayout>;
  subjects: Record<string, Subject>;
  /** 星期 → 时间点 id → 周次规则数组；缺失的格子视为空。 */
  grid: Partial<Record<DayKey, Record<string, Rule[]>>>;
}

export interface ClassEntry {
  /** 时间点 id（grid 的 key），不是节次数字。 */
  slot: string;
  /** 当前时间表中该 entry 的 name。 */
  slotName: string;
  /** 科目 id（subjects 字典的 key）。 */
  subject: string;
  /** 解析后的教室：规则 location → 科目默认 location → null。 */
  location: string | null;
}

export interface NowAndNext {
  week: number;
  current: ClassEntry | null;
  /** 当前时刻落在 break entry 内时为其时段，否则为 null。 */
  currentBreak: BreakEntry | null;
  next: ClassEntry | null;
}

/** "HH:MM" 转为当天秒数；格式非法时抛错。 */
function toSeconds(hhmm: string): number {
  const m = typeof hhmm === "string" ? hhmm.match(/^(\d{2}):(\d{2})$/) : null;
  if (!m || Number(m[1]) > 23 || Number(m[2]) > 59) {
    throw new Error(`schedule: 非法时间 "${String(hhmm)}"`);
  }
  return Number(m[1]) * 3600 + Number(m[2]) * 60;
}

/** 解析并校验 JSONC 课表文本。文件不合法时抛 Error。 */
export function parseSchedule(source: string): Schedule {
  const raw = parseJsonc(source) as Schedule;

  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new Error("schedule: 顶层必须是对象");
  }
  if (raw.formatVersion !== 2) {
    throw new Error(`schedule: 不支持的 formatVersion: ${String(raw.formatVersion)}`);
  }
  if (!raw.meta || typeof raw.meta.name !== "string" || typeof raw.meta.semesterStart !== "string") {
    throw new Error("schedule: meta.name / meta.semesterStart 缺失");
  }
  if (!raw.timeLayouts || !raw.subjects || !raw.grid) {
    throw new Error("schedule: timeLayouts / subjects / grid 缺失");
  }
  if (typeof raw.meta.defaultTimeLayout !== "string") {
    throw new Error("schedule: meta.defaultTimeLayout 缺失");
  }
  if (!Object.prototype.hasOwnProperty.call(raw.timeLayouts, raw.meta.defaultTimeLayout)) {
    throw new Error(`schedule: defaultTimeLayout "${raw.meta.defaultTimeLayout}" 不在 timeLayouts 中`);
  }

  for (const [layoutId, layout] of Object.entries(raw.timeLayouts)) {
    if (!layout || typeof layout.name !== "string" || !Array.isArray(layout.entries)) {
      throw new Error(`schedule: timeLayouts.${layoutId} 缺少 name / entries`);
    }
    const seen = new Set<string>();
    let prevStart = -1;
    for (const entry of layout.entries) {
      if (!entry || typeof entry.id !== "string" || typeof entry.name !== "string") {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 entry 缺少 id / name`);
      }
      if (seen.has(entry.id)) {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 entry id "${entry.id}" 重复`);
      }
      seen.add(entry.id);
      if (entry.type !== "class" && entry.type !== "break") {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 entry "${entry.id}" type 非法: ${String(entry.type)}`);
      }
      const start = toSeconds(entry.start);
      const end = toSeconds(entry.end);
      if (start >= end) {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 entry "${entry.id}" start 不早于 end`);
      }
      if (start < prevStart) {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 entries 未按 start 升序排列`);
      }
      prevStart = start;
    }
  }

  // 规则引用的科目必须存在于 subjects 字典，否则为文件错误
  for (const [day, cells] of Object.entries(raw.grid)) {
    if (!cells || typeof cells !== "object") {
      throw new Error(`schedule: grid.${day} 必须是对象`);
    }
    for (const [slotId, rules] of Object.entries(cells)) {
      if (!Array.isArray(rules)) {
        throw new Error(`schedule: grid.${day}.${slotId} 必须是规则数组`);
      }
      for (const rule of rules) {
        if (!rule || typeof rule.weeks !== "string" || typeof rule.subject !== "string") {
          throw new Error(`schedule: grid.${day}.${slotId} 的规则缺少 weeks / subject`);
        }
        if (!Object.prototype.hasOwnProperty.call(raw.subjects, rule.subject)) {
          throw new Error(`schedule: 规则引用了未知科目 "${rule.subject}"`);
        }
        if (rule.weekParity !== undefined && rule.weekParity !== "odd" && rule.weekParity !== "even") {
          throw new Error(`schedule: 非法 weekParity "${String(rule.weekParity)}"`);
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

/** 取某天某个时间点在该周命中的第一条规则，解析为 ClassEntry。 */
function resolveClassEntry(schedule: Schedule, day: DayKey, entry: TimeEntry, week: number): ClassEntry | null {
  const rules = schedule.grid[day]?.[entry.id];
  if (!rules) return null;
  const hit = rules.find((r) => ruleMatches(r, week));
  if (!hit) return null;
  return {
    slot: entry.id,
    slotName: entry.name,
    subject: hit.subject,
    location: hit.location ?? schedule.subjects[hit.subject].location ?? null,
  };
}

/**
 * 当前课 / 下一课。
 * - 当前时段：按 entries 顺序取第一个 start <= t < end（起点闭、终点开）；
 *   break 产生 currentBreak，class 命中规则才有 current。
 * - 下一课：今天当前时刻之后（start > t）的 class entry 中，按顺序第一个有命中规则的；不跨天。
 * - 时间表：显式 layoutId，缺省用 meta.defaultTimeLayout。
 */
export function currentAndNext(schedule: Schedule, at: Date, layoutId?: string): NowAndNext {
  const week = weekNumber(at, schedule.meta.semesterStart);
  const day = DAY_KEYS[at.getDay()];
  const t = at.getHours() * 3600 + at.getMinutes() * 60 + at.getSeconds();

  const layoutKey = layoutId ?? schedule.meta.defaultTimeLayout;
  const layout = schedule.timeLayouts[layoutKey];
  if (!layout) throw new Error(`schedule: 未知时间表 "${layoutKey}"`);

  let current: ClassEntry | null = null;
  let currentBreak: BreakEntry | null = null;
  let next: ClassEntry | null = null;

  const active = layout.entries.find((entry) => {
    const start = toSeconds(entry.start);
    return start <= t && t < toSeconds(entry.end);
  });

  if (active) {
    if (active.type === "break") {
      currentBreak = { id: active.id, name: active.name, start: active.start, end: active.end };
    } else {
      current = resolveClassEntry(schedule, day, active, week);
    }
  }

  for (const entry of layout.entries) {
    if (entry.type !== "class") continue;
    if (toSeconds(entry.start) <= t) continue;
    const resolved = resolveClassEntry(schedule, day, entry, week);
    if (resolved) {
      next = resolved;
      break;
    }
  }

  return { week, current, currentBreak, next };
}
