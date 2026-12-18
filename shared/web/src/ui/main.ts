import { currentAndNext, DAY_KEYS, parseSchedule, resolveEntry, type ClassEntry, type DayKey, type Schedule } from "../core/schedule";
import "./style.css";

const DAY_LABELS: Record<DayKey, string> = {
  mon: "周一",
  tue: "周二",
  wed: "周三",
  thu: "周四",
  fri: "周五",
  sat: "周六",
  sun: "周日",
};

/** 表格列顺序：周一 .. 周日。 */
const WEEK_DAYS: DayKey[] = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];

/** 内嵌 Web 服务的课表接口（标准 JSON）；App 未运行时回退到构建产物内的示例数据。 */
const API_URL = "/api/schedule";
const SCHEDULES_URL = "/api/schedules";
const MOCK_URL = "/university.schedule.jsonc";

interface ScheduleSummary {
  id: string;
  name: string;
  semesterStart?: string | null;
  active: boolean;
}

interface LoadedSchedule {
  schedule: Schedule;
  live: boolean;
  summaries: ScheduleSummary[];
  selectedId: string | null;
}

let scheduleSummaries: ScheduleSummary[] = [];

function el(tag: string, className?: string, text?: string): HTMLElement {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

function describeError(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

async function fetchScheduleSummaries(): Promise<ScheduleSummary[]> {
  const res = await fetch(SCHEDULES_URL);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const raw = (await res.json()) as unknown;
  if (!Array.isArray(raw)) throw new Error("课表列表格式非法");
  return raw
    .filter((item): item is ScheduleSummary =>
      item !== null && typeof item === "object"
      && typeof (item as ScheduleSummary).id === "string"
      && typeof (item as ScheduleSummary).name === "string")
    .map((item) => ({
      id: item.id,
      name: item.name,
      semesterStart: typeof item.semesterStart === "string" ? item.semesterStart : null,
      active: item.active === true,
    }));
}

async function fetchSchedule(id: string | null): Promise<Schedule> {
  const url = id ? `${API_URL}?id=${encodeURIComponent(id)}` : API_URL;
  const res = await fetch(url);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return parseSchedule(await res.text());
}

/**
 * 加载课表：优先请求本机 App 的课表列表与指定课表，成功即视为实时数据；
 * 网络错误、非 2xx 或响应无法解析时回退到 `/university.schedule.jsonc`（JSONC 示例）。
 */
export async function loadSchedule(): Promise<LoadedSchedule> {
  try {
    let summaries: ScheduleSummary[] = [];
    let selectedId: string | null = null;
    try {
      summaries = await fetchScheduleSummaries();
      const requested = new URLSearchParams(window.location.search).get("schedule");
      const selected = summaries.find((item) => item.id === requested)
        ?? summaries.find((item) => item.active)
        ?? summaries[0]
        ?? null;
      selectedId = selected?.id ?? null;
    } catch {
      // 旧版服务没有 /api/schedules，继续尝试 /api/schedule。
    }
    const schedule = await fetchSchedule(selectedId);
    return { schedule, live: true, summaries, selectedId };
  } catch (apiErr) {
    try {
      const res = await fetch(MOCK_URL);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return {
        schedule: parseSchedule(await res.text()),
        live: false,
        summaries: [],
        selectedId: null,
      };
    } catch (mockErr) {
      throw new Error(
        `实时接口不可用（${describeError(apiErr)}），示例数据也加载失败（${describeError(mockErr)}）`,
      );
    }
  }
}

async function switchSchedule(id: string): Promise<void> {
  const app = document.getElementById("app");
  try {
    const schedule = await fetchSchedule(id);
    const params = new URLSearchParams(window.location.search);
    params.set("schedule", id);
    window.history.replaceState(null, "", `${window.location.pathname}?${params.toString()}`);
    render({ schedule, live: true, summaries: scheduleSummaries, selectedId: id }, new Date());
  } catch (err) {
    if (app) app.textContent = `课表加载失败：${describeError(err)}`;
  }
}

function render(loaded: LoadedSchedule, now: Date): void {
  const { schedule, live, summaries, selectedId } = loaded;
  const app = document.getElementById("app");
  if (!app) return;
  app.textContent = "";

  const layout = schedule.timeLayouts[schedule.meta.defaultTimeLayout];
  const { week, current, currentBreak } = currentAndNext(schedule, now);
  const todayKey = DAY_KEYS[now.getDay()];

  const header = el("header", "header");
  const sourceBadge = el(
    "span",
    live ? "source-badge live" : "source-badge mock",
    live ? "实时数据" : "示例数据",
  );
  sourceBadge.title = live ? "来自本机 HoundClassTable 服务" : "未连接本机服务，展示内置示例课表";
  const title = el("h1", "title", schedule.meta.name);
  header.append(
    title,
    el("span", "week-badge", `第 ${week} 周`),
    sourceBadge,
  );
  if (live && summaries.length > 1) {
    const select = document.createElement("select");
    select.className = "schedule-select";
    select.setAttribute("aria-label", "选择课表");
    summaries.forEach((item) => {
      const option = document.createElement("option");
      option.value = item.id;
      option.textContent = item.active ? `${item.name}（本机当前）` : item.name;
      if (item.id === selectedId) option.selected = true;
      select.append(option);
    });
    select.addEventListener("change", () => { void switchSchedule(select.value); });
    header.append(select);
  }
  if (currentBreak) header.append(el("span", "break-badge", `${currentBreak.name}中`));
  app.append(header);

  const grid = el("div", "grid");
  grid.style.gridTemplateColumns = `4.5rem repeat(7, 1fr)`;

  // 表头：节次列 + 周一..周日；显式定位，数据行从第 2 行开始。
  const corner = el("div", "cell corner", "节次");
  corner.style.gridRow = "1";
  corner.style.gridColumn = "1";
  grid.append(corner);
  WEEK_DAYS.forEach((day, dayIndex) => {
    const h = el("div", "cell day-head", DAY_LABELS[day]);
    h.style.gridRow = "1";
    h.style.gridColumn = String(dayIndex + 2);
    if (day === todayKey) h.classList.add("today");
    grid.append(h);
  });

  const classEntries = layout.entries.filter((entry) => entry.type === "class");
  // 先解析每个物理 class 时间点属于哪个连堂块；只有块的锚点渲染格子。
  const resolvedByDay = new Map<DayKey, Array<ClassEntry | null>>();
  for (const day of WEEK_DAYS) {
    resolvedByDay.set(day, classEntries.map((entry) => resolveEntry(schedule, day, layout, entry, week)));
  }

  classEntries.forEach((entry, index) => {
    const row = index + 2;

    const head = el("div", "cell slot-head");
    head.style.gridRow = String(row);
    head.style.gridColumn = "1";
    head.append(el("div", "slot-name", entry.name), el("div", "slot-time", `${entry.start}–${entry.end}`));
    grid.append(head);

    WEEK_DAYS.forEach((day, dayIndex) => {
      const resolved = resolvedByDay.get(day)?.[index] ?? null;
      // 被更早的连堂块覆盖的行不再渲染，由锚点格子的 grid-row span 占位。
      if (resolved && resolved.blockStart !== entry.id) return;

      const cell = el("div", "cell class-cell");
      cell.style.gridRow = resolved ? `${row} / span ${resolved.span}` : String(row);
      cell.style.gridColumn = String(dayIndex + 2);
      if (resolved) {
        const subject = schedule.subjects[resolved.subject];
        cell.classList.add("has-class");
        cell.style.borderLeftColor = subject.color;
        cell.append(el("div", "subject-name", subject.name));
        if (resolved.location) cell.append(el("div", "meta-line", resolved.location));
        if (subject.teacher) cell.append(el("div", "meta-line", subject.teacher));
        if (current && day === todayKey && current.blockStart === resolved.blockStart) {
          cell.classList.add("current");
        }
      }
      grid.append(cell);
    });
  });

  app.append(grid);
}

async function main(): Promise<void> {
  const app = document.getElementById("app");
  if (!app) return;
  try {
    const loaded = await loadSchedule();
    scheduleSummaries = loaded.summaries;
    render(loaded, new Date());
  } catch (err) {
    app.textContent = `课表加载失败：${describeError(err)}`;
  }
}

void main();
