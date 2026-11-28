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
  /** 学期第一周内的一天，"YYYY-MM-DD"。 */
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
  /** 仅对 break 有意义：默认 true；false 表示允许连堂跨过的普通短课间。 */
  interruptsSpan?: boolean;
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
  /** 可选简称；省略时由 UI 自行缩写。 */
  shortName?: string;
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
  /** 从锚点起连续覆盖的 class 时间点数，默认 1。 */
  span?: number;
}

/** 某一天在给定周次下使用的时间表规则。 */
export interface DayLayoutRule {
  /** 逗号分隔的周次与闭区间，如 "1-8,10,12-16"。 */
  weeks: string;
  weekParity?: WeekParity;
  /** timeLayouts 的 key。 */
  layout: string;
}

export interface Schedule {
  formatVersion: number;
  meta: ScheduleMeta;
  timeLayouts: Record<string, TimeLayout>;
  /** 星期 → 时间表规则数组；缺失的星期或空数组等同使用 meta.defaultTimeLayout。 */
  dayLayouts?: Partial<Record<DayKey, DayLayoutRule[]>>;
  subjects: Record<string, Subject>;
  /** 星期 → 时间点 id → 周次规则数组；缺失的格子视为空。 */
  grid: Partial<Record<DayKey, Record<string, Rule[]>>>;
}

export interface ClassEntry {
  /** 时间点 id（grid 的 key），不是节次数字。 */
  slot: string;
  /** 当前时间表中该 entry 的 name。 */
  slotName: string;
  /** 连堂块起点 id；非连堂时等于 slot。 */
  blockStart: string;
  /** 该规则覆盖的连续 class 时间点数；非连堂时为 1。 */
  span: number;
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

/**
 * 校验一条 span > 1 的规则在某一套时间表中是否成立：
 * 锚点存在且为 class、后续 class 时间点足够、中间没有打断型 break。
 */
function validateSpanRule(
  layoutId: string,
  entries: TimeEntry[],
  anchorId: string,
  span: number,
  context: string,
): void {
  const anchorIndex = entries.findIndex((entry) => entry.id === anchorId);
  if (anchorIndex < 0) {
    throw new Error(`schedule: ${context} 的 span ${span} 在时间表 "${layoutId}" 中锚点 "${anchorId}" 不存在`);
  }
  if (entries[anchorIndex].type !== "class") {
    throw new Error(`schedule: ${context} 的 span ${span} 在时间表 "${layoutId}" 中锚点 "${anchorId}" 不是 class`);
  }

  let lastCoveredIndex = -1;
  let remaining = span;
  for (let i = anchorIndex; i < entries.length; i += 1) {
    if (entries[i].type !== "class") continue;
    remaining -= 1;
    if (remaining === 0) {
      lastCoveredIndex = i;
      break;
    }
  }
  if (lastCoveredIndex < 0) {
    throw new Error(`schedule: ${context} 的 span ${span} 在时间表 "${layoutId}" 中 class 时间点不足`);
  }

  for (let i = anchorIndex + 1; i <= lastCoveredIndex; i += 1) {
    const entry = entries[i];
    if (entry.type === "break" && entry.interruptsSpan !== false) {
      throw new Error(`schedule: ${context} 的 span ${span} 在时间表 "${layoutId}" 中跨过了打断型 break "${entry.id}"`);
    }
  }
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
      if (entry.type === "break" && entry.interruptsSpan !== undefined && typeof entry.interruptsSpan !== "boolean") {
        throw new Error(`schedule: timeLayouts.${layoutId} 的 break "${entry.id}" interruptsSpan 必须是布尔值`);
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

  const rawDayLayouts = raw.dayLayouts as unknown;
  if (rawDayLayouts !== undefined) {
    if (rawDayLayouts === null || typeof rawDayLayouts !== "object" || Array.isArray(rawDayLayouts)) {
      throw new Error("schedule: dayLayouts 必须是对象");
    }
    for (const [day, rules] of Object.entries(rawDayLayouts as Record<string, unknown>)) {
      if (!DAY_KEYS.includes(day as DayKey)) {
        throw new Error(`schedule: dayLayouts 的 key "${day}" 非法`);
      }
      if (!Array.isArray(rules)) {
        throw new Error(`schedule: dayLayouts.${day} 必须是规则数组`);
      }
      for (const rawRule of rules as unknown[]) {
        const rule = rawRule as Partial<DayLayoutRule> | null;
        if (rule === null || typeof rule !== "object" || typeof rule.weeks !== "string" || typeof rule.layout !== "string") {
          throw new Error(`schedule: dayLayouts.${day} 的规则缺少 weeks / layout`);
        }
        if (rule.weekParity !== undefined && rule.weekParity !== "odd" && rule.weekParity !== "even") {
          throw new Error(`schedule: dayLayouts.${day} 的非法 weekParity "${String(rule.weekParity)}"`);
        }
        parseWeeks(rule.weeks); // 顺带校验 weeks 字符串
        if (!Object.prototype.hasOwnProperty.call(raw.timeLayouts, rule.layout)) {
          throw new Error(`schedule: dayLayouts.${day} 引用了未知时间表 "${rule.layout}"`);
        }
      }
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
        if (rule.span !== undefined && (!Number.isInteger(rule.span) || rule.span < 1)) {
          throw new Error(`schedule: grid.${day}.${slotId} 的 span 必须是 >= 1 的整数`);
        }
        parseWeeks(rule.weeks); // 顺带校验 weeks 字符串

        const span = rule.span ?? 1;
        if (span > 1) {
          for (const [layoutId, layout] of Object.entries(raw.timeLayouts)) {
            validateSpanRule(layoutId, layout.entries, slotId, span, `grid.${day}.${slotId}`);
          }
        }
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

/** weeks 区间 + weekParity 过滤，grid 规则与 dayLayouts 规则共用。 */
function matchesWeeks(weeks: string, weekParity: WeekParity | undefined, w: number): boolean {
  if (!weekIncluded(weeks, w)) return false;
  if (weekParity === "odd") return w % 2 === 1;
  if (weekParity === "even") return w % 2 === 0;
  return true;
}

/** 一条规则在给定周次 w 下是否命中（weeks 区间 + weekParity 过滤）。 */
export function ruleMatches(rule: Rule, w: number): boolean {
  return matchesWeeks(rule.weeks, rule.weekParity, w);
}

/**
 * 周次计算：第 1 周是包含 semesterStart 的那一周（周一起算），
 * w = floor((at 的日期 - 第1周周一) / 7 天) + 1。
 * 早于第 1 周周一的一律按第 1 周处理（clamp）。
 */
export function weekNumber(at: Date, semesterStart: string): number {
  const m = semesterStart.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) throw new Error(`schedule: 非法 semesterStart "${semesterStart}"`);
  // 用 UTC 刻度比较两个本地日期，避免 DST 造成的非整数天差
  const startUtc = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  // getUTCDay()：周日 = 0，周一 = 1 … 周六 = 6。
  const startDay = new Date(startUtc).getUTCDay();
  const isoWeekday = startDay === 0 ? 7 : startDay;
  const weekOneMondayUtc = startUtc - (isoWeekday - 1) * 86_400_000;
  const atUtc = Date.UTC(at.getFullYear(), at.getMonth(), at.getDate());
  const days = Math.floor((atUtc - weekOneMondayUtc) / 86_400_000);
  return Math.max(1, Math.floor(days / 7) + 1);
}

function toClassEntry(
  schedule: Schedule,
  entry: TimeEntry,
  rule: Rule,
  blockStart: string,
  span: number,
): ClassEntry {
  return {
    slot: entry.id,
    slotName: entry.name,
    blockStart,
    span,
    subject: rule.subject,
    location: rule.location ?? schedule.subjects[rule.subject].location ?? null,
  };
}

/**
 * 覆盖解析：给定 class 时间点 X，求它在第 week 周的课程与连堂信息。
 * - 先由近到远找 X 之前本周命中、span 覆盖 X 的锚点规则；
 * - 找不到时使用 X 自身第一条命中的规则。
 */
export function resolveEntry(
  schedule: Schedule,
  day: DayKey,
  layout: TimeLayout,
  entry: TimeEntry,
  week: number,
): ClassEntry | null {
  if (entry.type !== "class") return null;
  const classEntries = layout.entries.filter((e) => e.type === "class");
  const targetIndex = classEntries.findIndex((e) => e.id === entry.id);
  if (targetIndex < 0) return null;

  for (let i = targetIndex - 1; i >= 0; i -= 1) {
    const anchor = classEntries[i];
    const hit = schedule.grid[day]?.[anchor.id]?.find((rule) => ruleMatches(rule, week));
    if (!hit) continue;
    const span = hit.span ?? 1;
    if (span < 2) continue;
    if (i + span > targetIndex) {
      return toClassEntry(schedule, entry, hit, anchor.id, span);
    }
  }

  const own = schedule.grid[day]?.[entry.id]?.find((rule) => ruleMatches(rule, week));
  if (!own) return null;
  return toClassEntry(schedule, entry, own, entry.id, own.span ?? 1);
}

/**
 * 当天使用的时间表 id：按数组顺序取 dayLayouts[dayKey] 中第一条命中第 week 周的规则。
 * 该天未配置、数组为空或全部未命中时回退 meta.defaultTimeLayout。
 */
export function layoutIdFor(schedule: Schedule, dayKey: DayKey, week: number): string {
  const hit = schedule.dayLayouts?.[dayKey]?.find((rule) => matchesWeeks(rule.weeks, rule.weekParity, week));
  return hit?.layout ?? schedule.meta.defaultTimeLayout;
}

/**
 * 当前课 / 下一课。
 * - 当前时段：按 entries 顺序取第一个 start <= t < end（起点闭、终点开）；
 *   break 产生 currentBreak，class 经覆盖解析命中才有 current。
 * - 下一课：当前课属于连堂块时跳过块内剩余 class 时间点；否则从 start > t 开始。
 *   今天后续没有课则为 null，不跨天。
 * - 时间表：显式 layoutId > dayLayouts 当天第一条命中 > meta.defaultTimeLayout。
 */
export function currentAndNext(schedule: Schedule, at: Date, layoutId?: string): NowAndNext {
  const week = weekNumber(at, schedule.meta.semesterStart);
  const day = DAY_KEYS[at.getDay()];
  const t = at.getHours() * 3600 + at.getMinutes() * 60 + at.getSeconds();

  const layoutKey = layoutId ?? layoutIdFor(schedule, day, week);
  const layout = schedule.timeLayouts[layoutKey];
  if (!layout) throw new Error(`schedule: 未知时间表 "${layoutKey}"`);

  const classEntries = layout.entries.filter((entry) => entry.type === "class");
  let current: ClassEntry | null = null;
  let currentBreak: BreakEntry | null = null;

  const active = layout.entries.find((entry) => {
    const start = toSeconds(entry.start);
    return start <= t && t < toSeconds(entry.end);
  });

  if (active) {
    if (active.type === "break") {
      currentBreak = { id: active.id, name: active.name, start: active.start, end: active.end };
    } else {
      current = resolveEntry(schedule, day, layout, active, week);
    }
  }

  let nextStartIndex: number;
  if (current) {
    const blockStartIndex = classEntries.findIndex((entry) => entry.id === current?.blockStart);
    const slotIndex = classEntries.findIndex((entry) => entry.id === current?.slot);
    nextStartIndex = blockStartIndex >= 0 ? blockStartIndex + current.span : slotIndex + 1;
  } else {
    nextStartIndex = classEntries.findIndex((entry) => toSeconds(entry.start) > t);
    if (nextStartIndex < 0) nextStartIndex = classEntries.length;
  }

  let next: ClassEntry | null = null;
  for (let i = nextStartIndex; i < classEntries.length; i += 1) {
    const resolved = resolveEntry(schedule, day, layout, classEntries[i], week);
    if (resolved) {
      next = resolved;
      break;
    }
  }

  return { week, current, currentBreak, next };
}
